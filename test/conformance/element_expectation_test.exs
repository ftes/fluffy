defmodule Fluffy.Conformance.ElementExpectationTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.Web.ExpectationsLive

  @miss by_css("#absent")
  @timeout 5_000

  for driver <- Drivers.all() do
    @tag driver: driver
    test "control expectations require a match even when negated with #{driver}", %{driver: driver} do
      session = session(driver)

      for state <- [
            enabled(@miss),
            disabled(@miss),
            editable(@miss),
            checked(@miss),
            checked(@miss, checked: false),
            value(@miss, ""),
            values(@miss, []),
            values(@miss, ["wand"])
          ],
          run <- [&Fluffy.Assert.assert/3, &Fluffy.Assert.refute/3] do
        assert_raise ExUnit.AssertionError, ~r/No element matched|element\(s\) not found/, fn ->
          run.(session, state, timeout: 50)
        end
      end
    end

    @tag driver: driver
    test "text compares normalized text with #{driver}", %{driver: driver} do
      spaced = by_css("#spaced")

      driver
      |> session()
      |> assert(text(spaced, "Sleeping dragon"))
      |> assert(text(spaced, "  Sleeping \n  dragon "))
      |> assert(text(spaced, "SLEEPING DRAGON", ignore_case: true))
      |> refute(text(spaced, "Sleeping"))
      |> assert(text(by_css("#noise"), "Seen"))
      |> assert(text(by_css("#buttons"), "SendClear"))
      |> assert(text(by_css("#rendered"), "ShownConcealed"))
      |> assert(text(by_css("#plain"), ""))
    end

    # LiveViewTest serializes its tree without these nodes.
    if driver != :live do
      @tag driver: driver
      test "whitespace-only text between elements counts as text with #{driver}", %{driver: driver} do
        driver
        |> session()
        |> assert(text(by_css("#inline"), "a b"))
        |> assert(text(by_css("#inline"), ~r/^a b$/))
        |> refute(empty(by_css("#area-blank")))
      end
    end

    @tag driver: driver
    test "regular expressions see text as is with #{driver}", %{driver: driver} do
      spaced = by_css("#spaced")

      driver
      |> session()
      |> assert(text(spaced, ~r/Sleeping\n\s+dragon/))
      |> refute(text(spaced, ~r/Sleeping dragon/))
      |> assert(text(spaced, ~r/sleeping/, ignore_case: true))
      |> refute(text(spaced, ~r/sleeping/i, ignore_case: false))
      |> assert(contain_text(spaced, ~r/dragon/))
      |> refute(contain_text(spaced, ~r/Sleeping dragon/))
    end

    @tag driver: driver
    test "regular expressions run as JS RegExps with #{driver}", %{driver: driver} do
      spaced = by_css("#spaced")

      # `[^]` is JS-only syntax.
      driver
      |> session()
      |> assert(text(spaced, Playwright.RegExp.new("sleeping[^]+dragon", "i")))
      |> assert(count(filter(by_css("p"), has_text: Playwright.RegExp.new("Sleeping[^]+dragon")), 1))
      |> assert(count(by_role(:button, name: ~r/^Send$/), 1))
    end

    @tag driver: driver
    test "a PCRE-only regular expression raises with #{driver}", %{driver: driver} do
      session = session(driver)

      for {expectation, message} <- [
            {fn -> text(by_css("#spaced"), ~r/\ASleeping/) end, "\\A is not JS RegExp syntax: ~r/\\ASleeping/"},
            {fn -> count(by_role(:button, name: ~r/Send\z/), 1) end, "\\z is not JS RegExp syntax: ~r/Send\\z/"},
            {fn -> visible(filter(by_css("p"), has_text: ~r/(?i)dragon/)) end,
             "an inline option group (?...) is not JS RegExp syntax: ~r/(?i)dragon/"},
            {fn -> text(by_css("#spaced"), ~r/dragon/x) end,
             "Regex options [:extended] have no JS RegExp equivalent: ~r/dragon/x"}
          ] do
        assert_raise ArgumentError, message, fn -> assert(session, expectation.()) end
      end
    end

    @tag driver: driver
    test "contain_text finds a normalized substring with #{driver}", %{driver: driver} do
      spaced = by_css("#spaced")

      driver
      |> session()
      |> assert(contain_text(spaced, "ing drag"))
      |> assert(contain_text(spaced, " ing  \n drag "))
      |> refute(contain_text(spaced, "ING DRAG"))
      |> assert(contain_text(spaced, "ING DRAG", ignore_case: true))
      |> assert(contain_text(spaced, ""))
      |> refute(contain_text(spaced, "basilisk"))
    end

    @tag driver: driver
    test "the list form of text matches every element in order with #{driver}", %{driver: driver} do
      items = by_css(".item")

      driver
      |> session()
      |> assert(text(items, ["One", ~r/^Tw/, "Three"]))
      |> refute(text(items, ["One", "Two"]))
      |> refute(text(items, ["Three", "Two", "One"]))
      |> assert(contain_text(items, ["Thr"]))
      |> assert(contain_text(items, ["On", ~r/^Thr/]))
      |> refute(contain_text(items, ["Three", "One"]))
      |> assert(text(@miss, []))
      |> assert(contain_text(@miss, []))
      |> refute(text(@miss, ["One"]))
      |> refute(contain_text(@miss, ["One"]))
    end

    @tag driver: driver
    test "attribute checks presence and raw values with #{driver}", %{driver: driver} do
      link = by_css("#link")

      driver
      |> session()
      |> assert(attribute(link, "href"))
      |> assert(attribute(link, "href", timeout: @timeout))
      |> assert(attribute(link, "data-flag", ""))
      |> refute(attribute(link, "open"))
      |> refute(attribute(link, "open", "x"))
      |> assert(attribute(link, "href", "/chamber"))
      |> assert(attribute(link, "href", ~r/^\/ch/))
      |> assert(attribute(link, "data-note", "Lumos  Maxima"))
      |> refute(attribute(link, "data-note", "Lumos Maxima"))
      |> refute(attribute(link, "href", "/CHAMBER"))
      |> assert(attribute(by_css("#vector"), "viewBox", "0 0 10 10"))
      |> refute(attribute(by_css("#vector"), "viewbox"))
      |> assert(attribute(link, "href", "/CHAMBER", ignore_case: true))
      |> assert(attribute(link, "href", ~r/CHAMBER/, ignore_case: true))
    end

    @tag driver: driver
    test "class matches the whole attribute with #{driver}", %{driver: driver} do
      classy = by_css("#classy")

      driver
      |> session()
      |> assert(class(classy, "middle  selected row"))
      |> refute(class(classy, "middle selected row"))
      |> refute(class(classy, "selected"))
      |> assert(class(classy, ~r/(^|\s)selected(\s|$)/))
      |> assert(class(by_css("#plain"), ""))
      |> assert(class(by_css(".item"), ["item first", ~r/^item$/, "item last"]))
      |> refute(class(by_css(".item"), ["item first", "item"]))
    end

    @tag driver: driver
    test "contain_class checks individual classes with #{driver}", %{driver: driver} do
      classy = by_css("#classy")

      driver
      |> session()
      |> assert(contain_class(classy, "row"))
      |> assert(contain_class(classy, " row   middle "))
      |> refute(contain_class(classy, "sele"))
      |> refute(contain_class(classy, "row absent"))
      |> assert(contain_class(by_css(".item"), ["first", "item", "last"]))
      |> refute(contain_class(by_css(".item"), ["first", "last"]))
    end

    @tag driver: driver
    test "id reads the element id with #{driver}", %{driver: driver} do
      driver
      |> session()
      |> assert(id(by_css("#link"), "link"))
      |> assert(id(by_css("#link"), ~r/^li/))
      |> refute(id(by_css("#link"), "LINK"))
      |> assert(id(by_css(".first"), ""))
    end

    @tag driver: driver
    test "attached requires a matching element with #{driver}", %{driver: driver} do
      concealed = by_css("#concealed")

      driver
      |> session()
      |> assert(attached(concealed))
      |> refute(attached(@miss))
      |> assert(attached(@miss, attached: false))
      |> refute(attached(concealed, attached: false))
      |> refutation_fails(attached(concealed))
      |> assertion_fails(attached(@miss))
      |> assertion_fails(attached(concealed, attached: false))
      |> refutation_fails(attached(@miss, attached: false))
    end

    @tag driver: driver
    test "hidden passes when nothing matches with #{driver}", %{driver: driver} do
      driver
      |> session()
      |> assert(hidden(by_css("#concealed")))
      |> assert(hidden(@miss))
      |> refute(visible(@miss))
      |> refute(hidden(by_css("#link")))
      |> assertion_fails(hidden(by_css("#link")))
      |> refutation_fails(hidden(@miss))
      |> refutation_fails(hidden(by_css("#concealed")))
    end

    @tag driver: driver
    test "hidden ancestors and hidden inputs are not visible with #{driver}", %{driver: driver} do
      for hidden <- [by_css("#nested-concealed"), by_css("#hidden-input")] do
        driver
        |> session()
        |> assert(hidden(hidden))
        |> refute(visible(hidden))
        |> assert(hidden |> filter(visible: true) |> count(0))
        |> assert(hidden |> filter(visible: false) |> count(1))
      end
    end

    @tag driver: driver
    test "empty reads values and text with #{driver}", %{driver: driver} do
      session = session(driver)

      session
      |> assert(empty(by_css("#plain")))
      |> assert(empty(by_css("#blank")))
      |> assert(empty(by_css("#comment")))
      |> assert(empty(by_css("#buttons")))
      |> refute(empty(by_css("#script-only")))
      |> refute(empty(by_css("#style-only")))
      |> assert(empty(by_css("#vacant")))
      |> assert(empty(by_css("#area")))
      |> refute(empty(by_css("#filled")))
      |> refute(empty(by_css("#area-filled")))
      |> refute(empty(by_css("#link")))
      |> fill(by_css("#vacant"), "typed")
      |> refute(empty(by_css("#vacant")))
      |> assertion_fails(empty(by_css("#link")))
      |> refutation_fails(empty(by_css("#plain")))
    end

    @tag driver: driver
    test "neither a value matcher nor its negation passes without an element with #{driver}", %{driver: driver} do
      driver
      |> session()
      |> assertion_fails(text(@miss, "x"))
      |> refutation_fails(text(@miss, "x"))
      |> refutation_fails(contain_text(@miss, "x"))
      |> refutation_fails(attribute(@miss, "href"))
      |> refutation_fails(attribute(@miss, "href", "x"))
      |> refutation_fails(class(@miss, "x"))
      |> refutation_fails(contain_class(@miss, "x"))
      |> refutation_fails(id(@miss, "x"))
      |> refutation_fails(empty(@miss))
      |> assertion_fails(empty(@miss))
    end

    @tag driver: driver
    test "single-element matchers reject an ambiguous locator with #{driver}", %{driver: driver} do
      items = by_css(".item")

      expectations = [
        text(items, "One"),
        contain_text(items, "One"),
        attribute(items, "class"),
        attribute(items, "class", "item"),
        class(items, "item"),
        contain_class(items, "item"),
        id(items, ""),
        attached(items),
        enabled(items),
        disabled(items),
        editable(items),
        checked(items),
        value(items, ""),
        values(items, []),
        hidden(items),
        empty(items)
      ]

      session = session(driver)

      for expectation <- expectations, run <- [&Fluffy.Assert.assert/3, &Fluffy.Assert.refute/3] do
        assert_raise ExUnit.AssertionError, ~r/strict mode violation|exactly one element/, fn ->
          run.(session, expectation, timeout: 1_000)
        end
      end
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "the element expectations retry a changing LiveView with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session
      |> visit("/live/expectations?delay=25")
      |> assert(text(by_test_id("text"), "ready"), timeout: @timeout)
      |> refute(contain_text(by_test_id("contain-text"), "waiting"), timeout: @timeout)
      |> assert(contain_text(by_test_id("contain-text"), "now ready"), timeout: @timeout)
      |> assert(attribute(by_test_id("attribute"), "data-state", "ready"), timeout: @timeout)
      |> assert(class(by_test_id("class"), "ready"), timeout: @timeout)
      |> assert(contain_class(by_test_id("contain-class"), "ready"), timeout: @timeout)
      |> assert(id(by_test_id("id"), "ready"), timeout: @timeout)
      |> assert(attached(by_test_id("attached")), timeout: @timeout)
      |> assert(hidden(by_test_id("hidden")), timeout: @timeout)
      |> assert(empty(by_test_id("empty")), timeout: @timeout)
    end
  end

  for driver <- Drivers.phoenix() do
    @tag driver: driver
    test "attachment failures describe the missing or matched element with #{driver}", %{driver: driver} do
      session = session(driver)
      locator = by_role(by_css("#buttons"), :button, "Nox")

      missing = assert_raise ExUnit.AssertionError, fn -> assert(session, attached(locator), timeout: :once) end
      assert missing.message =~ ~s(name: "Nox")
      assert missing.message =~ ~s(No element matched. Other button names in scope: "Send", "Clear")

      matched =
        assert_raise ExUnit.AssertionError, fn ->
          refute(session, attached(by_css("#concealed")), timeout: :once)
        end

      assert matched.message =~ "Matched an element: <p"
      assert matched.message =~ "Secret</p>"
    end
  end

  @tag driver: :live
  test "within resolves nth per parent on a LiveView" do
    item = by_css("li")

    :live
    |> session()
    |> assert(item |> nth(1) |> within(by_css("ul")) |> text("Two"))
    |> assert(count(within(item, by_css("ul")), 3))
  end

  @tag driver: :live
  test "a Live expectation fails once its timeout runs out" do
    session = session(:live)
    started_at = System.monotonic_time(:millisecond)

    assert_raise ExUnit.AssertionError, ~r/to have text "x"/, fn ->
      assert(session, text(by_css("#link"), "x"), timeout: 100)
    end

    assert System.monotonic_time(:millisecond) - started_at >= 100
  end

  @tag driver: :static
  test "a Static expectation does not wait" do
    session = session(:static)
    started_at = System.monotonic_time(:millisecond)

    assert_raise ExUnit.AssertionError, fn ->
      assert(session, text(by_css("#link"), "x"), timeout: @timeout)
    end

    assert System.monotonic_time(:millisecond) - started_at < @timeout
  end

  @tag driver: :playwright
  test "use_inner_text reads rendered text on Playwright" do
    rendered = by_css("#rendered")

    :playwright
    |> session()
    |> assert(text(rendered, "Shown", use_inner_text: true))
    |> assert(contain_text(rendered, "Shown", use_inner_text: true))
    |> refute(text(rendered, "Shown"))
    |> refute(contain_text(rendered, "Concealed", use_inner_text: true))
  end

  for driver <- Drivers.phoenix() do
    @tag driver: driver
    test "use_inner_text needs a browser with #{driver}", %{driver: driver} do
      session = session(driver)

      for expectation <- [
            text(by_css("#link"), "Go", use_inner_text: true),
            contain_text(by_css("#link"), "Go", use_inner_text: false)
          ] do
        error = assert_raise Fluffy.CapabilityError, fn -> assert(session, expectation) end
        assert error.capability == :computed_browser_semantics
      end
    end
  end

  test "constructors reject values a matcher cannot compare" do
    assert_raise ArgumentError, ~r/Fluffy\.Assert\.text: expected a list of strings or regular expressions/, fn ->
      text(by_css("p"), ["One", 2])
    end

    assert_raise ArgumentError, ~r/Fluffy\.Assert\.contain_class\/3: expected a string of class names/, fn ->
      contain_class(by_css("p"), [~r/row/])
    end

    assert_raise NimbleOptions.ValidationError, fn -> class(by_css("p"), "x", ignore_case: true) end
  end

  defp session(:live) do
    :phoenix
    |> start_session()
    |> visit("/live/expectations")
  end

  defp session(driver), do: session_for_html(driver, ExpectationsLive.markup())

  defp assertion_fails(session, expectation) do
    assert_raise ExUnit.AssertionError, fn -> assert(session, expectation, timeout: 50) end
    session
  end

  defp refutation_fails(session, expectation) do
    assert_raise ExUnit.AssertionError, fn -> refute(session, expectation, timeout: 50) end
    session
  end
end
