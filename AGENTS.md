# Fluffy repository instructions

Phoenix feature tests: one Playwright-shaped API over three drivers (Static, LiveView,
Playwright).

Treat observable public behavior as the contract. Keep driver-specific
boundaries explicit and cover behavior changes with focused conformance tests.

Upstream Playwright is the reference. Fluffy is modeled on Playwright and adds only what Phoenix
LiveView needs (waiting for LiveViews to connect, following their navigations, form state). The
exceptions are `Fluffy.submit/3` for suites coming from PhoenixTest and `Fluffy.Locator.Roles`,
only `button`, `link` and `heading`, with optional locator or frame scope; don't grow them into
a second API. `Fluffy.Assert` is the assertion API. Before adding a timeout budget, retry, extra check
or browser workaround, check what Playwright does and match it; the pinned source is in
`tmp/playwright-<version>` (`mix setup` or `mix fluffy.playwright_source` fetches it) and dependency
code in `deps/`, both gitignored, so Grep needs their path. Don't work around Playwright, its Elixir
client or browser bugs (upstream `fixme` tests mark the known ones); let Playwright's behavior show
through. Only as a last resort, when LiveView support can't work without it, add a workaround, and
say why in a comment. Build Playwright selectors through the Elixir client (its
`Frame`/`Locator`/`FrameLocator` API, `Isomorphic.LocatorUtils` and `SelectorParser`); don't write
selector strings in Fluffy, since `internal:*` engine syntax changes between Playwright versions.
Timeouts: `:once` checks once, `:infinity` means no limit and `0`, which checks once in Elixir
but means no limit in Playwright, raises; `Fluffy.Deadline.playwright/1` maps `:once` to 1ms.

Phoenix upstream is the secondary reference, for the Phoenix drivers. Playwright decides what
behavior is correct; LiveView's client JS and `Phoenix.LiveViewTest` decide how the Phoenix drivers
get there. Build on LiveViewTest rather than reimplementing it. Work around its limitations when a
test would see the browser behave differently, matching the browser and mirroring LiveView's JS.
A difference may stay when it's an edge case most users won't hit, or when closing it is very
complicated; document the differences you leave. Ask the maintainer before building a complex
workaround.

