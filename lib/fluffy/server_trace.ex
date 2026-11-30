defmodule Fluffy.ServerTrace do
  @moduledoc false
  # The server's side of a Playwright session in its test's trace (`Playwright.Test.ServerTrace`):
  # the app's requests, LiveView callbacks and queries as steps under the browser action in
  # flight, and their log lines. Telemetry handlers, attached when Fluffy starts, run in the
  # process that emits the event.
  #
  # A request or LiveView process belongs to the test whose sandbox metadata the browser sends
  # (`Fluffy.Sandbox.metadata_header/1`, whose owner is the test): the endpoint's `:start`
  # handler adopts it from the request's header, the LiveView `:mount` `:start` handler from the
  # socket's connect info. Both run before the app's code: the endpoint's telemetry plug follows
  # the sandbox plug, and LiveView's mount span wraps its `on_mount` hooks. Processes with an
  # adopted one in `$callers` (`assign_async`, `Task`s) belong to its test too.

  alias Playwright.Test.ServerTrace

  @spans {__MODULE__, :spans}

  @doc "Attaches the handlers, for the endpoint, router, LiveViews and the `ecto_repos`' queries."
  def attach do
    _ = :telemetry.detach(__MODULE__)

    spans =
      for prefix <- [
            [:phoenix, :endpoint],
            [:phoenix, :router_dispatch],
            [:phoenix, :live_view, :mount],
            [:phoenix, :live_view, :handle_params],
            [:phoenix, :live_view, :handle_event],
            [:phoenix, :live_component, :handle_event]
          ],
          suffix <- [:start, :stop, :exception],
          # Plug.Telemetry's endpoint events have no `:exception`.
          prefix != [:phoenix, :endpoint] or suffix != :exception,
          do: prefix ++ [suffix]

    :telemetry.attach_many(__MODULE__, spans ++ query_events(), &__MODULE__.handle_event/4, nil)
  end

  defp query_events do
    for repo <- Application.get_env(:fluffy, :ecto_repos, []),
        Code.ensure_loaded?(repo) and function_exported?(repo, :config, 0),
        do: Keyword.get(repo.config(), :telemetry_prefix, default_prefix(repo)) ++ [:query]
  end

  # `Ecto.Repo`'s default `:telemetry_prefix`.
  defp default_prefix(repo), do: repo |> Module.split() |> Enum.map(&(&1 |> Macro.underscore() |> String.to_atom()))

  @doc false
  def handle_event(event, measurements, metadata, config) do
    handle(event, measurements, metadata, config)
  rescue
    # A handler that raises is detached: none escapes.
    _exception -> :ok
  end

  defp handle([:phoenix, :endpoint, :start], _measurements, %{conn: conn}, _config) do
    case Fluffy.Sandbox.owner(conn) do
      nil -> ServerTrace.forget()
      owner -> ServerTrace.adopt(owner)
    end

    open(:endpoint)
  end

  defp handle([:phoenix, :endpoint, :stop], _measurements, %{conn: conn}, _config) do
    # A raised request's span closes at the router's exception: it reaches no endpoint `:stop`.
    close(:endpoint, "#{conn.method} #{conn.request_path} → #{conn.status}",
      params: [status: conn.status, request_id: request_id(conn), params: conn.params],
      error: if(conn.status >= 500, do: "#{conn.status} #{Plug.Conn.Status.reason_phrase(conn.status)}")
    )
  end

  defp handle([:phoenix, :router_dispatch, :start], _measurements, _metadata, _config), do: open(:router_dispatch)

  defp handle([:phoenix, :router_dispatch, :stop], _measurements, metadata, _config),
    do: close(:router_dispatch, route_title(metadata), params: route_params(metadata))

  defp handle([:phoenix, :router_dispatch, :exception], _measurements, metadata, _config) do
    error = error(metadata)
    close(:router_dispatch, route_title(metadata), params: route_params(metadata), error: error)
    %{conn: conn} = metadata
    close(:endpoint, "#{conn.method} #{conn.request_path}", params: [request_id: request_id(conn)], error: error)
  end

  defp handle([:phoenix, :live_view, :mount, :start], _measurements, %{socket: socket}, _config) do
    # A connected mount runs in the LiveView's own process; a disconnected one in the request's.
    if Phoenix.LiveView.connected?(socket) do
      case Fluffy.Sandbox.owner(socket) do
        nil -> ServerTrace.forget()
        owner -> ServerTrace.adopt(owner)
      end
    end

    open(:live)
  end

  defp handle([:phoenix, kind, callback, suffix], _measurements, metadata, _config)
       when kind in [:live_view, :live_component] and callback in [:mount, :handle_params, :handle_event] do
    case suffix do
      :start ->
        open(:live)

      :stop ->
        close(:live, live_title(kind, callback, metadata), params: live_params(metadata))

      :exception ->
        close(:live, live_title(kind, callback, metadata), params: live_params(metadata), error: error(metadata))
    end
  end

  defp handle(event, measurements, %{repo: repo} = metadata, _config) do
    if List.last(event) == :query and ServerTrace.tracing?() do
      stop = System.monotonic_time()
      start = stop - (measurements[:total_time] || 0)

      error =
        case metadata[:result] do
          {:error, exception} when is_exception(exception) -> Exception.message(exception)
          {:error, reason} -> inspect(reason)
          _ok -> nil
        end

      ServerTrace.span(metadata.query, start, stop,
        params: [repo: repo, source: metadata[:source], params: metadata[:params]],
        error: error
      )
    end
  end

  defp handle(_event, _measurements, _metadata, _config), do: :ok

  # The spans this process opened, innermost first, by kind: a raised callback's `:exception`
  # closes its own.
  defp open(kind) do
    if span = ServerTrace.start_span(), do: Process.put(@spans, [{kind, span} | Process.get(@spans, [])])
  end

  defp close(kind, title, options) do
    case List.keytake(Process.get(@spans, []), kind, 0) do
      {{^kind, span}, spans} ->
        Process.put(@spans, spans)
        ServerTrace.stop_span(span, title, options)

      nil ->
        :ok
    end
  end

  defp request_id(conn), do: conn |> Plug.Conn.get_resp_header("x-request-id") |> List.first()

  defp route_title(%{plug: plug, plug_opts: action} = metadata) do
    case metadata do
      %{phoenix_live_view: {view, nil, _options, _extra}} -> "live #{inspect(view)}"
      %{phoenix_live_view: {view, live_action, _options, _extra}} -> "live #{inspect(view)} #{inspect(live_action)}"
      _metadata -> "#{inspect(plug)} #{inspect(action)}"
    end
  end

  defp route_title(_metadata), do: "dispatch"

  defp route_params(metadata), do: [route: metadata[:route], plug: metadata[:plug], plug_opts: metadata[:plug_opts]]

  defp live_title(kind, callback, metadata) do
    module = if kind == :live_component, do: metadata[:component], else: metadata[:socket] && metadata.socket.view
    event = if callback == :handle_event, do: " #{inspect(metadata[:event])}", else: ""
    "#{callback}#{event} #{inspect(module)}"
  end

  defp live_params(metadata), do: [params: metadata[:params], uri: metadata[:uri]]

  # A raise in a plug arrives wrapped (`Plug.Conn.WrapperError`).
  defp error(%{reason: %Plug.Conn.WrapperError{kind: kind, reason: reason, stack: stack}}),
    do: Exception.format_banner(kind, reason, stack)

  defp error(%{kind: kind, reason: reason} = metadata),
    do: Exception.format_banner(kind, reason, metadata[:stacktrace] || [])

  defp error(_metadata), do: "exception"
end
