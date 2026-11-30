"""File, artifact and publication helpers for PlaywrightEx updates."""

import io
import json
import os
from pathlib import Path
import re
import stat
import zipfile

import publish
import run


LOCKFILES = ("mix.lock", "mix.lock.oldest", "integration/consumer/mix.lock")
HEX_LOCK = r'^  "playwright": \{:hex, :playwright_ex, "([^"]+)"'
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?")
INVENTORY = run.PLAYWRIGHT_MEMBERS
DEPENDENCY = r'^[ \t]*\{:playwright, "~> ([^"]+)", hex: :playwright_ex\},?$'
UPDATE_FILES = (
    *LOCKFILES, "mix.exs", "CHANGELOG.md", "docs/installation.md", "usage-rules.md", run.PLAYWRIGHT_CLASSIFICATIONS,
    ".agents/skills/playwright/SKILL.md",
    ".agents/skills/playwright/references/playwright/playwright.md",
)
MAX_ARTIFACT = 512 * 1024
CHECKS = "\n\nChecks: `mix check` and the oldest lockfile's `mix deps.get --check-locked` passed."


def version(value):
    run.check(isinstance(value, str) and VERSION.fullmatch(value), "Invalid PlaywrightEx release")
    return value


def validate_version(release, files):
    for name in (*LOCKFILES, "mix.exs"):
        match = re.search(HEX_LOCK if name in LOCKFILES else DEPENDENCY, files[name], re.M)
        run.check(match and match[1] == release, f"Expected PlaywrightEx {release} in {name}")


def identity(kind, run_id, parent, release):
    return {"kind": kind, "repository": run.REPO, "run": run_id, "base": parent, "release": release}


def write_artifact(kind, run_id, parent, release, **data):
    info = identity(kind, run_id, parent, release) | data
    result = json.dumps(info, ensure_ascii=False).encode()
    run.check(len(result) <= MAX_ARTIFACT, "Update data exceeds the artifact size limit")
    (Path(os.environ["RUNNER_TEMP"]) / f"{kind}.json").write_bytes(result)


def read_artifact(artifact_id, kind, run_id, parent, release):
    run.check(re.fullmatch(r"[0-9]+", artifact_id) and re.fullmatch(r"[0-9]+", run_id), "Invalid artifact identity")
    record = run.api(f"actions/artifacts/{artifact_id}")
    workflow = record["workflow_run"]
    run.check(not record["expired"] and record["size_in_bytes"] <= MAX_ARTIFACT
              and re.fullmatch(rf"playwright-{kind}-[0-9]+", record["name"])
              and str(workflow["id"]) == run_id and workflow["head_sha"] == parent
              and workflow["repository_id"] == workflow["head_repository_id"],
              "Artifact is not from the selected update run and base")
    archive = run.gh("api", f"repos/{run.REPO}/actions/artifacts/{artifact_id}/zip", raw=True)
    run.check(len(archive) <= MAX_ARTIFACT, "Oversized artifact archive")
    with zipfile.ZipFile(io.BytesIO(archive)) as contents:
        name = f"{kind}.json"
        run.check(contents.namelist() == [name], "Unexpected artifact files")
        entry = contents.getinfo(name)
        mode = stat.S_IFMT(entry.external_attr >> 16)
        run.check(mode in (0, stat.S_IFREG) and entry.file_size <= MAX_ARTIFACT, "Invalid artifact entry")
        data = json.loads(contents.read(entry))
    expected = identity(kind, run_id, parent, release)
    run.fields(data, *expected, "body", "files")
    run.check(all(data[key] == value for key, value in expected.items()), "Artifact metadata does not match")
    return data


def blob(revision, path):
    run.check(run.git("ls-tree", revision, "--", path).startswith("100644 blob "), f"Not a regular file: {path}")
    return run.git("show", f"{revision}:{path}", raw=True).decode()


def changed_files(parent, revision):
    paths = os.fsdecode(run.git("diff", "--name-only", "-z", "--no-renames", parent, revision, raw=True))
    names = paths.split("\0")[:-1]
    run.check(set(names) <= set(UPDATE_FILES), "Unexpected changed paths in the update")
    return {name: blob(revision, name) for name in names}


def checked_files(data, release):
    files = data["files"]
    run.check(type(files) is dict and set(LOCKFILES + ("mix.exs", "CHANGELOG.md")) <= files.keys()
              and files.keys() <= set(UPDATE_FILES),
              "Unexpected update paths or missing required files")
    run.check(all(type(value) is str and "\0" not in value for value in files.values()),
              "Update files must be text")
    validate_version(release, files)
    return files, run.text(data["body"], 12000)


def stage_replacements(parent, files):
    # Use a fresh Git index. No patch paths, modes, hooks, worktree files or Git
    # configuration from another job participate in staging.
    run.check(run.git("rev-parse", "HEAD") == parent, "Unexpected update base")
    for name, content in files.items():
        blob(parent, name)
        oid = run.git("hash-object", "-w", "--stdin", input=content)
        run.git("update-index", "--cacheinfo", f"100644,{oid},{name}")


def update_release_notes(previous, release):
    for name in ("docs/installation.md", "usage-rules.md"):
        path = Path(name)
        original = path.read_text()
        updated = original.replace(f"~> {previous}", f"~> {release}")
        if updated != original:
            path.write_text(updated)
    changelog = Path("CHANGELOG.md")
    changed, matches = re.subn(r"^## Unreleased\n", f"## Unreleased\n\n- Requires PlaywrightEx {release}.\n",
                               changelog.read_text(), count=1, flags=re.M)
    run.check(matches == 1, "CHANGELOG.md needs an Unreleased section")
    changelog.write_text(changed)


def check_verifier():
    run.check(not any(name in os.environ for name in ("ACTIONS_ID_TOKEN_REQUEST_URL", "ACTIONS_ID_TOKEN_REQUEST_TOKEN")),
              "The dependency verification job must not have OIDC")


def open_draft(branch, base, release, sha, body, token):
    existing = [pr for pr in publish.pull_requests(branch, token=token) if run.local_pr(pr)]
    if existing:
        pr = existing[0]
        run.check(len(existing) == 1 and pr["head"]["sha"] == sha
                  and pr["base"]["ref"] == base and pr["user"]["login"] == run.BOT,
                  "Existing PR does not match the update")
    else:
        run.check(publish.remote_head(branch) == sha, "Publication branch moved")
        pr = run.api("pulls", token=token, payload={
            "head": branch, "base": base, "title": f"Update PlaywrightEx to {release}",
            "body": body, "draft": True,
        })
        run.check(pr["head"]["sha"] == sha, "Publication branch moved during PR creation")
    return pr["html_url"], pr["state"]
