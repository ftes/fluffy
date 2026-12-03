defmodule Fluffy.Conformance.LiveActionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.Server

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "resolves a composed locator before dispatching a Live event with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      parent_button =
        "section[data-zone='primary']"
        |> by_css()
        |> by_role(:button, name: "Rouse guardian head", exact: true)

      session
      |> visit("/live/fluffy")
      |> click(parent_button)
      |> assert("Guardian head count: 1" |> by_text() |> visible())
    end

    @tag driver: driver
    test "routes a component-targeted event with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session
      |> visit("/live/fluffy")
      |> click(by_role(:button, name: "Summon phoenix", exact: true))
      |> assert("Phoenix count: 1" |> by_text() |> visible())
    end

    @tag driver: driver
    test "routes form changes and submission to the owning nested LiveView with #{driver}", %{
      driver: driver
    } do
      child = by_css("#nested-child")
      child_email = by_label(child, "Child email", exact: true)
      save_child = by_role(child, :button, name: "Save child", exact: true)

      session = start_session(driver)

      session
      |> visit("/live/nested")
      |> fill(child_email, "child@hogwarts.example")
      |> assert(child |> by_text("Child current: child@hogwarts.example", exact: true) |> visible())
      |> click(save_child)
      |> assert(child |> by_text("Child saved: child@hogwarts.example", exact: true) |> visible())
      |> assert("Parent saved: none" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "routes a click to the owning nested LiveView with #{driver}", %{driver: driver} do
      child = by_css("#nested-child")

      driver
      |> start_session()
      |> visit("/live/nested")
      |> click(by_role(child, :button, name: "Increment child", exact: true))
      |> assert(child |> by_text("Child count: 1", exact: true) |> visible())
      |> assert("Parent count: 0" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "routes a check's change to the nested LiveView its click moved with #{driver}", %{driver: driver} do
      child = by_css("#nested-child")

      driver
      |> start_session()
      |> visit("/live/nested")
      |> click(by_label(child, "Shift child", exact: true))
      |> assert("Child shifted" |> by_text(exact: true) |> visible())
      |> assert(child |> by_text("Child shift changes: 1", exact: true) |> visible())
    end

    @tag driver: driver
    test "retries an action and then routes it to the owning nested LiveView with #{driver}", %{
      driver: driver
    } do
      child = by_css("#nested-child")

      driver
      |> start_session()
      |> visit("/live/nested")
      |> click(by_role(child, :button, name: "Schedule child action", exact: true))
      |> click(by_role(child, :button, name: "Delayed child action", exact: true))
      |> assert(child |> by_text("Child count: 1", exact: true) |> visible())
      |> assert("Parent count: 0" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "follows navigation from the owning nested LiveView with #{driver}", %{driver: driver} do
      child = by_css("#nested-child")

      driver
      |> start_session()
      |> visit("/live/nested")
      |> click(by_role(child, :button, name: "Navigate from child", exact: true))
      |> assert("The secret chamber is open" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/live/secret-chamber"))
    end

    @tag driver: driver
    test "commits a patch from the owning nested LiveView with #{driver}", %{driver: driver} do
      child = by_css("#nested-child")

      driver
      |> start_session()
      |> visit("/live/nested")
      |> click(by_role(child, :button, name: "Patch from child", exact: true))
      |> assert(page_url(Server.base_url() <> "/live/nested?from=child"))
    end
  end

  test "Live ignores data-confirm before dispatching its event" do
    :phoenix
    |> start_session()
    |> visit("/live/mystic-creatures")
    |> click(by_role(:button, name: "Confirm", exact: true))
    |> assert("confirmed" |> by_text(exact: true) |> visible())
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "a button JS.dispatch change sends its name and value through the owning form with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/mystic-creatures")
      |> click(by_role(:button, name: "Reset via change", exact: true))
      |> assert("Dispatched action: reset" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "outside-form checkboxes preserve phx-value and JS.push payloads with #{driver}", %{
      driver: driver
    } do
      attrs = by_label("Attribute payload", exact: true)
      js = by_label("JS payload", exact: true)

      driver
      |> start_session()
      |> visit("/live/mystic-creatures")
      |> check(attrs)
      |> assert("Attribute payload state: checked" |> by_text(exact: true) |> visible())
      |> uncheck(attrs)
      |> assert("Attribute payload state: unchecked" |> by_text(exact: true) |> visible())
      |> click(attrs)
      |> assert("Attribute payload state: checked" |> by_text(exact: true) |> visible())
      |> click(attrs)
      |> assert("Attribute payload state: unchecked" |> by_text(exact: true) |> visible())
      |> check(js)
      |> assert("JS payload state: checked" |> by_text(exact: true) |> visible())
      |> uncheck(js)
      |> assert("JS payload state: unchecked" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "checkable click payloads omit unchecked values and preserve explicit overrides with #{driver}", %{
      driver: driver
    } do
      component = by_label("Component payload", exact: true)
      overridden = by_label("Override payload", exact: true)
      metadata = %{"id" => "component", "key" => "kept"}
      checked_payload = metadata |> Map.put("value", "on") |> inspect()
      unchecked_payload = inspect(metadata)
      override_payload = metadata |> Map.put("value", "from-js") |> inspect()

      driver
      |> start_session()
      |> visit("/live/mystic-creatures")
      |> check(component)
      |> assert(checked_payload |> by_text(exact: true) |> visible())
      |> uncheck(component)
      |> assert(unchecked_payload |> by_text(exact: true) |> visible())
      |> check(overridden)
      |> assert(override_payload |> by_text(exact: true) |> visible())
      |> uncheck(overridden)
      |> assert(override_payload |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "an outside-form radio sends its clicked value with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/mystic-creatures")
      |> check(by_label("Griffin", exact: true))
      |> assert("Selected creature: griffin" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "clicking a checkbox or radio sends its phx-click, then its form's phx-change, with #{driver}", %{
      driver: driver
    } do
      agree = by_label("Agree", exact: true)
      medium = by_label("Size m", exact: true)
      notify = by_label("Notify", exact: true)
      log = by_css("#log")

      driver
      |> start_session()
      |> visit("/live/click-checkable")
      |> click(agree)
      |> assert(text(log, "Log: click:yes change:yes/-"))
      |> assert(checked(agree))
      |> click(agree)
      |> assert(text(log, "Log: click:yes change:yes/- click:- change:no/-"))
      |> refute(checked(agree))
      |> click(medium)
      |> assert(text(log, ~r/ click:m change:no\/m$/))
      |> assert(checked(medium))
      # A click on a selected radio changes nothing, so only the click is sent.
      |> click(medium)
      |> assert(text(log, ~r/ change:no\/m click:m$/))
      |> click(notify)
      |> assert(text(log, ~r/ click:m click:yes notify-change:yes$/))
      |> assert(checked(notify))
    end

    # Like a browser, a click on a label clicks its control too. Each click
    # reaches its closest phx-click, and one both reach fires once.
    @tag driver: driver
    test "clicking a label clicks its control, with #{driver}", %{driver: driver} do
      log = by_css("#log")

      driver
      |> start_session()
      |> visit("/live/label-clicks")
      |> click(by_text("Invisibility cloak", exact: true))
      |> assert(text(log, "Log: click:yes change:yes,-,-,-"))
      |> assert(:checkbox |> by_role(name: "Invisibility cloak") |> checked())
      |> click(by_text("Gryffindor", exact: true))
      |> assert(text(log, ~r/ change:yes,-,-,gryffindor$/))
      |> assert(:radio |> by_role(name: "Gryffindor") |> checked())
      |> click(by_text("Owl post", exact: true))
      |> assert(text(log, ~r/gryffindor label click:yes change:yes,yes,-,gryffindor$/))
      |> click(by_text("Elder wand", exact: true))
      |> assert(text(log, ~r/gryffindor pick change:yes,yes,yes,gryffindor$/))
      # An href="#" binding prevents the label's click from reaching the box.
      |> click(by_text("Sorting hat", exact: true))
      |> assert(text(log, ~r/gryffindor sort$/))
      |> assert(:checkbox |> by_role(name: "Sorting hat") |> checked(checked: false))
      |> click(by_text("Accio", exact: true))
      |> assert(text(log, ~r/ sort summon$/))
      |> click(by_text("Mischief managed", exact: true))
      |> assert(text(log, ~r/ summon save$/))
    end

    # The browser clicks the control at once, before the label's phx-click
    # replies, so the control's click and change go as the click found them,
    # though the reply checks the box or removes it.
    @tag driver: driver
    test "a label's control clicks as the label's click found it, with #{driver}", %{driver: driver} do
      log = by_css("#log")
      familiar = by_role(:checkbox, name: "Familiar")

      driver
      |> start_session()
      |> visit("/live/label-clicks")
      |> click(by_text("Familiar", exact: true))
      |> assert(text(log, "Log: adopt familiar:yes,-"))
      |> assert(checked(familiar))
      |> click(by_text("Patronus", exact: true))
      |> assert(text(log, "Log: adopt familiar:yes,- banish click:yes familiar:yes,yes"))
      |> assert(:checkbox |> by_role(name: "Patronus") |> count(0))
    end

    # LiveView prevents the default of a click on an href="#" binding, even a
    # JS-only one, so a label in it doesn't click its control, and a control in
    # it doesn't take its default action.
    @tag driver: driver
    test "an href=\"#\" binding stops a label's click from activating its control, with #{driver}", %{driver: driver} do
      log = by_css("#log")

      driver
      |> start_session()
      |> visit("/live/label-clicks")
      |> click(by_text("Nimbus 2000", exact: true))
      |> assert(:checkbox |> by_role(name: "Nimbus 2000") |> checked(checked: false))
      |> assert(page_url(~r{/label-clicks$}))
      |> click(by_text("Cast lumos", exact: true))
      |> assert(text(log, "Log: sort"))
      |> click(by_text("Accio", exact: true))
      |> assert(text(log, "Log: sort summon"))
    end

    # A browser reverts the toggle of a click whose default an href="#"
    # binding prevents, and fires no change, whether the click is on the box
    # or on its label.
    @tag driver: driver
    test "an href=\"#\" binding reverts a checkbox's toggle, with #{driver}", %{driver: driver} do
      log = by_css("#log")
      quill = by_role(:checkbox, name: "Quill")

      driver
      |> start_session()
      |> visit("/live/label-clicks")
      |> click(quill)
      |> assert(text(log, "Log: sort"))
      |> refute(checked(quill))
      |> click(by_text("Quill", exact: true))
      |> assert(text(log, "Log: sort sort"))
      |> refute(checked(quill))
    end

    # Like Playwright's setChecked, check clicks the element its locator
    # finds, so a label sends its own phx-click before its control's.
    @tag driver: driver
    test "checking through a label clicks the label, with #{driver}", %{driver: driver} do
      log = by_css("#log")
      owl = by_text("Owl post", exact: true)

      session =
        driver
        |> start_session()
        |> visit("/live/label-clicks")
        |> check(owl)
        |> assert(text(log, "Log: label click:yes change:-,yes,-,-"))
        |> check(owl)
        |> uncheck(owl)
        |> assert(text(log, "Log: label click:yes change:-,yes,-,- label click:- change:-,-,-,-"))

      # The label's click still sends its phx-click before the check fails.
      assert_action_error(session, Fluffy.ActionabilityError, "did not change its state", fn ->
        check(session, by_text("Sorting hat", exact: true))
      end)

      assert(session, text(log, ~r/ sort$/))
    end

    # Like Chromium and WebKit, a label that is already clicking its control
    # doesn't click it again, so labels that contain each other's control click
    # each once. Firefox stops at the first label's control.
    @tag driver: driver
    test "labels containing each other's control click each once, with #{driver}", %{driver: driver} do
      expected =
        if driver == :playwright and playwright_engine?(:firefox), do: "Log: mirror:b", else: "Log: mirror:b mirror:a"

      driver
      |> start_session()
      |> visit("/live/label-clicks")
      |> click(by_text("Mirror A", exact: true))
      |> assert(text(by_css("#log"), expected))
    end

    @tag driver: driver
    test "a click reaches the closest phx-click, and an inner binding wins, with #{driver}", %{driver: driver} do
      log = by_css("#log")

      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> click(by_text("Alpha", exact: true))
      |> assert(text(log, "Log: select:alpha"))
      |> click(by_role(:button, name: "Remove beta", exact: true))
      |> assert(text(log, "Log: select:alpha remove:beta"))
      |> click(by_text("Gamma", exact: true))
      |> assert(text(log, "Log: select:alpha remove:beta component-pick:gamma"))
      # The submit button has no binding of its own: the click reaches the
      # outer phx-click, then the button submits its form.
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert(text(log, "Log: select:alpha remove:beta component-pick:gamma outer save"))
    end

    # LiveView's client sends an element's `value` property, which a div lacks
    # and a list item has as a number, and lets phx-value-key win over the key.
    @tag driver: driver
    test "click and press send the element's value property and phx-value-* with #{driver}", %{driver: driver} do
      log = by_css("#log")

      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> click(by_text("Inspect div", exact: true))
      |> assert(text(log, ~s(Log: inspect:name="div")))
      |> click(by_text("Inspect item", exact: true))
      |> assert(text(log, ~s(Log: inspect:name="div" inspect:value=3)))
      |> press(by_label("Keyed"), "Enter")
      |> assert(text(log, ~s(Log: inspect:name="div" inspect:value=3 inspect:key="custom",value="typed")))
    end

    # HTML disables a control in the first legend of a disabled fieldset nested
    # in another, so the browser sends it no click, though Playwright's
    # actionability finds it enabled. A disabled fieldset leaves other elements' clicks alone.
    @tag driver: driver
    if driver == :playwright, do: @tag(:webkit_difference)

    test "a legend in a disabled fieldset nested in another gets no click with #{driver}", %{driver: driver} do
      log = by_css("#log")
      feed = by_role(:button, name: "Feed Fluffy", exact: true)
      session = driver |> start_session() |> visit("/live/click-bindings")

      cond do
        clicks_nested_disabled_legend?(driver) ->
          session |> click(feed) |> assert(text(log, "Log: feed"))

        driver == :playwright ->
          click(session, feed)

        true ->
          assert_raise ArgumentError, ~r/because it is disabled/, fn -> click(session, feed) end
      end

      session
      |> click(by_text("Soothe Fluffy", exact: true))
      |> assert(text(log, if(clicks_nested_disabled_legend?(driver), do: "Log: feed soothe", else: "Log: soothe")))
    end

    @tag driver: driver
    test "a click on text inside a submit button or link takes its default action with #{driver}", %{driver: driver} do
      session = driver |> start_session() |> visit("/live/click-bindings")

      # Text inside a disabled button takes its disabled state, so nothing submits.
      assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled/, fn ->
        click(session, by_text("Save disabled", exact: true), timeout: 5)
      end)

      session
      |> click(by_text("Save by text", exact: true))
      |> assert(text(by_css("#log"), "Log: save"))
      |> click(by_text("Leave by text", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end

    # LiveView's link handler takes the click from the closest link before any
    # phx-click binding sees it.
    @tag driver: driver
    test "a click on text inside a LiveView link patches or navigates, past a closer phx-click, with #{driver}", %{
      driver: driver
    } do
      log = by_css("#log")

      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> click(by_text("Patch by text", exact: true))
      |> assert(text(by_css("#tab"), "Tab: two"))
      |> click(by_text("Alpha", exact: true))
      |> assert(text(log, "Log: select:alpha"))
      |> click(by_text("Navigate by text", exact: true))
      |> assert("The secret chamber is open" |> by_text() |> visible())
    end

    # Only a LiveView link or href="#" has its default action prevented.
    @tag driver: driver
    test "an element's own phx-click goes before its default action unless its href is # with #{driver}", %{
      driver: driver
    } do
      log = by_css("#log")
      page = Server.base_url() <> "/live/click-bindings"

      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> click(by_role(:link, name: "Track here", exact: true))
      |> assert(text(log, "Log: track"))
      |> assert(page_url(page))
      |> click(by_role(:button, name: "Track and save", exact: true))
      |> assert(text(log, "Log: track track save"))
      |> click(by_role(:link, name: "Track and leave", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a JS.push target replaces the element's phx-target with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> click(by_role(:button, name: "Ping b", exact: true))
      |> assert(text(by_css("#log"), "Log: ping:target-b"))
    end

    @tag driver: driver
    test "a click sends the element's current value with #{driver}", %{driver: driver} do
      input = by_label("Pick value", exact: true)

      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> fill(input, "typed")
      |> click(input)
      |> assert(text(by_css("#log"), "Log: pick-value:typed"))
    end

    # The browser submits the form as the click finds it, before the reply to
    # the click's own phx-click renders.
    @tag driver: driver
    test "a click submits the form as it was before its phx-click renders with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/click-bindings")
      |> click(by_role(:button, name: "Rename and save", exact: true))
      |> assert(text(by_css("#log"), "Log: rename save-name:Rex"))
      |> assert(value(by_label("Name", exact: true), "Fido"))
    end

    @tag driver: driver
    test "unchecked checkboxes and deselected options leave the form payload with #{driver}", %{driver: driver} do
      last = by_css("#last")

      driver
      |> start_session()
      |> visit("/live/unchecked-controls")
      |> uncheck(by_label("Tag a", exact: true))
      |> assert(text(last, "Last: change tag_ids=b bare=on solo=on colours=red,green plan=pro"))
      |> click(by_label("Tag b", exact: true))
      |> assert(text(last, "Last: change tag_ids=- bare=on solo=on colours=red,green plan=pro"))
      |> uncheck(by_label("Bare", exact: true))
      |> assert(text(last, "Last: change tag_ids=- bare=- solo=on colours=red,green plan=pro"))
      |> uncheck(by_label("Solo", exact: true))
      |> assert(text(last, "Last: solo tag_ids=- bare=- solo=- colours=- plan=-"))
      |> select_option(by_label("Colours", exact: true), [])
      |> assert(text(last, "Last: change tag_ids=- bare=- solo=- colours=- plan=pro"))
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert(text(last, "Last: save tag_ids=- bare=- solo=- colours=- plan=pro"))
    end

    @tag driver: driver
    test "a single select with every option deselected leaves the form payload with #{driver}", %{driver: driver} do
      last = by_css("#last")

      driver
      |> start_session()
      |> visit("/live/unchecked-controls")
      |> select_option(by_label("Plan", exact: true), [])
      |> assert(text(last, "Last: change tag_ids=a,b bare=on solo=on colours=red,green plan=-"))
    end

    @tag driver: driver
    test "the form's phx-value-* wins over a field of the same name with #{driver}", %{driver: driver} do
      last = by_css("#last")

      driver
      |> start_session()
      |> visit("/live/unchecked-controls")
      |> fill(by_label("Note", exact: true), "typed")
      |> assert(text(last, "Last: note-change note=meta"))
      |> click(by_role(:button, name: "Save note", exact: true))
      |> assert(text(last, "Last: note-save note=meta"))
    end
  end

  # WebKit dispatches the click, as it submits such a control; Phoenix keeps HTML's rule.
  defp clicks_nested_disabled_legend?(:playwright), do: playwright_engine?(:webkit)
  defp clicks_nested_disabled_legend?(_driver), do: false
end
