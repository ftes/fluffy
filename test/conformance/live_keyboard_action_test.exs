defmodule Fluffy.Conformance.LiveKeyboardActionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.Server

  for key <- ["Enter", "Tab", "Space", " ", "Backspace", "Escape", "ArrowDown", "ControlOrMeta+A", "arbitrary"] do
    test "LiveView passes #{inspect(key)} unchanged to both handlers without phx-key filtering" do
      input = by_label("Element key", exact: true)

      session()
      |> press(input, unquote(key))
      |> assert("Event count: 2" |> by_text(exact: true) |> visible())
      |> assert("element-keydown:key=#{unquote(key)};value=;scope=element" |> by_text(exact: true) |> visible())
      |> assert("element-keyup:key=#{unquote(key)};value=;scope=element" |> by_text(exact: true) |> visible())
    end
  end

  test "Enter dispatches a keydown-only binding without submitting the form" do
    session()
    |> press(by_label("Search query", exact: true), "Enter")
    |> assert("Event count: 1" |> by_text(exact: true) |> visible())
    |> assert("form-keydown:key=Enter;value=;scope=form" |> by_text(exact: true) |> visible())
    |> assert("Submitted: none" |> by_text(exact: true) |> visible())
  end

  test "keydown-only and keyup-only bindings are supported" do
    first = by_label("Tab first", exact: true)
    second = by_label("Tab second", exact: true)

    session()
    |> press(first, "Tab")
    |> press(second, "Tab")
    |> assert("Event count: 2" |> by_text(exact: true) |> visible())
    |> assert("tab-keyup:key=Tab;value=;scope=none" |> by_text(exact: true) |> visible())
  end

  test "Space dispatches handlers without toggling a checkbox" do
    checkbox = by_label("Space checkbox", exact: true)

    session()
    |> press(checkbox, "Space")
    |> refute(checked(checkbox))
    |> assert("Event count: 2" |> by_text(exact: true) |> visible())
  end

  test "a target without keyboard bindings raises instead of reaching global handlers" do
    session = session()

    assert_raise ArgumentError, ~r/does not have phx-keydown or phx-window-keydown/, fn ->
      press(session, by_label("Window key", exact: true), "Enter")
    end
  end

  test "a keyup carries the element's value as its keydown does" do
    session()
    |> press(by_label("Valued key", exact: true), "Enter")
    |> assert("element-keydown:key=Enter;value=x;scope=none" |> by_text(exact: true) |> visible())
    |> assert("element-keyup:key=Enter;value=x;scope=none" |> by_text(exact: true) |> visible())
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "a key press carries the value a fill left with #{driver}", %{driver: driver} do
      input = by_label("Valued key", exact: true)

      driver
      |> session()
      |> fill(input, "Hermione")
      |> press(input, "Enter")
      |> assert("Event count: 2" |> by_text(exact: true) |> visible())
      |> assert("element-keydown:key=Enter;value=Hermione;scope=none" |> by_text(exact: true) |> visible())
      |> assert("element-keyup:key=Enter;value=Hermione;scope=none" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "a key press on an empty input carries an empty value with #{driver}", %{driver: driver} do
      driver
      |> session()
      |> press(by_label("Tab first", exact: true), "Tab")
      |> assert("tab-keydown:key=Tab;value=;scope=none" |> by_text(exact: true) |> visible())
    end
  end

  test "a keyup-only binding on a disabled element raises" do
    session = session()

    assert_raise ArgumentError, ~r/because it is disabled/, fn ->
      press(session, by_label("Disabled keyup key", exact: true), "Enter")
    end
  end

  test "window bindings are addressed on their own element" do
    session()
    |> press(by_css("#window-keydown"), "Escape")
    |> assert("Event count: 1" |> by_text(exact: true) |> visible())
    |> assert("window-keydown:key=Escape;value=none;scope=window" |> by_text(exact: true) |> visible())
  end

  test "a key event goes to its phx-target" do
    session()
    |> press(by_label("Component key", exact: true), "Escape")
    |> assert(
      "Component event: component-keydown:key=Escape;value=;scope=component"
      |> by_text(exact: true)
      |> visible()
    )
  end

  test "a press sends its keyup to a component that survives the keydown" do
    session()
    |> press(by_label("Component press key", exact: true), "a")
    |> assert("Component event: component-press-up:key=a" |> by_text(exact: true) |> visible())
  end

  test "a key handler patch is reconciled" do
    session()
    |> press(by_label("Patch key", exact: true), "Enter")
    |> assert(page_url(Server.base_url() <> "/live/keyboard?step=patched"))
    |> assert("Step: patched" |> by_text(exact: true) |> visible())
  end

  test "a keydown navigation stops dispatch and adopts the destination" do
    session()
    |> press(by_label("Navigate key", exact: true), "Enter")
    |> assert(page_url(Server.base_url() <> "/live/secret-chamber"))
    |> assert("The secret chamber is open" |> by_text(exact: true) |> visible())
  end

  test "Live surfaces a crashing key handler as a LiveView error" do
    session = session()

    assert %Fluffy.OperationError{cause: %Fluffy.LiveViewError{}} =
             assert_raise(Fluffy.OperationError, fn ->
               press(session, by_label("Crash key", exact: true), "Enter")
             end)
  end

  defp session(driver \\ :phoenix) do
    driver
    |> start_session()
    |> visit("/live/keyboard")
  end
end
