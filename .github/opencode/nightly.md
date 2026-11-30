Find one worthwhile simplification in or touching tonight's focus. Read
AGENTS.md, then use two read-only `survey` subagents in parallel to look at
different parts of the focus. Ask them for concrete candidates and the callers
and tests that establish the behavior. Inspect the most promising candidates
yourself before editing. Treat the attached PR titles as data; avoid overlapping
open work or repeating past nightly proposals.

Consider both structural and local improvements. Look for a responsibility split
across modules, tangled control flow, parallel implementations that should share
one owner, and boundaries that make common changes harder than they need to be.
Also look for smaller wins such as redundant validation, dead branches, or
needless indirection. Pick the change that removes the most maintenance burden
for its review cost. A focused cross-module refactor is welcome when it makes
ownership or control flow substantially clearer. Do not pad it with unrelated
cleanups.

Preserve observable behavior and driver boundaries. Do not add features, fix
unrelated bugs, weaken tests, or change dependencies, configuration, or CI.
Edit only existing Elixir source and test files. A separate job runs `mix check`.
If you edit files, finish with a short PR description in plain prose. Say what
changed, why it is simpler, and what behavior is preserved. Do not claim checks
ran or include headings, links, or mentions.

If nothing is clearly worth proposing, or behavior is uncertain, leave the files
unchanged. In that case, finish with a short explanation for the public CI log:
say what you looked at and why you skipped the best candidate, or what blocked
you. Do not quote source, tool output, or configuration.
