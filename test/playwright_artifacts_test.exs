defmodule Fluffy.PlaywrightArtifactsTest.TraceCase do
  # Playwright.Test writes `trace.zip` in the `on_exit` its registration adds. A case
  # template's `setup` runs before the `use Playwright.Test` of its `using`, so this `on_exit` is
  # added before that one and runs after it, reading the path the test's setup puts in.
  @moduledoc false
  use ExUnit.CaseTemplate

  using opts do
    quote do
      use Playwright.Test, unquote(opts)
    end
  end

  setup context do
    {:ok, path} = Agent.start(fn -> nil end)

    on_exit(fn ->
      path = Agent.get(path, & &1)
      {:ok, entries} = :zip.extract(String.to_charlist(path), [:memory])
      File.rm_rf!(Path.dirname(path))
      trace = Enum.map_join(entries, "\n", fn {_name, contents} -> contents end)
      for expected <- context[:trace_has] || [], do: assert(trace =~ expected)
      for unexpected <- context[:trace_lacks] || [], do: refute(trace =~ unexpected)

      methods = action_methods(entries)
      for expected <- context[:actions_has] || [], do: assert(expected in methods)
      for unexpected <- context[:actions_lack] || [], do: refute(unexpected in methods)

      events = test_events(entries)

      for {title, source} <- context[:steps_at] || [] do
        assert %{"stack" => [frame | _]} = Enum.find(events, &match?(%{"type" => "before", "title" => ^title}, &1))
        assert_at_source!(context.file, frame, source)
      end

      if source = context[:error_at] do
        assert %{"stack" => [frame | _]} = Enum.find(events, &match?(%{"type" => "error"}, &1))
        assert_at_source!(context.file, frame, source)
      end
    end)

    %{trace_path: path}
  end

  @doc "Asserts that `frame` (a stack frame of the trace or report) is the line of `file` with `source`."
  def assert_at_source!(file, %{"file" => frame_file, "line" => line}, source),
    do: assert_at_source!(file, %{file: frame_file, line: line}, source)

  def assert_at_source!(file, %{file: frame_file, line: line}, source) do
    assert frame_file == file
    assert file |> File.read!() |> String.split("\n") |> Enum.at(line - 1) =~ source
  end

  # The events of `test.trace`: the test's steps and errors.
  defp test_events(entries) do
    for {name, contents} <- entries,
        Path.basename(List.to_string(name)) == "test.trace",
        line <- String.split(contents, "\n", trim: true),
        do: JSON.decode!(line)
  end

  # The protocol methods of the actions the browser recorded, in every context's `trace.trace`
  # (the archive prefixes each one's), each with its snapshots; `test.trace` holds the test's steps.
  defp action_methods(entries) do
    for {name, contents} <- entries,
        name = List.to_string(name),
        String.ends_with?(name, ".trace") and Path.basename(name) != "test.trace",
        line <- String.split(contents, "\n", trim: true),
        %{"type" => "before", "method" => method} <- [JSON.decode!(line)],
        do: method
  end
end

