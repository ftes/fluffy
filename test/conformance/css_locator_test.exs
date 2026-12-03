defmodule Fluffy.Conformance.CSSLocatorTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy.Locator

  for driver <- Drivers.html() do
    @tag driver: driver
    test "re-resolves a CSS locator against the current document with #{driver}", %{
      driver: driver
    } do
      item = by_css(".item")

      session =
        session_for_html(driver, ~s(<div class="item">First</div>))

      session
      |> assert(count(item, 1))
      |> set_html(~s(<div class="item">First</div><div class="item">Second</div>))
      |> assert(count(item, 2))
    end
  end
end
