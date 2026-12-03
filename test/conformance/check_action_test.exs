defmodule Fluffy.Conformance.CheckActionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Playwright

  for driver <- Drivers.html() do
    @tag driver: driver
    test "check and uncheck are idempotent for checkboxes with #{driver}" do
      checkbox = by_role(:checkbox, name: "Updates")

      html =
        ~s(<label for="updates">Updates</label><input id="updates" type="checkbox" checked>)

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(checked(checkbox, checked: true))
        |> check(checkbox)
        |> assert(checked(checkbox))
        |> uncheck(checkbox)
        |> assert(checked(checkbox, checked: false))
        |> uncheck(checkbox)
        |> refute(checked(checkbox))
        |> check(checkbox)
        |> assert(checked(checkbox))
      end)
    end

    @tag driver: driver
    test "checking a radio unchecks its named group peer with #{driver}" do
      email = by_role(:radio, name: "Email")
      sms = by_role(:radio, name: "SMS")

      html = """
      <label><input type="radio" name="contact" value="email" checked>Email</label>
      <label><input type="radio" name="contact" value="sms">SMS</label>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert(checked(email))
        |> refute(checked(sms))
        |> check(sms)
        |> refute(checked(email))
        |> assert(checked(sms))
        |> check(sms)
        |> assert(checked(sms))
      end)
    end

    @tag driver: driver
    test "same-named radios with different form owners are separate groups with #{driver}" do
      first = by_role(:radio, name: "First email")
      second = by_role(:radio, name: "Second SMS")

      html = """
      <form id="first-form">
        <label><input type="radio" name="contact" value="email" checked>First email</label>
        <label><input type="radio" name="contact" value="sms">First SMS</label>
      </form>
      <form id="second-form">
        <label><input type="radio" name="contact" value="email" checked>Second email</label>
        <label><input type="radio" name="contact" value="sms">Second SMS</label>
      </form>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> check(second)
        |> assert(checked(first))
        |> assert(checked(second))
      end)
    end

    @tag driver: driver
    test "the last initially checked radio wins within a group with #{driver}" do
      html = """
      <label><input type="radio" name="contact" checked>Email</label>
      <label><input type="radio" name="contact" checked>SMS</label>
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> refute(:radio |> by_role(name: "Email") |> checked())
        |> assert(:radio |> by_role(name: "SMS") |> checked())
      end)
    end

    @tag driver: driver
    test "a selected radio cannot be directly unchecked with #{driver}" do
      html = ~s(<label><input type="radio" name="contact" checked>Email</label>)

      with_html(unquote(driver), html, fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/cannot uncheck a selected radio/, fn ->
          uncheck(session, by_role(:radio, name: "Email"), timeout: 5)
        end)
      end)
    end

    @tag driver: driver
    test "changing a disabled checkbox is rejected with #{driver}" do
      html = ~s(<label><input type="checkbox" disabled>Updates</label>)

      with_html(unquote(driver), html, fn session ->
        assert_action_error(session, Fluffy.ActionabilityError, ~r/disabled/, fn ->
          check(session, by_role(:checkbox, name: "Updates"), timeout: 5)
        end)
      end)
    end
  end

  test "Playwright can assert a browser-owned indeterminate checkbox state" do
    checkbox = by_role(:checkbox, name: "Construction")
    html = ~s(<label><input id="construction" type="checkbox">Construction</label>)

    with_html(:playwright, html, fn session ->
      session
      |> tap(fn session ->
        Playwright.evaluate(
          session,
          "document.querySelector('#construction').indeterminate = true"
        )
      end)
      |> assert(checked(checkbox, indeterminate: true))
    end)
  end

  # As in Playwright, the state is read back right after the click. Page code
  # here reverts the click at once; a LiveView patch may do the same a round
  # trip later.
  test "Playwright check and uncheck fail when page code reverts the click" do
    revert = ~s|oninput="queueMicrotask(() => this.checked = !this.checked)"|

    html = """
    <label><input type="checkbox" #{revert}>Updates</label>
    <label><input type="checkbox" checked #{revert}>Digest</label>
    """

    with_html(:playwright, html, fn session ->
      assert_raise Fluffy.OperationError, ~r/Clicking the checkbox did not change its state/, fn ->
        check(session, by_role(:checkbox, name: "Updates"))
      end

      assert_raise Fluffy.OperationError, ~r/Clicking the checkbox did not change its state/, fn ->
        uncheck(session, by_role(:checkbox, name: "Digest"))
      end
    end)
  end

  test "Playwright check fails when the click does not change the state" do
    html = ~s|<label><input type="checkbox" onclick="event.preventDefault()">Updates</label>|

    with_html(:playwright, html, fn session ->
      assert_raise Fluffy.OperationError, ~r/Clicking the checkbox did not change its state/, fn ->
        check(session, by_role(:checkbox, name: "Updates"))
      end
    end)
  end

  for {action, label} <- [{:check, "check"}, {:uncheck, "uncheck"}] do
    test "Playwright #{action} reports its own timeout for a box that never appears" do
      with_html(:playwright, "<p>Empty</p>", fn session ->
        assert_raise Fluffy.OperationError, ~r/locator\.#{unquote(label)}: Timeout \d+ms exceeded/, fn ->
          apply(Fluffy, unquote(action), [session, by_css("#absent"), [timeout: 200]])
        end
      end)
    end
  end

  test "the Static driver rejects browser-owned indeterminate checkbox state" do
    checkbox = by_role(:checkbox, name: "Construction")
    html = ~s(<label><input type="checkbox">Construction</label>)

    with_html(:static, html, fn session ->
      assert_raise Fluffy.CapabilityError, ~r/browser-owned DOM property/, fn ->
        assert(session, checked(checkbox, indeterminate: true))
      end
    end)
  end

  test "checked options reject Playwright's conflicting state request" do
    assert_raise ArgumentError, ~r/Fluffy\.Assert\.checked\/2:.*cannot be used together/, fn ->
      :checkbox |> by_role() |> checked(checked: false, indeterminate: true)
    end
  end
end
