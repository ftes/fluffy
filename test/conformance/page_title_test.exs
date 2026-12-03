defmodule Fluffy.Conformance.PageTitleTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "matches a static page title with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/chamber")
      |> assert(page_title("  Sleeping\n chamber  "))
      |> assert(page_title(~r/^Sleeping chamber$/))
      |> refute(page_title("Another title"))
    end

    @tag driver: driver
    test "retries a changing LiveView page title with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/enchanted-title")
      |> assert(page_title("Sealed chamber"))
      |> click(by_role(:button, name: "Change title"))
      |> assert(page_title(~r/^Revealed chamber$/))
    end
  end
end
