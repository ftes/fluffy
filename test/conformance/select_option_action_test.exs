defmodule Fluffy.Conformance.SelectOptionActionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.html() do
    @tag driver: driver
    test "select_option with an empty list deselects every option of a multiple select with #{driver}" do
      html =
        ~s(<select aria-label="Colours" multiple><option selected>red</option><option selected>green</option></select>)

      field = by_label("Colours")

      unquote(driver)
      |> session_for_html(html)
      |> select_option(field, [])
      |> assert(values(field, []))
      |> refute(values(field, ["red"]))
    end

    @tag driver: driver
    test "values reads a disabled multiple select and fails on a single select with #{driver}" do
      session =
        session_for_html(unquote(driver), """
        <select aria-label="Colours" multiple disabled><option selected>red</option></select>
        <select aria-label="Plan"><option>Free</option></select>
        """)

      assert(session, values(by_label("Colours"), ["red"]))

      for {run, expected} <- [{&Fluffy.Assert.assert/2, ["Free"]}, {&Fluffy.Assert.refute/2, ["Pro"]}] do
        error = assert_raise ExUnit.AssertionError, fn -> run.(session, values(by_label("Plan"), expected)) end
        assert error.message =~ ~r/not a select element with a multiple attribute/i
      end
    end

    @tag driver: driver
    test "select_option with an empty list deselects every option of a single select with #{driver}" do
      html = ~s(<select aria-label="Plan"><option>Free</option><option selected>Pro</option></select>)
      field = by_label("Plan")

      unquote(driver)
      |> session_for_html(html)
      |> select_option(field, [])
      |> assert(value(field, ""))
    end

    @tag driver: driver
    test "select_option converts scalar and explicit option values with #{driver}" do
      session =
        session_for_html(unquote(driver), """
        <select aria-label="Value" multiple>
          <option value="">Empty</option>
          <option value="42">Number</option>
          <option value="12.5">Fraction</option>
          <option value="ready">Atom</option>
          <option value="2026-09-30">Date</option>
          <option value="literal">&lt;tag&gt;&amp;</option>
          <option value="custom:&lt;tag&gt;&amp;">Custom</option>
        </select>
        """)

      field = by_label("Value")

      session
      |> select_option(field, 42)
      |> assert(values(field, ["42"]))
      |> select_option(field, nil)
      |> assert(values(field, [""]))
      |> select_option(field, ~D[2026-09-30])
      |> assert(values(field, ["2026-09-30"]))
      |> select_option(field, %Fluffy.Support.FormValue{value: "<tag>&"})
      |> assert(values(field, ["custom:<tag>&"]))
      |> select_option(field, %{label: ~c"<tag>&"})
      |> assert(values(field, ["literal"]))
      |> select_option(field, %{index: 1})
      |> assert(values(field, ["42"]))
      |> select_option(field, [%{value: 12.5}, %{value: :ready}, %{value: ~D[2026-09-30]}, %{label: :Number}])
      |> assert(values(field, ["42", "12.5", "ready", "2026-09-30"]))
      |> select_option(field, %{value: ~c"ready"})
      |> assert(values(field, ["ready"]))

      assert_raise Protocol.UndefinedError, fn -> select_option(session, field, %{value: %{}}) end
    end

    @tag driver: driver
    test "select_option matches a single option by value or label with #{driver}" do
      field = by_label("Country")

      html = """
      <label for="country">Country</label>
      <select id="country">
        <option value="us">United States</option>
        <option value="gb">United Kingdom</option>
      </select>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(value(field, "us"))
        |> select_option(field, "gb")
        |> assert(value(field, "gb"))
        |> select_option(field, "United States")
        |> assert(value(field, "us"))
      end)
    end

    @tag driver: driver
    test "select_option replaces a multiple select in document order with #{driver}" do
      field = by_label("Colours")

      html = """
      <label for="colours">Colours</label>
      <select id="colours" multiple>
        <option value="red" selected>Red</option>
        <option value="green">Green</option>
        <option value="blue">Blue</option>
      </select>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(values(field, ["red"]))
        |> select_option(field, ["blue", "green"])
        |> assert(values(field, ["green", "blue"]))
      end)
    end

    @tag driver: driver
    test "successive multiple-select actions replace rather than accumulate with #{driver}" do
      field = by_label("Races")

      html = """
      <label for="races">Races</label>
      <select id="races" multiple>
        <option value="elf">Elf</option>
        <option value="dwarf">Dwarf</option>
        <option value="human">Human</option>
      </select>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> select_option(field, ["elf", "dwarf"])
        |> assert(values(field, ["elf", "dwarf"]))
        |> select_option(field, "human")
        |> assert(values(field, ["human"]))
      end)
    end

    @tag driver: driver
    test "select_option supports an explicit label match with #{driver}" do
      field = by_label("Plan")
      html = ~s(<label>Plan<select><option value="pro">Professional</option></select></label>)

      with_html(unquote(driver), html, fn session ->
        session
        |> select_option(field, %{label: "Professional"})
        |> assert(value(field, "pro"))
      end)
    end

    @tag driver: driver
    test "select_option rejects a disabled option with #{driver}" do
      html = ~s(<select aria-label="Plan"><option disabled>Unavailable</option></select>)

      with_html(unquote(driver), html, fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled option/, fn ->
          select_option(session, by_label("Plan"), "Unavailable", timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    test "select defaults to the first enabled option and respects list size with #{driver}" do
      html = """
      <label>Plan
        <select>
          <option disabled value="unavailable">Unavailable</option>
          <optgroup disabled><option value="legacy">Legacy</option></optgroup>
          <option value="current">Current</option>
        </select>
      </label>
      <label>Queue
        <select size="2"><option value="first">First</option><option value="second">Second</option></select>
      </label>
      <label>Sloppy
        <select size="2x"><option value="first">First</option><option value="second">Second</option></select>
      </label>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert("Plan" |> by_label() |> value("current"))
        |> assert("Queue" |> by_label() |> value(""))
        |> assert("Sloppy" |> by_label() |> value(""))
      end)
    end

    @tag driver: driver
    test "a disabled fieldset does not change a select's default option with #{driver}" do
      html = """
      <fieldset disabled>
        <select aria-label="Plain"><option value="first">First</option></select>
        <select aria-label="Own"><option disabled value="first">First</option><option value="second">Second</option></select>
        <select aria-label="Group">
          <optgroup disabled><option value="first">First</option></optgroup>
          <option value="second">Second</option>
        </select>
      </fieldset>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert("Plain" |> by_label() |> value("first"))
        |> assert("Own" |> by_label() |> value("second"))
        |> assert("Group" |> by_label() |> value("second"))
      end)
    end

    @tag driver: driver
    test "select_option rejects a select in a disabled fieldset with #{driver}" do
      html = ~s(<fieldset disabled><select aria-label="Plan"><option>First</option></select></fieldset>)

      with_html(unquote(driver), html, fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled/, fn ->
          select_option(session, by_label("Plan"), "First", timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    test "select_option rejects an option disabled by its optgroup with #{driver}" do
      html =
        ~s(<select aria-label="Plan"><optgroup disabled><option>Legacy</option></optgroup></select>)

      with_html(unquote(driver), html, fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled option/, fn ->
          select_option(session, by_label("Plan"), "Legacy", timeout: 5)
        end)
      end)
    end
  end

  @tag driver: :playwright
  test "the browser oracle fixes select input/change ordering" do
    html = """
    <select aria-label="Plan"
      oninput="events.value += 'input:' + this.value + '|'"
      onchange="events.value += 'change:' + this.value + '|'">
      <option value="free">Free</option>
      <option value="pro">Pro</option>
    </select>
    <input id="events" aria-label="Events" value="">
    """

    with_html(:playwright, html, fn session ->
      session
      |> select_option(by_label("Plan"), "pro")
      |> assert("Events" |> by_label() |> value("input:pro|change:pro|"))
    end)
  end

  # Playwright types a list by its first element, which a mixed list breaks.
  for driver <- Drivers.all() do
    @tag driver: driver
    test "select_option rejects a list mixing values and option maps with #{driver}", %{driver: driver} do
      session =
        if driver == :live do
          :phoenix |> start_session() |> visit("/live/potions")
        else
          html = ~s(<select aria-label="Potion colours" multiple><option>blue</option></select>)
          session_for_html(driver, html)
        end

      for requested <- [[:blue, %{value: :green}], [%{value: :green}, "blue"]] do
        assert_raise ArgumentError, ~r/values and labels or a list of option maps/, fn ->
          select_option(session, by_label("Potion colours"), requested)
        end
      end
    end
  end
end
