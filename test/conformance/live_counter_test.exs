defmodule Fluffy.Conformance.LiveCounterTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "lulls a head through a real LiveView counter with #{driver}", %{driver: driver} do
      session =
        start_session(driver)

      session
      |> visit("/live/three-heads")
      |> click(by_role(:button, name: "Play the flute"))
      |> assert("Sleeping heads: 1" |> by_text() |> visible())
    end
  end
end
