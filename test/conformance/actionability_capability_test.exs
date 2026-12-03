defmodule Fluffy.Conformance.ActionabilityCapabilityTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  for driver <- Drivers.html() do
    @tag driver: driver
    @tag :webkit_difference
    test "click ignores unrelated layout-sensitive stylesheet rules with #{driver}" do
      html =
        ~s(<style>.unrelated { min-width: 1px; }</style><div class="unrelated" style="min-width: 1px"></div><button>Save</button>)

      with_html(unquote(driver), html, fn session ->
        session
        |> click(by_role(:button, name: "Save"))
        |> assert(:button |> by_role(name: "Save") |> count(1))
      end)
    end
  end

  test "Static ignores target inline width when clicking structurally" do
    session = session_for_html(:static, ~s(<button style="width: 1px">Save</button>))

    session
    |> click(by_role(:button, name: "Save"))
    |> assert(:button |> by_role(name: "Save") |> count(1))
  end

  test "Static ignores ancestor inline height when filling structurally" do
    session =
      session_for_html(
        :static,
        ~s(<div style="height: 1px"><label>Name <input></label></div>)
      )

    session
    |> fill(by_label("Name"), "Hermione")
    |> assert("Name" |> by_label() |> value("Hermione"))
  end

  test "Static ignores matching stylesheet rules when clicking structurally" do
    session =
      session_for_html(
        :static,
        ~s(<style>.target { opacity: 0; }</style><button class="target">Save</button>)
      )

    session
    |> click(by_role(:button, name: "Save"))
    |> assert(:button |> by_role(name: "Save") |> count(1))
  end

  test "Static ignores unparsed stylesheet rules when clicking structurally" do
    session =
      session_for_html(
        :static,
        ~S|<style>@media (min-width: 1px) { .target { opacity: 0; } }</style><button class="target">Save</button>|
      )

    session
    |> click(by_role(:button, name: "Save"))
    |> assert(:button |> by_role(name: "Save") |> count(1))
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "fill ignores unrelated layout-sensitive markup in a LiveView with #{driver}" do
      session =
        start_session(unquote(driver))

      session
      |> visit("/live/mystic-creatures")
      |> fill(by_label("Search bestiary"), "phoenix")
      |> assert("Bestiary search: phoenix" |> by_text(exact: true) |> visible())
    end

    @tag driver: driver
    test "checking survives minimum-dimension ancestors in a LiveView with #{driver}" do
      checkbox = by_label("Vaults", exact: true)

      session =
        start_session(unquote(driver))

      session
      |> visit("/live/mystic-creatures")
      |> check(checkbox)
      |> assert(checked(checkbox))
      |> assert("Vaults: checked" |> by_text(exact: true) |> visible())
    end
  end

  for driver <- Drivers.html() do
    @tag driver: driver
    test "checking survives minimum-dimension ancestors with #{driver}" do
      checkbox = by_label("Vaults", exact: true)

      html =
        ~s(<div style="min-width: 100%; min-height: 1px"><label>Vaults <input type="checkbox"></label></div>)

      with_html(unquote(driver), html, fn session ->
        session
        |> check(checkbox)
        |> assert(checked(checkbox))
      end)
    end
  end
end
