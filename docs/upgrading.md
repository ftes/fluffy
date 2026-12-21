# Upgrading from 0.8

Fluffy 0.9 follows Playwright on every driver: the same options, timeouts, assertions and
traces, with no Node.js or npm to install. The Phoenix backend mimics a real browser more
closely, so some Phoenix tests behave differently. Update the setup, check the behavior
changes, then replace removed calls using the table. The [changelog](../CHANGELOG.md) lists
every change.

Coming from a release before 0.8? Also read the
[0.8 changelog](https://github.com/ftes/fluffy/blob/v0.8.0/CHANGELOG.md). Its change most
likely to bite is that LiveView sessions see the root layout and portal content, so a locator
that matched once can now match twice.

## Setup

1. **Dependencies.** Upgrade to Phoenix 1.7.10, LiveView 1.1.32 and `lazy_html` 0.1.13 or
   later, then change the Fluffy and `lazy_html` lines, so Playwright's Mix tasks work in
   `:dev`:

   ```elixir
   {:fluffy, "~> 0.9.0", only: [:dev, :test]},
   {:lazy_html, ">= 0.1.13", only: [:dev, :test]}
   ```

   Remove `playwright` from `assets/package.json`. PlaywrightEx is renamed `Playwright`: its app is
   `:playwright` and its modules are `Playwright.*`; the Hex package stays `playwright_ex`.
   If your `mix.exs` lists `playwright_ex` directly, use the line from
   [Usage rules](installation.md#usage-rules-for-coding-agents) (`hex: :playwright_ex` is
   required) and run `mix deps.unlock --unused`. Several files through one input on the
   Phoenix drivers need LiveView 1.2.10.
2. **Install and CI.** Run `mix playwright.install chromium` (or the `browser_name` you
   configure), with `--with-deps` on Linux CI.
   It downloads the pinned driver and Node.js. Artifacts go to `test-results/<test>/`: ignore
   it in git and upload it when CI fails ([CI](installation.md#ci)). For Microsoft's image or
   a system browser, see [Troubleshooting](installation.md#troubleshooting).
3. **Test case.** Replace `setup context do Fluffy.Test.setup(context) end` in your case
   template or test modules. The order matters:

   ```elixir
   use MyAppWeb.ConnCase, async: true  # starts the sandbox owner
   use Playwright.Test                 # every session, Phoenix ones too, needs it
   use Fluffy.Assert
   import Fluffy
   import Fluffy.Locator
   ```

   Remove `alias Fluffy.Playwright`, which 0.8's guide suggested, and write
   `Fluffy.Playwright.…`: it shadows `Playwright.*`, so `@tag Playwright.Test.use(...)` and
   `%Playwright.Page{}` stop compiling.

   The app owns the Ecto sandbox: keep the generated `start_owner!` / `stop_owner` setup. A
   plain `checkout` doesn't work for browser tests. A LiveView sandbox hook of your own passes
   `Fluffy.Sandbox` to `Phoenix.Ecto.SQL.Sandbox.allow/2`
   ([Keeping your own LiveView hook](installation.md#keeping-your-own-liveview-hook)).
4. **Config.** `config :fluffy` is validated at startup, so an unknown key raises. Browser
   settings and timeouts move to Playwright Test:

   ```diff
   -config :fluffy, timeout: 2_000, base_url: "http://localhost:4002",
   -  playwright: [engine: :firefox, assets_dir: "assets", timeout: 15_000,
   -    launch_options: [headless: true], trace_dir: "traces", js_logger: false]
   +config :fluffy, phoenix_backend_timeout: 2_000
   +config :playwright, :test,
   +  browser_name: :firefox,
   +  launch_options: [headless: true],
   +  action_timeout: 15_000, navigation_timeout: 15_000, expect: [timeout: 5_000],
   +  trace: :retain_on_failure, screenshot: :only_on_failure
    config :fluffy, endpoint: MyAppWeb.Endpoint, ecto_repos: [MyApp.Repo]
   ```

   Keep `ecto_repos`: browser tests get the sandbox only for the repos listed there, and
   `repos:` per test is gone. Rename any `config :playwright_ex` to `config :playwright`.
   `phoenix_backend_timeout` defaults to 1 s. Without `action_timeout` or
   `navigation_timeout`, only the test's timeout bounds browser actions and navigations. Set
   `base_url` only if the browser can't reach the endpoint's `url` host
   ([Configuration](installation.md#configuration)).

## Behavior changes

These changes compile, but tests behave differently. The silent ones come first.

- **Phoenix clicks take the default action.** `click` sends the closest `phx-click` (the
  target's or an ancestor's), then acts on the closest button, link or label: it submits the
  form, follows the link, or clicks the label's control. In 0.8 it sent only the target's own
  `phx-click`, and a click on text inside a button did nothing. A click inside a LiveView link
  patches or navigates, even past a closer `phx-click`. `href="#"` does nothing. A test that
  now submits or navigates unexpectedly shows what a browser does: give the button
  `type="button"`, or update the test.
- **Phoenix events carry what the browser sends.** That is the form's current serialization,
  so an unchecked checkbox no longer sends its rendered value. `phx-click` on a control sends
  its current `value`, not the rendered one, and `JS.push(target: ...)` sends to that target.
  Clicking a checkbox or radio also sends its form's
  `phx-change`. Assert on what the app did with the params, not on what 0.8 sent.
- **Labels stand for their control.** `enabled` and `disabled` on a label follow its control,
  and `check` or `uncheck` on a label clicks it, sending its `phx-click` too.
- **Only native form controls can be disabled.** A `disabled` link or `div` is clickable, and
  text inside a disabled button is disabled.
- **Visibility follows Playwright.** `aria-hidden` doesn't hide anything. These count as
  hidden: `<input type="hidden">`, descendants of `hidden`, `<title>`, `<script>`,
  `<template>`, and a dropdown `<select>`'s options on Static and LiveView. Check a hidden
  input with `value` or `attached`, and a selection with `by_role(:option, selected: true)`
  ([Selects and options](actions.md#selects-and-options)).
- **`assert_has` accepts several visible matches** and `refute_has` requires none to be
  visible. In 0.8 both rejected an ambiguous locator. Use `session |> assert(visible(locator))`
  to require a single element, and drop `filter(visible: true) |> first()` added to avoid ambiguity.
- **Locators follow Playwright.** `by_role` names follow Playwright's rules: landmarks, lists,
  list items and dialogs take no name from their content, so name them with `aria-label`. A
  child's `title`, such as an icon's, becomes part of its button's or link's name.
  Chained locators and `filter(has:)` search descendants only. Text matching skips `<script>`,
  `<style>` and `<template>`. In a regex, `$` no longer matches before a final newline.
- **Requests look like a browser's.** The default base URL is the endpoint's `url` host on
  its listener's port: `http://localhost:4002`, not `http://127.0.0.1:4002`, so you can drop a
  `check_origin: false` you added for tests. Browsers use the `en-US` locale. Phoenix sessions
  now send it as `Accept-Language` unless the `conn:` sets one. An app that picks its language
  from the request may render another language: set `use Playwright.Test, locale: ...`.
  `start_session(extra_http_headers:)` replaces the `use Playwright.Test, extra_http_headers:`
  ones instead of merging with them.
- **Navigation leaves the app.** On Phoenix, a link, form or redirect to another origin ends
  at a page with that URL instead of raising, and a `phx-trigger-action` form submits from
  mount or a pushed render, so the test ends where the app sends the user. Assert that with
  `page_url`, and a flash shown on the way in a controller or LiveView test.
- **Browser output is quieter.** Console messages aren't logged; register an
  `Event.console()` listener ([Troubleshooting](installation.md#troubleshooting)). Failed
  operations no longer write HTML or the error text: use Playwright Test's traces and
  screenshots.
- **Launch and downloads use Playwright's timeouts.** Browser launch has a 3-minute default.
  A `launch_options: [timeout: ...]` that raised the limit in 0.8 now shortens it, so drop
  it. Download `read` and `save_as` wait until the test times out.
- **Playwright 1.65's own breaking changes apply.** Actions wait for an element to be not
  inert, cookie matching follows RFC 6265, and text the browser doesn't render isn't part of
  accessible names.
- **Rarer Phoenix differences** follow the browser too. Controls inside `<noscript>` aren't
  submitted. `press` raises in layout content without key bindings. A render resets local
  field state only in the views it changed. A `select` in a disabled `fieldset` keeps its
  default option. `select_option` with `[]` deselects every option and rejects a list mixing
  values with option maps, the `values` assertion requires a multiple select, and LiveView
  `set_input_files` raises unless the upload's form has an id.

## What replaces what

### Setup and config

| 0.8 | 0.9 |
| --- | --- |
| `Fluffy.Test.setup(context)` | `use Playwright.Test` |
| `Fluffy.Test.setup(context, sandbox: false)` | gone: the app owns the sandbox |
| `Fluffy.Test.setup(context, repos: [...])` | `config :fluffy, ecto_repos: [...]` (browser tests need it) |
| `config :fluffy, :playwright` | `config :playwright, :test` |
| `engine:` | `browser_name:` |
| `assets_dir:`, `enabled:` | gone |
| `executable:` | usually drop it; otherwise `config :playwright, :driver, executable:` with a Playwright 1.66.1 CLI such as `node_modules/.bin/playwright`, not `cli.js` |
| `config :fluffy, timeout:` | `phoenix_backend_timeout`; Playwright Test's `action_timeout`, `navigation_timeout`, `expect: [timeout:]` |
| `start_session(timeout:)` | gone: pass `timeout:` per call, or for a browser test `@tag Playwright.Test.use(action_timeout: ...)` |
| `config :fluffy, base_url:` | Playwright Test's `base_url` |
| `Fluffy.Playwright.trace/2`, `artifact_dir:`, `trace_dir:` | `trace:`, `screenshot:`, `video:` in `config :playwright, :test`, `use Playwright.Test, ...` or `@tag Playwright.Test.use(...)` |
| `trace/2`'s `coverage: true` | gone |
| `js_logger:`, `Fluffy.Playwright.ConsoleLogger` | `on(session, Fluffy.Event.console(), fun)` |
| `start_session(headers: [{k, v}])` | `start_session(extra_http_headers: %{k => v})` |
| `extra_http_headers` in `browser_context:` | the session option (raises in `browser_context:`) |
| `config :playwright_ex`, `PlaywrightEx.*` | `config :playwright`, `Playwright.*` |

### Assertions

| 0.8 | 0.9 |
| --- | --- |
| `import Fluffy.Expect`, `expect(check)`, `expect(not_(check))` | `use Fluffy.Assert`, `session \|> assert(check)`, `session \|> refute(check)` |
| `to_be_checked`, `to_have_count`, ... | `checked`, `count`, ... (drop `to_be_` / `to_have_`) |
| `page_to_have_url`, `page_to_have_title`, `page_to_have_opener` | `page_url`, `page_title`, `page_opener` |
| `expect_event` | `assert_event` |
| `Fluffy.Expect.t()` in your specs | `Fluffy.Assert.expectation()` |
| `page_status`, `page_to_have_status`, `Fluffy.Page.status` | gone: on Playwright, assert on `Fluffy.Event.response/1`; on Phoenix, check the status in a controller test |
| `page_url(path: "/potions", query: ...)` | `page_path("/potions", params: %{...})` (a subset of the query), or a `page_url` regex or predicate |
| `timeout: 0` | `timeout: :once` (`0` raises); Playwright actions, locator waits and screenshot assertions reject `:once`, so pass a short timeout such as `timeout: 100` there |

### PhoenixTest helpers

| 0.8 | 0.9 |
| --- | --- |
| `import Fluffy.PhoenixTest` | `import Fluffy`, `import Fluffy.Locator`, `use Fluffy.Assert` ([Coming from PhoenixTest](migration-from-phoenix-test.md)) |
| PhoenixTest `visit(conn, path)` | `start_session(:phoenix, conn: Phoenix.ConnTest.ensure_recycled(conn)) \|> visit(path)` |
| PhoenixTest `within(...)`, bare `submit()` | scoped locators; `submit` on a form locator or a click on its button |
| `%Fluffy.PhoenixTest.Session{}` | `%Fluffy.Session{}` |

### Locators

| 0.8 | 0.9 |
| --- | --- |
| `by_test_id(id, attribute: "data-owl")` | `test_id_attribute` in `config :playwright, :test`, or `by_css` |
| `filter(has_text: "Pro", exact: true)` | `filter(has: by_text("Pro", exact: true))`; a `has_text` regex isn't trimmed |
| PCRE-only regex (`\A`, `\z`, `(?i)`, `x`) | JavaScript syntax (`^`, `$`, `i`) or `Playwright.RegExp`; PCRE raises |
| `Fluffy.Locator.describe`, `new`, `append` | gone; `inspect/1` renders a locator |

### Playwright driver and `unwrap`

| 0.8 | 0.9 |
| --- | --- |
| `timeout:` on `evaluate`, `storage_state`, `cookies`, `clear_cookies` | gone, as in Playwright |
| `Fluffy.HTTPEvent`, `Fluffy.Dialog`, `Fluffy.Frame` | `Playwright.Request`, `Playwright.Response`, `Playwright.Dialog`, `Playwright.Frame` |
| `Fluffy.Playwright.Handle` in `unwrap/2` | `%Playwright.Page{}`; `unwrap_and_return/2` for a result |
| `evaluate(session, expr, is_function: true, arg: arg)` | `Fluffy.Playwright.evaluate(session, expr, arg)`; `null` is `:null` |
| `Fluffy.Playwright.add_cookies`, `cookies`, `clear_cookies` | `Fluffy.add_cookies`, ... on every driver; camelCase keys (`httpOnly:`) |
| `cookies(session, urls: urls)` | `cookies(session, urls)` |
| `storage_state(session)["cookies"]` | `storage_state(session).cookies` |
| `screenshot(session, path)` | `screenshot(session, path: path)`: returns the image, not the session, so split the pipe |
| `Fluffy.Download.read!`, `save_as!` | `read`, `save_as` |
| `unwrap` calling `Frame.press`, `Page.route`, `clock_install`, `add_init_script` | `Fluffy.press/4`, `Fluffy.Playwright.route/4`, `Fluffy.Playwright.Clock`, `Fluffy.Playwright.add_init_script/3` |
| `unwrap` calling `Frame.wait_for_function`, `"to.be.in.viewport"` | `Fluffy.Playwright.wait_for_function/3`, `session \|> assert(in_viewport(locator))` |
| `unwrap` evaluating `querySelector` for text or an attribute | `Fluffy.text_content/3`, `Fluffy.get_attribute/4` |
| `unwrap` for a position, mouse or bounding box | `click(..., position: %{x: 5, y: 5})`, `Fluffy.Playwright.Mouse`, `bounding_box/3` |

Other `unwrap` callbacks get a `%Playwright.Page{}`. Port their calls using Playwright's
[changelog](`e:playwright:changelog.md`).

### Errors, if you match on them

| 0.8 | 0.9 |
| --- | --- |
| `RuntimeError` on a failed navigation | `Fluffy.OperationError`; a crashed LiveView is its `Fluffy.LiveViewError` cause |
| `CapabilityError` `capability: :hover` (or `:press`, `:download_path`, `:browser_dialogs`) | a `Fluffy.Capability.matrix/0` id, with the call in `operation:`, e.g. `capability: :browser_pointer_typing, operation: :hover`; new `backend` field, `driver` can be `nil` |
| `go_back` on Phoenix: `capability: :pages` | `capability: :browser_history` |
| `browser:` or `browser_context:` on Phoenix, `conn:` on Playwright: `ArgumentError` | `Fluffy.CapabilityError` |
