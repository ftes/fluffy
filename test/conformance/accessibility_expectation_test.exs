defmodule Fluffy.Conformance.AccessibilityExpectationTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy.Locator

  # Role, accessible name and description assertions, which Phoenix computes with
  # its port of getAriaRole, getElementAccessibleName and
  # getElementAccessibleDescription (roleUtils.ts). The cases follow upstream's
  # expect-to-have-accessible.spec.ts.
  for driver <- Drivers.html() do
    @tag driver: driver
    test "role reads explicit and implicit roles with #{driver}" do
      html = """
      <div data-testid="explicit" role="button">Alohomora!</div>
      <a data-testid="link" href="/hogwarts">Hogwarts</a>
      <a data-testid="anchor">Diagon Alley</a>
      <input data-testid="search" type="search">
      """

      with_html(unquote(driver), html, fn session ->
        session
        |> assert("explicit" |> by_test_id() |> role(:button))
        |> refute("explicit" |> by_test_id() |> role(:checkbox))
        |> assert("link" |> by_test_id() |> role(:link))
        |> refute("anchor" |> by_test_id() |> role(:link))
        |> assert("search" |> by_test_id() |> role(:searchbox))
      end)
    end

    @tag driver: driver
    test "accessible_name matches the flat name with #{driver}" do
      html = """
      <div data-testid="labelled" role="button" aria-label="Hedwig"></div>
      <button data-testid="content">Wingardium&nbsp;Leviosa
      feather</button>
      <select><option data-testid="option">&nbsp;Gryffindor</option></select>
      <span id="first">Expecto</span><span id="second">Patronum</span>
      <button data-testid="referenced" aria-labelledby="first second">Cast</button>
      <label for="wand">Wand</label><input data-testid="wand" id="wand">
      <p data-testid="paragraph" aria-label="Prohibited">Daily Prophet</p>
      """

      with_html(unquote(driver), html, fn session ->
        labelled = by_test_id("labelled")

        session
        |> assert(accessible_name(labelled, "Hedwig"))
        |> refute(accessible_name(labelled, "hedwig"))
        |> assert(accessible_name(labelled, "hedwig", ignore_case: true))
        |> assert(accessible_name(labelled, ~r/edw\w/))
        |> refute(accessible_name(labelled, ~r/hedwig/))
        |> assert(accessible_name(labelled, ~r/hedwig/, ignore_case: true))
        |> assert("content" |> by_test_id() |> accessible_name("Wingardium Leviosa feather"))
        |> assert("option" |> by_test_id() |> accessible_name("Gryffindor"))
        |> assert("referenced" |> by_test_id() |> accessible_name("Expecto Patronum"))
        |> assert("wand" |> by_test_id() |> accessible_name("Wand"))
        |> assert("paragraph" |> by_test_id() |> accessible_name(""))
      end)
    end

    @tag driver: driver
    test "accessible_description follows describedby, description and title with #{driver}" do
      html = """
      <div data-testid="described" role="button" aria-description="Hedwig"></div>
      <div data-testid="referenced" role="button" aria-describedby="desc missing"></div>
      <span id="desc">Solemnly&nbsp;swear
      mischief</span>
      <span id="hidden" hidden>Under the <b>cloak</b></span>
      <input data-testid="hidden-reference" aria-describedby="hidden" title="Ignored">
      <button data-testid="titled" title="Lumos">Light</button>
      <button data-testid="invalid" aria-describedby="missing" title="Ignored">Light</button>
      """

      with_html(unquote(driver), html, fn session ->
        described = by_test_id("described")

        session
        |> assert(accessible_description(described, "Hedwig"))
        |> refute(accessible_description(described, "hedwig"))
        |> assert(accessible_description(described, "hedwig", ignore_case: true))
        |> assert(accessible_description(described, ~r/edw\w/))
        |> assert("referenced" |> by_test_id() |> accessible_description("Solemnly swear mischief"))
        |> assert("hidden-reference" |> by_test_id() |> accessible_description("Under the cloak"))
        |> assert("titled" |> by_test_id() |> accessible_description("Lumos"))
        |> assert("invalid" |> by_test_id() |> accessible_description(""))
      end)
    end
  end
end
