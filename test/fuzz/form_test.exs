defmodule Fluffy.Fuzz.Form do
  @moduledoc false
  use Playwright.Case
  use ExFuzz

  alias Fluffy.Driver.Phoenix.ClientDOM
  alias Fluffy.Driver.Phoenix.Form
  alias Fluffy.Driver.Phoenix.HTML.DocumentIndex

  @moduletag skip: if(not Fluffy.Support.Case.playwright_engine?(:chromium), do: "seed replay uses Chromium")

  @controls {
    ~s(<input form="post" name="owl" value="Hedwig">),
    ~s(<input form="post" name="owl" value="Errol">),
    ~s(<input form="post" type="radio" name="house" value="Ravenclaw" checked>),
    ~s(<input form="post" type="radio" name="house" value="Hufflepuff" checked disabled>),
    ~s(<input type="checkbox" name="owl" checked>),
    ~s(<input type="checkbox" name="owl" value="" checked>),
    ~s(<input type="checkbox" name="owl">),
    ~s(<input form="other" name="owl" value="Pigwidgeon">),
    ~s(<input type="submit" name="owl" value="Save draft">),
    ~s(<textarea name="note">Dear Harry,&#10;⚡</textarea>),
    ~s(<fieldset disabled><legend><input name="spell"></legend><input name="owl"></fieldset>),
    ~s(<input form="post" type="radio" name="house" value="Gryffindor" checked>)
  }
  @options {
    ~s(<option selected value="O">Outstanding</option>),
    ~s(<option selected disabled value="T">Troll</option>),
    ~s(<option>  Exceeds   Expectations </option>),
    ~s(<optgroup disabled><option selected>Poor</option></optgroup>),
    ~s(<option selected value="">Unknown</option>)
  }

  fuzz "form",
       controls <- binary(max_length: 12),
       options <- binary(max_length: 8),
       multiple <- boolean(),
       outside <- binary(max_length: 6),
       %{page: page},
       seeds: [
         {"", <<0, 1>>, false, ""},
         {"", <<0, 0>>, true, ""},
         {<<0>>, "", false, <<1>>},
         {<<2, 3>>, "", false, ""},
         {<<8>>, "", false, ""},
         {<<2, 11>>, "", false, ""}
       ] do
    html = """
    <form id="post">
      #{expand(controls, @controls)}
      <select name="grade" #{if multiple, do: "multiple"}>#{expand(options, @options)}</select>
    </form>
    <button form="post" name="owl" value="Send">Send</button>
    #{expand(outside, @controls)}
    """

    dom = ClientDOM.from_document(html)
    index = ClientDOM.index(dom)
    [submitter] = DocumentIndex.targets_by_tag(index, ["button"])
    fields = Form.build(index, dom.properties, submitter).fields

    expected =
      Page.evaluate!(
        page,
        """
        html => {
          const doc = new DOMParser().parseFromString(html, 'text/html');
          return Array.from(new FormData(doc.querySelector('form'), doc.querySelector('button')));
        }
        """,
        html
      )

    assert Enum.map(fields, &Tuple.to_list/1) == expected, html
  end

  defp expand(data, choices) do
    for <<byte <- data>>, into: "", do: elem(choices, rem(byte, tuple_size(choices)))
  end
end
