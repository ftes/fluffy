"""Run a read-only OpenCode PR review and publish its validated verdict."""

import base64
import contextlib
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import urllib.request


BOT = "opencode-agent[bot]"
LEGACY_BOT = "claude[bot]"
REVIEW_BOTS = (BOT, LEGACY_BOT)
MAINTAINERS = ("OWNER", "MEMBER", "COLLABORATOR")
REPO = os.environ.get("GITHUB_REPOSITORY")
CONTEXT = Path("tmp/opencode")
TEXT_DIFF_ARGS = ("diff", "--no-ext-diff", "--no-textconv")
DIFF_ARGS = (*TEXT_DIFF_ARGS, "--binary")
READ_TOOLS = ("read", "glob", "grep")
SAFE_ENV = ("PATH", "HOME", "USER", "LANG", "LC_ALL", "TMPDIR")
DEFAULT_MODEL = "claude-agent/claude-opus-5-5"
PLAYWRIGHT_RELEASE_BRANCH = "opencode/playwright-ex-release-"
LEGACY_PLAYWRIGHT_BRANCH = "opencode/playwright-ex-pilot-"
NIGHTLY_BRANCH = "opencode/nightly-"
NIGHTLY_COMMIT_BODY = "Nightly improvement verified with mix check."
PLAYWRIGHT_MEMBERS = "test/support/playwright_members.ex"
PLAYWRIGHT_CLASSIFICATIONS = "test/support/playwright_classifications.json"
PLAYWRIGHT_MANUAL_REVIEW = "PlaywrightEx update or inventory changes require unprivileged CI and manual review."
PLAYWRIGHT_SETUP_INPUTS = {
    "mix.exs": r'^[ \t]*\{:playwright\b.*$',
    "mix.lock": r'^[ \t]*"playwright".*$',
    "mix.lock.oldest": r'^[ \t]*"playwright".*$',
    "integration/consumer/mix.lock": r'^[ \t]*"playwright".*$',
}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def capture(*args, raw=False, **kwargs):
    if raw:
        return subprocess.check_output(args, **kwargs)
    return subprocess.check_output(args, text=True, **kwargs).strip()


def git(*args, **kwargs):
    return capture("git", "-c", "core.hooksPath=/dev/null", *args, **kwargs)


def gh(*args, token=None, **kwargs):
    env = dict(os.environ, GH_REPO=REPO)
    if token is not None:
        env["GH_TOKEN"] = token
    return capture("gh", *args, env=env, **kwargs)


def api(path, *, token=None, payload=None, paginate=False, method="POST"):
    args = ["api", f"repos/{REPO}/{path}"]
    if paginate:
        args += ["--paginate", "--slurp"]
    if payload is not None:
        args += ["--method", method, "--input", "-"]
    data = json.loads(gh(*args, token=token, input=json.dumps(payload) if payload is not None else None))
    return [item for page in data for item in page] if paginate else data


