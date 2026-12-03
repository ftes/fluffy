defmodule Fluffy.Conformance.LiveDocumentTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "locates root layout content around a LiveView with #{driver}", %{driver: driver} do
      nav = by_role(:navigation, name: "Kennel")

      driver
      |> start_session()
      |> visit("/live/kennel")
      |> assert(visible(nav))
      |> assert(nav |> by_role(:link) |> count(3))
      |> assert("html[lang=en] > body > nav" |> by_css() |> count(1))
      |> assert(:heading |> by_role(name: "Fluffy's kennel") |> visible())
    end

    @tag driver: driver
    test "applies LiveView title updates through live_title with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/kennel")
      |> assert(page_title("Kennel · Fluffy's kennel"))
      |> click(by_role(:button, name: "Rename kennel"))
      |> assert(page_title("Kennel · Fluffy & friends"))
    end

    @tag driver: driver
    test "dispatches root layout bindings to the main LiveView with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/kennel")
      |> click(by_role(:button, name: "Bark"))
      |> assert("Barks: loud" |> by_text() |> visible())
      |> fill(by_label("Tune"), "Lullaby")
      |> click(by_role(:button, name: "Whistle"))
      |> assert("Tune: Lullaby" |> by_text() |> visible())
    end

    @tag driver: driver
    test "follows root layout links with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/kennel")
      |> click(by_role(:link, name: "Garden"))
      |> assert(page_url("/live/kennel?yard=garden"))
      |> assert("Yard: garden" |> by_text() |> visible())
      |> click(by_role(:link, name: "Kitchen"))
      |> assert(page_url("/live/kennel/kitchen"))
      |> assert(:heading |> by_role(name: "Kennel kitchen") |> visible())
      |> click(by_role(:link, name: "Chamber"))
      |> assert(page_url("/chamber"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end

    @tag driver: driver
    test "renders and acts on portal content in its target with #{driver}", %{driver: driver} do
      dialog = by_role(:dialog, name: "Treats")

      driver
      |> start_session()
      |> visit("/live/kennel")
      |> assert(visible(dialog))
      |> assert("#portal-root > [data-phx-teleported-src=treat-portal] > #treat-dialog" |> by_css() |> count(1))
      |> click(by_role(dialog, :button, name: "Give treat"))
      |> assert(dialog |> by_text("Treats: 1") |> visible())
      |> fill(by_label(dialog, "Treat name"), "Bone")
      |> click(by_role(dialog, :button, name: "Name treat"))
      |> assert(dialog |> by_text("Treat name: Bone") |> visible())
    end

    @tag driver: driver
    test "matches portal content only where it is teleported with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/kennel")
      |> assert("Treats: 0" |> by_text() |> count(1))
      |> assert("Bones: 0" |> by_text() |> count(1))
      |> assert("main" |> by_css() |> filter(has_text: "Treats") |> count(0))
      |> assert(:button |> by_role(name: "Give treat") |> count(1))
    end

    @tag driver: driver
    test "sends the element's current value with both phases of a key press in portal content with #{driver}", %{
      driver: driver
    } do
      dialog = by_role(:dialog, name: "Treats")
      key = by_label(dialog, "Treat key")

      driver
      |> start_session()
      |> visit("/live/kennel")
      |> press(key, "Enter")
      |> assert(dialog |> by_text("Treat keys: keydown:Enter=x, keyup:Enter=x") |> visible())
      |> fill(key, "y")
      |> press(key, "Enter")
      |> assert(dialog |> by_text("keydown:Enter=x, keyup:Enter=x, keydown:Enter=y, keyup:Enter=y") |> visible())
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "teleports a portal nested in portal content with #{driver}", %{driver: driver} do
      status = by_role(:status, name: "Bones")

      driver
      |> start_session()
      |> visit("/live/kennel")
      |> assert(visible(status))
      |> assert("body > [data-phx-teleported-src=bone-portal] > #bone-status" |> by_css() |> count(1))
      |> click(by_role(status, :button, name: "Bury bone"))
      |> assert(status |> by_text("Bones: 1") |> visible())
    end
  end

  @tag driver: :phoenix
  test "reports why LiveViewTest's client crashed rather than the view's exit with phoenix" do
    session = :phoenix |> start_session() |> visit("/live/kennel")

    error = assert_raise Fluffy.OperationError, fn -> click(session, by_role(:button, name: "Grow a head")) end

    assert %Fluffy.LiveViewError{reason: {:client_crashed, {%RuntimeError{}, _stacktrace}}} = error.cause
    assert Exception.message(error) =~ "Duplicate id found while testing LiveView: fluffy-head"
  end

  # As inside the LiveView container, rather than doing nothing where window
  # bindings would hear the key in the browser.
  @tag driver: :phoenix
  test "a key press on portal content without keyboard bindings raises with phoenix" do
    session = :phoenix |> start_session() |> visit("/live/kennel")

    assert_raise ArgumentError, ~r/does not have phx-keydown or phx-window-keydown/, fn ->
      press(session, by_label(by_role(:dialog, name: "Treats"), "Treat name"), "Enter")
    end
  end

  @tag driver: :playwright
  test "interacts with a LiveView rendered in the root layout with playwright" do
    :playwright
    |> start_session()
    |> visit("/live/kennel")
    |> click(by_role(:button, name: "Nap"))
    |> assert("Naps: 1" |> by_text() |> visible())
  end

  @tag driver: :phoenix
  test "reads but does not connect a LiveView rendered in the root layout with phoenix" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/kennel")
      |> assert("Naps: 0" |> by_text() |> visible())

    error = assert_raise Fluffy.CapabilityError, fn -> click(session, by_role(:button, name: "Nap")) end
    assert error.capability == :live_document
  end
end
