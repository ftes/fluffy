# Developing Fluffy

The project pins the current local-development toolchain in `.tool-versions`.
Fluffy's compatibility floor is Elixir 1.18 on OTP 27 with Phoenix 1.7.10 and LiveView
1.1.32 (`.tool-versions.oldest` and `mix.lock.oldest`, which CI's oldest lane uses);
development also requires PostgreSQL. From a clean checkout:

```bash
mix setup
mix test
```

`mix.lock.oldest` locks every direct runtime dependency at its floor, the lowest version its
requirement in `mix.exs` accepts, which `DependencyFloorsTest` checks. To move one, copy
`.tool-versions.oldest` to `.tool-versions` and `mix.lock.oldest` to `mix.lock`, require
exactly the new floor, run `mix deps.update <dep>`, restore the requirement, and keep the
lock as `mix.lock.oldest` once `mix deps.get --check-locked` accepts it from an empty `deps/`,
as CI checks it. Then restore `.tool-versions` and `mix.lock`.
Renovate never updates `mix.lock.oldest`. When `mix.exs` no longer accepts what it locks (a raised
floor, or a dev dependency's new major), CI's oldest lane fails at its deps task
(`deps-oldest`), whose `mix deps.get` changes the lock; update the lock as above.

`mix setup` installs Chromium and fetches Playwright's source, for reference, into
`tmp/playwright-<version>`. To run the suite on Firefox or WebKit, install it with
`mix playwright.install firefox` (or `webkit`) and set `FLUFFY_BROWSER=firefox`.

Upstream Playwright's behavior is the reference for Fluffy's, and Phoenix LiveView's the
secondary one for the Phoenix drivers; see `AGENTS.md`.

The layers of the code, and where a new feature belongs, are in [Architecture](AGENTS.md#architecture).

Run the local gate, the same checks CI runs (Styler-backed formatting, warnings-as-errors
compilation, the usage rules check, strict Credo, the docs build and Dialyzer), then the test
suite, with:

```bash
mix check
```

`mix lint` runs the checks without the tests. Rules for compatibility code and the changelog are
in `AGENTS.md`.

CI runs on [RWX](https://www.rwx.com) (`.rwx/ci.yml`), on PRs, on `main`, nightly and for
releases; its run also previews the PR's docs at `https://fluffy-docs-pr-<number>--ftes.rwx.run`.
It doesn't run on draft PRs, except the bots' own, and below the top of a stack its run skips
every task that needs the code, the preview too (unless the GitHub API can't say where the PR is).
RWX tests the PR's head, not its merge with `main`. GitHub Actions (`.github/workflows/ci.yml`)
only releases.

A fork's PR runs on RWX only with "Enable runs on forks" on in its settings for this repo. A
maintainer then starts each run by hand, after looking at the changes, and again after each push.
The logs need access to the RWX organization, so a maintainer posts the failures. `mix check` runs
the same checks locally.

## Differential fuzzing

On Chromium, `mix test` (including `mix check` and PR CI) replays each target's
declared seeds and any locally saved failures. Run `mix test --only fuzz` for just
that replay. ExFuzz is a test dependency with a prebuilt native engine for macOS
and Linux on x86-64 and ARM64.

Generate new inputs manually:

```bash
mix fuzz.all
mix fuzz.all locator interaction --max-time 60000
```

Run all targets before a release or after upgrading LazyHTML or PlaywrightEx. The budget is
in milliseconds **per target**, five minutes each by default (about 20 minutes total).
For a port or behavior change, pass the names of the affected targets to run them in order:

- `page` compares `title/1` and `content/1` with Chromium.
- `form` compares Phoenix's initial ordered string entries with Chromium's
  `FormData(form, submitter)`, including duplicate names and values, before HTTP encoding.
- `locator` compares ordered element IDs on Static and Playwright for scoped role, label
  and text queries, including hidden and disabled controls and overlapping `aria-labelledby` references.
- `interaction` compares current values, checked state, selections and ordered form
  entries after up to six actions on both drivers.

ExFuzz saves failures under `tmp/fuzz/corpus`, outside version control.
Reduce a mismatch to a readable example in `test/conformance/`.
Spell out the expected result for every driver, using an actual HTTP submission for
form entry regressions.

## Updating PlaywrightEx

**PlaywrightEx Release Update** checks Hex daily at 04:37 UTC. Maintainers can also run it on
the default branch from Actions, optionally selecting an exact release. Only a newer release
gets a draft PR from `opencode/playwright-ex-release-<version>`, after `mix check` passes.
The workflow summary lists API and documentation recommendations and proposed release notes even if verification
blocks the draft. Review new functions and options against the wrappers, including passthroughs.
For options outside the native tables, update `PlaywrightMembers.other_options/0` with the exact
keys and explain any omissions. Check inherited driver changes against the PlaywrightEx changelog,
including breaking changes and their migration steps, before marking the PR ready.
The updater replays seeds through `mix check`.
On the updated branch, run [differential fuzzing](#differential-fuzzing) locally with the
new Chromium version and record the results on the PR.

The updater skips releases with an existing update branch or any previous update PR, even a
closed one. If publication stops after the push, inspect the branch and open the draft manually;
reruns do not recover or replace it.

To prepare the requirement, lockfiles, usage rules and release notes locally, run
`elixir dev/playwright_release.exs prepare <version>`.

## Terms

In docs, a *backend* is what `start_session` picks, Phoenix or Playwright; a *driver* runs a
page: Static and LiveView (the Phoenix drivers) or Playwright. What only a browser can do is
*Playwright only*, as ex_doc's annotation says.

Use Fluffy's `assert` and `refute` terminology for assertions. Use Playwright's matcher
names when referring to the upstream API.

## Reviewing

Besides correctness, review a change for simplicity, consistency and scope. This applies to
human and agent reviews alike.

- Prefer simplicity over deduplication. Share a rule when its implementations must change
  together. Keep similar code separate when it expresses different driver responsibilities
  or makes control flow easier to follow.
- Follow how the codebase already does the same thing. A new pattern needs a reason.
- A PR fixes its issue. Edge cases and gaps that predate it are follow-ups: note them
  instead of adding code for them in the PR.

## Nightly improvements

The nightly looks for concrete maintenance problems, using recent changes as leads. It
normally skips. If a fresh reviewer prefers the refactor and `mix check` passes, it can open
one PR ready for automated review and normal CI. Maintainers decide whether
to merge or close it; the nightly waits while its previous PR is open.
Maintainers can also run `gh workflow run opencode-nightly.yml --ref main`.

## Asking the agent

Maintainers can use `/agent` followed by a request in an issue, PR comment, or review.
The command works on pull requests from this repository.

## Releasing

Run [differential fuzzing](#differential-fuzzing) locally on the release candidate first.
The release workflow does not run `mix fuzz.all`.

Releases run from a checkout of [ftes/ci](https://github.com/ftes/ci), with `gh` logged in as a
repo admin (to push `main` past its ruleset and create the tag) and `jj` and `elixir` on the PATH:

```sh
# Makes both commits in a clone and prints them; pushes nothing.
release/release.exs fluffy --dry-run <version>
release/release.exs fluffy <version>
```

It clones this repo into a temporary directory, commits "Release <version>" and "Start the next
release", pushes `main` and tags the first commit. The tag runs `.github/workflows/ci.yml`: its
`release-tests` job runs the tagged commit's tests on RWX, dispatched with the `RWX_RELEASE_TOKEN`
secret of the `release-tests` environment (limited to `v*` tags). Once they passed, its publish job
stages the release on Hex. Approve it on hex.pm; the job then creates the GitHub release.

- RWX outage, or the job lost its connection to RWX: rerun the failed job later
  (`gh run rerun <run-id> --failed`). RWX reuses the tasks that passed on that commit.
- RWX stays down: publish by hand, only if `release-tests` failed or hangs. If it passed, the
  workflow publishes.
  1. No CI tests the tagged commit then. Check that `RWX: ci.yml (push)` is green on the "Start the
     next release" commit after it, which `main`'s push ran and which should differ from the tag only in
     the version and the changelog (`git diff <tag> <commit>`), and that `mix check` passes on the tag.
  2. Stop the workflow, whose publish job starts once `release-tests` passes too: if the run isn't
     completed, `gh run cancel <run-id>`, until `gh run view <run-id> --json status,conclusion` says
     `completed`. Don't rerun it afterwards.
  3. Only then check what the publish job would: the tag is on `main` and matches `@version`. Check
     that hex.pm has no live or staged release of the version, too.
  4. As an owner of the Hex package, from a clean checkout of the tag: `mix local.hex --force`
     (`--wait` needs a recent Hex), `mix deps.get`, `mix hex.publish --wait`.
  5. Once the release is live, create the GitHub release:
     `gh release create v<version> --verify-tag --title "Fluffy <version>" --notes-file <file>`
     (the version's CHANGELOG.md section; `--prerelease` for a release candidate).

`## Unreleased` gathers every change since the last final release, across the release candidates.
For a final release, drop the entries that only matter to release-candidate users (fixes for bugs
an RC introduced, changes to APIs first shipped in an RC); the script refuses `RC only:` entries.
The publish job copies the release's section verbatim into the GitHub release notes.
`release/release.exs` lists the conventions it relies on.
