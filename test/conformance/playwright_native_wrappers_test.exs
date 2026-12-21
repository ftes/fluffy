defmodule Fluffy.Conformance.PlaywrightNativeWrappersTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.HTTPFixtures
  alias Playwright.TargetClosedError
  alias Playwright.Test

  @moduletag driver: :playwright

  describe "options in the argument position" do
    # As in Playwright, page evaluation has no timeout.
    test "evaluate on the page rejects options, timeout: included" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      for options <- [[timeout: 1_000], [signal: :none]] do
        assert_raise NimbleOptions.ValidationError, ~r/unknown options/, fn ->
          Fluffy.Playwright.evaluate(session, "1", options)
        end

        assert_raise NimbleOptions.ValidationError, ~r/unknown options/, fn ->
          Fluffy.Playwright.evaluate(session, "1", nil, options)
        end
      end

      assert Fluffy.Playwright.evaluate(session, "value => value", "arg", []) == "arg"
    end

    test "evaluate keeps other lists as JavaScript arrays" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert Fluffy.Playwright.evaluate(session, "value => Array.isArray(value) && value.length === 0", []) == true
      assert Fluffy.Playwright.evaluate(session, "value => value", [1, "two"]) == [1, "two"]
      assert Fluffy.Playwright.evaluate(session, "value => value", [%{a: 1}]) == [%{"a" => 1}]
      assert Fluffy.Playwright.evaluate(session, "value => Array.isArray(value)", [], []) == true
    end

    test "wait_for_function takes options in place of the argument" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert Fluffy.Playwright.wait_for_function(session, "() => true", timeout: 1_000) == session
      assert Fluffy.Playwright.wait_for_function(session, "() => true", nil, timeout: 1_000) == session

      assert_raise Fluffy.OperationError, ~r/wait_for_function.*[Tt]imeout/s, fn ->
        Fluffy.Playwright.wait_for_function(session, "() => false", timeout: 100)
      end

      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        Fluffy.Playwright.wait_for_function(session, "() => true", signal: :none)
      end
    end

    test "wait_for_function keeps other lists as JavaScript arrays" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert Fluffy.Playwright.wait_for_function(session, "value => Array.isArray(value) && value.length === 0", []) ==
               session

      assert Fluffy.Playwright.wait_for_function(session, "value => value[1] === 'two'", [1, "two"]) == session
    end
  end

  describe "css" do
    @html ~s|<style>#styled::before { content: "x"; color: rgb(0, 0, 255) }</style>
             <p id="styled" style="color: rgb(255, 0, 0)">Styled</p>|

    test "asserts a computed style, negated, by regular expression and on a pseudo-element" do
      target = by_css("#styled")

      :playwright
      |> session_for_html(@html)
      |> assert(css(target, "color", "rgb(255, 0, 0)"))
      |> refute(css(target, "color", "rgb(0, 0, 0)"))
      |> assert(css(target, "color", ~r/^rgb\(255/))
      |> assert(css(target, "color", "rgb(0, 0, 255)", pseudo: :before))
    end

    test "fails naming the property" do
      session = session_for_html(:playwright, @html)

      assert_raise ExUnit.AssertionError, ~r/to have CSS color "red"/, fn ->
        assert(session, css(by_css("#styled"), "color", "red", timeout: 100))
      end
    end

    test "rejects an unknown option" do
      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        css(by_css("#styled"), "color", "red", signal: :none)
      end
    end
  end

  test "js_property asserts a primitive or an object, negated" do
    html = ~s(<input id="field" value="hello">)
    field = by_css("#field")

    session =
      :playwright
      |> session_for_html(html)
      |> assert(js_property(field, "value", "hello"))
      |> refute(js_property(field, "value", "other"))
      |> assert(js_property(field, "disabled", false))

    Fluffy.Playwright.evaluate(session, "document.querySelector('#field').settings = {depth: 2}")
    assert(session, js_property(field, "settings", %{depth: 2}))

    assert_raise ExUnit.AssertionError, ~r/to have JS property value "other"/, fn ->
      assert(session, js_property(field, "value", "other", timeout: 100))
    end
  end

  describe "accessibility assertions" do
    test "role asserts the role, negated" do
      :playwright
      |> session_for_html("<button>Cast</button>")
      |> assert(role(by_text("Cast"), :button))
      |> refute(role(by_text("Cast"), :link))
    end

    test "accessible_name matches strings, regular expressions and ignore_case" do
      button = by_role(:button)

      :playwright
      |> session_for_html(~s(<button aria-label="Cast spell">x</button>))
      |> assert(accessible_name(button, "Cast spell"))
      |> assert(accessible_name(button, ~r/^Cast/))
      |> assert(accessible_name(button, "cast SPELL", ignore_case: true))
      |> refute(accessible_name(button, "Other"))
    end

    test "accessible_description reads the described-by text" do
      field = by_label("Name")

      :playwright
      |> session_for_html(~s(<label>Name <input aria-describedby="hint"></label><p id="hint">Your full name</p>))
      |> assert(accessible_description(field, "Your full name"))
      |> assert(accessible_description(field, "your FULL name", ignore_case: true))
      |> refute(accessible_description(field, "Other"))
    end

    test "accessible_error_message reads the error message" do
      field = by_label("Name")

      html =
        ~s(<label>Name <input aria-invalid="true" aria-errormessage="problem"></label><p id="problem">Too short</p>)

      :playwright
      |> session_for_html(html)
      |> assert(accessible_error_message(field, "Too short"))
      |> assert(accessible_error_message(field, ~r/short/))
      |> assert(accessible_error_message(field, "TOO short", ignore_case: true))
      |> refute(accessible_error_message(field, "Other"))
    end

    test "fail naming the expectation" do
      session = session_for_html(:playwright, ~s(<button aria-label="Cast">x</button>))

      assert_raise ExUnit.AssertionError, ~r/to have accessible name "Other"/, fn ->
        assert(session, accessible_name(by_role(:button), "Other", timeout: 100))
      end

      assert_raise ExUnit.AssertionError, ~r/to have role :link/, fn ->
        assert(session, role(by_role(:button), :link, timeout: 100))
      end
    end
  end

  describe "match_screenshot" do
    @html ~s|<div id="box" style="width: 60px; height: 40px; background: rgb(0, 128, 0)"></div>|

    @tag :tmp_dir
    test "writes a missing baseline at path:, then compares against it", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "nested/box.png")
      box = by_css("#box")
      session = session_for_html(:playwright, @html)

      notice = ExUnit.CaptureIO.capture_io(fn -> assert(session, match_screenshot(box, path: path)) end)
      assert notice =~ "A snapshot doesn't exist at #{path}, writing actual."
      baseline = File.read!(path)

      assert(session, match_screenshot(box, path: path))
      assert File.read!(path) == baseline

      paint(session, "rgb(200, 0, 0)")

      assert_raise ExUnit.AssertionError, ~r/to match the screenshot at/, fn ->
        assert(session, match_screenshot(box, path: path))
      end

      assert File.read!(path) == baseline
      assert File.exists?(Path.join(tmp_dir, "nested/box-actual.png"))
      assert File.exists?(Path.join(tmp_dir, "nested/box-diff.png"))
      assert File.exists?(Path.join(tmp_dir, "nested/box-expected.png"))
    end

    @tag :tmp_dir
    test "negation compares against the baseline and needs one", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "box.png")
      box = by_css("#box")
      session = session_for_html(:playwright, @html)

      assert_raise ExUnit.AssertionError, ~r/not .*to match the screenshot at/s, fn ->
        refute(session, match_screenshot(box, path: path))
      end

      refute File.exists?(path)
      ExUnit.CaptureIO.capture_io(fn -> assert(session, match_screenshot(box, path: path)) end)
      paint(session, "rgb(200, 0, 0)")
      refute(session, match_screenshot(box, path: path, timeout: 2_000))
    end

    @tag :tmp_dir
    test "page_match_screenshot compares the page", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "page.webp")
      session = session_for_html(:playwright, @html)

      ExUnit.CaptureIO.capture_io(fn -> assert(session, page_match_screenshot(path: path)) end)
      assert(session, page_match_screenshot(path: path, full_page: false, max_diff_pixels: 0))

      assert File.exists?(path)
      paint(session, "rgb(200, 0, 0)")

      assert_raise ExUnit.AssertionError, ~r/active page to match the screenshot at/, fn ->
        assert(session, page_match_screenshot(path: path))
      end
    end

    @tag :tmp_dir
    test "passes mask: as Fluffy locators", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "masked.png")
      box = by_css("#box")
      session = session_for_html(:playwright, @html)

      ExUnit.CaptureIO.capture_io(fn -> assert(session, match_screenshot(box, path: path, mask: [box])) end)
      paint(session, "rgb(200, 0, 0)")
      assert(session, match_screenshot(box, path: path, mask: [box]))
    end

    test "resolves name: through Playwright.Test's snapshot path" do
      path = Test.snapshot_path("fluffy-box.png", kind: :screenshot)
      on_exit(fn -> File.rm_rf!(Path.dirname(path)) end)
      session = session_for_html(:playwright, @html)

      ExUnit.CaptureIO.capture_io(fn -> assert(session, match_screenshot(by_css("#box"), name: "fluffy-box.png")) end)
      assert File.exists?(path)
      assert(session, match_screenshot(by_css("#box"), name: "fluffy-box.png"))
      paint(session, "rgb(200, 0, 0)")

      assert_raise ExUnit.AssertionError, ~r/to match the screenshot named "fluffy-box.png"/, fn ->
        assert(session, match_screenshot(by_css("#box"), name: "fluffy-box.png"))
      end
    end

    test "describes a screenshot named after the test without a file" do
      session = session_for_html(:playwright, @html)

      error =
        assert_raise ExUnit.AssertionError, fn ->
          refute(session, match_screenshot(by_css("#box")))
        end

      assert error.message =~ "to match the screenshot"
      refute error.message =~ "nil"
    end

    @tag :tmp_dir
    test "rejects timeout: :once, as a screenshot can't be taken at once", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "marauders-map.png")
      session = session_for_html(:playwright, @html)
      ExUnit.CaptureIO.capture_io(fn -> assert(session, match_screenshot(by_css("#box"), path: path)) end)

      for expectation <- [match_screenshot(by_css("#box"), path: path), page_match_screenshot(path: path)] do
        assert_raise ArgumentError, ~r/to_have_screenshot: timeout: :once checks once/, fn ->
          assert(session, expectation, timeout: :once)
        end
      end
    end

    test "rejects options that bypass tracking" do
      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        match_screenshot(by_css("#box"), path: "x.png", signal: :none)
      end
    end

    defp paint(session, color) do
      Fluffy.Playwright.evaluate(session, "color => { document.querySelector('#box').style.background = color }", color)
    end
  end

  describe "aria snapshots" do
    @html ~s(<section id="panel"><h1>Potions</h1><button>Cast</button></section>)

    test "snapshots include required fields" do
      session = session_for_html(:playwright, ~s(<input required aria-label="Potion">))
      assert Fluffy.Playwright.aria_snapshot(session) =~ ~s(textbox "Potion" [required])
    end

    test "aria_snapshot returns the snapshot of the page or a locator" do
      session = session_for_html(:playwright, @html)

      assert Fluffy.Playwright.aria_snapshot(session) =~ ~s(button "Cast")
      assert Fluffy.Playwright.aria_snapshot(session, timeout: 2_000) =~ ~s(heading "Potions")
      assert Fluffy.Playwright.aria_snapshot(session, by_role(:button)) =~ ~s(button "Cast")
      refute Fluffy.Playwright.aria_snapshot(session, by_role(:button), timeout: 2_000) =~ "heading"
    end

    test "aria_snapshot raises for a missing locator and rejects unknown options" do
      session = session_for_html(:playwright, @html)

      assert_raise Fluffy.OperationError, ~r/aria_snapshot.*[Tt]imeout/s, fn ->
        Fluffy.Playwright.aria_snapshot(session, by_css("#missing"), timeout: 100)
      end

      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        Fluffy.Playwright.aria_snapshot(session, signal: :none)
      end
    end

    test "match_aria_snapshot compares a locator or the page, negated" do
      :playwright
      |> session_for_html(@html)
      |> assert(match_aria_snapshot(by_css("#panel"), ~s(- button "Cast")))
      |> refute(match_aria_snapshot(by_css("#panel"), ~s(- button "Other")))
      |> assert(page_match_aria_snapshot(~s(- heading "Potions" [level=1])))
      |> refute(page_match_aria_snapshot(~s(- heading "Other")))
    end

    test "match_aria_snapshot fails with the current snapshot when none is given" do
      session = session_for_html(:playwright, @html)

      # As upstream, a new baseline waits out the timeout against an impossible match.
      assert_raise ExUnit.AssertionError, ~r/New snapshot:.*button "Cast"/s, fn ->
        assert(session, match_aria_snapshot(by_css("#panel"), "", timeout: 100))
      end
    end

    @tag tmp_dir: true
    test "match_aria_snapshot with path: writes a missing file, compares it and fails on a change", %{
      tmp_dir: tmp_dir
    } do
      session = session_for_html(:playwright, @html)
      file = Path.join(tmp_dir, "snapshots/panel.aria.yml")
      page_file = Path.join(tmp_dir, "page.aria.yml")

      # As upstream, writing a missing baseline waits out the timeout.
      ExUnit.CaptureIO.capture_io(fn ->
        session
        |> assert(match_aria_snapshot(by_css("#panel"), path: file, timeout: 100))
        |> assert(page_match_aria_snapshot(path: page_file, timeout: 100))
      end)

      assert File.read!(file) =~ ~s(button "Cast")
      assert File.read!(page_file) =~ ~s(button "Cast")

      session
      |> assert(match_aria_snapshot(by_css("#panel"), path: file))
      |> assert(page_match_aria_snapshot(path: page_file))

      changed = session_for_html(:playwright, String.replace(@html, "Cast", "Brew"))

      assert_raise ExUnit.AssertionError, ~r/to match the ARIA snapshot at .*panel\.aria\.yml/, fn ->
        assert(changed, match_aria_snapshot(by_css("#panel"), path: file, timeout: 100))
      end

      assert_raise ExUnit.AssertionError, ~r/active page to match the ARIA snapshot at .*page\.aria\.yml/, fn ->
        assert(changed, page_match_aria_snapshot(path: page_file, timeout: 100))
      end

      # As in Playwright, an argument error is no failed assertion.
      assert_raise RuntimeError, ~r/not both/, fn ->
        assert(session, match_aria_snapshot(by_css("#panel"), "- button", path: file))
      end
    end

    test "match_aria_snapshot fails naming the expectation" do
      session = session_for_html(:playwright, @html)
      path = Test.snapshot_path("fluffy-panel.aria.yml", kind: :aria)
      on_exit(fn -> File.rm_rf!(Path.dirname(path)) end)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, ~s(- button "Other"))

      assert_raise ExUnit.AssertionError, ~r/to match the ARIA snapshot named "fluffy-panel.aria.yml"/, fn ->
        assert(session, match_aria_snapshot(by_css("#panel"), name: "fluffy-panel.aria.yml", timeout: 100))
      end

      assert_raise ExUnit.AssertionError, ~r/to match the ARIA snapshot/, fn ->
        assert(session, match_aria_snapshot(by_css("#panel"), ~s(- button "Other"), timeout: 100))
      end

      assert_raise ExUnit.AssertionError, ~r/active page to match the ARIA snapshot/, fn ->
        assert(session, page_match_aria_snapshot(~s(- button "Other"), timeout: 100))
      end
    end
  end

  test "viewport_size returns the page's viewport" do
    session = session_for_html(:playwright, "<p>Harness</p>")
    size = %{width: 420, height: 300}

    assert session |> Fluffy.Playwright.set_viewport_size(size) |> Fluffy.Playwright.viewport_size() == size
  end

  describe "set_extra_http_headers" do
    test "sends the headers, replaces an earlier call and keeps the session's headers" do
      fixture = HTTPFixtures.register(fn _request -> %{body: "<p>Page</p>"} end)
      session = start_session(:playwright, extra_http_headers: %{"x-session" => "kept"})

      assert Fluffy.Playwright.set_extra_http_headers(session, %{"X-First" => "1"}) == session
      visit(session, HTTPFixtures.path(fixture, "/first"))

      session
      |> Fluffy.Playwright.set_extra_http_headers(%{"x-second" => "2"})
      |> visit(HTTPFixtures.path(fixture, "/second"))

      first = headers(fixture, "/first")
      assert {"x-first", "1"} in first
      assert {"x-session", "kept"} in first

      second = headers(fixture, "/second")
      assert {"x-second", "2"} in second
      assert {"x-session", "kept"} in second
      refute List.keymember?(second, "x-first", 0)
    end

    test "overrides a header of the same name" do
      fixture = HTTPFixtures.register(fn _request -> %{body: "<p>Page</p>"} end)

      :playwright
      |> start_session(extra_http_headers: %{"x-session" => "start"})
      |> Fluffy.Playwright.set_extra_http_headers(%{"X-Session" => "changed"})
      |> visit(HTTPFixtures.path(fixture, "/page"))

      assert {"x-session", "changed"} in headers(fixture, "/page")
    end

    defp headers(fixture, path) do
      fixture |> HTTPFixtures.requests() |> Enum.find(&(&1.path == path)) |> Map.fetch!(:headers)
    end
  end

  describe "add_script_tag and add_style_tag" do
    @tag :tmp_dir
    test "add_script_tag injects content, a file or a URL and is pipeable", %{tmp_dir: tmp_dir} do
      file = Path.join(tmp_dir, "script.js")
      File.write!(file, "window.fromFile = 'file'")

      fixture =
        HTTPFixtures.register(fn _request ->
          %{headers: [{"content-type", "text/javascript"}], body: "window.fromUrl = 'url'"}
        end)

      session =
        :playwright
        |> session_for_html("<p>Harness</p>")
        |> Fluffy.Playwright.add_script_tag(content: "window.fromContent = 'content'")
        |> Fluffy.Playwright.add_script_tag(path: file)
        |> Fluffy.Playwright.add_script_tag(url: HTTPFixtures.url(fixture, "/script.js"))

      assert Fluffy.Playwright.evaluate(session, "[window.fromContent, window.fromFile, window.fromUrl]") ==
               ["content", "file", "url"]
    end

    @tag :tmp_dir
    test "add_style_tag injects content or a file and is pipeable", %{tmp_dir: tmp_dir} do
      file = Path.join(tmp_dir, "style.css")
      File.write!(file, "#file { color: rgb(4, 5, 6) }")

      :playwright
      |> session_for_html(~s(<p id="content">Content</p><p id="file">File</p>))
      |> Fluffy.Playwright.add_style_tag(content: "#content { color: rgb(1, 2, 3) }")
      |> Fluffy.Playwright.add_style_tag(path: file)
      |> assert(css(by_css("#content"), "color", "rgb(1, 2, 3)"))
      |> assert(css(by_css("#file"), "color", "rgb(4, 5, 6)"))
    end

    test "reject unknown options" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      for call <- [&Fluffy.Playwright.add_script_tag(session, &1), &Fluffy.Playwright.add_style_tag(session, &1)] do
        assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn -> call.(signal: :none) end
      end
    end
  end

  describe "wait_for_load_state" do
    test "waits for a state, with options in its place, and is pipeable" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert Fluffy.Playwright.wait_for_load_state(session) == session
      assert Fluffy.Playwright.wait_for_load_state(session, :domcontentloaded) == session
      assert Fluffy.Playwright.wait_for_load_state(session, :load, timeout: 1_000) == session
      assert Fluffy.Playwright.wait_for_load_state(session, timeout: 1_000) == session
      assert Fluffy.Playwright.wait_for_load_state(session, []) == session
    end

    test "rejects unknown options" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        Fluffy.Playwright.wait_for_load_state(session, :load, signal: :none)
      end
    end
  end

  describe "wait_for" do
    test "waits for each state and is pipeable" do
      session =
        session_for_html(:playwright, ~s(<p id="here">Here</p><p id="gone">Gone</p><p id="hidden" hidden>Hidden</p>))

      Fluffy.Playwright.evaluate(
        session,
        "setTimeout(() => { document.querySelector('#gone').remove(); document.body.append(Object.assign(document.createElement('p'), {id: 'late', textContent: 'Late'})) }, 100); true"
      )

      assert session
             |> wait_for(by_css("#late"), [])
             |> wait_for(by_css("#gone"), state: :detached)
             |> wait_for(by_css("#hidden"), state: :hidden)
             |> wait_for(by_css("#here"), state: :attached) == session
    end

    test "is bounded by timeout:" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert_raise Fluffy.OperationError, ~r/wait_for.*[Tt]imeout/s, fn ->
        wait_for(session, by_css("#missing"), timeout: 100)
      end
    end

    test "rejects unknown options" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        wait_for(session, by_css("p"), signal: :none)
      end
    end
  end

  describe "locator scripts" do
    setup do
      [
        session:
          session_for_html(:playwright, """
          <ul><li id="one" data-n="1">One</li><li id="two" data-n="2">Two</li></ul>
          """)
      ]
    end

    test "evaluate runs on the locator's element and returns the value", %{session: session} do
      assert Fluffy.Playwright.evaluate(session, by_css("#one"), "element => element.textContent") == "One"
      assert Fluffy.Playwright.evaluate(session, by_css("#one"), "(element, arg) => element.id + arg", "!") == "one!"
      assert Fluffy.Playwright.evaluate(session, by_css("#one"), "(_, arg) => arg", [], timeout: 1_000) == []
      assert Fluffy.Playwright.evaluate(session, by_css("#one"), "element => element.id", timeout: 1_000) == "one"
    end

    test "evaluate on a string target still evaluates on the page", %{session: session} do
      assert Fluffy.Playwright.evaluate(session, "1 + 1") == 2
      assert Fluffy.Playwright.evaluate(session, "value => value", "arg") == "arg"
      assert Fluffy.Playwright.evaluate(session, "value => value", [], []) == []
    end

    test "wait_for_function on a locator raises when the page closes during the wait" do
      popup = closing_popup(~s(<p id="one">One</p>))

      assert_raise Fluffy.OperationError, ~r/wait_for_function.*closed/is, fn ->
        Fluffy.Playwright.wait_for_function(popup, by_css("#one"), "() => false", timeout: 10_000)
      end
    end

    test "reads raise when the page closes during them" do
      popup = closing_popup(~s(<p id="one">One</p>))

      assert_raise Fluffy.OperationError, ~r/evaluate.*closed/is, fn ->
        Fluffy.Playwright.evaluate(popup, by_css("#one"), "() => new Promise(() => {})", timeout: 10_000)
      end
    end

    test "evaluate on a locator is strict and bounded", %{session: session} do
      assert_raise Fluffy.OperationError, ~r/evaluate.*[Tt]imeout/s, fn ->
        Fluffy.Playwright.evaluate(session, by_css("#missing"), "element => element.id", timeout: 100)
      end

      assert_raise Fluffy.OperationError, ~r/strict mode/, fn ->
        Fluffy.Playwright.evaluate(session, by_css("li"), "element => element.id", timeout: 1_000)
      end
    end

    test "evaluate_all sees every element, or none", %{session: session} do
      assert Fluffy.Playwright.evaluate_all(session, by_css("li"), "items => items.map(item => item.id)") == [
               "one",
               "two"
             ]

      assert Fluffy.Playwright.evaluate_all(session, by_css("li"), "(items, arg) => items.length + arg", 1) == 3
      assert Fluffy.Playwright.evaluate_all(session, by_css("li"), "(_, arg) => arg", [], []) == []
      assert Fluffy.Playwright.evaluate_all(session, by_css("#missing"), "items => items.length") == 0
    end

    # As in Playwright, evaluate_all has no timeout.
    test "evaluate_all rejects options, timeout: included", %{session: session} do
      for options <- [[timeout: 1_000], [signal: :none]] do
        assert_raise NimbleOptions.ValidationError, ~r/unknown options/, fn ->
          Fluffy.Playwright.evaluate_all(session, by_css("li"), "items => items.length", options)
        end
      end
    end

    test "wait_for_function on a locator waits and returns the session", %{session: session} do
      Fluffy.Playwright.evaluate(
        session,
        "setTimeout(() => { document.querySelector('#one').dataset.ready = 'yes' }, 100); true"
      )

      one = by_css("#one")

      assert Fluffy.Playwright.wait_for_function(session, one, "element => element.dataset.ready === 'yes'") == session
      assert Fluffy.Playwright.wait_for_function(session, one, "(element, n) => element.dataset.n === n", "1") == session

      assert Fluffy.Playwright.wait_for_function(session, one, "element => element.id === 'one'", timeout: 1_000) ==
               session
    end

    test "wait_for_function retries an async locator predicate that resolves to false", %{session: session} do
      one = by_css("#one")
      predicate = "async el => (el.attempts = (el.attempts || 0) + 1) >= 2"
      Fluffy.Playwright.wait_for_function(session, one, predicate, timeout: 1_000)
      attempts = Fluffy.Playwright.evaluate(session, one, "el => el.attempts")
      assert is_integer(attempts) and attempts >= 2
    end

    test "wait_for_function on a locator is bounded", %{session: session} do
      assert_raise Fluffy.OperationError, ~r/wait_for_function.*[Tt]imeout/s, fn ->
        Fluffy.Playwright.wait_for_function(session, by_css("#one"), "() => false", timeout: 100)
      end
    end
  end

  describe "drop" do
    test "drops data on the target and returns the session" do
      session =
        session_for_html(:playwright, ~s|<div id="zone" style="width: 100px; height: 100px">Empty</div>|)

      zone = by_css("#zone")

      Fluffy.Playwright.evaluate(session, zone, """
      zone => {
        zone.addEventListener("dragover", event => event.preventDefault());
        zone.addEventListener("drop", event => {
          event.preventDefault();
          zone.textContent = event.dataTransfer.getData("text/plain");
        });
      }
      """)

      assert Fluffy.Playwright.drop(session, zone, %{data: %{"text/plain" => "dropped"}}) == session
      assert(session, text(zone, "dropped"))
    end

    test "is bounded" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert_raise Fluffy.OperationError, ~r/drop.*[Tt]imeout/s, fn ->
        Fluffy.Playwright.drop(session, by_css("#missing"), %{data: %{"text/plain" => "x"}}, timeout: 100)
      end
    end
  end

  describe "waits when the page closes" do
    test "wait_for on a locator raises" do
      popup = closing_popup("<p>Harness</p>")

      assert_raise Fluffy.OperationError, ~r/wait_for.*closed/is, fn ->
        wait_for(popup, by_css("#never"), timeout: 10_000)
      end
    end

    test "wait_for_load_state raises" do
      popup = closing_popup("<p>Harness</p>", "setInterval(() => fetch(location.href), 100)")

      assert_raise Fluffy.OperationError, ~r/wait_for_load_state.*closed/is, fn ->
        Fluffy.Playwright.wait_for_load_state(popup, :networkidle, timeout: 10_000)
      end
    end

    # Only Fluffy's LiveView readiness check reads this root's view, so the page
    # closes exactly while Fluffy adopts its document.
    @closes_on_adoption """
    <div id="root" data-phx-main></div>
    <script>
      document.getElementById('root').phxPrivate = {get view() { setTimeout(() => window.close()) }}
    </script>
    """

    test "a page closing while Fluffy adopts it fails the operation" do
      for {operation, call} <- [
            wait_for: &wait_for(&1, by_css("#never"), timeout: 10_000),
            click: &click(&1, by_css("#never"), timeout: 10_000),
            evaluate_all: &Fluffy.Playwright.evaluate_all(&1, by_css("#never"), "() => 1")
          ] do
        popup = popup_showing(@closes_on_adoption)
        assert_raise Fluffy.OperationError, ~r/#{operation}.*closed/is, fn -> call.(popup) end
      end
    end

    # As Playwright's frame.expect, a close fails the assertion, whenever it happens.
    test "a page closing while Fluffy adopts it fails an expectation" do
      for expectation <- [visible(by_css("#never")), page_url("/never")] do
        popup = popup_showing(@closes_on_adoption)

        assert_raise ExUnit.AssertionError, ~r/Expected .*closed/is, fn ->
          assert(popup, expectation, timeout: 10_000)
        end
      end
    end

    test "a page closing while an expectation waits fails it" do
      for expectation <- [visible(by_css("#never")), page_url("/never")] do
        popup = closing_popup("<p>Harness</p>")

        assert_raise ExUnit.AssertionError, ~r/Expected .*closed/is, fn ->
          assert(popup, expectation, timeout: 10_000)
        end
      end
    end

    test "a page closing while Fluffy adopts it fails unwrap and clock calls" do
      for {operation, call} <- [
            unwrap: &unwrap(&1, fn _page -> :ok end),
            "Clock.install": &Fluffy.Playwright.Clock.install/1
          ] do
        popup = popup_showing(@closes_on_adoption)
        error = assert_raise Fluffy.OperationError, fn -> call.(popup) end
        assert %Fluffy.OperationError{operation: ^operation, cause: %TargetClosedError{}} = error
      end
    end

    test "an action navigating to a page that closes while Fluffy adopts it succeeds" do
      closing = HTTPFixtures.register(%{body: @closes_on_adoption})
      popup = popup_showing(~s|<a href="#{HTTPFixtures.path(closing)}">Next</a>|)

      assert %Fluffy.Session{} = click(popup, by_role(:link, name: "Next"))
    end

    # Like @closes_on_adoption, but only when the document was reached by the
    # navigation type named in `?close=`.
    @closes_on_navigation """
    <div id="root" data-phx-main></div>
    <script>
      const want = new URLSearchParams(location.search).get('close')
      let type = performance.getEntriesByType('navigation')[0].type
      addEventListener('pageshow', e => { if (e.persisted) type = 'back_forward' })
      const root = document.getElementById('root')
      root.phxPrivate = {get view() { if (type === want) setTimeout(() => window.close()); else root.classList.add('phx-connected') }}
    </script>
    """

    test "a page closing while Fluffy adopts a navigation fails visit, reload and history navigation" do
      closing = HTTPFixtures.register(%{body: @closes_on_navigation})
      plain = HTTPFixtures.path(HTTPFixtures.register(%{body: "<p>Plain</p>"}))
      closes_on = &HTTPFixtures.path(closing, "?close=#{&1}")

      for {operation, call} <- [
            visit: &visit(&1, closes_on.("navigate")),
            reload: &(&1 |> visit(closes_on.("reload")) |> reload()),
            go_back: &(&1 |> visit(closes_on.("back_forward")) |> visit(plain) |> Fluffy.Playwright.go_back()),
            go_forward:
              &(&1 |> visit(closes_on.("back_forward")) |> Fluffy.Playwright.go_back() |> Fluffy.Playwright.go_forward())
          ] do
        popup = popup_showing("<p>Start</p>")
        error = assert_raise Fluffy.OperationError, fn -> call.(popup) end
        assert %Fluffy.OperationError{operation: ^operation, cause: %TargetClosedError{}} = error
      end
    end
  end

  describe "page output" do
    test "content passes include_shadow: through" do
      session = session_for_html(:playwright, "<p id='here'>Harness</p>")

      Fluffy.Playwright.evaluate(
        session,
        "document.querySelector('#here').attachShadow({mode: 'open'}).innerHTML = '<b>Shadowed</b>'"
      )

      refute content(session) =~ "Shadowed"
      assert content(session, include_shadow: true) =~ "<b>Shadowed</b>"
    end

    test "title reads the title page code sets" do
      session = session_for_html(:playwright, "<p>Harness</p>")
      Fluffy.Playwright.evaluate(session, "document.title = 'A title'")

      assert title(session) == "A title"
    end

    test "bring_to_front returns the session" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert Fluffy.Playwright.bring_to_front(session) == session
    end

    @tag :tmp_dir
    @tag skip: if(not playwright_engine?(:chromium), do: "only Chromium prints PDFs")
    test "pdf returns the page and writes it to path:", %{tmp_dir: tmp_dir} do
      session = session_for_html(:playwright, "<p>Harness</p>")
      path = Path.join([tmp_dir, "nested", "page.pdf"])

      assert <<"%PDF", _rest::binary>> = Fluffy.Playwright.pdf(session)
      assert <<"%PDF", _rest::binary>> = pdf = Fluffy.Playwright.pdf(session, path: path, landscape: true)
      assert File.read!(path) == pdf
    end

    # As in Playwright, none of these has a timeout.
    test "rejects unknown options, timeout: included" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      for option <- [signal: :none, timeout: 1_000],
          call <- [
            &content(session, &1),
            &title(session, &1),
            &Fluffy.Playwright.bring_to_front(session, &1),
            &Fluffy.Playwright.local_storage(session, &1),
            &Fluffy.Playwright.session_storage(session, &1),
            &Fluffy.Playwright.set_viewport_size(session, %{width: 100, height: 100}, &1),
            &Fluffy.Playwright.emulate_media(session, &1),
            &Fluffy.Playwright.add_script_tag(session, [content: "1"] ++ &1),
            &Fluffy.Playwright.add_style_tag(session, [content: "p {}"] ++ &1),
            &Fluffy.Playwright.unroute_all(session, &1),
            &Fluffy.Playwright.pdf(session, [path: "/tmp/fluffy-never-written.pdf"] ++ &1)
          ] do
        assert_raise NimbleOptions.ValidationError, ~r/unknown options/, fn -> call.([option]) end
      end
    end
  end

  describe "storage" do
    test "local_storage and session_storage read the page's origin" do
      session = session_for_html(:playwright, "<p>Harness</p>")
      Fluffy.Playwright.evaluate(session, "localStorage.setItem('l', '1'); sessionStorage.setItem('s', '2')")

      assert Fluffy.Playwright.local_storage(session) == [%{name: "l", value: "1"}]
      assert Fluffy.Playwright.session_storage(session) == [%{name: "s", value: "2"}]
    end

    test "set_storage_state replaces storage with a saved state" do
      session = session_for_html(:playwright, "<p>Harness</p>")
      Fluffy.Playwright.evaluate(session, "localStorage.setItem('kept', 'yes')")
      state = Fluffy.Playwright.storage_state(session)
      Fluffy.Playwright.evaluate(session, "localStorage.clear(); localStorage.setItem('other', 'x')")

      assert Fluffy.Playwright.set_storage_state(session, state) == session
      assert Fluffy.Playwright.local_storage(session) == [%{name: "kept", value: "yes"}]
    end
  end

  describe "bounding_box" do
    test "returns the box, and nil for an element without one" do
      html =
        ~s(<div id="box" style="position: fixed; left: 10px; top: 20px; width: 30px; height: 40px"></div>
           <div id="hidden" style="display: none"></div>)

      session = session_for_html(:playwright, html)

      assert %{x: x, y: y, width: width, height: height} = Fluffy.Playwright.bounding_box(session, by_css("#box"))
      assert {x, y, width, height} == {10, 20, 30, 40}
      assert Fluffy.Playwright.bounding_box(session, by_css("#hidden"), timeout: 1_000) == nil
    end

    test "raises for a missing locator and rejects unknown options" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert_raise Fluffy.OperationError, ~r/bounding_box.*[Tt]imeout/s, fn ->
        Fluffy.Playwright.bounding_box(session, by_css("#missing"), timeout: 100)
      end

      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        Fluffy.Playwright.bounding_box(session, by_css("p"), signal: :none)
      end
    end
  end

  describe "unroute_all" do
    @fetch "url => fetch(url).then(response => response.text())"

    test "removes every route, which unroute and route can then follow" do
      fixture = HTTPFixtures.register(fn _request -> %{body: "server"} end)
      session = start_session(:playwright)
      visit(session, HTTPFixtures.path(fixture, "/page"))
      url = HTTPFixtures.url(fixture, "/api")
      other = HTTPFixtures.url(fixture, "/other")
      handler = fn route -> Playwright.Route.fulfill!(route, body: "routed") end

      session = session |> Fluffy.Playwright.route("**/api", handler) |> Fluffy.Playwright.route("**/other", handler)
      assert Fluffy.Playwright.evaluate(session, @fetch, url) == "routed"

      assert Fluffy.Playwright.unroute_all(session) == session
      assert Fluffy.Playwright.evaluate(session, @fetch, url) == "server"
      assert Fluffy.Playwright.evaluate(session, @fetch, other) == "server"

      assert Fluffy.Playwright.unroute(session, "**/api") == session
      Fluffy.Playwright.route(session, "**/api", handler)
      assert Fluffy.Playwright.evaluate(session, @fetch, url) == "routed"
    end

    test "works without routes and rejects unknown options" do
      session = session_for_html(:playwright, "<p>Harness</p>")

      assert Fluffy.Playwright.unroute_all(session) == session

      assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:signal/, fn ->
        Fluffy.Playwright.unroute_all(session, signal: :none)
      end
    end
  end

  for driver <- Drivers.phoenix() do
    @tag driver: driver
    test "the assertions require a browser with #{driver}" do
      session =
        case unquote(driver) do
          :static -> session_for_html(:static, "<p>Top</p>")
          :live -> :phoenix |> start_session() |> visit("/live/potions")
        end

      p = by_css("p")

      for expectation <- [
            css(p, "color", "red"),
            js_property(p, "value", "x"),
            match_screenshot(p, path: "x.png"),
            page_match_screenshot(path: "x.png"),
            accessible_error_message(p, "x"),
            match_aria_snapshot(p, "- paragraph"),
            page_match_aria_snapshot("- paragraph")
          ],
          run <- [&Fluffy.Assert.assert/2, &Fluffy.Assert.refute/2] do
        error = assert_raise Fluffy.CapabilityError, fn -> run.(session, expectation) end
        assert error.driver == unquote(driver)
        assert Fluffy.Capability.status(error.capability, unquote(driver)) == :browser_only
      end
    end
  end

  @tag driver: :static
  test "the browser functions reject Phoenix sessions" do
    session = start_session(:phoenix)
    p = by_css("p")

    for operation <- [
          fn -> Fluffy.Playwright.evaluate(session, "1") end,
          fn -> Fluffy.Playwright.wait_for_function(session, "true", timeout: 100) end,
          fn -> Fluffy.Playwright.set_extra_http_headers(session, %{"x-a" => "1"}) end,
          fn -> Fluffy.Playwright.add_script_tag(session, content: "1") end,
          fn -> Fluffy.Playwright.add_style_tag(session, content: "p {}") end,
          fn -> Fluffy.Playwright.wait_for_load_state(session) end,
          fn -> Fluffy.Playwright.unroute_all(session) end,
          fn -> Fluffy.Playwright.evaluate(session, p, "1") end,
          fn -> Fluffy.Playwright.evaluate_all(session, p, "1") end,
          fn -> Fluffy.Playwright.wait_for_function(session, p, "true") end,
          fn -> Fluffy.Playwright.drop(session, p, %{data: %{"text/plain" => "x"}}) end,
          fn -> Fluffy.Playwright.pdf(session) end,
          fn -> Fluffy.Playwright.bring_to_front(session) end,
          fn -> Fluffy.Playwright.set_storage_state(session, %{}) end,
          fn -> Fluffy.Playwright.local_storage(session) end,
          fn -> Fluffy.Playwright.session_storage(session) end,
          fn -> Fluffy.Playwright.bounding_box(session, p) end,
          fn -> Fluffy.Playwright.aria_snapshot(session) end,
          fn -> Fluffy.Playwright.aria_snapshot(session, p) end,
          fn -> Fluffy.Playwright.viewport_size(session) end
        ] do
      assert_raise Fluffy.CapabilityError, operation
    end
  end

  # A popup whose `body` has loaded, not yet adopted by any Fluffy action.
  defp popup_showing(body) do
    ready = "<script>window.opener.postMessage('ready', '*')</script>"
    fixture = HTTPFixtures.register(%{body: body <> ready})
    session = session_for_html(:playwright, "<p>Opener</p>")
    pending = wait_for(session, Fluffy.Event.popup())

    Fluffy.Playwright.evaluate(
      session,
      "url => new Promise(resolve => { window.addEventListener('message', resolve); window.open(url) }).then(() => true)",
      HTTPFixtures.path(fixture)
    )

    Fluffy.Playwright.switch_page(session, await(pending))
  end

  # A popup showing `html` that closes itself soon, which its opener's page does not allow.
  defp closing_popup(html, script \\ "1") do
    session = session_for_html(:playwright, "<p>Opener</p>")
    pending = wait_for(session, Fluffy.Event.popup())
    Fluffy.Playwright.evaluate(session, "window.open('/harness'); true")
    popup = Fluffy.Playwright.switch_page(session, await(pending))

    Fluffy.Playwright.evaluate(popup, """
    document.body.innerHTML = #{JSON.encode!(html)}
    #{script}
    true
    """)

    # Adopted first, so the close races only the wait under test.
    popup = wait_for(popup, by_css("body"), state: :attached)
    Fluffy.Playwright.evaluate(popup, "setTimeout(() => window.close(), 500); true")
    popup
  end
end
