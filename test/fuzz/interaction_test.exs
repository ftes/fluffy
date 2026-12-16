defmodule Fluffy.Fuzz.Interaction do
  @moduledoc false
  use ExUnit.Case
  use Playwright.Test, assert_steps: false
  use ExFuzz

  import Fluffy
  import Fluffy.Locator
  import Fluffy.Support.Case, only: [session_for_html: 2, set_html: 2]

  alias Fluffy.Assert
  alias Fluffy.Driver.Phoenix.ClientDOM
  alias Fluffy.Driver.Phoenix.Form
  alias Fluffy.Driver.Phoenix.HTML.DocumentIndex

  @moduletag skip: if(not Fluffy.Support.Case.playwright_engine?(:chromium), do: "seed replay uses Chromium")

  @html """
  <form id="post">
    <label>Owl<input name="owl" value="Hedwig"></label>
    <label>Copy<input type="checkbox" name="owl" value="Errol" checked></label>
    <label>Express<input type="radio" name="rate" value="fast"></label>
    <label>Regular<input type="radio" name="rate" value="slow" checked></label>
    <label>Extras<select name="extra" multiple>
      <option selected>Wax</option><option>Ribbon</option><option>Seal</option>
    </select></label>
    <button name="action" value="send">Send</button>
  </form>
  <label>Note<textarea form="post" name="note">Dear Harry</textarea></label>
  """

  @actions {
    {:fill, "Owl", "Pigwidgeon"},
    {:fill, "Owl", ""},
    {:fill, "Note", "Fred & George\n⚡"},
    {:check, "Copy"},
    {:uncheck, "Copy"},
    {:click, "Copy"},
    {:check, "Express"},
    {:click, "Regular"},
    {:select_option, "Extras", ["Seal", "Wax"]},
    {:select_option, "Extras", "Ribbon"},
    {:select_option, "Extras", []}
  }

  setup do
    [static: start_session(:phoenix), chromium: session_for_html(:playwright, "")]
  end

  fuzz "interaction",
       bytes <- binary(max_length: 6),
       %{static: static, chromium: chromium},
       seeds: [<<0, 4, 4, 5, 2>>, <<6, 6, 7, 6>>, <<8, 1, 3>>, <<9, 8, 10>>] do
    actions = for <<byte <- bytes>>, do: elem(@actions, rem(byte, tuple_size(@actions)))
    compare(static, chromium, actions)
  end

  defp compare(static, chromium, actions) do
    static = run(set_html(static, @html), actions)
    chromium = run(set_html(chromium, @html), actions)

    for label <- ["Owl", "Note", "Extras"] do
      assert input_value(static, by_label(label)) == input_value(chromium, by_label(label)), "Field: #{label}"
    end

    [[copy, express, regular], extras, entries] =
      Fluffy.Playwright.evaluate(chromium, """
      () => {
        const form = document.querySelector('#post');
        return [
          Array.from(form.querySelectorAll('input[type=checkbox], input[type=radio]'), input => input.checked),
          Array.from(form.elements.extra.selectedOptions, option => option.value),
          Array.from(new FormData(form, form.querySelector('button')))
        ];
      }
      """)

    for {label, checked} <- [{"Copy", copy}, {"Express", express}, {"Regular", regular}] do
      Assert.assert(static, Assert.checked(by_label(label), checked: checked, timeout: :once))
    end

    Assert.assert(static, Assert.values(by_label("Extras"), extras, timeout: :once))
    assert entries(static) == entries
  rescue
    error in [ExUnit.AssertionError, Fluffy.OperationError] ->
      reraise %{error | message: "Actions: #{inspect(actions)}\n#{error.message}"}, __STACKTRACE__
  end

  defp run(session, actions) do
    Enum.reduce(actions, session, fn
      {:fill, label, value}, session -> fill(session, by_label(label), value)
      {:check, label}, session -> check(session, by_label(label))
      {:uncheck, label}, session -> uncheck(session, by_label(label))
      {:click, label}, session -> click(session, by_label(label))
      {:select_option, label, values}, session -> select_option(session, by_label(label), values)
    end)
  end

  defp entries(session) do
    dom = Fluffy.Session.page_state(session).client_dom
    index = ClientDOM.index(dom)
    [submitter] = DocumentIndex.targets_by_tag(index, ["button"])
    Enum.map(Form.build(index, dom.properties, submitter).fields, &Tuple.to_list/1)
  end
end
