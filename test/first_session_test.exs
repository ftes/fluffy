defmodule Fluffy.FirstSessionTest do
  use ExUnit.Case, async: true

  test "the Livebook requirement admits the version being documented" do
    notebook = File.read!("docs/first-session.livemd")
    [_, requirement] = Regex.run(~r/\{:fluffy, "([^"]+)"\}/, notebook)
    assert Version.match?(Mix.Project.config()[:version], requirement)
  end
end
