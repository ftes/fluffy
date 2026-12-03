defmodule Fluffy.Conformance.PhoenixSessionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Session

  test "one Phoenix session classifies page drivers without losing history" do
    session = start_session(:phoenix)

    assert Session.current_driver(session) == :unvisited

    session = visit(session, "/chamber")
    assert Session.current_driver(session) == :static
    assert(session, "The guardian sleeps" |> by_text() |> visible())

    session = visit(session, "/live/three-heads")
    assert Session.current_driver(session) == :live
    assert(session, "Sleeping heads: 0" |> by_text() |> visible())

    session = click(session, by_role(:button, name: "Play the flute"))
    assert Session.current_driver(session) == :live
    assert(session, "Sleeping heads: 1" |> by_text() |> visible())

    session = visit(session, "/chamber")
    assert Session.current_driver(session) == :static
  end
end
