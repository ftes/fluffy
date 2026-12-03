defmodule Fluffy.Conformance.TextLocatorTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy.Locator

  cases = [
    {"normalizes whitespace", "<p>Save\n   changes</p>", "Save changes", [], 1},
    {"normalizes the expected text", "<p>Lumos Maxima</p>", " LUMOS\n  maxima ", [], 1},
    {"normalizes the exact expected text", "<p>Lumos Maxima</p>", " Lumos\n  Maxima ", [exact: true], 1},
    {"matches substrings case-insensitively by default", "<p>Welcome back to Hogwarts</p>", "back to hog", [], 1},
    {"matches exact normalized text", "<p>Lumos</p><p>Lumos Maxima</p>", "Lumos", [exact: true], 1},
    {"keeps exact matching case-sensitive", "<p>Lumos</p>", "lumos", [exact: true], 0},
    {"selects the deepest matching descendant", "<div>Outer <span>Inner</span></div>", "Inner", [], 1},
    {"can match a parent including descendant text", "<div>Outer <span>Inner</span></div>", "Outer Inner", [exact: true],
     1},
    {"uses button input values as text", ~s(<input type="submit" value="Floo in">), "Floo in", [], 1},
    {"leaves script and style text out of an element's text", "<p>Hi<script>x = 1</script><style>b {}</style></p>", "Hi",
     [exact: true], 1},
    {"escapes quotes in selector values", "<p>Say &quot;hello&quot;</p>", ~s(Say "hello"), [exact: true], 1},
    {"matches apostrophes, backticks and selector delimiters", "<p>Don't run `mix` &gt;&gt; logs</p>",
     "Don't run `mix` >> logs", [exact: true], 1},
    {"normalizes nonbreaking spaces in text", "<p>Common&nbsp;room</p>", "Common room", [exact: true], 1},
    {"escapes backslashes in selector values", ~S(<p>Use C:\temp</p>), ~S(Use C:\temp), [exact: true], 1}
  ]

  for {case_name, html, text, options, expected} <- cases,
      driver <- Drivers.html() do
    @tag driver: driver
    test "#{case_name} with #{driver}" do
      session =
        session_for_html(unquote(driver), unquote(html))

      assert(session, unquote(text) |> by_text(unquote(options)) |> count(unquote(expected)))
    end
  end
end
