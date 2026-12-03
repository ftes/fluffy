defmodule Fluffy.Conformance.LiveManagedUploadTest do
  use Fluffy.Support.Case, async: false
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Driver.Live.UploadState
  alias Fluffy.FilePayload
  alias Fluffy.Session
  alias Fluffy.Support.Server

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "uploads, progresses, and consumes one local file with #{driver}" do
      file = fixture_path()

      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), file)
      |> assert("Validated: true" |> by_text() |> visible())
      |> assert("Progress: 0" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Progress: 100" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "uploads and consumes one in-memory payload with #{driver}" do
      payload = %FilePayload{
        name: "generated.txt",
        bytes: "Generated in memory.",
        content_type: "text/plain"
      }

      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), payload)
      |> assert("Validated: true" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Consumed: generated.txt / Generated in memory." |> by_text() |> visible())
    end

    test "preserves a clicked submitter through a managed upload with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> click(by_role(:button, name: "Draft"))
      |> assert("Submitted action: draft" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "follows an ordinary link from a form with a tracked upload with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> click(by_role(:link, name: "Leave upload form"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=upload-link"))
    end

    test "follows a Live redirect after a managed upload submit with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/redirect")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=upload-redirect"))
    end

    test "follows navigation returned by an upload progress callback with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/progress-redirect")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=upload-progress"))
    end

    @tag driver: driver
    test "routes a managed upload through its owning nested LiveView with #{driver}", %{
      driver: driver
    } do
      child = by_css("#nested-child")

      driver
      |> start_session()
      |> visit("/live/nested")
      |> set_input_files(by_label(child, "Child attachment", exact: true), fixture_path())
      |> click(by_role(child, :button, name: "Upload child attachment", exact: true))
      |> assert(child |> by_text("Child uploaded: fluffy-upload.txt", exact: true) |> visible())
    end

    test "hands a managed upload form to HTTP after phx-trigger-action with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/trigger")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end

    test "submits the title captured when a managed upload starts with #{driver}" do
      expected_title = if unquote(driver) == :playwright, do: "Hermione", else: "initial"

      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/disable-title-on-progress")
      |> fill(by_label("Title"), "Hermione")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> click(by_role(:button, name: "Save", exact: true))
      |> assert("Saved title: #{expected_title}" |> by_text() |> visible())
    end

    test "auto uploads one local file before submit with #{driver}" do
      file = fixture_path()

      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/auto")
      |> set_input_files(by_label("Attachment"), file)
      |> assert("Validated: true" |> by_text() |> visible())
      |> assert("Progress: 100" |> by_text() |> visible())
      |> assert("Completed uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> assert("Completed uploads: 1" |> by_text() |> visible())
    end

    # LiveViewTest's upload client before 1.2.10 stops after the first entry (phoenix_live_view #3480).
    if driver == :phoenix, do: @tag(requires(phoenix_live_view: ">= 1.2.10"))

    test "auto uploads two selected files before submit with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/auto-multiple")
      |> set_input_files(by_label("Attachment"), [fixture_path(), second_fixture_path()])
      |> assert("Completed uploads: 2" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> assert(
        "Consumed: fluffy-upload-second.txt / Fluffy's second chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> assert("Completed uploads: 2" |> by_text() |> visible())
    end

    test "auto uploads files selected in separate changes with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/auto-multiple")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Completed uploads: 1" |> by_text() |> visible())
      |> set_input_files(by_label("Attachment"), second_fixture_path())
      |> assert("Completed uploads: 2" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> assert(
        "Consumed: fluffy-upload-second.txt / Fluffy's second chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    # LiveViewTest's upload client before 1.2.10 stops after the first entry (phoenix_live_view #3480).
    if driver == :phoenix, do: @tag(requires(phoenix_live_view: ">= 1.2.10"))

    test "uploads and consumes two selected files in order with #{driver}" do
      files = [fixture_path(), second_fixture_path()]

      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), files)
      |> assert("Validated: true" |> by_text() |> visible())
      |> assert("Pending uploads: 2" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Completed uploads: 2" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> assert(
        "Consumed: fluffy-upload-second.txt / Fluffy's second chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "rejects too many selected files with #{driver}" do
      files = [fixture_path(), second_fixture_path()]

      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), files ++ [fixture_path()])
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "accumulates files selected in separate changes with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> set_input_files(by_label("Attachment"), second_fixture_path())
      |> assert("Pending uploads: 2" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Completed uploads: 2" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> assert(
        "Consumed: fluffy-upload-second.txt / Fluffy's second chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "selection change can remove its upload form with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/remove-on-validate")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("#upload-form" |> by_css() |> count(0))
      |> assert("Validated: true" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "rejects one invalid-extension file with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), invalid_fixture_path())
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "valid selection replaces rejected selection with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), invalid_fixture_path())
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Upload errors: 0" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Completed uploads: 1" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "rejects one oversized file with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/oversized")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "rejects each oversized file in a multi-entry selection with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple-oversized")
      |> set_input_files(by_label("Attachment"), [fixture_path(), second_fixture_path()])
      |> assert("Upload errors: 2" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "uploads the valid entry after cancelling an invalid sibling with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), [fixture_path(), invalid_fixture_path()])
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> assert("Pending uploads: 2" |> by_text() |> visible())
      |> click(:button |> by_role(name: "Cancel upload", exact: true) |> nth(1))
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Completed uploads: 1" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "leaves a mixed selection pending when submitted before its invalid entry is cancelled with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), [fixture_path(), invalid_fixture_path()])
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Pending uploads: 2" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "cancels one selected upload before submit with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Cancel upload", exact: true))
      |> assert("Pending uploads: 0" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Submitted without input: true" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "does not upload entries the view cancelled without a phx-value-ref with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Cancel all uploads"))
      |> assert("Pending uploads: 0" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Submitted without input: true" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "does not upload entries the view cancelled from handle_info with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Cancel later"))
      |> assert("Pending uploads: 0" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Submitted without input: true" |> by_text() |> visible())
      |> assert("Completed uploads: 0" |> by_text() |> visible())
    end

    test "a submit whose phx-click removes its upload form uploads nothing with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Finish and close"))
      |> assert(:button |> by_role(name: "Save") |> count(0))
      |> assert("Completed uploads: 0" |> by_text() |> visible())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
    end

    test "clearing the file input does not cancel its pending LiveView entry with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> set_input_files(by_label("Attachment"), [])
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Completed uploads: 1" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
    end

    test "cancels one of two selected uploads without discarding the other with #{driver}" do
      unquote(driver)
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), [fixture_path(), second_fixture_path()])
      |> assert("Pending uploads: 2" |> by_text() |> visible())
      |> click(:button |> by_role(name: "Cancel upload", exact: true) |> nth(0))
      |> assert("Pending uploads: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Completed uploads: 1" |> by_text() |> visible())
      |> assert(
        "Consumed: fluffy-upload-second.txt / Fluffy's second chamber secret, sealed for upload."
        |> by_text()
        |> visible()
      )
      |> refute("Consumed: fluffy-upload.txt" |> by_text() |> visible())
    end

    for mode <- [:remove, :replace] do
      @tag driver: driver
      test "does not upload a stale selected file after its input is #{mode} with #{driver}" do
        file = fixture_path()

        unquote(driver)
        |> start_session()
        |> visit("/live/scrolls/#{unquote(mode)}")
        |> set_input_files(by_label("Attachment"), file)
        |> click(by_role(:button, name: input_mutation_label(unquote(mode))))
        |> click(by_role(:button, name: "Save"))
        |> assert("Submitted without input: true" |> by_text() |> visible())
        |> assert("Completed uploads: 0" |> by_text() |> visible())
      end
    end
  end

  test "releases the Live upload client when selection change removes its form" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls/remove-on-validate")
      |> set_input_files(by_label("Attachment"), fixture_path())

    assert upload_clients(session) == []
    assert UploadState.empty?(Session.page_state(session).live_uploads)
  end

  test "releases the rejected Live upload client before replacing its selection" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), invalid_fixture_path())

    [rejected_client] = upload_clients(session)

    session = set_input_files(session, by_label("Attachment"), fixture_path())

    assert [replacement_client] = upload_clients(session)
    refute replacement_client == rejected_client
    refute Process.alive?(rejected_client)
  end

  test "starts no Live upload client for a selection the input rejects" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls")

    error =
      assert_raise Fluffy.OperationError, fn ->
        set_input_files(session, by_label("Attachment"), [fixture_path(), second_fixture_path()])
      end

    assert error.cause.reason == :multiple_files_not_allowed

    {:ok, supervisor} = ExUnit.fetch_test_supervisor()

    assert supervisor
           |> Supervisor.which_children()
           |> Enum.filter(&match?({_id, _pid, _type, [Phoenix.LiveViewTest.UploadClient]}, &1)) == []
  end

  test "releases a managed upload client after a successful Phoenix submit" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())

    [upload_client] = upload_clients(session)
    assert Process.alive?(upload_client)

    session
    |> click(by_role(:button, name: "Save"))
    |> assert(
      "Consumed: fluffy-upload.txt / Fluffy's first chamber secret, sealed for upload."
      |> by_text()
      |> visible()
    )

    assert upload_clients(session) == []
    refute Process.alive?(upload_client)
  end

  test "releases a managed upload client before following a Phoenix redirect" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls/redirect")
      |> set_input_files(by_label("Attachment"), fixture_path())

    [upload_client] = upload_clients(session)

    session
    |> click(by_role(:button, name: "Save", exact: true))
    |> assert("The guardian sleeps" |> by_text() |> visible())

    refute Process.alive?(upload_client)
  end

  test "releases a managed upload client after Phoenix cancels its entry" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())

    [upload_client] = upload_clients(session)

    session =
      session
      |> click(by_role(:button, name: "Cancel upload", exact: true))
      |> assert("Pending uploads: 0" |> by_text() |> visible())

    assert upload_clients(session) == []
    refute Process.alive?(upload_client)
    assert UploadState.empty?(Session.page_state(session).live_uploads)
  end

  test "keeps the managed upload client for an uncancelled Phoenix entry" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), [fixture_path(), second_fixture_path()])

    [upload_client] = upload_clients(session)

    session =
      session
      |> click(:button |> by_role(name: "Cancel upload", exact: true) |> nth(0))
      |> assert("Pending uploads: 1" |> by_text() |> visible())

    assert upload_clients(session) == [upload_client]
    assert Process.alive?(upload_client)

    session
    |> click(by_role(:button, name: "Save"))
    |> assert("Completed uploads: 1" |> by_text() |> visible())

    assert upload_clients(session) == []
    refute Process.alive?(upload_client)
  end

  test "releases every Phoenix upload client accumulated through separate selections" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls/multiple")
      |> set_input_files(by_label("Attachment"), fixture_path())
      |> set_input_files(by_label("Attachment"), second_fixture_path())

    [first_client, second_client] = upload_clients(session)
    assert Process.alive?(first_client)
    assert Process.alive?(second_client)

    session
    |> click(by_role(:button, name: "Save"))
    |> assert("Completed uploads: 2" |> by_text() |> visible())

    assert upload_clients(session) == []
    refute Process.alive?(first_client)
    refute Process.alive?(second_client)
  end

  test "releases a managed upload client when Phoenix navigation replaces the document" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())

    [upload_client] = upload_clients(session)

    session = visit(session, "/live/three-heads")

    assert upload_clients(session) == []
    refute Process.alive?(upload_client)
  end

  test "closing the session releases a managed upload client after an assertion failure" do
    session =
      :phoenix
      |> start_session()
      |> visit("/live/scrolls")
      |> set_input_files(by_label("Attachment"), fixture_path())

    [upload_client] = upload_clients(session)

    assert_raise ExUnit.AssertionError, fn ->
      assert(session, "not rendered" |> by_text() |> visible(), timeout: :once)
    end

    trap_exits? = Process.flag(:trap_exit, true)

    try do
      :ok = close_session(session)
      refute Process.alive?(upload_client)
    after
      Process.flag(:trap_exit, trap_exits?)
    end
  end

  defp fixture_path do
    Path.expand("../support/fixtures/fluffy-upload.txt", __DIR__)
  end

  defp invalid_fixture_path do
    Path.expand("../support/fixtures/fluffy-upload.invalid", __DIR__)
  end

  defp second_fixture_path do
    Path.expand("../support/fixtures/fluffy-upload-second.txt", __DIR__)
  end

  defp input_mutation_label(:remove), do: "Remove attachment"
  defp input_mutation_label(:replace), do: "Replace attachment"

  defp upload_clients(session) do
    {:ok, resources} = Fluffy.SessionRuntime.resources(session.runtime)

    Enum.flat_map(resources, fn
      {:upload_client, pid} -> [pid]
      _resource -> []
    end)
  end
end
