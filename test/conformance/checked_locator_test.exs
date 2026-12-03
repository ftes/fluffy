defmodule Fluffy.Conformance.CheckedLocatorTest do
  use Fluffy.Support.Case, async: false
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator
  import Fluffy.Playwright

  alias Fluffy.Support.HTTPFixtures

  for driver <- Drivers.html() do
    @tag driver: driver
    test "checked selectors follow user input without changing default attributes with #{driver}", %{driver: driver} do
      html = """
      <form>
        <label><input id="enabled" type="checkbox" checked> Enabled</label>
        <label><input id="red" type="radio" name="colour" checked> Red</label>
        <label><input id="blue" type="radio" name="colour"> Blue</label>
      </form>
      """

      driver
      |> session_for_html(html)
      |> assert("input:checked" |> by_css() |> count(2))
      |> uncheck(by_css("#enabled:checked"))
      |> check(by_css("#blue:not(:checked)"))
      |> assert("#blue:checked" |> by_css() |> count(1))
      |> assert("#enabled:checked, #red:checked" |> by_css() |> count(0))
      |> assert("input[checked]" |> by_css() |> count(2))
      |> assert("form" |> by_css() |> filter(has: by_css("#blue:checked")) |> count(1))
      |> assert("form" |> by_css() |> filter(has_not: by_css("#red:checked")) |> count(1))
    end

    @tag driver: driver
    test "checked option selectors follow implicit, single and multiple selections with #{driver}", %{driver: driver} do
      html = """
      <select aria-label="Default"><option disabled>Disabled</option><option>First</option><option>Second</option></select>
      <section><select aria-label="Explicit"><option selected>First</option><option>Second</option></select></section>
      <select aria-label="Multiple" multiple><option selected>First</option><option>Second</option></select>
      <select aria-label="List" size="2"><option>First</option><option>Second</option></select>
      """

      driver
      |> session_for_html(html)
      |> assert("option:checked" |> by_css() |> count(3))
      |> assert("Default" |> by_label() |> by_css("option:checked") |> filter(has_text: "First") |> count(1))
      |> assert("List" |> by_label() |> by_css("option:checked") |> count(0))
      |> select_option(by_label("Default"), "Second")
      |> select_option(by_label("Explicit"), "Second")
      |> select_option(by_label("Multiple"), ["First", "Second"])
      |> assert("option:checked" |> by_css() |> filter(has_text: "Second") |> count(3))
      |> assert("Default" |> by_label() |> by_css("option:checked") |> filter(has_text: "Second") |> count(1))
      |> assert("Explicit" |> by_label() |> by_css("option:checked") |> filter(has_text: "Second") |> count(1))
      |> assert("Explicit" |> by_label() |> by_css("option[selected]") |> filter(has_text: "First") |> count(1))
      |> select_option(by_label("Multiple"), "Second")
      |> assert("Multiple" |> by_label() |> by_css("option:checked") |> count(1))
    end

    @tag driver: driver
    test "checked rewriting respects quoted values and escaped colons with #{driver}", %{driver: driver} do
      html = ~s(<input id="literal:checked" data-note=":checked" type="checkbox" checked>)

      driver
      |> session_for_html(html)
      |> assert(~s([data-note=":checked"]:checked) |> by_css() |> count(1))
      |> assert(~S(#literal\:checked:checked) |> by_css() |> count(1))
      |> uncheck(by_css(~s([data-note=":checked"])))
      |> assert(~s([data-note=":checked"]:checked) |> by_css() |> count(0))
      |> assert(~S(#literal\:checked) |> by_css() |> count(1))
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "checked selectors match on a page that starts with a comment with #{driver}", %{driver: driver} do
      html = ~s(<!-- Owlery --><!doctype html><html><body><p>Owls</p><input type="checkbox" checked></body></html>)

      driver
      |> start_session()
      |> visit(HTTPFixtures.path(HTTPFixtures.register(%{body: html})))
      |> uncheck(by_css("body > :checked"))
      |> assert("input:not(:checked)" |> by_css() |> count(1))
    end

    @tag driver: driver
    test "state-dependent check locators dispatch changes to the original control after click patches with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> check(by_css("#enabled:not(:checked)"))
      |> assert("Checkbox clicks: 1" |> by_text(exact: true) |> visible())
      |> assert("#enabled:checked" |> by_css() |> count(1))
      |> uncheck(by_css("#enabled:checked"))
      |> assert("Checkbox clicks: 2" |> by_text(exact: true) |> visible())
      |> assert("Event targets: wizard/enabled, wizard/enabled" |> by_text(exact: true) |> visible())
      |> assert("#enabled:checked" |> by_css() |> count(0))
    end

    @tag driver: driver
    test "LiveView checked selectors read user input before it is rendered by the server with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/checked-controls")
      |> check(by_label("Enabled"))
      |> select_option(by_label("Colour"), "green")
      |> assert("#enabled:checked" |> by_css() |> count(1))
      |> assert("#enabled[checked]" |> by_css() |> count(0))
      |> assert("option:checked[value=green]" |> by_css() |> count(1))
      |> assert("option[selected][value=red]" |> by_css() |> count(1))
      |> uncheck(by_css("#enabled:checked"))
      |> assert("#enabled:checked" |> by_css() |> count(0))
    end

    @tag driver: driver
    test "focused select protection during a LiveView patch is browser-specific with #{driver}", %{driver: driver} do
      topic = "checked-controls-#{System.unique_integer([:positive])}"
      field = by_label("Colour")

      # Phoenix adopts the changed server selection. The browser's LiveView
      # patcher protects the current value while this single select has focus.
      expected = if driver == :playwright, do: "green", else: "blue"

      driver
      |> start_session()
      |> visit("/live/checked-controls?topic=#{topic}")
      |> select_option(field, "green")
      |> then(fn session -> if driver == :playwright, do: focus(session, field), else: session end)
      |> assert("option:checked[value=green]" |> by_css() |> count(1))
      |> tap(fn _session -> Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, :choose_blue) end)
      |> assert("Revision 1" |> by_text(exact: true) |> visible())
      |> then(fn session -> if driver == :playwright, do: assert(session, focused(field)), else: session end)
      |> assert(value(field, expected))
      |> assert("option:checked[value=#{expected}]" |> by_css() |> count(1))
    end

    @tag driver: driver
    test "a LiveView patch resets a checkbox whose checked attribute is unchanged with #{driver}", %{
      driver: driver
    } do
      topic = "checked-controls-#{System.unique_integer([:positive])}"
      field = by_label("Enabled")

      driver
      |> start_session()
      |> visit("/live/checked-controls?topic=#{topic}")
      |> check(field)
      |> assert("#enabled:checked" |> by_css() |> count(1))
      |> tap(fn _session -> Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, :choose_blue) end)
      |> assert("Revision 1" |> by_text(exact: true) |> visible())
      |> assert(checked(field, checked: false))
      |> assert("#enabled:checked" |> by_css() |> count(0))
    end
  end
end
