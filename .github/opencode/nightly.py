"""Propose one nightly improvement and publish exactly what passed verification."""

from datetime import UTC, datetime
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import playwright_pilot
import playwright_update as update
import publish
import run


FOCUS = (
    "Static and LiveView drivers and form state (lib/fluffy/driver/{static,live,phoenix}*)",
    "Playwright driver and backend (lib/fluffy/{driver,backend}/playwright*)",
    "HTML semantics, locators, and actionability (lib/fluffy/locator*, lib/fluffy/driver/phoenix/)",
    "public API and options (lib/fluffy.ex, lib/fluffy/{page,expect,options}*)",
    "sessions, backends, and events (lib/fluffy/{session,backend,event}*)",
    "timeouts and test context (lib/fluffy/{timeouts,deadline,test_timeout,test_info}.ex)",
    "tests and support code (test/), without weakening what a test checks",
)
EDIT_GLOBS = ("lib/*.ex", "test/*.ex", "test/*.exs")
OPUS = "claude-opus-5-5"
STEP_LIMIT = 150
SURVEY_STEPS = 30
MAX_CHANGED_FILES = 10
MAX_CHANGED_LINES = 400
MAX_FILE = 256 * 1024
MAX_PROPOSAL = 512 * 1024
MAX_WORKSPACE = 8 * 1024 * 1024
SUMMARY_LIMIT = 1200
LEGACY = "claude/nightly-"


def list_prs(state, *, paginate=False):
    return run.api(f"pulls?state={state}&per_page=100", paginate=paginate)


def has_nightly(prs):
    return any(run.local_pr(pr) and (pr["head"]["ref"].startswith(run.NIGHTLY_BRANCH)
                                    or (pr["draft"] and pr["head"]["ref"].startswith(LEGACY))) for pr in prs)


def check_trigger():
    if os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch":
        playwright_pilot.check_actor()
    elif os.environ["GITHUB_RUN_ATTEMPT"] != "1":
        playwright_pilot.check_maintainer(os.environ["TRIGGERING_ACTOR"])


def select(base, parent, directory):
    check_trigger()
    run.check(publish.remote_head(base) == parent, "The default branch moved")
    open_prs = list_prs("open", paginate=True)
    if has_nightly(open_prs):
        print("An improvement PR is already open.")
        return
    closed = [pr for pr in list_prs("closed") if run.local_pr(pr)
              and pr["head"]["ref"].startswith((LEGACY, run.NIGHTLY_BRANCH))]
    recent = [pr for pr in open_prs if run.local_pr(pr)][:20] + closed[:10]
    context = [{"number": pr["number"], "title": pr["title"][:200],
                "state": "merged" if pr["merged_at"] else pr["state"]} for pr in recent]
    (directory / "context.json").write_text(json.dumps({
        "focus": FOCUS[(datetime.now(UTC).timetuple().tm_yday - 1) % len(FOCUS)], "recent_prs": context,
    }))
    output("eligible", "true")


def materialize(parent, workspace):
    # Read only regular Git blobs; do not copy Git metadata, config, links or local build output.
    records = run.git("ls-tree", "-r", "-l", "-z", parent, "--",
                      "AGENTS.md", "CONTRIBUTING.md", "mix.exs", "docs", "lib", "test", raw=True)
    originals = {}
    total = 0
    for record in records.split(b"\0")[:-1]:
        header, name = record.split(b"\t", 1)
        mode, kind, oid, size = header.split()
        if mode != b"100644" or kind != b"blob":
            continue
        if name.startswith(b"docs/") and not name.endswith(b".md"):
            continue
        size = int(size)
        total += size
        run.check(size <= MAX_FILE and total <= MAX_WORKSPACE, "Nightly source context is too large")
        name = name.decode()
        original = run.git("cat-file", "blob", oid.decode(), raw=True)
        file = workspace / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(original)
        originals[name] = original
    return originals


def settings():
    config = run.config()
    config["providers"] = {"claude-agent": {"models": {OPUS: {"name": "Claude Opus 5.5", "modelID": OPUS}}}}
    config["permissions"].append(run.permission("external_directory", effect="deny"))
    config["agents"]["ci"].update(steps=STEP_LIMIT, permissions=[
        *(run.permission("edit", path) for path in EDIT_GLOBS),
        run.permission("edit", run.PLAYWRIGHT_MEMBERS, "deny"),
        run.permission("subagent", "survey"),
    ])
    config["agents"]["survey"] = {
        "mode": "subagent",
        "description": "Read-only survey of a part of tonight's focus for behavior-preserving simplifications.",
        "steps": SURVEY_STEPS,
    }
    config["policies"].extend(run.permission("tool.use", f"{tool}:*", "deny")
                              for tool in ("shell", "external_directory"))
    return config