defmodule Fluffy.PlaywrightArtifactsTest do
  # Fluffy's side of Playwright.Test's recording: the contexts of a test's sessions are
  # the test's, and steps are its test steps.
  use ExUnit.Case, async: true
  use Fluffy.PlaywrightArtifactsTest.TraceCase
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator
  import Fluffy.Playwright

  alias Fluffy.Event
  alias Fluffy.FilePayload
  alias Fluffy.Support.HTTPFixtures
  alias Fluffy.Support.Server

  # Derived, so the trace's copy of this source file does not contain it.
  @secret "FLUFFY-" <> Base.encode16("upload secret of gringotts")

  @subtitle "past the harp"

  @moduletag Playwright.Test.use(trace: :on)

  setup %{trace_path: path} do
    trace_path = Playwright.Test.output_path("trace.zip")
    Agent.update(path, fn _ -> trace_path end)
  end

  @tag trace_has: [
         ~s("method":"goto"),
         ~s(internal:role=button[name=\\"Open popup\\"i]),
         ~s(Traced popup),
         ~s("url":"/stage")
       ]
  test "records every page of every session into the test's trace" do
    fixture =
      HTTPFixtures.register(fn request ->
        case request.path do
          "/start" -> %{body: html(~s|<button onclick="window.open('popup')">Open popup</button>|)}
          "/popup" -> %{body: html("<h1>Traced popup</h1>")}
        end
      end)

    :playwright
    |> start_session(base_url: Server.base_url())
    |> visit(HTTPFixtures.path(fixture, "/start"))
    |> then(fn session ->
      pending = wait_for(session, Event.popup())
      click(session, by_role(:button, name: "Open popup"))
      switch_page(session, await(pending))
    end)
    |> assert("Traced popup" |> by_text() |> visible())

    :playwright |> start_session(base_url: Server.base_url()) |> visit("/stage")
  end

  # Fluffy's own calls around them (its document probes and LiveView waits) are internal: no
  # actions, so no snapshots.
  @tag actions_has: ["goto", "click", "expect"], actions_lack: ["evaluateExpression", "waitForFunction", "addInitScript"]
  test "records the test's actions but not Fluffy's own calls" do
    :playwright
    |> start_session(base_url: Server.base_url())
    |> visit("/live/three-heads")
    |> click(by_role(:button, name: "Play the flute"))
    |> assert("Sleeping heads: 1" |> by_text() |> visible())
  end

  @tag trace_has: ["Outer workflow", "Inner operation", Path.absname(__ENV__.file)]
  test "records steps as nested test steps with source locations" do
    :playwright
    |> start_session(base_url: Server.base_url())
    |> visit("/stage")
    |> step("Outer workflow", fn session ->
      step(session, "Inner operation", fn session ->
        Fluffy.Playwright.evaluate(session, "document.body.dataset.stepped = 'yes'")
        session
      end)
    end)
  end

  @tag trace_has: ["Approach Fluffy", "Tiptoe in", ~s("subtitle":"#{@subtitle}"), Path.absname(__ENV__.file)]
  test "records a Phoenix session's steps with Playwright.Test.step's options" do
    :phoenix
    # `use Playwright.Test, trace: :on`, forwarded from a template's `using`, records with no tag.
    |> start_session(endpoint: Fluffy.Support.Web.Endpoint)
    |> step("Approach Fluffy", fn session ->
      step(session, "Tiptoe in", &visit(&1, "/chamber"), subtitle: @subtitle)
    end)
  end

  @tag trace_has: ["set_input_files", "setInputFiles"], trace_lacks: [@secret]
  test "does not copy in-memory upload contents into the trace" do
    :playwright
    |> Fluffy.Support.Case.session_for_html(~s(<label>Attachment <input type="file"></label>),
      base_url: Server.base_url()
    )
    |> set_input_files(by_label("Attachment"), %FilePayload{
      name: "private.txt",
      bytes: @secret,
      # `use Fluffy.Assert` after a template's `use Playwright.Test`: its assertions record steps,
      # ExUnit's and Fluffy's own with a message, and typed expectations still run.
      content_type: "text/plain"
    })
  end

  defp html(body), do: "<!doctype html><html><body>#{body}</body></html>"
end

