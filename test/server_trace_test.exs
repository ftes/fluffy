defmodule Fluffy.ServerTraceTest.TraceCase do
  # Reads the test's `test.trace` after Playwright.Test writes it: this `on_exit` is added before
  # the one of the `use Playwright.Test` in `using`, so it runs after it (as
  # `Fluffy.PlaywrightArtifactsTest.TraceCase`). The test's `check_trace/1` gets the trace's
  # steps (`before` events with their `after`'s `error`, and `parent`, the parent's title) and log
  # lines.
  @moduledoc false
  use ExUnit.CaseTemplate

  using opts do
    quote do
      use Playwright.Test, unquote(opts)

      import Fluffy.ServerTraceTest.TraceCase, only: [check_trace: 1]
    end
  end

  setup do
    {:ok, check} = Agent.start(fn -> nil end)

    on_exit(fn ->
      {path, check} = Agent.get(check, & &1)
      {:ok, entries} = :zip.extract(String.to_charlist(path), [:memory])
      File.rm_rf!(Path.dirname(path))
      {_name, contents} = List.keyfind(entries, ~c"test.trace", 0)
      check.(trace(contents))
    end)

    %{check_trace: check}
  end

  @doc "Runs `fun` on the test's trace once it is written (the test's dir is known once it runs)."
  defmacro check_trace(fun) do
    quote do
      path = Playwright.Test.output_path("trace.zip")
      Agent.update(var!(context).check_trace, fn _ -> {path, unquote(fun)} end)
    end
  end

  defp trace(contents) do
    events = contents |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)
    titles = Map.new(for %{"type" => "before"} = event <- events, do: {event["callId"], event["title"]})
    errors = Map.new(for %{"type" => "after"} = event <- events, do: {event["callId"], event["error"]})

    steps =
      for %{"type" => "before"} = event <- events,
          do: Map.merge(event, %{"parent" => titles[event["parentId"]], "error" => errors[event["callId"]]})

    lines = for %{"type" => type, "text" => text} <- events, type in ["stdout", "stderr"], do: {type, text}
    %{steps: steps, lines: lines}
  end
end