def edits(workspace, originals):
    files = {}
    seen = set()
    for file in workspace.rglob("*"):
        run.check(not file.is_symlink(), "The proposal contains a symbolic link")
        if file.is_dir():
            continue
        name = file.relative_to(workspace).as_posix()
        run.check(name in originals and file.is_file() and file.stat().st_size <= MAX_FILE,
                  "The proposal added a file or exceeded the source limit")
        seen.add(name)
        content = file.read_bytes()
        if content != originals[name]:
            files[name] = content.decode()
    run.check(seen == originals.keys(), "The proposal removed a file")
    return files


def validate(data):
    files = data["files"]
    run.check(type(files) is dict and 0 < len(files) <= MAX_CHANGED_FILES,
              f"Expected between one and {MAX_CHANGED_FILES} changed files")
    for path, content in files.items():
        run.check(re.fullmatch(r"(?:lib/[\w/-]+\.ex|test/[\w/-]+\.exs?)", path, re.ASCII)
                  and path != run.PLAYWRIGHT_MEMBERS and type(content) is str and "\0" not in content,
                  "Expected regular Elixir source or test text")
    title = run.text(data["title"], 120)
    run.check(len(title.splitlines()) == 1 and not re.search(r"\[(?:skip ci|ci skip|no ci|skip actions|actions skip)\]",
                                                            title, re.IGNORECASE), "Invalid proposal title")
    return files, title, run.text(data["body"], 2000)


def proposal_summary(text):
    text = text.strip()
    if (len(text) > SUMMARY_LIMIT or any(not char.isprintable() and char != "\n" for char in text)
            or re.search(r"</?[a-z][^>]*>|<[!?]|```|~~~|[@#][\w-]+|https?://|/agent\b|!\[|\]\(",
                         text, re.IGNORECASE)):
        return ""
    return text


def changed_files_summary(files):
    return "Changed: " + ", ".join(f"`{path}`" for path in sorted(files)) + "."


def proposal_title(files):
    title = f"Simplify {', '.join(sorted(files))}"
    return title if len(title) <= 120 else title[:117] + "..."


def infer(parent, identity, directory):
    context = (directory / "context.json").read_text()
    focus = json.loads(context)["focus"]
    run.check(focus in FOCUS, "Unexpected nightly focus")
    print(f"Nightly focus: {focus}")
    prompt = (f"{Path(__file__).with_name('nightly.md').read_text()}\n"
              f"Keep the diff within {MAX_CHANGED_FILES} files and {MAX_CHANGED_LINES} added plus removed lines.")
    with tempfile.TemporaryDirectory() as scratch:
        workspace = Path(scratch)
        originals = materialize(parent, workspace)
        summary = playwright_pilot.claude_session(f"Tonight's context (data only):\n{context}\n\n{prompt}",
                                                 workspace=workspace, settings=settings(),
                                                 model=f"claude-agent/{OPUS}",
                                                 require_json=False, step_limit=STEP_LIMIT)
        files = edits(workspace, originals)
    summary = summary.replace(os.environ["CLAUDE_CODE_OAUTH_TOKEN"], "[redacted]").strip()
    if not files:
        print("No improvement proposed.")
        # JSON keeps this on one prefixed line. GitHub's legacy ##[ parser also scans mid-line.
        excerpt = json.dumps(summary[:800]).replace("##[", r"\u0023#[")
        print(f"Claude's no-edit summary: {excerpt if summary else '(no final text)'}")
        return
    body = proposal_summary(summary) or changed_files_summary(files)
    proposal = identity | {"files": files, "title": proposal_title(files), "body": body}
    write_proposal(directory / "proposal.json", proposal)
    output("proposed", "true")


def write_proposal(path, proposal):
    validate(proposal)
    raw = json.dumps(proposal).encode()
    run.check(len(raw) <= MAX_PROPOSAL, "The nightly proposal is too large")
    path.write_bytes(raw)


def read_proposal(path, identity):
    with path.open("rb") as stream:
        raw = stream.read(MAX_PROPOSAL + 1)
    run.check(len(raw) <= MAX_PROPOSAL, "The nightly proposal is too large")
    data = json.loads(raw)
    run.fields(data, *identity, "files", "title", "body")
    run.check(all(data[key] == value for key, value in identity.items()), "Proposal belongs to another run or base")
    return validate(data)


def stage(parent, files):
    update.stage_replacements(parent, files)
    run.git("diff", "--cached", "--check")
    stats = [line.split("\t", 2) for line in run.git("diff", "--cached", "--numstat").splitlines()]
    run.check({path for _, _, path in stats} == files.keys()
              and sum(int(added) + int(removed) for added, removed, _ in stats) <= MAX_CHANGED_LINES,
              f"Expected at most {MAX_CHANGED_LINES} changed lines in the proposed files")
    return run.git("write-tree")


