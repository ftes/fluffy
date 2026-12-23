# Debugging and native access

Start with the failure message. If the sequence of actions matters, open the
test trace. The examples use the setup from [Your first test](usage.md#your-first-test).

## Operation failures and browser diagnostics

**Did the assertion fail?** `ExUnit.AssertionError` tells you which condition
the page missed. On Playwright, read the received values, timeout and call log:
these describe the check when it ran, without reconstructing a later DOM.
On Phoenix, a failed `visible` assertion tells you whether the locator matched
nothing or matched a hidden element. `attached` checks for a match regardless
of visibility: a failure reports a missing element or, when you expected no match,
shows the element that matched. If a named role locator matched nothing,
look for other accessible names for that role in the locator’s scope.

**Did the action fail?** `Fluffy.OperationError` records the operation, backend,
driver, locator (or file chooser), and underlying `cause`:

- On Playwright, a native exception such as `Playwright.TimeoutError` carries
  the call log. On Phoenix, strictness and actionability errors identify the
  matching candidates or structural reason; `Fluffy.LiveViewError` means the
  view exited. LiveView reports the final failure after its retries. If a single-target
  Phoenix action finds no match for a named role, the error can suggest other
  accessible names when elements with that role exist in scope.
  For `by_label`, look for other labels in scope or a matching `<label>` with
  no associated control.
- If a click found its target but the navigation failed, the navigation error
  has `locator: nil`, just as for `visit` or `reload`. Fluffy supplies a reason
  for failures it detects, such as too many redirects or a view that never connected.

The same error wrapper covers file selection, `submit`, browser history and
clock operations, and Playwright page handling around `unwrap`. The callback's
own errors, invalid arguments, unsupported capabilities and programming errors
pass through.

When a Phoenix action finds no match for a locator ending in `filter(has_text: ...)`,
look for **Matches before filter**. It shows up to five elements that matched the
preceding locator in the same scope. If that locator also matched nothing, the
section is omitted.

### Replay the failing step

Tag the test to record a trace. Name the sequence you want to find in the viewer:

```elixir
@tag Playwright.Test.use(trace: :on)
test "brews Polyjuice" do
  start_session(:playwright)
  |> visit("/potions/polyjuice")
  |> step("Brew Polyjuice Potion", fn session ->
    session
    |> fill(by_label("Boomslang skin"), "3")
    |> click(button("Brew"))
  end)
  |> assert_has(by_text("Polyjuice Potion is ready"))
end
```

Read `test-results/<test>/error-context.md` for the failure, source and, when available,
the page's ARIA snapshot and [server log](#the-server-in-the-trace). Open the trace with
`mix playwright.cli show-trace test-results/<test>/trace.zip` or
[inspect it in the terminal](https://hexdocs.pm/playwright_ex/debugging-and-ci.html#traces).
One trace covers every page of every session in the test. Steps nest and link to source on all
drivers; a Phoenix-only trace contains steps but no browser pages. To keep
traces only for failures, configure `trace: :retain_on_failure`
([CI](installation.md#ci)).

Each Fluffy call that acts on, reads or waits for the page, and each assertion, is a step
titled after the call, such as `click by_role(:button, name: "Brew")`. Calls that set up the
session or its browser context, wait for events or hand you native values (`unwrap/2`,
`assert_event/3`) aren't. The trace and the HTML report locate each step, the Playwright
actions and checks inside it, and its error at the first frame outside Fluffy: the test's
line, or the code that raised. ExUnit's stacktrace keeps every frame, Fluffy's too. Titles
show the values you type, as Playwright's do, so mind that before sharing a trace.

### The server in the trace

A Playwright session's trace also shows what the app did for the test. Its requests, router
dispatches, LiveView mounts, `handle_params`, events and live component events, and the queries
of `config :fluffy, ecto_repos:`, are steps under the browser action that caused them: the
Howler's `handle_event "open"` under the click on "Open the Howler", its queries under that. A
step that raised or answered with a 5xx is marked failed. The log lines of those request and
LiveView processes, and of the processes they start (`assign_async`, `Task`s), are on the
Console tab, and under `# Server log` in a failed test's `error-context.md`.

It needs the [Ecto sandbox](installation.md#ecto-sandbox) setup and nothing more: Fluffy finds
each request's and LiveView's test from the sandbox metadata the browser sends. The log lines are
those your `Logger` level lets through, `:warning` in Phoenix's `config/test.exs`. To see more
in traces without more console output:

```elixir
# config/test.exs
config :logger, level: :info
config :logger, :default_handler, level: :warning
```

Phoenix sessions' requests and LiveViews run in the test's process and are not part of it.

### Inspect the current page

On Playwright, check the accessible names and states in the part of the page
you're debugging. Omit the locator for the whole page:

```elixir
IO.puts(Fluffy.Playwright.aria_snapshot(session, by_role(:dialog)))
```

To try this at a breakpoint, follow Playwright's
[IEx and Inspector instructions](https://hexdocs.pm/playwright_ex/debugging-and-ci.html#watching-it-run).
Put `IEx.pry()` where `session` is bound. To pause a headed browser in the Inspector
from a pipeline, insert `|> Fluffy.unwrap(&Playwright.Page.pause!/1)`.

For a layout problem, capture the rendered browser page. `screenshot/2` returns
the PNG bytes; `path:` also saves them:

```elixir
Fluffy.Playwright.screenshot(session, path: "tmp/screenshots/polyjuice.png", full_page: true)
```

`Fluffy.open_browser/1` opens an HTML snapshot of the active page in your default
browser and returns the session, on every driver. Scripts are removed, and browser
state such as unsaved input values is not captured:

```elixir
session
|> visit("/chamber")
|> open_browser()
```

See [CI](installation.md#ci) to keep traces, screenshots and videos from failures,
or [Troubleshooting](installation.md#troubleshooting) to log browser output. See [Advanced events and pages](advanced-events.md)
for downloads, popups, dialogs, and network events.

## From a bug report to a regression test

Use [Playwright's CLI](https://hexdocs.pm/playwright_ex/debugging-and-ci.html#explore-a-bug-report) to try
the reported steps against the running app. If you need an existing login, follow
[Automating your existing browser](https://hexdocs.pm/playwright_ex/existing-browser.html).

`start_session(:playwright, ...)` creates a fresh context even with `browser:`, so your
browser login doesn't carry over. Recreate the data and login with test fixtures.
Start with the Phoenix backend if it
can reproduce the bug. Use Playwright when the failure depends on JavaScript, layout
or browser events. For example, if clicking “Brew” does nothing after editing a field,
assert the potion appears and check [which events the click triggered](#the-server-in-the-trace).
Confirm the test fails for the reported reason before fixing the app, then rerun it.

## Native escape hatch

When a test needs an operation Fluffy doesn't expose, use `Fluffy.unwrap/2` to
perform it and continue the pipeline. For example, trigger a LiveView hook and
assert on what the student sees:

```elixir
session
|> unwrap(fn %Phoenix.LiveViewTest.View{} = view ->
  Phoenix.LiveViewTest.render_hook(view, "open-chamber", %{"phrase" => "open"})
end)
|> assert_has(by_text("Chamber opened"))
```

To read a native value, use `Fluffy.unwrap_and_return/2`:

```elixir
html = unwrap_and_return(session, &Phoenix.LiveViewTest.render/1)
assert html =~ "Chamber opened"
```

The active driver determines what the callback receives and how to continue:

- **Static:** the callback receives a `%Plug.Conn{}`. Return the updated conn
  from `unwrap` to keep changes. `unwrap_and_return` can return any value and
  leaves the session's conn alone.
- **LiveView:** the callback receives a `%Phoenix.LiveViewTest.View{}`. Both
  helpers reconcile the original view, including redirects. Leave `assert_patch`
  and `assert_redirect` notifications for Fluffy; assert the resulting page or URL
  afterwards.
- **Playwright:** the callback receives a `%Playwright.Page{}`. Both helpers
  keep tracking that page after navigation. Use bang functions when failure
  should stop the test. Callback exceptions, throws and exits propagate on every driver.

Reach the context and frame with `Playwright.Page.context/1` and
`Playwright.Page.main_frame/1`. Fluffy adopts a natively navigated document
before the next action. Do not close the page or
context natively; use the [event and page APIs](advanced-events.md) for lifecycle
operations and registrations that must precede an action. To act on a page you got
natively, pass it to `Fluffy.Playwright.page/2`, then `Fluffy.Playwright.switch_page/2`.

`Fluffy.Playwright.unwrap/3` passes the `%Playwright.Locator{}` for a Fluffy
locator instead, resolved in the active page and through its frame locators, with
the same navigation handling. `Fluffy.Playwright.unwrap_and_return/3` returns the
callback's result instead:

```elixir
html = Fluffy.Playwright.unwrap_and_return(session, by_css("#prophecy"), &Playwright.Locator.inner_html!/1)
assert html =~ "<em>Lumos</em>"
```

A `Fluffy.Download` and `Fluffy.FileChooser` keep their Playwright counterpart private;
`Fluffy.unwrap_and_return/2` on them reaches it for members Fluffy does not wrap. Other
events and route handlers get Playwright's values themselves. Phoenix downloads have none
and raise `Fluffy.CapabilityError`. See
[Playwright coverage](capabilities.md#playwright-coverage) for which native
calls are safe.
