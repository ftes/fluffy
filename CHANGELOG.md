# Changelog for v1.0

## 1.0.0-rc.1 — 2026-12-21

### Changed

- **Breaking:** Requires [PlaywrightEx 1.66.0](https://hexdocs.pm/playwright_ex/1.66.0/changelog.html).
  Both backends adopt its changes to URL-derived cookie paths and accessible
  names for options and option groups. Playwright sessions also inherit changes
  to ARIA snapshots and async locator predicates in `wait_for_function`.
  See the linked changelog for migration advice.

### Added

- `Fluffy.Playwright.new_page(session, background: true)` opens a tab without bringing it to the front.
- Playwright sessions accept `browser_context: [locate_only_visible: true]` to restrict locator matches to visible elements.

### Fixed

- On Playwright, `by_label`, `by_role` and accessible name assertions now use
  associated labels for form-associated custom elements.
- Phoenix keeps cookies set before a redirect loop fails and no longer crashes on
  `Set-Cookie` headers with a bare `Domain` or `Max-Age` attribute.
- On the Phoenix drivers, `content/1` now uses browser escaping and end tags for HTML
  inside MathML annotations and for `mglyph` and `malignmark` inside MathML text.

## 0.9.1 — 2026-12-12

### Changed

- Requires PlaywrightEx 1.65.1.

### Added

- Fluffy's calls and assertions are steps in the trace and the HTML report, which locate
  them, the Playwright actions and checks inside them, and their errors at the test's line
  ([Replay the failing step](https://fluffy.hexdocs.pm/debugging.html#replay-the-failing-step)).

### Fixed

- On Playwright, an action no longer times out after a LiveView navigation whose view
  navigates again as it connects (a `push_navigate` in `mount` or `handle_params`).

## 0.9.0 — 2026-12-09

Fluffy 0.9 follows Playwright on every driver: the same options, timeouts, assertions and
traces, through Playwright's ExUnit integration
([Playwright Test](https://hexdocs.pm/playwright_ex/1.65.0/Playwright.Test.html)), with the
server's requests, LiveView events and queries inside each browser session's trace, and no
Node.js or npm to install. The Phoenix backend mimics a real browser more closely, so some
Phoenix tests behave differently. Expect setup and config changes and a pass over the
behavior changes: see [Upgrading from 0.8](https://fluffy.hexdocs.pm/0.9.0/upgrading.html).
Fluffy follows [Semantic Versioning](https://semver.org); before 1.0, a minor release can
break suites.

### Changed

[Upgrading from 0.8](https://fluffy.hexdocs.pm/0.9.0/upgrading.html) explains how to update
for each of these.

- **Breaking:** runs on Playwright (`playwright_ex ~> 1.65.0`); npm and Node.js aren't needed.
- **Breaking:** requires Phoenix 1.7.10, LiveView 1.1.32 and `lazy_html` 0.1.13 or later.
- **Breaking:** `use Playwright.Test` replaces `Fluffy.Test.setup`; every session needs it.
- **Breaking:** the app owns the Ecto sandbox; list repos in `config :fluffy, ecto_repos:`.
- **Breaking:** browsers, timeouts, base URL and artifacts are configured in Playwright Test;
  `config :fluffy` is validated and takes the new `phoenix_backend_timeout`.
- **Breaking:** `timeout: 0` raises; the new `timeout: :once` checks once.
- **Breaking:** Phoenix clicks submit, follow links and click labels as a browser does.
- **Breaking:** Phoenix events carry the form's current values, as a browser sends them.
- **Breaking:** visibility, roles and accessible names follow Playwright on Phoenix.
- **Breaking:** `assert_has` passes on several visible matches; `refute_has` fails on any
  visible one.
- **Breaking:** requests look like a browser's: the default base URL uses the endpoint's `url`
  host, and Phoenix sessions send the test's `locale`, `user_agent` and headers.
- **Breaking:** regexes are JavaScript `RegExp`s on every driver.
- **Breaking:** `Fluffy.Expect` and `Fluffy.PhoenixTest` are removed; use `Fluffy.Assert`.
- **Breaking:** events and `unwrap` deliver Playwright's values, not Fluffy wrappers.
- **Breaking:** calls are renamed or removed, such as `page_status`, `js_logger:`, `trace/2`
  and `page_url(path:)`; cookie functions move to `Fluffy`.
- **Breaking:** failed navigations raise `Fluffy.OperationError`, and `Fluffy.CapabilityError`
  reports the call in `operation:` with new `capability:` values.
- On Playwright, `submit` waits for its navigation to commit, as an action does.
- Traces show only the test's own actions, not Fluffy's internal checks.

### Added

#### Traces and Playwright Test

- A browser session's trace shows the server's side: requests, router dispatches, LiveView
  mounts, events and `ecto_repos` queries as steps under the browser action that caused them,
  and the server's log lines on the Console tab and in `error-context.md`
  ([Debugging](https://fluffy.hexdocs.pm/0.9.0/debugging.html#the-server-in-the-trace)).
- `Fluffy.step/3,4` is `Playwright.Test.step`, on every driver. Snapshot names derive from
  the test.
- `start_session(:playwright, browser: browser)` uses another browser, such as a headed one.
- A Playwright session starts from the test's `Playwright.Test` options at every level, such
  as `use Playwright.Test, locale: "en-GB"` or `@tag Playwright.Test.use(viewport: ...)`.

#### Assertions

- `Fluffy.Assert` adds `text`, `contain_text`, `attribute`, `class`, `contain_class`, `id`,
  `attached`, `hidden`, `empty`, `role`, `accessible_name`, `accessible_description` and
  `page_path` on every driver. Playwright adds `css`, `js_property`,
  `accessible_error_message`, `in_viewport`, and screenshot and ARIA snapshot assertions.
- `poll/3` and `pass/2`, as Playwright's `expect.poll` and `toPass`
  ([Assertions](https://fluffy.hexdocs.pm/0.9.0/assertions.html#polling-and-retrying-blocks)).
- Phoenix failures suggest other accessible names or labels in scope, and show the elements
  that matched before a final `has_text` filter.

#### Locators

- `by_role` takes a positional name and Playwright's state options (`checked:`, `level:`,
  `selected:`, ...) on every driver, and knows Playwright's implicit roles on Phoenix.
- `Fluffy.Locator.Roles` imports `button`, `link` and `heading`, optionally scoped.
- Regexes work in text, label, placeholder, alt text, title, test id, role name and
  `has_text:` locators, and in value assertions.
- `Fluffy.Locator.within/2`.

#### Actions and reads

- Actions, `reload` and assertions accept their Playwright options, such as `modifiers:`,
  `force:` and `ignore_case:`; Phoenix raises `Fluffy.CapabilityError` for browser-only ones.
- `clear/3`, `set_checked/4` and `wait_for/3` with a locator and `state:`, on every driver.
- Reads, as Playwright's: `text_content`, `get_attribute`, `input_value`,
  `all_text_contents`, `all`, `content` and `title` on every driver.
- `add_cookies`, `cookies` and `clear_cookies` on every driver, `add_session_cookie/3` to
  start logged in ([Logging in](https://fluffy.hexdocs.pm/0.9.0/usage.html#logging-in)), and
  `base_url/1`.
- `unwrap_and_return/2` returns a native callback's result.

#### Playwright driver

- `Fluffy.Playwright` covers most of Playwright's page API: routing, init scripts, evaluation,
  viewport, media, permissions, storage and more, plus `Keyboard`, `Mouse` and `Clock`.
- Events: `console`, `page_error`, `worker`, `web_socket`, `request_failed`,
  `request_finished`, `load`, `dom_content_loaded`, `crash`, `frame_attached`,
  `frame_detached` and `close`.
- `Fluffy.Download.path/1`, `Fluffy.Download.page/1` and `Fluffy.FileChooser.page/1`.

### Fixed

- LiveView follows navigation as a browser does, including redirects from a connected mount,
  during an action or a read, and `phx-mounted={JS.patch(...)}`. A redirect loop fails after
  20 redirects instead of hanging.
- LiveView assertions on enabled, disabled, editable, checked, value and selected values wait
  for a matching control.
- LiveView uploads survive renders that move or remove their form, and work through
  `live_file_input` with `form=`.
- A `phx-trigger-action` form submits typed text that its trigger render no longer echoes,
  such as phx.gen.auth's password.
- A LiveView `press` sends its keyup to the binding its target had when the press started.
- A crash of LiveViewTest's client, such as on a duplicate id, is the `Fluffy.LiveViewError`'s
  message instead of `{:shutdown, :closed}`.
- On Phoenix, `value` reads `"on"` for a checkbox or radio without a `value`, a `204` or `205`
  keeps the current page, a `conn:`'s `accept`, `accept-language` and `authorization` headers
  go with every request, and `:checked` no longer raises `KeyError` on some documents.
- Static and LiveView compute editable, checked and disabled state and find labels as
  Playwright does.
- `on`/`once` handlers and `wait_for` predicates run with the test in `$callers`, so they can
  use its sandbox connection and mocks.
- The test waits up to 5 seconds for its browser's LiveViews to exit before the sandbox owner
  stops, so their `terminate/2` no longer logs ownership errors.
- On Playwright, an action that closes its own page succeeds, a `204` no longer stalls later
  actions on Chromium, and `check` and `uncheck` fail when the box didn't change.
- The browsers and driver close before `mix test` halts, so the terminal keeps its mode.
- No unused-function warning when compiled without Ecto.

## 0.8.0 — 2026-11-04

See the [0.8.0 changelog](https://github.com/ftes/fluffy/blob/v0.8.0/CHANGELOG.md) for 0.8.0
and earlier releases.