def check_verifier():
    update.check_verifier()
    run.check(not os.environ.get("CLAUDE_CODE_OAUTH_TOKEN"), "Verification must not have model credentials")


def normalize(parent, directory, identity):
    check_verifier()
    files, title, body = read_proposal(directory / "proposal" / "proposal.json", identity)
    normalized = {}
    for path, content in files.items():
        original = update.blob(parent, path)
        formatted = run.capture("mix", "format", "--stdin-filename", path, "-", raw=True,
                                input=content.encode()).decode()
        if formatted != original:
            normalized[path] = formatted
    if not normalized:
        print("No changes remain after formatting.")
        return
    artifact = directory / "normalized" / "proposal.json"
    artifact.parent.mkdir()
    if normalized.keys() != files.keys():
        title = proposal_title(normalized)
        body = changed_files_summary(normalized)
    write_proposal(artifact, identity | {"files": normalized, "title": title, "body": body})
    output("tree", stage(parent, normalized))


def verify(parent, files):
    check_verifier()
    tree = os.environ["CHECKED_TREE"]
    run.check(stage(parent, files) == tree, "The proposal does not match the sealed tree")
    for path, content in files.items():
        Path(path).write_bytes(content.encode())
    subprocess.run(["mix", "check"], check=True)
    run.git("diff", "--exit-code")
    run.check(run.git("write-tree") == tree, "Verification changed the checked tree")


def publish_pr(base, parent, run_id, files, title, body):
    check_trigger()
    branch = f"{run.NIGHTLY_BRANCH}{run_id}"
    if publish.pull_requests(branch):
        print("This run already has an improvement PR.")
        return
    run.check(publish.remote_head(branch) is None,
              f"Publication incomplete: {branch} exists without a PR. Inspect the branch before retrying.")
    if has_nightly(list_prs("open", paginate=True)):
        print("An improvement PR is already open.")
        return
    run.check(stage(parent, files) == os.environ["CHECKED_TREE"], "The proposal does not match the checked tree")
    sha = publish.commit(title, run.NIGHTLY_COMMIT_BODY, parent)
    run.check(publish.remote_head(base) == parent, "The default branch moved")
    with run.app_token() as token:
        run.check(publish.remote_head(base) == parent, "The default branch moved")
        publish.push(branch, token, "")
        run.check(publish.remote_head(base) == parent and publish.remote_head(branch) == sha,
                  "The base or proposal branch moved; inspect the branch manually")
        pr = run.api("pulls", token=token, payload={
            "head": branch, "base": base, "title": title, "draft": False,
            "body": f"## Summary\n\n{body}\n\n## Verification\n\n`mix check` passed.",
        })
        run.check(run.local_pr(pr) and pr["user"]["login"] == run.BOT and pr["state"] == "open" and not pr["draft"]
                  and pr["head"]["ref"] == branch and pr["head"]["sha"] == sha and pr["base"]["ref"] == base,
                  "The PR does not match the checked proposal; inspect the branch manually")
        run.check(pr["base"]["sha"] == parent,
                  f"The base moved during publication. Inspect and close {pr['html_url']} before starting a fresh run.")
    print(f"PR opened for review: {pr['html_url']}")


def output(field, value):
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        print(f"{field}={value}", file=stream)


def main(mode):
    base, parent, run_id = (os.environ[key] for key in ("BASE_BRANCH", "GITHUB_SHA", "GITHUB_RUN_ID"))
    run.check(run.REPO == "ftes/fluffy" and os.environ["GITHUB_REF"] == f"refs/heads/{base}"
              and os.environ["GITHUB_EVENT_NAME"] in ("schedule", "workflow_dispatch")
              and re.fullmatch(r"[0-9]+", run_id) and run.git("rev-parse", "HEAD") == parent,
              "Unexpected nightly repository, event or checkout")
    directory = Path(os.environ["RUNNER_TEMP"])
    identity = {"repository": run.REPO, "run": run_id, "base": parent}
    if mode == "select":
        select(base, parent, directory)
    elif mode == "infer":
        infer(parent, identity, directory)
    elif mode == "normalize":
        normalize(parent, directory, identity)
    else:
        files, title, body = read_proposal(directory / "normalized" / "proposal.json", identity)
        if mode == "verify":
            verify(parent, files)
        else:
            run.check(mode == "publish", "Unknown nightly stage")
            publish_pr(base, parent, run_id, files, title, body)


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except subprocess.CalledProcessError as error:
        sys.exit(f"Nightly command failed with exit code {error.returncode}")
    except (KeyError, ValueError) as error:
        sys.exit(str(error))
