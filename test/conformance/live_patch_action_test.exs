defmodule Fluffy.Conformance.LivePatchActionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  @upload Path.expand("../support/fixtures/fluffy-upload.txt", __DIR__)
  @second_upload Path.expand("../support/fixtures/fluffy-upload-second.txt", __DIR__)

  defp url_query(session), do: URI.parse(Fluffy.Session.current_page(session).url).query

  defp assert_text(session, text), do: assert_has(session, by_text(text, exact: true))

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "a key press whose keydown patches still sends its keyup with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/keys")
      |> press(by_label("Keys", exact: true), "Enter")
      |> assert_text("Keyups: 1")
    end

    @tag driver: driver
    test "a checkbox whose click patches still sends its change with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/toggle")
      |> click(by_label("Toggle", exact: true))
      |> assert_text("Changes: 1")
    end

    @tag driver: driver
    test "an upload whose progress patches still submits with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/progress")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saves: 1")
    end

    @tag driver: driver
    test "an auto upload still starts when its change patches with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/auto-change")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> assert_text("Uploaded: 1")
    end

    @tag driver: driver
    test "an upload whose progress inserts content before the form still submits with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/progress-insert")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saves: 1")
    end

    @tag driver: driver
    test "an auto upload whose progress removes its form ends cleanly with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/auto-remove")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> assert_text("Uploaded: 1")
    end

    @tag driver: driver
    test "a key press whose keydown patches its input away finishes with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/keydown-remove")
      |> press(by_label("Keys", exact: true), "Enter")
      |> assert(page_url("/live/patching/keydown-remove?step=keydown"))
    end

    @tag driver: driver
    test "a last() key press keeps its keyup on its id-less input when the keydown adds a row with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/patching/rows-append")
      |> press("Twin" |> by_label(exact: true) |> last(), "Enter")
      |> assert_text("Row keyups: b.")
    end

    @tag driver: driver
    test "a key press goes on after its keydown changes what its locator matches with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/keydown-rename")
      |> press(by_label("Keys", exact: true), "Enter")
      |> assert_text("Keyups: 1")
    end

    @tag driver: driver
    test "a form that hides its file input during the upload still submits with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/input-hide")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saves: 1")
      |> assert_text("Consumed: 1")
    end

    # LiveViewTest's upload client before 1.2.10 stops after the first entry (phoenix_live_view #3480).
    if driver == :phoenix, do: @tag(requires(phoenix_live_view: ">= 1.2.10"))
    @tag driver: driver
    test "the remaining uploads go on after a patch inserts a form before theirs with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/progress-insert-form")
      |> set_input_files(by_label("Attachment", exact: true), [@upload, @second_upload])
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Consumed: 2")
    end

    @tag driver: driver
    test "an upload survives a render that inserts content before its form with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/validate-insert")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Consumed: 1")
    end

    @tag driver: driver
    test "a key press sends no keyup once its keydown removes the binding with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/keydown-unbind")
      |> press(by_label("Keys", exact: true), "Enter")
      |> assert(page_url("/live/patching/keydown-unbind?step=keydown"))
    end

    @tag driver: driver
    test "an upload cancels after a render shifts its form with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/validate-insert")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> assert_text("Upload received")
      |> click(by_role(:button, name: "Cancel upload", exact: true))
      |> refute(:button |> by_role(name: "Cancel upload", exact: true) |> visible())
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saves: 1")
      |> assert_text("Consumed: 0")
    end

    @tag driver: driver
    test "a file selection keeps a server-bound field filled before it with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/fill-upload")
      |> fill(by_label("Title", exact: true), "north")
      |> assert_text("Validated title: north")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> assert(:button |> by_role(name: "Cancel upload", exact: true) |> visible())
      |> assert_text("Validated title: north")
      |> assert("Title" |> by_label(exact: true) |> value("north"))
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saved title: north")
      |> assert_text("Consumed: 1")
    end

    @tag driver: driver
    test "an auto upload stays consumable after its input is removed with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/auto-hide")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> assert_text("Uploaded: 1")
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Consumed: 1")
    end

    @tag driver: driver
    test "an auto upload can be cancelled after its input is removed with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/auto-hide")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> assert_text("Uploaded: 1")
      |> click(by_role(:button, name: "Cancel upload", exact: true))
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Consumed: 0")
    end

    @tag driver: driver
    test "a file input outside its form uploads with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/outside-input")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Consumed: 1")
    end

    @tag driver: driver
    test "a form that patches after consuming its uploads can be submitted again with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/patching/submit")
      |> set_input_files(by_label("Attachment", exact: true), @upload)
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saves: 1")
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert_text("Saves: 2")
    end
  end

  @tag driver: :phoenix
  test "set_input_files on a LiveView upload whose form has no id raises" do
    session = :phoenix |> start_session() |> visit("/live/patching/idless-form")

    assert_raise ArgumentError, ~r/give the form an id/, fn ->
      set_input_files(session, by_label("Attachment", exact: true), @upload)
    end
  end

  @tag driver: :phoenix
  test "an upload whose progress removes its form stops at the entry that did" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/patching/progress-remove")
      |> set_input_files(by_label("Attachment", exact: true), [@upload, @second_upload])
      |> click(by_role(:button, name: "Save", exact: true))

    assert_text(session, "Uploaded: 1")
    assert_text(session, "Saves: 0")
    assert url_query(session) == "step=uploaded"
  end

  # Browsers race the keyup against the keydown's patch. Chromium and WebKit send
  # it first by default, which these pin; Firefox or a press delay may not.
  @tag driver: :phoenix
  test "a key press sends its keyup after its keydown removes the target" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/keydown-remove-unpatched")
    |> press(by_label("Keys", exact: true), "Enter")
    |> assert_text("Keyups: 1")
  end

  @tag driver: :phoenix
  test "a key press sends its keyup after its keydown removes its keyup binding" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/keydown-unbind")
    |> press(by_label("Keys", exact: true), "Enter")
    |> assert_text("Keyups: 1")
  end

  for {pick, row} <- [first: "a", last: "b"] do
    @tag driver: :phoenix
    test "a key press keeps its keyup on its id-less input when the keydown removes the #{pick} row" do
      input = by_label("Twin", exact: true)

      :phoenix
      |> start_session()
      |> visit("/live/patching/rows-remove")
      |> press(apply(Fluffy.Locator, unquote(pick), [input]), "Enter")
      |> assert_text("Row keyups: #{unquote(row)}.")
    end
  end

  @tag driver: :phoenix
  test "a first() key press keeps its keyup on its id-less input when the keydown prepends a twin" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/rows-prepend")
    |> press("Twin" |> by_label(exact: true) |> first(), "Enter")
    |> assert_text("Row keyups: a.")
  end

  @tag driver: :phoenix
  test "a key press ends cleanly when its keydown makes the parent remove its nested view" do
    :phoenix
    |> start_session()
    |> visit("/live/nested")
    |> press(by_label("Remove child key", exact: true), "Enter")
    |> assert_text("Child removed")
  end

  # LiveViewTest destroys the component before a keyup can reach it. A browser
  # that sends the keyup before the patch still reaches it.
  @tag driver: :phoenix
  test "a key press ends cleanly when its keydown removes the component that handles its keyup" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/component-myself")
    |> press(by_label("Component keys", exact: true), "Enter")
    |> assert_text("Component keyups: 0")
  end

  @tag driver: :phoenix
  test "a key press keeps its keyup on an id-less input when a bound row is prepended" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/idless-row")
    |> press(by_label("Row keys", exact: true), "Enter")
    |> assert_text("Keyups: 1")
    |> assert_text("Inserted keyups: 0")
  end

  @tag driver: :phoenix
  test "a key press keeps its keyup on an id-less input when a wrapper is prepended" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/idless-wrapper")
    |> press(by_label("Row keys", exact: true), "Enter")
    |> assert_text("Keyups: 1")
  end

  @tag driver: :phoenix
  test "a key press keeps its keyup on an id-less input its locator stops matching" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/idless-rename")
    |> press(by_label("Row keys", exact: true), "Enter")
    |> assert_text("Keyups: 1")
  end

  @tag driver: :phoenix
  test "a key press keeps its keyup on an id-less input its locator starts matching twice" do
    :phoenix
    |> start_session()
    |> visit("/live/patching/idless-append")
    |> press(by_label("Row keys", exact: true), "Enter")
    |> assert_text("Keyups: 1")
    |> assert_text("Inserted keyups: 0")
  end
end
