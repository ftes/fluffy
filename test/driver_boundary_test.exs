defmodule Fluffy.DriverBoundaryTest do
  use ExUnit.Case, async: true

  Mix.ensure_application!(:tools)

  test "drivers do not call backends directly" do
    {:ok, xref} = :xref.start([])
    on_exit(fn -> :xref.stop(xref) end)

    ebin = String.to_charlist(Mix.Project.compile_path())
    {:ok, modules} = :xref.add_directory(xref, ebin, warnings: false)
    assert Fluffy.Driver.Static in modules
    assert Fluffy.Backend in modules

    # Restrict call edges (E) by caller (|) and callee (||), including both namespace roots.
    query = ~c'E | "^Elixir[.]Fluffy[.]Driver([.].*)?" : Mod || "^Elixir[.]Fluffy[.]Backend([.].*)?" : Mod'
    assert {:ok, []} = :xref.q(xref, query)
  end
end
