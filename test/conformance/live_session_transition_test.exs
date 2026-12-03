defmodule Fluffy.Conformance.LiveSessionTransitionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "preserves session identity across Static and Live pages with #{driver}", %{
      driver: driver
    } do
      session =
        start_session(driver)

      session
      |> visit("/session/start?identity=flute-keeper")
      |> assert(page_url("/live/session"))
      |> assert("Live identity: flute-keeper" |> by_text() |> visible())
      |> click(by_role(:link, name: "Show static identity", exact: true))
      |> assert(page_url("/session/show"))
      |> assert("Static identity: flute-keeper" |> by_text() |> visible())
    end

    @tag driver: driver
    test "reclassifies each document across Static, Live, and Static with #{driver}", %{
      driver: driver
    } do
      session =
        start_session(driver)

      session
      |> visit("/actions/live")
      |> assert("Enter the live chamber" |> by_text() |> visible())
      |> click(by_role(:link, name: "Enter the live chamber", exact: true))
      |> assert(page_url("/live/chamber-map"))
      |> assert("Map position: initial" |> by_text() |> visible())
      |> click(by_role(:link, name: "Sleeping chamber", exact: true))
      |> assert(page_url("/chamber"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end

    @tag driver: driver
    test "preserves Live redirect flash with #{driver}", %{driver: driver} do
      session =
        start_session(driver)

      session
      |> visit("/live/chamber-map")
      |> click(by_role(:button, name: "Open secret passage", exact: true))
      |> assert(page_url("/live/secret-chamber"))
      |> assert("The secret passage opened" |> by_text() |> visible())
    end
  end
end
