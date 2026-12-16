defmodule Fluffy.Conformance.LivePatchReconcileTest do
  use Fluffy.Support.Case, async: false
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.HTTPFixtures

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "checked state stays on its id-less radio when a patch inserts an element before it with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/radio-shift")
      |> check(by_role(:radio, name: "c"))
      |> assert("Choice: c" |> by_text() |> visible())
      |> assert(checked(by_role(:radio, name: "c")))
      |> assert("input[type=radio]:checked" |> by_css() |> count(1))
    end

    @tag driver: driver
    test "a server-rendered radio choice clears a local choice in its group with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/radio-shift?override=a")
      |> click(by_role(:radio, name: "c"))
      |> assert("Choice: c" |> by_text() |> visible())
      |> assert(checked(by_role(:radio, name: "a")))
      |> assert("input[type=radio]:checked" |> by_css() |> count(1))
    end

    @tag driver: driver
    test "local checkbox state does not move to a shifted id-less sibling with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/radio-shift")
      |> click(by_role(:checkbox, name: "y"))
      |> assert("Changed: true" |> by_text() |> visible())
      |> assert(checked(by_role(:checkbox, name: "x"), checked: false))
    end

    @tag driver: driver
    test "a select's choice does not move to a shifted id-less select with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/shifted-controls")
      |> select_option(by_label("Second", exact: true), "y")
      |> assert("Changed: true" |> by_text() |> visible())
      |> assert(value(by_label("First", exact: true), "x"))
      |> assert(value(by_label("Second", exact: true), "x"))
    end

    @tag driver: driver
    test "a file selection does not move to a shifted id-less file input with #{driver}", %{driver: driver} do
      fixture = HTTPFixtures.register(%{body: "<!doctype html><html><body><h1>Saved</h1></body></html>"})
      action = HTTPFixtures.path(fixture, "/submit")

      driver
      |> start_session()
      |> visit("/live/shifted-controls?action=#{URI.encode_www_form(action)}")
      |> set_input_files(by_label("Second file"), Path.expand("../support/fixtures/fluffy-upload.txt", __DIR__))
      |> fill(by_label("Trigger"), "shift")
      |> assert("Changed: true" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Saved" |> by_text() |> visible())

      [submission] = HTTPFixtures.requests(fixture)
      refute submission.body =~ ~s(filename="fluffy-upload.txt")
    end

    @tag driver: driver
    test "a title update keeps typed text with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> fill(by_label("Note", exact: true), "typed")
      |> click(by_role(:button, name: "Retitle"))
      |> assert(page_title("Retitled controls"))
      |> assert(value(by_label("Note", exact: true), "typed"))
    end

    @tag driver: driver
    test "a view patch resets typed text in the view but not in an unchanged component with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> fill(by_label("Note", exact: true), "typed")
      |> fill(by_label("Component note"), "typed")
      |> click(by_role(:button, name: "Bump", exact: true))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(value(by_label("Note", exact: true), ""))
      |> assert(value(by_label("Component note"), "typed"))
    end

    @tag driver: driver
    test "a component patch resets typed text in the component but not in its view with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> fill(by_label("Note", exact: true), "typed")
      |> fill(by_label("Component note"), "typed")
      |> click(by_role(:button, name: "Bump component"))
      |> assert("Component count: 1" |> by_text() |> visible())
      |> assert(value(by_label("Note", exact: true), "typed"))
      |> assert(value(by_label("Component note"), ""))
    end

    @tag driver: driver
    test "a view patch keeps typed text in an unchanged component's portal with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> fill(by_label("Portal note"), "typed")
      |> click(by_role(:button, name: "Bump", exact: true))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(value(by_label("Portal note"), "typed"))
    end

    @tag driver: driver
    test "a component patch resets typed text in its portal but not in its view with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> fill(by_label("Note", exact: true), "typed")
      |> fill(by_label("Portal note"), "typed")
      |> click(by_role(:button, name: "Bump component"))
      |> assert("Component count: 1" |> by_text() |> visible())
      |> assert(value(by_label("Note", exact: true), "typed"))
      |> assert(value(by_label("Portal note"), ""))
    end

    @tag driver: driver
    test "a multiple selection survives title and component patches until the view patches with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> select_option(by_label("Many"), ["a", "b"])
      |> click(by_role(:button, name: "Retitle"))
      |> assert(page_title("Retitled controls"))
      |> click(by_role(:button, name: "Bump component"))
      |> assert("Component count: 1" |> by_text() |> visible())
      |> assert(values(by_label("Many"), ["a", "b"]))
      |> click(by_role(:button, name: "Bump", exact: true))
      |> assert("Count: 1" |> by_text(exact: true) |> visible())
      |> assert(values(by_label("Many"), ["b"]))
    end

    @tag driver: driver
    test "a re-edited portal follows its component across a view patch with #{driver}", %{driver: driver} do
      portal = by_label("Portal note")
      bump = by_role(:button, name: "Bump component")

      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> fill(portal, "first")
      |> click(bump)
      |> assert("Component count: 1" |> by_text() |> visible())
      |> assert(value(portal, ""))
      |> fill(portal, "second")
      |> click(by_role(:button, name: "Bump", exact: true))
      |> assert("Count: 1" |> by_text(exact: true) |> visible())
      |> assert(value(portal, "second"))
      |> click(bump)
      |> assert("Component count: 2" |> by_text() |> visible())
      |> assert(value(portal, ""))
    end

    @tag driver: driver
    test "a view patch keeps typed text in the root layout but resets it in the view's portal with #{driver}", %{
      driver: driver
    } do
      dialog = by_role(:dialog, name: "Treats")

      driver
      |> start_session()
      |> visit("/live/kennel")
      |> fill(by_label("Tune"), "Lullaby")
      |> fill(by_label(dialog, "Treat name"), "Bone")
      |> click(by_role(dialog, :button, name: "Give treat"))
      |> assert(dialog |> by_text("Treats: 1") |> visible())
      |> assert(value(by_label("Tune"), "Lullaby"))
      |> assert(value(by_label(dialog, "Treat name"), ""))
    end

    for {label, pick, rendered} <- [{"Pick", "b", "a"}, {"Preset", "c", "b"}] do
      @tag driver: driver
      test "a view patch resets the #{label} select to its rendered option with #{driver}", %{driver: driver} do
        driver
        |> start_session()
        |> visit("/live/patched-controls")
        |> select_option(by_label(unquote(label)), unquote(pick))
        |> click(by_role(:button, name: "Bump", exact: true))
        |> assert("Count: 1" |> by_text() |> visible())
        |> assert(value(by_label(unquote(label)), unquote(rendered)))
      end
    end

    @tag driver: driver
    test "a view patch resets a multiple select to its rendered options with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> select_option(by_label("Many"), ["a"])
      |> click(by_role(:button, name: "Bump", exact: true))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(values(by_label("Many"), ["b"]))
    end

    @tag driver: driver
    test "a view patch resets a checkbox and radio to their rendered state but not an ignored one with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> check(by_label("Loose", exact: true))
      |> check(by_label("Loose b"))
      |> check(by_label("Ignored"))
      |> click(by_role(:button, name: "Bump"))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(checked(by_label("Loose", exact: true), checked: false))
      |> assert(checked(by_label("Loose a")))
      |> assert(checked(by_label("Ignored")))
    end

    # Even with focus, LiveView resets a checkbox or radio to its rendered state.
    # These click: Playwright's check fails when the patch beats its own check
    # of the new state, as it does in Firefox.
    @tag driver: driver
    test "a checkbox's own phx-change patch resets it to its rendered state with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> click(by_label("Tracked"))
      |> assert("Changes: 1" |> by_text() |> visible())
      |> assert(checked(by_label("Tracked"), checked: false))
    end

    @tag driver: driver
    test "a checkbox's phx-click patch resets it though its phx-change renders nothing with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> click(by_label("Clicked"))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(checked(by_label("Clicked"), checked: false))
    end

    # The change goes before the click's reply, so the patch that unchecks the
    # box and clears the text doesn't reach it.
    @tag driver: driver
    test "a checkbox's phx-change sends the form as the click left it, not as its phx-click patch reset it with #{driver}",
         %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> fill(by_label("Stored note"), "typed")
      |> check(by_label("Other box"))
      |> click(by_label("Bumped box"))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(value(by_label("Stored note"), ""))
      |> click(by_role(:button, name: "Show params"))
      |> assert("Params: bumped=on, note=typed, other=on" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a second click sends fresh values without the checkbox reset by the first with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> check(by_label("Other box"))
      |> click(by_label("Bumped box"))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(checked(by_label("Other box"), checked: false))
      |> fill(by_label("Stored note"), "owl")
      |> click(by_label("Bumped box"))
      |> assert("Count: 2" |> by_text() |> visible())
      |> click(by_role(:button, name: "Show params"))
      |> assert("Params: bumped=on, note=owl" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "an ignored checkbox keeps its latest state across change and click patches with #{driver}", %{driver: driver} do
      ignored = by_label("Ignored")

      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> check(ignored)
      |> click(by_label("Tracked"))
      |> assert("Changes: 1" |> by_text() |> visible())
      |> assert(checked(ignored))
      |> uncheck(ignored)
      |> click(by_label("Clicked"))
      |> assert("Count: 1" |> by_text() |> visible())
      |> assert(checked(ignored, checked: false))
      |> check(ignored)
      |> click(by_label("Clicked"))
      |> assert("Count: 2" |> by_text() |> visible())
      |> assert(checked(ignored))
    end

    @tag driver: driver
    test "a radio's own phx-change patch resets its group to the rendered choice with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-checks")
      |> click(by_label("Pick b"))
      |> assert("Changes: 1" |> by_text() |> visible())
      |> assert(checked(by_label("Pick a")))
    end

    @tag driver: driver
    test "a title update keeps a select's choice with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patched-controls")
      |> select_option(by_label("Pick"), "b")
      |> click(by_role(:button, name: "Retitle"))
      |> assert(page_title("Retitled controls"))
      |> assert(value(by_label("Pick"), "b"))
    end
  end
end
