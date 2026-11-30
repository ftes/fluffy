defmodule Fluffy.Support.Web.HowlerLive do
  @moduledoc false
  # Logs, queries the sandbox, starts a Task and raises: the server's side of a trace
  # (`Fluffy.ServerTraceTest`).

  use Phoenix.LiveView

  alias Fluffy.Support.Repo

  require Logger

  @impl true
  def mount(params, _session, socket) do
    # The test broadcasts on its own topic: a PubSub-driven update.
    if connected?(socket) and params["topic"], do: Phoenix.PubSub.subscribe(Fluffy.TestPubSub, params["topic"])
    %{rows: [[owls]]} = Repo.query!("SELECT 3")
    Logger.warning("Howler for Ron, connected: #{connected?(socket)}")

    {:ok,
     socket |> assign(:shouted, false) |> assign(:owls, owls) |> assign(:news, nil) |> assign_async(:reply, &reply/0)}
  end

  @impl true
  def handle_info({:news, news}, socket) do
    Logger.warning("Owl post: #{news}")
    {:noreply, assign(socket, :news, news)}
  end

  # LiveView 1.1 passes on the `assign_async` Task's exit, which the sandbox's `trap_exit` traps.
  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def handle_event("open", _params, socket) do
    Repo.query!("SELECT 'RONALD WEASLEY'")
    Logger.error("RONALD WEASLEY! How dare you steal that car!")
    {:noreply, assign(socket, :shouted, true)}
  end

  def handle_event("burn", _params, _socket), do: raise("the Howler burst into flames")

  # A Task of the LiveView: its query and log line are the LiveView's test's.
  defp reply do
    Repo.query!("SELECT 'sorry, mum'")
    Logger.warning("Ron writes back")
    {:ok, %{reply: "sorry, mum"}}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main>
      <h1>Howler</h1>
      <p :if={@shouted}>The Howler shouted</p>
      <p>Owls: {@owls}</p>
      <p :if={@news}>News: {@news}</p>
      <.async_result :let={reply} assign={@reply}>Reply: {reply}</.async_result>
      <button type="button" phx-click="open">Open the Howler</button>
      <button type="button" phx-click="burn">Burn the Howler</button>
      <.link navigate="/live/three-heads">To Fluffy</.link>
    </main>
    """
  end
end
