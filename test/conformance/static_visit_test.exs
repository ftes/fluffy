defmodule Fluffy.Conformance.StaticVisitTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "visits the static smoke page with #{driver}", %{driver: driver} do
      session =
        start_session(driver)

      session
      |> visit("/chamber")
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end
  end
end
