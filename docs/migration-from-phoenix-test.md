# Coming from PhoenixTest

Use `Fluffy` for actions, `Fluffy.Locator` for locators,
and `Fluffy.Assert` for assertions. The same setup works for
PhoenixTest and PhoenixTest.Playwright ports; see the [browser helper mappings](#coming-from-phoenixtestplaywright)
for the latter.

## Drop waits Fluffy does for you

LiveView assertions retry and supported actions wait for their target by default, for up to
`phoenix_backend_timeout` (1 s, set under `config :fluffy`). A `timeout:` added only to wait can go
if that's long enough; keep a longer one where the page takes longer. In the browser, a visit waits for the LiveView to connect,
so drop `assert_has("body .phx-connected")` after each visit; keep assertions for your
application's own loading. See [Actionability checks and waiting](actions.md#actionability-checks-and-waiting).

## Check assertions on layout content

LiveView tests see the root layout, `live_title` and portal content, as the browser does. A
`refute_has` or `count:` that relied on layout content being absent can now fail, and title
assertions include `live_title`'s prefix and suffix.
See [LiveView document and patch boundaries](capabilities.md#liveview-document-and-patch-boundaries).

## Rewrite on Fluffy's API

Replace `import PhoenixTest` with `import Fluffy`, `import Fluffy.Locator`, and
`use Fluffy.Assert`, after your `ConnCase` and `use Playwright.Test`, and start the
session in a setup; see [Your first test](usage.md#your-first-test) and
[Shared test case](usage.md#shared-test-case) for complete setup, and
[Logging in](usage.md#logging-in) for a prepared connection. The `ConnCase` keeps owning
the sandbox ([Ecto sandbox](installation.md#ecto-sandbox)).

Each PhoenixTest helper becomes a pipeline step (`button` and `link`
need `import Fluffy.Locator.Roles`):

| PhoenixTest | Native locator API |
| --- | --- |
| `fill_in("Name", with: name)` | `fill(by_label("Name", exact: true), name)` |
| `select("Boomslang skin", from: "Ingredient")` | `select_option(by_label("Ingredient", exact: true), %{label: "Boomslang skin"})` |
| `check("Ready")` | `check(by_label("Ready", exact: true))` |
| `uncheck("Ready")` | `uncheck(by_label("Ready", exact: true))` |
| `click_button("Brew")` | `click(button("Brew"))` |
| `click_link("Potions")` | `click(link("Potions"))` |
| `assert_has("#notice", text: "Saved")` in PhoenixTest | `assert_has(by_text(by_css("#notice"), ~r/Saved/))` |
| `assert_has("#notice", text: "Saved")` in PhoenixTest.Playwright | `assert_has(by_text(by_css("#notice"), "Saved"))` |
| `refute_has("#notice")` | `refute_has(by_css("#notice"))` |
| `assert_has("#notice", count: 0)` for DOM absence | `assert(count(by_css("#notice"), 0))` |
| `assert_has(".potion", count: 2)` | `assert(count(by_css(".potion"), 2))` |
| `assert_has("#name", value: "Polyjuice")` | `assert(value(by_css("#name"), "Polyjuice"))` |
| `assert_has("#ready", checked: true)` | `assert(checked(by_css("#ready")))` |
| `assert_has("#house", selected: "Ravenclaw")` | `refute(count(by_text(by_css("#house option:checked"), "Ravenclaw", exact: true), 0))` |
| `assert_path("/potions")` / `refute_path("/potions")` | `assert(page_path("/potions"))` / `refute(page_path("/potions"))` |
| `assert_path("/potions", query_params: %{page: 2})` | `assert(page_path("/potions", params: &(&1 == %{"page" => "2"})))` |
| `assert_has("title", text: "Potions", exact: true)` | `assert(page_title("Potions"))` |
| `reload_page()` | `reload()` |
| `upload("Recipe", path)` | `set_input_files(by_label("Recipe", exact: true), path)` |
| `submit()` | `submit(by_css("#potion-form"))`, or click its submit button |
| `within("#potion-form", callback)` | Scope the locators in the callback to `by_css("#potion-form")` |

When rewriting, preserve the original assertion's intent:

- Use `assert_has(by_text("Shared spellbook"))` when at least one match must be visible,
  and `refute_has` when none may be visible. To require a single unambiguous element,
  use `assert(session, visible(locator))`.
- For DOM presence or absence, use `attached` or `count`. This matters for
  [options in a closed dropdown](actions.md#selects-and-options): assert the option
  is present to test availability, or assert the select's value or selected option text
  to test the selection.
- The `selected:` replacement checks whether any selected option has the given
  text, including in a multi-select. Use `values` to check the entire ordered
  list of selected values.
- PhoenixTest's `text:` matches a case-sensitive substring. Use `by_text(~r/Saved/)`
  to preserve case. PhoenixTest.Playwright ignores case, like `by_text("Saved")`.
  For a case-sensitive full match, use `by_text("Saved", exact: true)`.
- Role-name and label locators also default to substring matching; use `exact: true`
  to retain an exact field label.
- Use `text` for exact normalized text or `contain_text`
  for a substring. Pass `ignore_case: true` to retain a case-insensitive assertion.
  To require both text and visibility, use a text locator with `assert_has`, or add
  `filter(visible: true)` to the locator passed to the text assertion.
- `nth` is zero-based. `count` and `nth` include hidden elements, as did PhoenixTest's and
  Fluffy 0.8's `count:` and `at:`. Use `count(locator, n)` and
  `nth(locator, n - 1)` on the unfiltered locator. For `at:` with `text:`, apply the text
  and visibility checks after choosing the position. PhoenixTest.Playwright's `count:`
  counted only visible matches: to retain that, or wherever the original check counted only
  visible matches, apply `filter(visible: true)` before `count` or `nth`. See [Locators](locators.md#locators).
- `page_title("Potions")` is an exact normalized match. Use a regex
  for an intentional substring title assertion. `page_path` matches only the path
  and ignores the query unless you pass `params:`. For exact `query_params:` checks,
  use a predicate that compares the decoded map, with string keys and values.
  Pass a map when you intend to check only those parameters, or use `page_url`
  to check the full URL or raw query.
  For a path wildcard, pass a `page_url` predicate that checks the URI's `path`.
  See [Page assertions](assertions.md#page-assertions).
- Select a form explicitly for `submit`, or click the intended submitter.
- Use `timeout: :once` in place of `timeout: 0` for a single assertion check.

Here is a test with a scoped form, a path assertion and a flash assertion:

```elixir
test "saves a potion", %{session: session} do
  form = by_css("#potion-form")

  session
  |> visit("/potions/new")
  |> fill(by_label(form, "Name", exact: true), "Polyjuice")
  |> click(button(form, "Save"))
  |> assert(page_path("/potions"))
  |> assert_has(by_text(by_css("#notice"), "Saved"))
end
```

### Prepared connections

Replace `visit(conn, path)` with `start_session(:phoenix, conn: conn) |> visit(path)`.
To override the configured endpoint, pass `endpoint: MyAppWeb.Endpoint` to
`start_session`. Prepare initial LiveView connect params before starting the session:

```elixir
conn = Phoenix.LiveViewTest.put_connect_params(conn, %{"timezone" => "Europe/Berlin"})

start_session(:phoenix, conn: conn)
|> visit("/chambers/secrets")
```

Connect params apply only to the initial mount. Browser tests use the application's
real LiveSocket parameters; see [Logging in](usage.md#logging-in) for browser sessions.

## Coming from PhoenixTest.Playwright

- **Setup:** drop `PhoenixTest.Playwright.Supervisor` from `test_helper.exs` and replace
  `config :phoenix_test` as [Installation and runtime](installation.md) shows: `timeout`
  becomes `action_timeout`, `navigation_timeout` and `expect: [timeout: ...]`, `trace: true`
  and `screenshot: true` become `:on`, and `browser_launch_timeout` moves into
  `launch_options`. Add `/test-results/` to `.gitignore`. Drop a `runtime: false` from the
  dependency: sessions need Fluffy's application started. PhoenixTest.Playwright's `js_logger` becomes a
  listener ([Console, page errors, and page lifecycle](advanced-events.md#console-page-errors-and-page-lifecycle)).
- **`use PhoenixTest.Playwright.Case`:** `use Playwright.Test`, and start the sandbox owner and
  session in your own setup ([Ecto sandbox](installation.md#ecto-sandbox),
  [Shared test case](usage.md#shared-test-case)). A context option
  tag such as `browser_context_opts` becomes `@tag Playwright.Test.use(...)`.
- **Extra helpers:** use Fluffy's browser API. Replace CSS selectors
  with `by_css/1`, `Selector.role/3` with `by_role/2`, and `Selector.text/2` with `by_text/2`.
  - `evaluate`: `Fluffy.Playwright.evaluate/3`, with `arg:` positional and no `is_function:`;
    it returns the value instead of passing it to a callback. JavaScript run for its effect
     in a pipeline becomes `unwrap(&Playwright.Page.evaluate!(&1, js, arg))` (`Fluffy.unwrap/2`);
  - `click(selector)` and `press`: `Fluffy.click/3` and `Fluffy.press/4`; `click`'s text
    argument becomes `filter(has: by_text(text) |> filter(visible: true))`, or `by_text(text)` chained under the
    selector before PhoenixTest.Playwright 0.16, which clicked the text itself;
  - `type`: `Fluffy.Playwright.press_sequentially/4`;
  - `drag`: `Fluffy.Playwright.drag_to/4`;
  - `add_cookies` and `clear_cookies`: `Fluffy.add_cookies/2` and `Fluffy.clear_cookies/2`;
    give each cookie a `url:` (such as `Fluffy.base_url(session)`) or both `domain:`
    and `path:`. Convert relative `max_age:` seconds to an absolute Unix timestamp
    in seconds for `expires:`;
  - `add_session_cookie`: same name, other arguments. `add_session_cookie(conn, [value: values], options)`
    becomes `Fluffy.add_session_cookie(session, values)`, with the options from the endpoint's
     `session_options/0` ([Logging in](usage.md#logging-in));
  - `screenshot`: `Fluffy.Playwright.screenshot/2` (with `path:` and
    `full_page: true` for the old default; it returns the image bytes);
  - `assert_screenshot`: `|> assert(page_match_screenshot(name: "owlery.png"))`;
  - `with_dialog`: see [Listeners and dialogs](advanced-events.md#listeners-and-dialogs);
  - `assert_download`: wait for `Fluffy.Event.download/1`, then `Fluffy.Download.read/2` or
    `Fluffy.Download.save_as/2` ([Downloads](advanced-events.md#downloads)). The event comes
    when downloading starts; reading or saving waits for completion and raises on failure,
    which PhoenixTest.Playwright's read of the file checked.
- **`assert_has` and `refute_has` with `text:`:** PhoenixTest.Playwright checked the visible element
  holding the text inside the selector. `assert_has(by_text(by_css(".potion"), "Polyjuice"))`
  retains this, since `assert_has` counts only visible matches; or select the visible element
  directly with a named role.
- **`fill_in`:** PhoenixTest.Playwright blurred the field after filling it; `fill` doesn't, as
  in Playwright. Until the field loses focus, a `phx-debounce="blur"` input sends no change
  event, and LiveView doesn't apply server changes to its value. Where a check depends on
  either, add `Fluffy.Playwright.blur/3` after `fill`. `blur` is Playwright-only; Phoenix
  sessions don't track focus and need none.
- **`check` and `uncheck`:** PhoenixTest.Playwright ignored Playwright's "Clicking the
  checkbox did not change its state"; Fluffy raises it, as Playwright does, on both backends.
  It means the app set the box back after the click, such as a hook mirroring server state:
  click it and assert `checked` instead. A click toggles, so do this only where the test knows
  the box's state before. For a switch or radio card whose input is hidden, pass the
  visible label element to the native `check` or `uncheck`, for example
  `check(by_css("label[for=terms]"))`. `by_label("Accept the terms")` would locate the
  input, rather than the label element the user clicks.
- **Hand-written waits:** replace sleeps and JavaScript loops over page text with an
  assertion on the resulting UI. For example, after submitting a form expected to fail,
  wait for the rejection message before checking that a database row is unchanged;
  a check of the row alone could pass before the save runs. Use `Fluffy.Playwright.wait_for_function`
  for a condition that needs browser-side JavaScript, `poll` for a value outside the DOM,
  or `pass` to retry a block of assertions.
- **Direct `PlaywrightEx` calls:** use playwright_ex 1.65's `Playwright` API through `unwrap`,
  whose callback gets the `Playwright.Page` instead of a map. Remove PhoenixTest continuation
  tuples such as `{:ok, view, metadata}` from callbacks; see [Native escape hatch](debugging.md#native-escape-hatch).
  JavaScript `null` is returned as `:null`.