@contextlib.contextmanager
def app_token():
    # Same exchange as the OpenCode GitHub App integration. Only the publisher gets the token.
    def exchange(url, bearer, method="GET"):
        # OpenCode's edge rejects urllib's default Python-urllib user agent.
        request = urllib.request.Request(url, method=method, headers={
            "Authorization": f"Bearer {bearer}",
            "User-Agent": "opencode",
        })
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)

    oidc = exchange(os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"] + "&audience=opencode-github-action",
                    os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"])["value"]
    token = exchange("https://api.opencode.ai/exchange_github_app_token", oidc, "POST")["token"]
    print(f"::add-mask::{token}", flush=True)
    try:
        yield token
    finally:
        gh("api", "--method", "DELETE", "/installation/token", "--silent", token=token)


def trusted(comment):
    user = comment.get("user") or {}
    if not user:
        return False
    if user.get("type") == "Bot":
        return user.get("login") in REVIEW_BOTS
    return comment["author_association"] in MAINTAINERS


def save(name, value):
    path = CONTEXT / name
    if isinstance(value, bytes):
        path.write_bytes(value)
    else:
        path.write_text(value if isinstance(value, str) else json.dumps(value, ensure_ascii=False))


def context(number, *, is_pr=True, item=None):
    if item is None:
        item = api(f"{'pulls' if is_pr else 'issues'}/{number}")
    # PR titles/descriptions and diffs are task data. The only discussion we collect is trusted.
    data = {key: item.get(key) for key in ("number", "title", "body", "state", "html_url")}
    paths = [f"issues/{number}/comments"]
    if is_pr:
        data.update(head=item["head"]["sha"], base=item["base"]["ref"], branch=item["head"]["ref"])
        paths += [f"pulls/{number}/reviews", f"pulls/{number}/comments"]
    data["discussion"] = [
        {key: comment.get(key) for key in ("id", "in_reply_to_id", "body", "path", "line",
                                          "state", "submitted_at", "created_at")}
        | {"author": comment["user"]["login"]}
        for path in paths for comment in api(path, paginate=True) if trusted(comment) and comment.get("body")
    ]
    save(f"{number}.json", data)
    return item


def local_pr(pr):
    head = pr["head"]
    return (head["repo"] is not None and head["repo"]["full_name"] == REPO
            and not head["ref"].startswith("renovate/"))


def permission(action, resource="*", effect="allow"):
    return {"action": action, "resource": resource, "effect": effect}


def config():
    rules = [permission("*", effect="deny"), *(permission(tool) for tool in READ_TOOLS)]
    for pattern in (".git", ".git/*", "*.env", "*.env.*"):
        rules.append(permission("read", pattern, "deny"))
    return {
        "share": "disabled",
        "formatter": False,
        "lsp": False,
        "snapshots": False,
        "permissions": rules,
        "policies": [permission(action, effect="deny") for action in ("plugin.use", "mcp.use", "skill.use")],
        "agents": {"ci": {"mode": "primary", "steps": 80}},
    }


def result_from_events(events, *, allow_tools=True):
    chunks = []
    finished = False
    for number, line in enumerate(events, 1):
        try:
            event = json.loads(line)
            kind = event["type"]
            if not isinstance(kind, str):
                raise TypeError
            if kind in ("text", "step_finish"):
                value = event["part"]["text" if kind == "text" else "reason"]
                if not isinstance(value, str):
                    raise TypeError
        except (ValueError, KeyError, TypeError, RecursionError):
            raise ValueError(f"OpenCode response [invalid_event_stream]: invalid record {number}") from None

        if kind == "error":
            error = event.get("error")
            label = error.get("type") if isinstance(error, dict) else None
            known = ("provider.auth", "provider.rate-limit", "provider.quota", "provider.content-filter",
                     "provider.transport", "provider.internal", "provider.invalid-output", "provider.timeout",
                     "permission.rejected", "tool.execution")
            raise ValueError(f"OpenCode response [upstream_error]: {label if label in known else 'unknown'}")
        if kind == "tool_use" and not allow_tools:
            raise ValueError("OpenCode response [unexpected_tool]: tools were disabled")
        if kind == "step_start":
            chunks = []
            finished = False
        if kind == "text":
            chunks.append(value)
        if kind == "step_finish":
            finished = value == "stop"
    check(finished, "OpenCode response [not_final]: OpenCode did not finish its final answer")
    final = "".join(chunks)
    check(final.strip(), "OpenCode response [empty_final]: the completed step returned no text")
    answer = final_object(final)
    check(isinstance(answer, dict), "OpenCode response [invalid_final_json]: expected one JSON object")
    return answer


def closes(text, start):
    """Whether the brace at start is balanced, so a failed candidate isn't a truncated answer."""
    depth, quoted, escaped = 0, False, False
    for char in text[start:]:
        if quoted:
            escaped, quoted = (False, quoted) if escaped else (char == "\\", char != '"')
        elif char == '"':
            quoted = True
        elif char in "{}":
            depth += 1 if char == "{" else -1
            if depth == 0:
                return True
    return False


def final_object(text):
    """The JSON object that ends the answer; Claude models may put a sentence or a fence before it."""
    text = re.sub(r"\s*```\s*$", "", text.strip())
    decoder = json.JSONDecoder()
    # The object must start the answer or a line, so a nested object can't stand in for a truncated one.
    for match in re.finditer(r"(?:^|(?<=\n))\{", text):
        try:
            value, end = decoder.raw_decode(text, match.start())
        except (ValueError, RecursionError):
            if not closes(text, match.start()):
                raise ValueError("OpenCode response [invalid_final_json]: expected one JSON object") from None
            continue
        if not text[end:].strip():
            check(isinstance(value, dict), "OpenCode response [invalid_final_json]: expected one JSON object")
            return value
    raise ValueError("OpenCode response [invalid_final_json]: expected one JSON object")


def model(*, claude_only=False):
    """vars.OPENCODE_MODEL, limited to the Claude subscription and OpenCode Go (as in ftes/ci).

    A job without OIDC passes claude_only: a Go model can't authenticate there, so it warns and
    uses the default."""
    name = os.environ.get("OPENCODE_MODEL", "") or DEFAULT_MODEL
    check(re.fullmatch(r"(?:claude-agent|opencode-go)/[A-Za-z0-9][A-Za-z0-9._-]*(?:#[A-Za-z0-9_-]+)?", name),
          "OPENCODE_MODEL must be claude-agent/<model>[#variant] or opencode-go/<model>[#variant]")
    if claude_only and not name.startswith("claude-agent/"):
        print(f"::warning::This job runs only Claude models; using {DEFAULT_MODEL} instead of {name}.")
        return DEFAULT_MODEL
    return name


def session_env(home, settings, name, *, base=SAFE_ENV):
    """An isolated OpenCode environment holding only the selected provider's credential."""
    env = {key: os.environ[key] for key in base if key in os.environ}
    env.update(
        XDG_CONFIG_HOME=f"{home}/config", XDG_DATA_HOME=f"{home}/data",
        XDG_CACHE_HOME=f"{home}/cache", XDG_STATE_HOME=f"{home}/state",
        OPENCODE_DISABLE_PROJECT_CONFIG="1", OPENCODE_CONFIG_PROJECT_DISABLE="1",
    )
    provider, model_id = name.partition("#")[0].split("/", 1)
    if provider == "opencode-go":
        check(os.environ.get("OPENCODE_API_KEY"), "OPENCODE_API_KEY is required for opencode-go models")
        env.update(OPENCODE_API_KEY=os.environ["OPENCODE_API_KEY"], OPENCODE_CONFIG_CONTENT=json.dumps(settings))
        return env
    check(os.environ.get("CLAUDE_CODE_OAUTH_TOKEN"), "CLAUDE_CODE_OAUTH_TOKEN is required for claude-agent models")
    settings = dict(settings, providers={"claude-agent": {"models": {model_id: {"name": model_id, "modelID": model_id}}}})
    env.update(HOME=f"{home}/home", CLAUDE_CONFIG_DIR=f"{home}/claude",
               CLAUDE_CODE_OAUTH_TOKEN=os.environ["CLAUDE_CODE_OAUTH_TOKEN"],
               OPENCODE_CONFIG_CONTENT=json.dumps(settings))
    Path(env["HOME"]).mkdir(exist_ok=True)
    subprocess.run(["opencode", "--standalone", "auth", "login", "claude-agent", "--method", "claude-login"],
                   cwd=home, env=env, stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    return env


def agent(prompt, shape, *, settings=None, tool_env=()):
    name = model()
    with tempfile.TemporaryDirectory() as tmp:
        env = session_env(tmp, settings if settings is not None else config(), name, base=(*SAFE_ENV, *tool_env))
        message = (
            f"{prompt}\n\n"
            "Do not publish anything. "
            "End with exactly one JSON object, without Markdown fences or prose, in this shape:\n"
            f"{shape}"
        )
        events_path = Path(tmp) / "events"
        with events_path.open("w") as events:
            run = subprocess.run(
                ["opencode", "--standalone", "run", "--archived", "--format", "json",
                 "--agent", "ci", "--model", name, message],
                env=env, stdout=events, check=False,
            )
        with events_path.open() as events:
            result = result_from_events(events)
        run.check_returncode()
        return result


def fields(value, *keys):
    check(type(value) is dict and value.keys() == set(keys), f"Expected fields: {', '.join(keys)}")


def text(value, limit):
    check(type(value) is str and len(value) <= limit and "\0" not in value and value.strip(), "Invalid output text")
    check(not re.search(r"<!--\s*(?:(?:claude|opencode)-review|opencode-command):", value),
          "Reserved review marker or command marker in output")
    return value.strip()


def patch_lines(patch):
    left = right = 0
    valid = set()
    for line in patch.split("\n"):
        if line.startswith("@@"):
            match = re.match(r"@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@", line)
            if match:
                left, right = map(int, match.groups())
        elif line.startswith("-"):
            valid.add(("LEFT", left))
            left += 1
        elif line.startswith("+"):
            valid.add(("RIGHT", right))
            right += 1
        elif line.startswith(" "):
            valid.add(("RIGHT", right))
            left += 1
            right += 1
    return valid


def snapshot(pr):
    return pr["head"]["sha"], pr["base"]["ref"], pr["base"]["sha"]


def ensure_commit(sha):
    try:
        git("cat-file", "-e", f"{sha}^{{commit}}")
    except subprocess.CalledProcessError:
        git("fetch", "--quiet", "--no-tags", "origin", sha, env=git_http_env(os.environ["GH_TOKEN"]))


def privileged_setup_allowed(trusted, head, branch):
    if branch.startswith((PLAYWRIGHT_RELEASE_BRANCH, LEGACY_PLAYWRIGHT_BRANCH)):
        return False
    check(all(re.fullmatch(r"[0-9a-f]{40}", sha) for sha in (trusted, head)), "Invalid setup commit")
    ensure_commit(head)
    # Compare to trusted default-branch history, even when the PR targets a stack
    # or the default branch has since moved. This inspects blobs, not candidate code.
    base = git("merge-base", trusted, head)
    for path, pattern in PLAYWRIGHT_SETUP_INPUTS.items():
        if any(not git("ls-tree", sha, "--", path).startswith("100644 blob ") for sha in (base, head)):
            return False
        default_entries = re.findall(pattern, git("show", f"{base}:{path}", raw=True).decode(), re.M)
        head_entries = re.findall(pattern, git("show", f"{head}:{path}", raw=True).decode(), re.M)
        if len(default_entries) != 1 or default_entries != head_entries:
            return False
    return not git("diff", "--name-only", "--no-renames", base, head, "--",
                   PLAYWRIGHT_MEMBERS, PLAYWRIGHT_CLASSIFICATIONS)


def snapshot_diff(pr):
    head, _, base = snapshot(pr)
    ensure_commit(base)
    ensure_commit(head)
    merge_base = git("merge-base", base, head)
    return merge_base, git(*DIFF_ARGS, merge_base, head, raw=True)


def reviewed_diff(marker):
    head, merge_base, _, _ = marker
    ensure_commit(head)
    ensure_commit(merge_base)
    return git(*DIFF_ARGS, merge_base, head, raw=True)


def review_marker(body):
    match = re.search(
        r"<!-- (?:claude|opencode)-review: ([0-9a-f]{40}) ([0-9a-f]{40})"
        r"(?: ([0-9a-f]{64}) ([0-9a-f]{40}))? -->\s*$", body or "",
    )
    return match.groups() if match else None


def previous_review(number):
    # New reviews carry the marker themselves; continue to recognize historical summary comments.
    items = api(f"issues/{number}/comments", paginate=True) + api(f"pulls/{number}/reviews", paginate=True)
    for item in sorted(items, key=lambda entry: entry.get("submitted_at") or entry.get("created_at") or "", reverse=True):
        if item.get("state") == "PENDING" or not item["user"]:
            continue
        if item["user"]["type"] == "Bot" and item["user"]["login"] in REVIEW_BOTS:
            marker = review_marker(item["body"])
            if marker:
                return marker, item.get("state") != "DISMISSED"
    return None, False


def active_review(pr, expected):
    user = pr["user"]
    return (local_pr(pr) and pr["state"] == "open" and not pr["draft"] and snapshot(pr) == expected
            and (user["type"] != "Bot" or user["login"] in REVIEW_BOTS))


def dismiss_review(number, review_id, token, message):
    path = f"pulls/{number}/reviews/{review_id}"
    if api(path)["state"] not in ("APPROVED", "CHANGES_REQUESTED"):
        return
    try:
        api(f"{path}/dismissals", token=token, method="PUT", payload={"message": message})
    except subprocess.CalledProcessError:
        if api(path)["state"] != "DISMISSED":  # GitHub may dismiss it concurrently.
            raise


STALE_VERDICT = "The PR snapshot changed. This verdict applies only to the previous snapshot."
REPLACED_VERDICT = "OpenCode approved the current snapshot. Existing review threads still need resolution."


def legacy_verdict(item):
    user = item["user"] or {}
    if user.get("type") != "Bot" or user.get("login") != LEGACY_BOT:
        return False
    body = (item["body"] or "").strip()
    if item["state"] == "APPROVED":
        return body == "Verdict: OK to merge."
    return item["state"] == "CHANGES_REQUESTED" and bool(re.fullmatch(
        r"Verdict: Issues found: \d+ blocking, \d+ non-blocking\.", body,
    ))


def last_retarget(number, ref):
    # Read the timeline when needed. A base edit on a draft has no review job of its own.
    event = json.loads(gh(
        "api", "graphql", "-f", f"owner={REPO.split('/')[0]}", "-f", f"name={REPO.split('/')[1]}",
        "-F", f"pr={number}", "-f",
        """query=query($owner: String!, $name: String!, $pr: Int!) {
          repository(owner: $owner, name: $name) { pullRequest(number: $pr) {
            timelineItems(last: 1, itemTypes: [BASE_REF_CHANGED_EVENT]) {
              nodes { ... on BaseRefChangedEvent { createdAt currentRefName } }
            }
          } }
        }""",
        "--jq", ".data.repository.pullRequest.timelineItems.nodes[0] // null",
    ))
    return event["createdAt"] if event and event["currentRefName"] == ref else None


def reconcile_reviews(number, token=None):
    pr = api(f"pulls/{number}")
    expected = snapshot(pr)
    if not active_review(pr, expected):
        return
    head, ref, base = expected
    target = hashlib.sha256(ref.encode()).hexdigest()
    items = api(f"pulls/{number}/reviews", paginate=True)
    stale = {}
    current_verdict = None
    current_diff = None
    # GitHub lists reviews chronologically; the last verdict for this diff wins.
    for item in items:
        user = item["user"] or {}
        if item["state"] not in ("APPROVED", "CHANGES_REQUESTED") or user.get("login") != BOT:
            continue
        marker = review_marker(item["body"])
        if marker and marker[2]:
            if (marker[0], *marker[2:]) == (head, target, base):
                current_verdict = item["state"]
                continue
            if marker[2:] == (target, base):
                try:
                    if current_diff is None:
                        current_diff = snapshot_diff(pr)[1]
                    if reviewed_diff(marker) == current_diff:
                        current_verdict = item["state"]
                        continue
                except subprocess.CalledProcessError:
                    print("Could not verify unchanged diff for the previous review.")
            stale[item["id"]] = STALE_VERDICT
    # Main's ruleset dismisses approvals when the diff changes. A retarget can keep
    # a legacy approval, whose verdict did not identify the base.
    legacy = [item for item in items if legacy_verdict(item)]
    legacy_approvals = [item for item in legacy if item["state"] == "APPROVED"]
    retargeted_at = last_retarget(number, ref) if legacy_approvals else None
    for item in legacy:
        if current_verdict == "APPROVED" and item["state"] == "CHANGES_REQUESTED":
            stale[item["id"]] = REPLACED_VERDICT
    for item in legacy_approvals:
        if retargeted_at and item.get("submitted_at") and retargeted_at >= item["submitted_at"]:
            stale[item["id"]] = STALE_VERDICT
    if stale:
        with (contextlib.nullcontext(token) if token else app_token()) as credential:
            if active_review(api(f"pulls/{number}"), expected):
                for review_id, message in stale.items():
                    dismiss_review(number, review_id, credential, message)


def snapshot_marker(expected, merge_base):
    head, ref, base = expected
    return head, merge_base, hashlib.sha256(ref.encode()).hexdigest(), base


def review_candidate_allowed(pr):
    head = pr["head"]
    allowed = privileged_setup_allowed(git("rev-parse", "HEAD"), head["sha"], head["ref"])
    if not allowed:
        print(PLAYWRIGHT_MANUAL_REVIEW)
    return allowed


def prepare_review(number, head, retargeted=False):
    pr = api(f"pulls/{number}")
    expected = snapshot(pr)
    if expected[0] != head or not active_review(pr, expected):
        return
    if not review_candidate_allowed(pr):
        return
    base, full = snapshot_diff(pr)
    marker = snapshot_marker(expected, base)
    previous, previous_active = previous_review(number)
    if previous_active and previous == marker:
        return
    if previous_active and not retargeted and previous[2:] == marker[2:]:
        try:
            if reviewed_diff(previous) == full:
                print("Same changes as the previous review; skipping.")
                return
        except subprocess.CalledProcessError:
            print("Could not verify unchanged diff for the previous review.")
    if not active_review(context(number), expected):
        return
    resolved = gh(
        "api", "graphql", "--paginate", "-f", f"owner={REPO.split('/')[0]}", "-f", f"name={REPO.split('/')[1]}",
        "-F", f"pr={number}", "-f",
        """query=query($owner: String!, $name: String!, $pr: Int!, $endCursor: String) {
          repository(owner: $owner, name: $name) { pullRequest(number: $pr) {
            reviewThreads(first: 100, after: $endCursor) {
              pageInfo { hasNextPage endCursor }
              nodes { isResolved path line originalLine comments(first: 1) { nodes { databaseId } } }
            }
          } }
        }""",
        "--jq", '.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved)',
    )
    save("resolved.jsonl", resolved)
    save("pr.diff", git(*TEXT_DIFF_ARGS, base, head, raw=True))
    return expected, base


def publish_review(number, expected, marker, result):
    pr = api(f"pulls/{number}")
    if not active_review(pr, expected):
        return
    if previous_review(number) == (marker, True):
        reconcile_reviews(number)
        return
    if not review_candidate_allowed(pr):
        return
    fields(result, "summary", "open_blocking", "open_non_blocking", "findings")
    summary = text(result["summary"], 12000)
    blocking, non_blocking = result["open_blocking"], result["open_non_blocking"]
    check(all(type(n) is int and 0 <= n <= 100 for n in (blocking, non_blocking)), "Invalid finding counts")
    findings = result["findings"]
    check(type(findings) is list and len(findings) <= 30, "Invalid findings array")
    patches = {item["filename"]: patch_lines(item.get("patch", ""))
               for item in api(f"pulls/{number}/files", paginate=True)}
    counts = {"blocking": 0, "non-blocking": 0}
    seen = set()
    comments = []
    for finding in findings:
        fields(finding, "path", "line", "side", "body")
        path, line, side = text(finding["path"], 4096), finding["line"], finding["side"]
        if finding["path"] in patches:
            path = finding["path"]
        check(type(line) is int and side in ("LEFT", "RIGHT") and (side, line) in patches.get(path, ()),
              "Finding does not refer to a commentable line of the current PR")
        check((path, line, side) not in seen, "Duplicate inline finding location")
        seen.add((path, line, side))
        body = text(finding["body"], 3000)
        match = re.match(r"(?:issue|suggestion|question|nitpick|todo|thought|note) \((blocking|non-blocking)\): \S", body)
        check(match, "Invalid Conventional Comments finding")
        counts[match[1]] += 1
        comments.append(dict(path=path, line=line, side=side, body=body))
    check(blocking >= counts["blocking"] and non_blocking >= counts["non-blocking"], "Inconsistent finding counts")
    verdict = ("OK to merge." if not non_blocking else f"OK to merge ({non_blocking} non-blocking suggestions).")
    if blocking:
        verdict = f"Issues found: {blocking} blocking, {non_blocking} non-blocking."
    with app_token() as token:
        current = api(f"pulls/{number}")
        if not active_review(current, expected) or current["head"]["ref"] != pr["head"]["ref"]:
            print("PR changed; discarding review.")
            return
        own_pr = pr["user"]["login"] == BOT
        event = "COMMENT" if own_pr else ("REQUEST_CHANGES" if blocking else "APPROVE")
        note = "\n\nNo approval or change request was submitted on the app's own PR." if own_pr else ""
        body = f"**Verdict: {verdict}**\n\n{summary}{note}\n\n<!-- opencode-review: {' '.join(marker)} -->"
        # GitHub persists the summary, inline comments, verdict and retry marker together.
        submitted = api(f"pulls/{number}/reviews", token=token, payload={
            "commit_id": expected[0], "event": event, "body": body, "comments": comments,
        })
        if not own_pr:
            if not active_review(api(f"pulls/{number}"), expected):
                dismiss_review(number, submitted["id"], token, STALE_VERDICT)
            elif event == "APPROVE":
                reconcile_reviews(number, token=token)


def git_http_env(token):
    auth = base64.b64encode(f"x-access-token:{token}".encode()).decode()
    print(f"::add-mask::{auth}", flush=True)
    return dict(os.environ, GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="http.https://github.com/.extraheader",
                GIT_CONFIG_VALUE_0=f"Authorization: Basic {auth}", GIT_TERMINAL_PROMPT="0")


def main(mode):
    if mode in ("setup-gate", "require-safe-setup"):
        allowed = privileged_setup_allowed(git("rev-parse", "HEAD"), os.environ["HEAD"], os.environ["HEAD_BRANCH"])
        if not allowed:
            print(PLAYWRIGHT_MANUAL_REVIEW)
        if mode == "require-safe-setup":
            check(allowed, "Candidate setup declined")
        elif allowed:
            with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
                print("allowed=true", file=stream)
        return
    check(mode == "reconcile-reviews", "Expected setup-gate, require-safe-setup or reconcile-reviews")
    reconcile_reviews(int(os.environ["NUMBER"]))


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except subprocess.CalledProcessError as error:
        # Command arguments may include credentials; don't log them.
        sys.exit(f"Command failed with exit code {error.returncode}")
    except (ValueError, KeyError) as error:
        sys.exit(str(error))
