defmodule Fluffy.Conformance.HTMLIsolationTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy.Locator

  for driver <- Drivers.html() do
    @tag driver: driver
    test "isolates parallel injected documents with #{driver}", %{driver: driver} do
      # Sessions start in the test process, which owns them; the documents run in parallel.
      [{"Alpha", "Beta"}, {"Beta", "Alpha"}]
      |> Enum.map(fn {present, absent} ->
        session = session_for_html(driver, "<button>#{present}</button>")

        Task.async(fn ->
          session
          |> assert(:button |> by_role(name: present) |> count(1))
          |> assert(:button |> by_role(name: absent) |> count(0))
        end)
      end)
      |> Task.await_many(30_000)
    end
  end
end