defmodule Fluffy.ServerTraceTest do
  # The server's side of a Playwright session in its test's trace (`Fluffy.ServerTrace`): the
  # requests, LiveView callbacks and queries as steps under the browser actions, and the log
  # lines (`config :logger, level: :warning` lets warnings and errors through).
  use ExUnit.Case, async: true
  use Fluffy.ServerTraceTest.TraceCase, trace: :on

  import Fluffy
  import Fluffy.Expect
  import Fluffy.Locator

  alias Fluffy.Support.Server
  alias Fluffy.Support.Web.Endpoint

  # The console stays quiet; the trace still gets the lines.
  @moduletag :capture_log

  setup {Fluffy.Support.Case, :start_sandbox}

  defp step(trace, title), do: Enum.find(trace.steps, &(&1["title"] == title)) || flunk("no step #{inspect(title)}")
  defp steps(trace, title), do: Enum.filter(trace.steps, &(&1["title"] == title))
  defp line?(trace, type, text), do: Enum.any?(trace.lines, fn {t, line} -> t == type and line =~ text end)

  test "a LiveView's requests, mounts, events and queries, under the browser's actions", context do
    topic = "owlery-#{System.unique_integer([:positive])}"

    :playwright
    |> start_session(base_url: Server.base_url(), endpoint: Endpoint)
    |> visit("/live/howler?topic=#{topic}")
    |> expect("Reply: sorry, mum" |> by_text() |> to_be_visible())
    |> click(by_role(:button, name: "Open the Howler"))
    |> expect("The Howler shouted" |> by_text() |> to_be_visible())
    # The LiveView crashes and rejoins in a new process: the Howler is unopened again.
    |> click(by_role(:button, name: "Burn the Howler"))
    |> expect("The Howler shouted" |> by_text() |> to_be_hidden())
    |> tap(fn _session -> Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, {:news, "Errol crashed"}) end)
    |> expect("News: Errol crashed" |> by_text() |> to_be_visible())
    |> click(by_role(:link, name: "To Fluffy"))
    |> click(by_role(:button, name: "Play the flute"))
    |> expect("Sleeping heads: 1" |> by_text() |> to_be_visible())

    check_trace(fn trace ->
      # The static render, in the request's process.
      request = step(trace, "GET /live/howler → 200")
      assert request["parent"] == "Navigate"
      assert request["params"]["status"] == "200"
      assert step(trace, "live Fluffy.Support.Web.HowlerLive")["parent"] == request["title"]

      [static_mount, connected_mount, rejoined_mount] = steps(trace, "mount Fluffy.Support.Web.HowlerLive")
      assert static_mount["parent"] == "live Fluffy.Support.Web.HowlerLive"
      # Each LiveView process is adopted at its mount, before its own queries.
      for mount <- [static_mount, connected_mount, rejoined_mount],
          do: assert(Enum.any?(trace.steps, &(&1["title"] == "SELECT 3" and &1["parentId"] == mount["callId"])))

      open = step(trace, ~s(handle_event "open" Fluffy.Support.Web.HowlerLive))
      assert open["parent"] == "Click"
      assert step(trace, "SELECT 'RONALD WEASLEY'")["parentId"] == open["callId"]

      assert %{"message" => "** (RuntimeError) the Howler burst into flames"} =
               step(trace, ~s(handle_event "burn" Fluffy.Support.Web.HowlerLive))["error"]

      # A live navigation's LiveView, and its event.
      step(trace, "mount Fluffy.Support.Web.CounterLive")
      assert step(trace, ~s(handle_event "increment" Fluffy.Support.Web.CounterLive))["parent"] == "Click"

      assert line?(trace, "stdout", "Howler for Ron, connected: false")
      assert Enum.count(trace.lines, fn {_type, line} -> line =~ "Howler for Ron, connected: true" end) == 2
      assert line?(trace, "stderr", "RONALD WEASLEY! How dare you steal that car!")
      assert line?(trace, "stderr", "the Howler burst into flames")
      # The `assign_async` Task's query and line, and a PubSub message's.
      assert length(steps(trace, "SELECT 'sorry, mum'")) == 2
      assert line?(trace, "stdout", "Ron writes back")
      assert line?(trace, "stdout", "Owl post: Errol crashed")
    end)
  end

  test "a raised request's spans are failed", context do
    :playwright
    |> start_session(base_url: Server.base_url(), endpoint: Endpoint)
    |> visit("/burnt-howler")

    check_trace(fn trace ->
      request = step(trace, "GET /burnt-howler")
      assert request["parent"] == "Navigate"
      assert request["error"]["message"] == "** (RuntimeError) the Howler burst into flames"
      dispatch = step(trace, "Fluffy.Support.Web.PageController :burnt_howler")
      assert dispatch["parentId"] == request["callId"]
      assert dispatch["error"]["message"] == "** (RuntimeError) the Howler burst into flames"
    end)

    # Tests at once against one endpoint: each trace has its own LiveView's lines only.
  end
end

for owl <- ~w(Hedwig Pigwidgeon Errol) do
  defmodule Module.concat(Fluffy.ServerTraceTest, owl) do
    use ExUnit.Case, async: true
    use Fluffy.ServerTraceTest.TraceCase, trace: :on

    import Fluffy
    import Fluffy.Expect
    import Fluffy.Locator

    alias Fluffy.Support.Server
    alias Fluffy.Support.Web.Endpoint

    # The console stays quiet; the trace still gets the lines.
    @moduletag :capture_log

    setup {Fluffy.Support.Case, :start_sandbox}

    @owl owl
    test "the lines of #{@owl}'s own LiveView", context do
      session = start_session(:playwright, base_url: Server.base_url(), endpoint: Endpoint)
      session = visit(session, "/live/howler?topic=#{@owl}")

      for n <- 1..3 do
        Phoenix.PubSub.broadcast(Fluffy.TestPubSub, @owl, {:news, "#{@owl} #{n}"})
        expect(session, "News: #{@owl} #{n}" |> by_text() |> to_be_visible())
      end

      check_trace(fn trace ->
        posts = for {_type, line} <- trace.lines, [_, post] <- [Regex.run(~r/Owl post: (.*)$/, line)], do: post
        assert posts == for(n <- 1..3, do: "#{@owl} #{n}")
      end)
    end
  end
end