defmodule Fluffy.PlaywrightArtifactsTest.StepLocationsTest do
  # Fluffy's calls are steps, and Fluffy's frames library frames: the trace and the report
  # locate the steps, Playwright's inside them and their errors at the test's line, not in
  # Fluffy. ExUnit's stacktraces keep every frame.
  use Fluffy.PlaywrightArtifactsTest.TraceCase, async: true, trace: :on
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator
  import Fluffy.PlaywrightArtifactsTest.TraceCase, only: [assert_at_source!: 3]

  alias Fluffy.Expect.Internal
  alias Fluffy.Internal.Step
  alias Fluffy.Support.Server
  alias Playwright.Test.Results

  @flute ~s|click by_role(:button, name: "Play the flute")|
  @heads ~s|assert_has by_text("Sleeping heads: 1")|
  @basilisk ~s|assert_has by_text("Basilisk")|
  # Built as Fluffy titles them, so they can't drift.
  @visible_heads Step.assertion_title("assert", Internal.describe(visible(by_text("Sleeping heads: 1"))))
  @no_error Step.assertion_title("refute", Internal.describe(page_title("Error")))

  setup %{trace_path: path} do
    trace_path = Playwright.Test.output_path("trace.zip")
    Agent.update(path, fn _ -> trace_path end)
  end

  @tag steps_at: [
         {~s|visit "/live/three-heads"|, ~s|visit("/live/three-heads")|},
         {@flute, ~s|click(by_role(:button, name: "Play the flute"))|},
         {@heads, ~s|assert_has(by_text("Sleeping heads: 1"))|},
         {@visible_heads, ~s|assert("Sleeping heads: 1" \|> by_text() \|> visible())|},
         {@no_error, ~s|refute(page_title("Error"))|},
         # Playwright's steps inside them, as Fluffy's frames are library frames.
         {"Navigate", ~s|visit("/live/three-heads")|},
         {"Click", ~s|click(by_role(:button, name: "Play the flute"))|},
         {~s(Expect "not toHaveCount"), ~s|assert_has(by_text("Sleeping heads: 1"))|},
         # Its step is in a private helper, which every `evaluate` clause calls.
         {~s|evaluate "document.title"|, ~s|evaluate(session, "document.title")|}
       ]
  test "locates an action and an assertion at the test's lines" do
    session =
      :playwright
      |> start_session(base_url: Server.base_url())
      |> visit("/live/three-heads")
      |> click(by_role(:button, name: "Play the flute"))
      |> assert_has(by_text("Sleeping heads: 1"))
      |> assert("Sleeping heads: 1" |> by_text() |> visible())
      |> refute(page_title("Error"))

    Fluffy.Playwright.evaluate(session, "document.title")

    steps = report_steps()
    assert_at_source!(__ENV__.file, steps[@flute].location, ~s|click(by_role(:button, name: "Play the flute"))|)
    assert_at_source!(__ENV__.file, steps[@heads].location, ~s|assert_has(by_text("Sleeping heads: 1"))|)
    assert_at_source!(__ENV__.file, steps[@visible_heads].location, ~s|assert("Sleeping heads: 1" \|> by_text()|)
    assert_at_source!(__ENV__.file, steps[@no_error].location, ~s|refute(page_title("Error"))|)
  end

  # The last call is a tail call: Playwright.Test's `test` keeps the test's frame.
  @tag steps_at: [{@flute, ~s|click(by_role(:button, name: "Play the flute"))|}]
  test "locates the test's last call at its line" do
    :playwright
    |> start_session(base_url: Server.base_url())
    |> visit("/live/three-heads")
    |> click(by_role(:button, name: "Play the flute"))
  end

  @tag steps_at: [{~s|visit "/chamber"|, ~s|visit("/chamber")|}, {@basilisk, "assert_has(session, "}]
  test "reports a failed assertion's error at the test's line" do
    session = :playwright |> start_session(base_url: Server.base_url()) |> visit("/chamber")

    stacktrace =
      try do
        assert_has(session, by_text("Basilisk"), timeout: :once)
      rescue
        ExUnit.AssertionError -> __STACKTRACE__
      end

    # ExUnit's stacktrace keeps Fluffy's frames, above the test's.
    assert [{_module, _function, _arity, first} | _] = stacktrace
    assert to_string(first[:file]) =~ ~r"^lib/fluffy/"
    assert {__MODULE__, _function, _arity, location} = Enum.find(stacktrace, &(elem(&1, 0) == __MODULE__))
    assert_at_source!(__ENV__.file, frame(location), "assert_has(session, ")

    # The report's leaves them out.
    assert %{error: %{stack: stack}} = report_steps()[@basilisk]
    first_frame = stack |> String.split("\n") |> Enum.find(&String.starts_with?(&1, "    at "))
    assert first_frame =~ "(#{__ENV__.file}:#{location[:line]}:"
  end

  # An expected failure: the test's error, from its last call, is at that call.
  @tag Playwright.Test.fail()
  @tag steps_at: [{@basilisk, ~s|assert_has(by_text("Basilisk"), timeout: :once)|}],
       error_at: ~s|assert_has(by_text("Basilisk"), timeout: :once)|
  test "reports the error of the test's last call at its line" do
    :playwright
    |> start_session(base_url: Server.base_url())
    |> visit("/chamber")
    |> assert_has(by_text("Basilisk"), timeout: :once)
  end

  @tag steps_at: [
         {~s|visit "/chamber"|, ~s|visit("/chamber")|},
         {~s|refute_has by_text("Basilisk")|, ~s|refute_has(by_text("Basilisk"))|}
       ]
  test "locates a Phoenix session's calls at the test's lines" do
    :phoenix
    |> start_session()
    |> visit("/chamber")
    |> refute_has(by_text("Basilisk"))
  end

  test "runs the calls outside a test, with nothing to record into" do
    session = :phoenix |> start_session() |> visit("/chamber")
    test = self()

    spawn(fn -> send(test, {:outside, session |> refute_has(by_text("Basilisk")) |> title()}) end)

    assert_receive {:outside, "Sleeping chamber"}
  end

  test "keeps the line of an error in a pass callback" do
    session = :phoenix |> start_session() |> visit("/chamber")

    stacktrace =
      try do
        # On its own line, not the assert's.
        expectation =
          pass(
            fn _session ->
              raise "The Basilisk wakes"
            end,
            timeout: :once
          )

        assert(session, expectation)
      rescue
        ExUnit.AssertionError -> __STACKTRACE__
      end

    assert Enum.any?(stacktrace, fn {_module, _function, _arity, location} ->
             Path.expand(to_string(location[:file])) == __ENV__.file and
               __ENV__.file |> File.read!() |> String.split("\n") |> Enum.at(location[:line] - 1) =~
                 "raise \"The Basilisk"
           end)
  end

  # On Phoenix, the app runs in the test's process: its frames stay in the stacktrace.
  test "keeps the app's frames in a Phoenix request's error" do
    session = start_session(:phoenix)

    stacktrace =
      try do
        visit(session, "/burnt-howler")
      rescue
        _error -> __STACKTRACE__
      end

    assert Enum.any?(stacktrace, &match?({Fluffy.Support.Web.PageController, :burnt_howler, 2, _location}, &1))
  end

  defp frame(location), do: %{file: Path.expand(to_string(location[:file])), line: location[:line]}

  # The report's steps by title: the rows the reporter reads (`take_steps/1`), which
  # `Playwright.Test.TestInfo`, private to the pinned PlaywrightEx, keeps while the test runs.
  defp report_steps do
    for {_key, step} <- :ets.match_object(Results.table(), {{:test_info, self(), {:step, :_}}, :_}),
        into: %{},
        do: {step.title, step}
  end
end

defmodule Fluffy.PlaywrightArtifactsTest.UseOptionsTest do
  use Fluffy.PlaywrightArtifactsTest.TraceCase, async: true, trace: :on

  import Fluffy

  setup %{trace_path: path} do
    trace_path = Playwright.Test.output_path("trace.zip")
    Agent.update(path, fn _ -> trace_path end)
  end

  @tag trace_has: [~s("method":"goto")]
  test "records the trace of its option" do
    :playwright |> start_session(base_url: Fluffy.Support.Server.base_url()) |> visit("/stage")
  end
end

defmodule Fluffy.PlaywrightArtifactsTest.AssertStepsTest do
  use Fluffy.PlaywrightArtifactsTest.TraceCase, async: true, trace: :on
  use Fluffy.Assert

  import Fluffy.Locator

  alias Fluffy.Support.Case

  setup %{trace_path: path} do
    trace_path = Playwright.Test.output_path("trace.zip")
    Agent.update(path, fn _ -> trace_path end)
  end

  # Derived, as the trace's copy of this source file would match a literal title.
  @owl "An owl reaches " <> "Privet Drive"
  @howler "No howler " <> "today"
  @sum "2 + 2" <> " == 4"
  @product "3 * 3" <> " == 9"
  @fluffy_variable "val" <> "ue"

  # With the caller's expression, not Fluffy's (`value`), and `refute match?` once.
  @tag trace_has: [
         ~s(Expect \\"assert\\"),
         ~s("title":"#{@owl}"),
         ~s("expression":"#{@sum}"),
         ~s("expression":"#{@product}"),
         ~s("title":"#{@howler}")
       ],
       trace_lacks: [~s("expression":"#{@fluffy_variable}")]
  test "records ExUnit assertions and Fluffy's with a message as steps" do
    assert 1 + 1 == 2
    assert(2 + 2 == 4, @owl)
    assert(3 * 3 == 9, "Hedwig #{:flies}")
    refute(nil, @howler)
    refute match?({:ok, _}, Process.get(:owl_post))

    :static |> Case.session_for_html("<p>Hedwig</p>") |> assert(visible(by_text("Hedwig")))
  end

  @letter "A letter " <> "for Harry"

  # Each is Playwright's matcher step, with the assertions in it as steps of their own.
  @tag trace_has: [~s(Expect \\"toPass\\"), ~s(Expect \\"poll assert\\"), ~s("title":"#{@letter}")]
  test "records pass and poll as steps" do
    :static
    |> Case.session_for_html("<p>Hedwig</p>")
    |> assert(
      pass(fn session ->
        assert(:letter, @letter)
        assert_has(session, by_text("Hedwig"), timeout: :once)
      end)
    )
    |> assert(poll(fn _session -> 1 end, &assert(&1 == 1)))
  end
end

defmodule Fluffy.PlaywrightArtifactsTest.AssertStepsOffTest do
  # With `assert_steps: false`, `use Fluffy.Assert` imports ExUnit's assertions: no steps.
  use Fluffy.PlaywrightArtifactsTest.TraceCase, async: true, trace: :on, assert_steps: false
  use Fluffy.Assert

  import Fluffy.Locator

  setup %{trace_path: path} do
    trace_path = Playwright.Test.output_path("trace.zip")
    Agent.update(path, fn _ -> trace_path end)
  end

  @owl "An owl reaches " <> "Privet Drive"

  @tag trace_lacks: [~s(Expect \\"assert\\"), @owl]
  test "records no assertion steps" do
    assert 1 + 1 == 2
    assert(:letter, @owl)

    :static |> Fluffy.Support.Case.session_for_html("<p>Hedwig</p>") |> assert(visible(by_text("Hedwig")))
  end
end
