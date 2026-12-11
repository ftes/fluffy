defmodule Fluffy.Internal.StepTest do
  # The titles of Fluffy's boxed steps; their locations: Fluffy.PlaywrightArtifactsTest.BoxedStepsTest.
  use ExUnit.Case, async: true

  import Fluffy.Locator

  alias Fluffy.FilePayload
  alias Fluffy.Internal.Step

  test "titles an upload by its files' names, not their contents" do
    payload = %FilePayload{name: "diary.txt", bytes: "Tom Riddle's secret", content_type: "text/plain"}

    assert Step.title("set_input_files", [by_label("Diary"), ["map.pdf", payload]]) ==
             ~s|set_input_files by_label("Diary"), ["map.pdf", %Fluffy.FilePayload{name: "diary.txt"}]|

    # An invalid selection raises after its title is recorded.
    for selection <- [%{files: [payload]}, {:file, payload}] do
      refute Step.title("set_input_files", [by_label("Diary"), selection]) =~ "Riddle"
    end
  end
end
