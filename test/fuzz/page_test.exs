defmodule Fluffy.Fuzz.Page do
  @moduledoc false
  use Playwright.Case
  use ExFuzz

  alias Fluffy.Driver.Phoenix.ClientDOM

  @moduletag skip: if(not Fluffy.Support.Case.playwright_engine?(:chromium), do: "seed replay uses Chromium")

  @text {"Hogwarts", "⚡", " ", "\n", "\t", "\r", "\f", "&nbsp;", "&#13;", "&amp;", "&lt;", "&#x200B;", "\r\n", "&quot;",
         "&#39;", "&#x1F989;", "  notice board  "}

  # Start with fragments from /notice-board, including the MathML regressions.
  @fragments {
    ~s(<h1 title='The "official" board' data-houses="Gryffindor &amp; Slytherin">Notices &amp; owls</h1>),
    "Fred&nbsp;&amp;&nbsp;George's<br>Wizard Wheezes &lt;opening soon&gt;",
    ~s(<svg viewBox="0 0 10 10"><circle r="1"/></svg>),
    ~s(<math><annotation-xml encoding="text/html">Owl<br>post</annotation-xml></math>),
    "<math><mi><mglyph><style>a&amp;b</style></mglyph></mi></math>",
    ~S|<script type="text/plain">if (owls < 3 && post) send("Hedwig")</script>|,
    ~s(<input NAME="owl" name="ignored" disabled value="">),
    "<math><mo><malignmark><style>a&amp;b</style></malignmark></mo></math>",
    ~s(<math><annotation-xml encoding="application/xml"><style>a&amp;b</style></annotation-xml></math>)
  }

  fuzz "page",
       title <- binary(max_length: 64),
       fragment <- binary(max_length: 6),
       body <- binary(max_length: 8),
       %{page: page},
       seeds: [
         {<<3, 0, 16, 12>>, <<0, 1, 2, 3, 4, 5>>, ""},
         {"", <<6>>, <<1, 5>>},
         {<<2, 0, 4, 7, 1, 3>>, <<7>>, <<2, 8>>},
         {<<12, 15, 12>>, <<1>>, <<9, 10>>},
         {"", <<8>>, ""}
       ] do
    text = expand(title, @text)
    inner = expand(fragment, @fragments)
    html = "<title>#{text}</title>#{wrap(body, inner)}"
    dom = ClientDOM.from_document(html)

    [expected_title, expected_content] =
      Page.evaluate!(
        page,
        """
        html => {
          const doc = new DOMParser().parseFromString(html, 'text/html');
          return [doc.title, doc.documentElement.outerHTML];
        }
        """,
        html
      )

    assert ClientDOM.title(dom) == expected_title, html
    assert ClientDOM.content(dom) == expected_content, html
  end

  defp expand(data, choices) do
    for <<byte <- data>>, into: "", do: elem(choices, rem(byte, tuple_size(choices)))
  end

  defp wrap(data, fragment) do
    data
    |> :binary.bin_to_list()
    |> Enum.reduce(fragment, fn byte, inner ->
      case rem(byte, 15) do
        0 -> ~s(<div title="&quot;&amp;&lt;#{byte}">#{inner}</div>)
        1 -> "<br>#{inner}<input disabled>"
        2 -> "<svg><foreignObject>#{inner}</foreignObject></svg>"
        3 -> "<template>#{inner}</template>"
        4 -> "<style>#{inner}</style>"
        5 -> ~s(<math><annotation-xml encoding="text/html">#{inner}</annotation-xml></math>)
        6 -> "<!--Hedwig-->#{inner}&lt;"
        7 -> "<textarea>#{inner}</textarea>"
        8 -> "<math><mtext>#{inner}</mtext></math>"
        9 -> "<ul><li>Notices<li>#{inner}</ul>"
        10 -> "<table><tr><td>#{inner}<td>Owls</table>"
        11 -> "<p>Notices<div>#{inner}</div></p>"
        12 -> ~s(<math><annotation-xml encoding="Application/XHTML+XML">#{inner}</annotation-xml></math>)
        13 -> "<svg><desc>#{inner}</desc></svg>"
        14 -> "<pre>\r\n#{inner}</pre>"
      end
    end)
  end
end
