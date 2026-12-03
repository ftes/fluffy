defmodule Fluffy.Conformance.LiveEventNavigationReadinessTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "waits for a LiveView event navigation before returning with #{driver}", %{
      driver: driver
    } do
      topic = "event-ready-#{System.unique_integer([:positive])}"
      message = "connected"

      session = start_session(driver)

      session =
        session
        |> visit("/live/chamber-map?topic=#{topic}")
        |> click(by_role(:button, name: "Navigate ready", exact: true))
        |> assert(page_url("/live/redirect-ready?topic=#{topic}"))

      :ok = Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, {:redirect_ready, message})

      assert(session, "Broadcast: #{message}" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "keeps an in-place LiveView patch out of document adoption with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/chamber-map")
      |> click(by_role(:link, name: "Reveal passage", exact: true))
      |> assert(page_url("/live/chamber-map?step=patched"))
      |> assert("Map position: patched" |> by_text(exact: true) |> visible())
    end
  end
end