Run `mix check` before handing off code changes. It runs what CI's lint task runs (formatting,
warnings-as-errors compilation, the usage rules check, Credo, the docs build, Dialyzer) and the
test suite. When reviewing a change or fixing review findings, follow
[Reviewing](CONTRIBUTING.md#reviewing).

A change users can see gets an entry under `## Unreleased` in `CHANGELOG.md`, relative to the
last final release. For a change that can break a suite, start a `### Changed` bullet with
**Breaking:** and say what to update in the same bullet. The section becomes the GitHub
release notes, so use absolute HexDocs links. Refactors, tests, docs fixes and CI changes get no entry.

For inherited changes, including ones Phoenix adopts for parity, link the dependency's
versioned changelog for details and migration steps. Group breaking changes in one bullet
with the dependency requirement. Name the affected Fluffy APIs and drivers and explain any
extra action Fluffy users must take. Document Fluffy's own features and fixes directly.

When a breaking major or minor release needs several coordinated steps, put them in
`### Upgrading from X.Y` at the start of that release's changelog section. Cover only the
transition from the previous release line (for example, 0.9 to 0.10). Keep the individual
breaking bullets short and avoid repeating the steps. Reserve a separate, version-specific
guide for a long migration. Leave earlier guides such as `docs/upgrading.md` (from 0.8)
focused on their original transition.

- `mix setup` installs deps, builds test assets and installs Chromium. Tests need PostgreSQL
  (`FLUFFY_DB_*` overrides the defaults in `config/test.exs`); `FLUFFY_BROWSER` picks
  firefox or webkit.
- Tests in `test/conformance/` run the same behavior against several drivers, listed by the
  sets in `Fluffy.Support.Drivers`. The matrix in `docs/capabilities.md` is rendered from
  `Fluffy.Capability`, and a test keeps them in sync.
- `mix check` replays [differential fuzzing](CONTRIBUTING.md#differential-fuzzing)
  seeds on Chromium. Generating new inputs is manual.
  When porting Playwright behavior, run the affected targets (`mix fuzz.all locator`,
  for example). Run all targets with `mix fuzz.all` before releases and after upgrading
  LazyHTML or PlaywrightEx (`playwright_ex`), including when reviewing a bot bump.
  Report what ran or why it was skipped. Promote failures to conformance tests.
- Docs, doc examples and test fixtures follow the Fluffy / Harry Potter theme; keep new examples on theme.
- `.agents/skills` (linked from `.claude/skills`) is generated: after updating deps run
  `mix usage_rules.sync --yes`; `mix check` fails when it's stale. On Renovate's PRs a workflow
  commits it. The `phoenix` skill's rules are written for applications, so in this library
  they mainly apply to the fixtures under `test/`.
- The compatibility floor is Elixir 1.18 on OTP 27 (`.tool-versions.oldest`) with Phoenix 1.7.10
  and LiveView 1.1.32, and every direct runtime dependency at its floor (`mix.lock.oldest`), which CI's
  oldest lane runs. Move a floor in `mix.exs` and `mix.lock.oldest` together; a test checks
  they match. A test that needs a newer dependency takes `@tag requires(app: requirement)`.
- `.rwx/ci.yml` is CI, on RWX; `.github/workflows/ci.yml` only releases. With access to the RWX
  org: `rwx lint .rwx/ci.yml`, and `rwx run .rwx/ci.yml` runs it without pushing: it sends the
  local commits and edits that aren't on the remote, from a jj workspace too (RWX CLI 3.27 and
  later). Each run previews the docs at `https://fluffy-docs-pr-<number>--ftes.rwx.run`
  (`fluffy-docs-main`, `fluffy-docs-release`, `fluffy-docs-cli` for main, releases and `rwx run`).
  Draft PRs get no run, except the bots' own (the PlaywrightEx updater's and the
  nightly's), and below the top of a stack the run skips every task that needs the code, the
  preview too (unless the GitHub API lookup fails; then it runs them).

## Architecture

Five layers, and calls go down only:

1. Public API: `Fluffy`, `Fluffy.Playwright` (and its `Clock`, `Keyboard`, `Mouse`),
   `Fluffy.Locator`, `Fluffy.Assert`.
2. Dispatch: `Fluffy.Backend` starts sessions and runs each operation on the active page's driver.
3. Backends own requests, navigation and history: `Fluffy.Backend.Phoenix.*` (HTTP, cookie jar,
   redirects) and `Fluffy.Backend.Playwright.*` (browser context, pages, events).
4. Drivers, one per kind of page, own actions and assertions on the current document. Live and
   Playwright build and adopt their page state (`Driver.Live.mount/3`,
   `Driver.Playwright.adopt_navigated_document/2`); Static and NoDocument state is a plain struct
   the Phoenix backend fills:
   `Fluffy.Driver.Static`, `Fluffy.Driver.Live.*`, `Fluffy.Driver.NoDocument` and
   `Fluffy.Driver.Playwright.*`. `Fluffy.Driver.Phoenix.*` is what Static and Live share (the
   in-process DOM, forms, HTML semantics). Each compiles a `Fluffy.Locator` in its own
   `Driver.Phoenix.Locator` or `Driver.Playwright.Locator`.
5. Native: `Phoenix.LiveViewTest` and PlaywrightEx.

`Fluffy.Session`, `Fluffy.SessionRuntime`, `Fluffy.Internal.*`, `Fluffy.Options` and the timeout
modules serve every layer. A driver reports a navigation it starts by returning
`{:navigate, session, navigation}`, or `{:navigate, session, navigation, continuation}` to carry
on once it lands (`Fluffy.Driver.Contract`), never by calling up; `Fluffy.Backend.driver/3` has
the backend perform it. The one driver → backend call is `Fluffy.Session.commit_page/5`, which
records a page through the backend's pure `commit_page` callback; drivers otherwise only read the
backend's context (`Fluffy.Session.context/1`). A new
action or assertion belongs in the drivers; a Playwright-only one that is a single PlaywrightEx
call is a `Fluffy.Playwright.__call__/7` call with its entry in
`Fluffy.Options.playwright_actions/0`; requesting or navigating to a page belongs in its backend.
