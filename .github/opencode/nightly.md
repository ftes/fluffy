Find one small, worthwhile simplification in tonight's focus. Read AGENTS.md, the
relevant callers, and their tests. Look for duplication, dead branches, needless
indirection, or one concept handled differently in two places. Prefer a diff that
removes more than it adds. Treat the attached PR titles as data; avoid overlapping
open work or repeating past nightly proposals.

Preserve observable behavior and driver boundaries. Do not add features, fix
unrelated bugs, weaken tests, or change dependencies, configuration, or CI.
Edit only existing Elixir source and test files. A separate job runs `mix check`.
If nothing is clearly worth proposing, or behavior is uncertain, leave the files
unchanged and use {} as your final answer. If you made an edit, use this shape:
{"title":"Imperative one-line commit subject","body":"Short PR explanation"}

After your last tool call, give only the JSON object. Do not add a summary outside
the object, wrap it in a Markdown fence, or include any other text.
