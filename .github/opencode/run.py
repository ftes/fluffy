"""Utilities for Fluffy's OpenCode commands and Playwright release updates."""

import base64
import contextlib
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
DIFF_ARGS = ("diff", "--no-ext-diff", "--no-textconv", "--binary")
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


def agent(prompt, schema, *, settings=None, tool_env=()):
    import structured_output

    name = model()
    settings = structured_output.configure(settings if settings is not None else config(), schema)
    with tempfile.TemporaryDirectory() as tmp:
        env = session_env(tmp, settings, name, base=(*SAFE_ENV, *tool_env))
        message = f"{prompt}\n\nDo not publish anything. {structured_output.INSTRUCTIONS}"
        events_path = Path(tmp) / "events"
        with events_path.open("w") as events:
            run = subprocess.run(
                ["opencode", "--standalone", "run", "--archived", "--format", "json",
                 "--agent", "ci", "--model", name, message],
                env=env, stdout=events, check=False,
            )
        with events_path.open() as events:
            result = structured_output.result_from_events(events)
        run.check_returncode()
        return result


def fields(value, *keys):
    check(type(value) is dict and value.keys() == set(keys), f"Expected fields: {', '.join(keys)}")


def text(value, limit):
    check(type(value) is str and len(value) <= limit and "\0" not in value and value.strip(), "Invalid output text")
    check(not re.search(r"<!--\s*(?:(?:claude|opencode)-review|opencode-command):", value),
          "Reserved review marker or command marker in output")
    return value.strip()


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


def git_http_env(token):
    auth = base64.b64encode(f"x-access-token:{token}".encode()).decode()
    print(f"::add-mask::{auth}", flush=True)
    return dict(os.environ, GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="http.https://github.com/.extraheader",
                GIT_CONFIG_VALUE_0=f"Authorization: Basic {auth}", GIT_TERMINAL_PROMPT="0")


def main(mode):
    check(mode == "setup-gate", "Expected setup-gate")
    allowed = privileged_setup_allowed(git("rev-parse", "HEAD"), os.environ["HEAD"], os.environ["HEAD_BRANCH"])
    if not allowed:
        print(PLAYWRIGHT_MANUAL_REVIEW)
        return
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        print("allowed=true", file=stream)


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except subprocess.CalledProcessError as error:
        # Command arguments may include credentials; don't log them.
        sys.exit(f"Command failed with exit code {error.returncode}")
    except (ValueError, KeyError) as error:
        sys.exit(str(error))
