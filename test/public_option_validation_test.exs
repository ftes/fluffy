defmodule Fluffy.PublicOptionValidationTest do
  use ExUnit.Case, async: true
  use Playwright.Test

  alias Fluffy.Assert
  alias Fluffy.Assertion
  alias Fluffy.Event
  alias Fluffy.Locator

  setup do
    session = Fluffy.Support.Case.session_for_html(:static, "<button>Save</button>")
    %{session: session, button: Locator.by_role(:button, name: "Save")}
  end

  test "locator option values are validated when the locator is constructed" do
    assert_raise NimbleOptions.ValidationError, ~r/:exact.*boolean/, fn ->
      Locator.by_text("Save", exact: :yes)
    end

    assert_raise NimbleOptions.ValidationError, ~r/:name.*string/, fn ->
      Locator.by_role(:button, name: 123)
    end

    assert_raise NimbleOptions.ValidationError, ~r/:has.*Fluffy.Locator/, fn ->
      "button" |> Locator.by_css() |> Locator.filter(has: "button")
    end
  end

  # `import` skips `__name__` functions such as `__struct__`.
  test "importing Fluffy.Locator or Fluffy.Assert brings in no hidden helpers" do
    for module <- [Locator, Assert] do
      {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(module)

      hidden =
        for {{:function, name, arity}, _, _, :hidden, _} <- docs,
            not String.starts_with?(Atom.to_string(name), "__"),
            do: {name, arity}

      assert hidden == [], "move #{inspect(module)}'s hidden functions #{inspect(hidden)} to its Internal module"
    end
  end

  test "event options are validated before registration", %{session: session} do
    assert_raise NimbleOptions.ValidationError, ~r/:timeout.*expected a positive integer, :once or :infinity/, fn ->
      Fluffy.wait_for(session, Event.download(), timeout: -1)
    end

    assert_raise NimbleOptions.ValidationError, ~r/unknown options.*scope/, fn ->
      Fluffy.wait_for(session, Event.download(), scope: :context)
    end

    assert_raise NimbleOptions.ValidationError, fn ->
      Fluffy.wait_for(session, Event.request(), scope: :unknown)
    end

    assert_raise FunctionClauseError, fn -> apply(Event, :download, [:legacy_key]) end
  end

  test "expectation option values are validated when the expectation is constructed", %{button: button} do
    assert_raise NimbleOptions.ValidationError, ~r/:timeout.*expected a positive integer, :once or :infinity/, fn ->
      Assert.visible(button, timeout: -1)
    end

    assert_raise NimbleOptions.ValidationError, ~r/:checked.*boolean/, fn ->
      Assert.checked(button, checked: :yes)
    end
  end

  test "page expectation options share expectation validation" do
    assert_raise NimbleOptions.ValidationError, ~r/:timeout.*expected a positive integer, :once or :infinity/, fn ->
      Assert.page_title("Houses", timeout: -1)
    end

    assert_raise NimbleOptions.ValidationError, ~r/:timeout.*expected a positive integer, :once or :infinity/, fn ->
      Assert.page_url("/houses", timeout: -1)
    end

    assert_raise NimbleOptions.ValidationError, ~r/:timeout.*expected a positive integer, :once or :infinity/, fn ->
      Assert.page_opener(nil, timeout: -1)
    end
  end

  test "page-level constructors have one explicit namespace" do
    assert %Event{type: :page} = Event.page()
    assert %Event{type: :popup} = Event.popup()
    assert %Event{type: :close} = Event.close()

    assert %Assertion{target: :page, kind: :url} = Assert.page_url("/houses")
    assert %Assertion{target: :page, kind: :opener} = Assert.page_opener(nil)
    refute function_exported?(Assert, :url, 1)
    refute function_exported?(Assert, :url, 2)
    refute function_exported?(Assert, :url, 3)
  end

  test "action options fail before reaching a driver", %{session: session, button: button} do
    assert_raise NimbleOptions.ValidationError, ~r/:timeout.*expected a positive integer, :once or :infinity/, fn ->
      Fluffy.click(session, button, timeout: -1)
    end

    assert_raise NimbleOptions.ValidationError, ~r/unknown options.*:mystery/, fn ->
      Fluffy.reload(session, mystery: true)
    end

    # A Playwright-only option fails on Phoenix before its target is looked up.
    error = assert_raise Fluffy.CapabilityError, fn -> Fluffy.check(session, Locator.by_text("Missing"), force: true) end
    assert {error.capability, error.operation, error.driver} == {:playwright_action_options, :check, :static}

    error = assert_raise Fluffy.CapabilityError, fn -> Fluffy.reload(session, wait_until: :load) end
    assert {error.capability, error.operation} == {:playwright_action_options, :reload}
  end

  test "file input bounds fail before selection preflight", %{session: session} do
    assert_raise NimbleOptions.ValidationError, ~r/:max_bytes.*non[- ]negative integer/, fn ->
      Fluffy.set_input_files(session, Locator.by_label("Upload"), "/missing", max_bytes: -1)
    end
  end
end
