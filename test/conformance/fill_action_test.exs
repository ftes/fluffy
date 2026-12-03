defmodule Fluffy.Conformance.FillActionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator
  import Fluffy.Playwright

  @set_value_input_cases [
    {"color", "#123456", ""},
    {"date", "2025-01-02", ""},
    {"datetime-local", "2025-01-02T03:04", ""},
    {"month", "2025-01", ""},
    {"range", "7", ~s(min="0" max="10")},
    {"time", "03:04", ""},
    {"week", "2025-W01", ""}
  ]

  for attribute <- ["contenteditable", ~s(contenteditable="true"), ~s(contenteditable="plaintext-only")] do
    @tag driver: :playwright
    test "Playwright fills #{attribute} as text" do
      editor = by_role(:textbox, name: "Editor")
      html = ~s(<div role="textbox" aria-label="Editor" #{unquote(attribute)}>Initial</div>)

      with_html(:playwright, html, fn session ->
        session
        |> fill(editor, "Updated")
        |> assert(visible(by_text(editor, "Updated", exact: true)))
      end)
    end

    test "Static rejects filling #{attribute}" do
      editor = by_role(:textbox, name: "Editor")
      html = ~s(<div role="textbox" aria-label="Editor" #{unquote(attribute)}>Initial</div>)
      session = session_for_html(:static, html)

      error = assert_raise Fluffy.CapabilityError, fn -> fill(session, editor, "Updated") end
      assert error.capability == :element_actions
      assert error.driver == :static
      assert(session, visible(by_text(editor, "Initial", exact: true)))
    end
  end

  test "LiveView rejects filling contenteditable" do
    session = :phoenix |> start_session() |> visit("/live/mystic-creatures")
    editor = by_role(:textbox, name: "Editor")

    error = assert_raise Fluffy.CapabilityError, fn -> fill(session, editor, "Updated") end
    assert error.capability == :element_actions
    assert error.driver == :live
    assert(session, visible(by_text(editor, "Initial", exact: true)))
  end

  for driver <- Drivers.html() do
    @tag driver: driver
    test "fill converts String.Chars values without escaping with #{driver}" do
      session = session_for_html(unquote(driver), ~s(<input aria-label="Value"><textarea aria-label="Notes"></textarea>))

      values = [
        {42, "42"},
        {12.5, "12.5"},
        {true, "true"},
        {:ready, "ready"},
        {nil, ""},
        {~D[2026-09-30], "2026-09-30"},
        {~T[12:34:56], "12:34:56"},
        {~N[2026-09-30 12:34:56], "2026-09-30 12:34:56"},
        {~U[2026-09-30 12:34:56Z], "2026-09-30 12:34:56Z"},
        {~c"<tag>&\"'", "<tag>&\"'"},
        {"<tag>&\"'", "<tag>&\"'"},
        {%Fluffy.Support.FormValue{value: "<tag>&"}, "custom:<tag>&"}
      ]

      Enum.reduce(values, session, fn {value, expected}, session ->
        session
        |> fill(by_label("Value"), value)
        |> assert(value(by_label("Value"), expected))
        |> fill(by_label("Notes"), value)
        |> assert(value(by_label("Notes"), expected))
      end)

      assert_raise Protocol.UndefinedError, fn -> fill(session, by_label("Value"), %{}) end
    end

    @tag driver: driver
    test "fill replaces an input's current value with #{driver}" do
      field = by_label("Email")
      html = ~s(<label for="email">Email</label><input id="email" value="old@hogwarts.example">)

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(value(field, "old@hogwarts.example"))
        |> fill(field, "new@hogwarts.example")
        |> assert(value(field, "new@hogwarts.example"))
      end)
    end

    @tag driver: driver
    test "fill accepts an empty textarea value with #{driver}" do
      field = by_label("Notes")
      html = ~s(<label for="notes">Notes</label><textarea id="notes">Initial notes</textarea>)

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(value(field, "Initial notes"))
        |> fill(field, "")
        |> assert(value(field, ""))
      end)
    end

    @tag driver: driver
    test "fill requires exactly one target with #{driver}" do
      with_html(unquote(driver), ~s(<input title="Name"><input title="Name">), fn session ->
        assert_action_error(session, Fluffy.StrictnessError, ~r/it matched 2/, fn ->
          fill(session, by_title("Name"), "Hermione", timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    test "fill rejects a disabled field with #{driver}" do
      with_html(unquote(driver), ~s(<input aria-label="Name" disabled>), fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled/, fn ->
          fill(session, by_label("Name"), "Hermione", timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    test "fill rejects a readonly field with #{driver}" do
      with_html(unquote(driver), ~s(<input aria-label="Name" readonly>), fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/readonly/, fn ->
          fill(session, by_label("Name"), "Hermione", timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    test "readonly does not hide a non-fillable target error with #{driver}" do
      with_html(unquote(driver), ~s(<button readonly>Save</button>), fn session ->
        error =
          assert_action_error(session, Fluffy.ActionabilityError, ~r/not editable/, fn ->
            fill(session, by_role(:button, name: "Save"), "Hermione", timeout: 5)
          end)

        if Fluffy.Session.current_driver(session) != :playwright, do: assert(error.cause.reason == :not_editable)
      end)
    end

    @tag driver: driver
    test "editable matches enabled and readonly form state with #{driver}" do
      html = """
      <label>Writable <input></label>
      <label>Readonly <input readonly></label>
      <label>Disabled <input disabled></label>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert("Writable" |> by_label() |> editable())
        |> refute("Readonly" |> by_label() |> editable())
        |> refute("Disabled" |> by_label() |> editable())
      end)
    end

    @tag driver: driver
    test "enabled and disabled match native, fieldset, and ARIA state with #{driver}" do
      html = """
      <button>Enabled</button>
      <button disabled>Native disabled</button>
      <fieldset disabled><button>Fieldset disabled</button></fieldset>
      <button aria-disabled="true">ARIA disabled</button>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(:button |> by_role(name: "Enabled") |> enabled())
        |> refute(:button |> by_role(name: "Enabled") |> disabled())
        |> assert(:button |> by_role(name: "Native disabled") |> disabled())
        |> assert(:button |> by_role(name: "Fieldset disabled") |> disabled())
        |> assert(:button |> by_role(name: "ARIA disabled") |> disabled())
        |> refute(:button |> by_role(name: "ARIA disabled") |> enabled())
      end)
    end

    @tag driver: driver
    test "ARIA readonly does not replace native input readonly with #{driver}" do
      with_html(unquote(driver), ~s(<input aria-label="Name" aria-readonly="true">), fn session ->
        session
        |> fill(by_label("Name"), "Hermione")
        |> assert("Name" |> by_label() |> value("Hermione"))
      end)
    end

    @tag driver: driver
    test "fill treats an invalid input type as text with #{driver}" do
      with_html(unquote(driver), ~s(<input type="check" aria-label="Fallback">), fn session ->
        session
        |> fill(by_label("Fallback"), "updated")
        |> assert("Fallback" |> by_label() |> value("updated"))
      end)
    end

    for {type, value, attributes} <- @set_value_input_cases do
      @tag driver: driver
      test "fill accepts a valid #{type} value with #{driver}" do
        html =
          ~s(<input type="#{unquote(type)}" aria-label="Specialized" #{unquote(attributes)}>)

        with_html(unquote(driver), html, fn session ->
          session
          |> fill(by_label("Specialized"), unquote(value))
          |> assert("Specialized" |> by_label() |> value(unquote(value)))
        end)
      end
    end

    @tag driver: driver
    test "a disabled fieldset disables controls outside its first legend with #{driver}" do
      html = """
      <fieldset disabled>
        <legend><label>Allowed <input value="old"></label></legend>
        <label>Blocked <input value="old"></label>
      </fieldset>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> fill(by_label("Allowed"), "new")
        |> assert("Allowed" |> by_label() |> value("new"))

        assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled/, fn ->
          fill(session, by_label("Blocked"), "new", timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    # Native reset is a documented driver difference (docs/capabilities.md, Forms and files).
    test "only Playwright resets current properties from form defaults with #{driver}" do
      html = """
      <form>
        <label>Name <input value="initial"></label>
        <label><input type="checkbox" checked>Enabled</label>
        <label><input type="radio" name="colour" value="red" checked>Red</label>
        <label><input type="radio" name="colour" value="blue">Blue</label>
        <label>Notes <textarea>original</textarea></label>
        <label>Plan
          <select>
            <option value="free" selected>Free</option>
            <option value="pro">Pro</option>
          </select>
        </label>
        <button type="reset">Reset</button>
      </form>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> fill(by_label("Name"), "changed")
        |> uncheck(by_role(:checkbox, name: "Enabled"))
        |> check(by_label("Blue"))
        |> fill(by_label("Notes"), "changed")
        |> select_option(by_label("Plan"), "pro")
        |> click(by_role(:button, name: "Reset"))
        |> assert(
          "Name"
          |> by_label()
          |> value(if(unquote(driver) == :playwright, do: "initial", else: "changed"))
        )
        |> assert(
          ~s(input[type="radio"]:checked)
          |> by_css()
          |> value(if(unquote(driver) == :playwright, do: "red", else: "blue"))
        )
        |> assert(:checkbox |> by_role(name: "Enabled") |> checked(checked: unquote(driver) == :playwright))
        |> assert(
          "Notes"
          |> by_label()
          |> value(if(unquote(driver) == :playwright, do: "original", else: "changed"))
        )
        |> assert("Plan" |> by_label() |> value(if(unquote(driver) == :playwright, do: "free", else: "pro")))
      end)
    end

    @tag driver: driver
    test "only Playwright restores radio defaults on reset with #{driver}" do
      first = by_role(:radio, name: "First")
      second = by_role(:radio, name: "Second")

      html = """
      <form>
        <label><input type="radio" name="choice" checked>First</label>
        <label><input type="radio" name="choice" checked>Second</label>
        <button type="reset">Reset</button>
      </form>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> check(first)
        |> assert(checked(first))
        |> click(by_role(:button, name: "Reset"))
        |> assert(checked(first, checked: unquote(driver) != :playwright))
        |> assert(checked(second, checked: unquote(driver) == :playwright))
      end)
    end
  end

  @tag driver: :playwright
  test "the browser oracle fixes fill input/change timing" do
    html = """
    <input aria-label="Name" value="old"
      onfocus="events.value += 'focus:' + this.value + '|'"
      oninput="events.value += 'input:' + this.value + '|'"
      onchange="events.value += 'change:' + this.value + '|'"
      onblur="events.value += 'blur:' + this.value + '|'">
    <input id="events" aria-label="Events" value="">
    """

    with_html(:playwright, html, fn session ->
      name = by_label("Name")
      events = by_label("Events")

      session
      |> fill(name, "new")
      |> assert(value(events, "focus:old|input:new|"))
      |> blur(name)
      |> assert(value(events, "focus:old|input:new|change:new|blur:new|"))
    end)
  end

  # Playwright's retarget(..., "follow-label"): an element in a label acts as its control.
  for driver <- Drivers.html() do
    @tag driver: driver
    test "fill, clear, select_option and set_checked follow a label to its control with #{driver}" do
      html = """
      <label>Wand wood <input name="wand" value="Elder"></label>
      <label>Patronus <input name="patronus" value="Stag"></label>
      <label>House <select name="house"><option>Gryffindor</option><option>Slytherin</option></select></label>
      <label><input type="checkbox" name="order"> Join the Order of the Phoenix</label>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> fill(by_text("Wand wood"), "Holly")
        |> assert(value(by_text("Wand wood"), "Holly"))
        |> assert(value(by_label("Wand wood"), "Holly"))
        |> clear(by_text("Patronus"))
        |> assert(value(by_label("Patronus"), ""))
        |> select_option(by_text("House"), "Slytherin")
        |> assert(value(by_label("House"), "Slytherin"))
        |> set_checked(by_text("Join the Order of the Phoenix"), true)
        |> assert(checked(by_label("Join the Order of the Phoenix")))
      end)
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "fill, select_option and set_checked through a label reach LiveView with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> fill(by_text("First ingredient", exact: true), "ash")
      |> assert(visible(by_text("Last first: ash")))
      |> select_option(by_text("Potion colours"), ["red", "blue"])
      |> assert(values(by_label("Potion colours"), ["red", "blue"]))
      |> set_checked(by_text("Enabled", exact: true), true)
      |> assert(checked(by_label("Enabled")))
    end
  end
end
