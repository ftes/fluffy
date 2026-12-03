defmodule Fluffy.Conformance.LiveRedirectReadinessTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  @tag driver: :playwright
  test "controller pages await every embedded LiveView before a broadcast" do
    topic = "embedded-ready-#{System.unique_integer([:positive])}"

    session =
      :playwright
      |> start_session()
      |> visit("/embedded-ready?topic=#{topic}")

    :ok = Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, {:redirect_ready, "connected"})
    assert(session, "Broadcast: connected" |> by_text(exact: true) |> count(2))
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "waits for an HTTP-redirected LiveView before returning with #{driver}", %{
      driver: driver
    } do
      topic = "redirect-ready-#{System.unique_integer([:positive])}"
      message = "connected"

      session =
        start_session(driver)

      session =
        session
        |> visit("/redirect/live-ready?topic=#{topic}")
        |> assert(page_url("/live/redirect-ready?topic=#{topic}"))

      :ok = Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, {:redirect_ready, message})

      assert(session, "Broadcast: #{message}" |> by_text(exact: true) |> visible())
    end
  end
end
