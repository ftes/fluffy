import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile
from unittest.mock import patch

import playwright_release as release
import run
import structured_output


PREVIOUS = "1.65.0-rc.6"
RELEASE = "1.65.0"
BASE = "a" * 40
BRANCH = f"{run.PLAYWRIGHT_RELEASE_BRANCH}{RELEASE}"


def updated_files():
    lock = f'  "playwright": {{:hex, :playwright_ex, "{RELEASE}", ...}}\n'
    return dict.fromkeys(release.LOCKFILES, lock) | {
        "mix.exs": f'{{:playwright, "~> {RELEASE}", hex: :playwright_ex}}',
        "CHANGELOG.md": f"## Unreleased\n\n### Changed\n\n- Requires [PlaywrightEx {RELEASE}](https://hexdocs.pm/playwright_ex/{RELEASE}/changelog.html).\n",
    }


class PlaywrightReleaseTest(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.object(run, "REPO", "ftes/fluffy"))

    def test_non_newer_targets_fail_only_when_explicitly_requested(self):
        with (tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory),
              patch.object(release, "publisher") as lookup, patch("builtins.print")):
            Path("mix.lock").write_text(f'  "playwright": {{:hex, :playwright_ex, "{PREVIOUS}", ...}}\n')
            for version in (PREVIOUS, "1.65.0-rc.5"):
                self.assertIsNone(release.select_release(version, "main", BASE, requested=False))
                with self.assertRaisesRegex(ValueError, "was requested; select a release newer"):
                    release.select_release(version, "main", BASE, requested=True)
        lookup.assert_not_called()

    def test_schedule_selects_latest_hex_release_and_passes_it_to_later_jobs(self):
        with (tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory),
              patch.dict(os.environ, GITHUB_EVENT_NAME="schedule", GITHUB_RUN_ATTEMPT="1", BASE_BRANCH="main",
                         GITHUB_SHA=BASE, GITHUB_RUN_ID="9", PLAYWRIGHT_TO="", GITHUB_OUTPUT="outputs"),
              patch.object(run, "git", return_value=BASE), patch.object(run, "api") as role,
              patch.object(release, "public_json", return_value={"latest_version": RELEASE}) as hex_api,
              patch.object(release, "publisher") as publisher):
            publisher.return_value.remote_head.return_value = BASE
            Path("mix.lock").write_text(f'  "playwright": {{:hex, :playwright_ex, "{PREVIOUS}", ...}}\n')
            release.main("select")
            self.assertEqual(Path("outputs").read_text().splitlines(), [f"release={RELEASE}", f"previous={PREVIOUS}"])
            hex_api.assert_called_once_with("https://hex.pm/api/packages/playwright_ex")
            role.assert_not_called()

    def test_scheduled_rerun_requires_original_actor_with_current_maintainer_access(self):
        with (patch.dict(os.environ, GITHUB_EVENT_NAME="schedule", GITHUB_RUN_ATTEMPT="2",
                         GITHUB_ACTOR="owner", GITHUB_TRIGGERING_ACTOR="other"), patch.object(run, "api") as api):
            with self.assertRaisesRegex(ValueError, "original maintainer"):
                release.authorize()
            api.assert_not_called()
            os.environ["GITHUB_TRIGGERING_ACTOR"] = "owner"
            api.return_value = {"role_name": "write"}
            with self.assertRaisesRegex(ValueError, "maintain or admin"):
                release.authorize()
            api.return_value = {"role_name": "maintain"}
            release.authorize()

    def test_dispatch_role_and_rerun_actor_must_match(self):
        with (patch.dict(os.environ, GITHUB_ACTOR="owner", GITHUB_TRIGGERING_ACTOR="other"),
              patch.object(run, "api") as api):
            with self.assertRaisesRegex(ValueError, "original maintainer"):
                release.check_actor()
            api.assert_not_called()
            os.environ["GITHUB_TRIGGERING_ACTOR"] = "owner"
            for role in ("admin", "maintain"):
                api.return_value = {"role_name": role}
                release.check_actor()
            api.return_value = {"role_name": "write"}
            with self.assertRaisesRegex(ValueError, "maintain or admin"):
                release.check_actor()

    def test_publication_requires_the_exact_verified_tree(self):
        files = updated_files()
        tree = "c" * 40
        with (patch.dict(os.environ, CHECKED_TREE=tree), patch.object(release, "publisher") as publisher,
              patch.object(release, "read_artifact", return_value={"files": files, "body": release.BODY}) as load,
              patch.object(release, "stage_replacements") as stage,
              patch.object(run, "git", side_effect=[BASE, tree]), patch("builtins.print")):
            with self.assertRaisesRegex(ValueError, "differs from the checked tree"):
                release.publish_update(RELEASE, "main", BASE, "9", "10")
            publisher.assert_not_called()
            release.publish_update(RELEASE, "main", BASE, "9", "10")
        load.assert_called_with("10", "verified", "9", BASE, RELEASE)
        stage.assert_called_with(BASE, files)
        body = release.BODY + release.CHECKS + "\n\n[API review and migration notes](https://github.com/ftes/fluffy/actions/runs/9)"
        publisher.return_value.publish_draft.assert_called_once_with(
            repository="ftes/fluffy", base="main", parent=BASE, branch=BRANCH,
            aliases=(f"opencode/playwright-ex-pilot-{RELEASE}", f"opencode/playwright-ex-{RELEASE}",
                     f"claude/playwright-ex-{RELEASE}"),
            title=f"Update PlaywrightEx to {RELEASE}", body=body, commit_body=body)

    def test_verify_refuses_to_run_any_project_code_with_oidc(self):
        with (patch.dict(os.environ, ACTIONS_ID_TOKEN_REQUEST_TOKEN="token"),
              patch.object(release.subprocess, "run") as shell):
            with self.assertRaisesRegex(ValueError, "must not have OIDC"):
                release.verify(RELEASE, BASE, "9")
        shell.assert_not_called()

    def test_classify_refuses_to_start_the_model_with_oidc(self):
        with (patch.dict(os.environ, CLAUDE_CODE_OAUTH_TOKEN="test", ACTIONS_ID_TOKEN_REQUEST_TOKEN="token"),
              patch.object(release.subprocess, "run") as shell):
            with self.assertRaisesRegex(ValueError, "must not have OIDC"):
                release.classify({"inventory": "reference"})
        shell.assert_not_called()

    def test_model_uses_private_profile_and_only_the_oauth_credential(self):
        events = [
            {"type": "step_start"},
            {"type": "tool_use", "part": {"tool": structured_output.TOOL,
                                          "state": {"status": "completed", "input": {"review": [], "docs": [], "notes": {}}}}},
            {"type": "step_finish", "part": {"reason": "stop"}},
        ]
        result = subprocess.CompletedProcess([], 0, stdout="\n".join(map(json.dumps, events)).encode())
        with (patch.dict(os.environ, CLAUDE_CODE_OAUTH_TOKEN="test", GH_TOKEN="unavailable",
                         OPENCODE_API_KEY="unavailable", ANTHROPIC_API_KEY="unavailable", PWD="/checkout",
                         OPENCODE_MODEL="opencode-go/kimi-k3.1-pro"),
              patch.dict(os.environ, GITHUB_STEP_SUMMARY=os.devnull),
              patch.object(subprocess, "run", return_value=result) as cli):
            self.assertEqual(release.classify({"inventory": "reference"}), {"classifications": {}, "notes": {}})
        auth, request = cli.call_args_list
        self.assertEqual(auth.args[0], ["opencode", "--standalone", "auth", "login", "claude-agent", "--method",
                                        "claude-login"])
        self.assertEqual(auth.kwargs["stdin"], subprocess.DEVNULL)
        env = request.kwargs["env"]
        self.assertFalse(env.keys() & {"GH_TOKEN", "OPENCODE_API_KEY", "ANTHROPIC_API_KEY", "PWD"})
        self.assertEqual(env["CLAUDE_CODE_OAUTH_TOKEN"], "test")
        self.assertEqual(Path(env["HOME"]).parent, request.kwargs["cwd"].parent)
        self.assertEqual(request.args[0][-2:], ["--model", run.DEFAULT_MODEL])
        self.assertIn(b'"inventory": "reference"', request.kwargs["input"])
        config = json.loads(env["OPENCODE_CONFIG_CONTENT"])
        self.assertEqual(config["providers"]["claude-agent"]["models"]["claude-opus-5-5"]["modelID"], "claude-opus-5-5")
        self.assertEqual(config["permissions"], [run.permission("*", effect="deny"),
                                                 run.permission(structured_output.TOOL)])
        self.assertIn(run.permission("tool.use", effect="deny"), config["policies"])

    def test_review_is_visible_before_verification_and_separate_from_inventory(self):
        answer = {"review": ["Expose new_page(background: true) <later>"], "notes": {"Added": ["Visible matches."]},
                  "docs": ["set_offline/2 can leave LiveView sockets open."]}
        with (tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory),
              patch.dict(os.environ, GITHUB_STEP_SUMMARY="summary"),
              patch.object(release, "classification_session", return_value=answer)):
            self.assertEqual(release.classify({}), {"classifications": {}, "notes": {"Added": ["Visible matches."]}})
            self.assertIn("new_page(background: true) &lt;later&gt;", Path("summary").read_text())
            self.assertIn("set_offline/2 can leave LiveView sockets open.", Path("summary").read_text())

    def test_release_notes_preserve_existing_sections_and_pair_breaking_changes_with_migrations(self):
        with tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory):
            log = Path("CHANGELOG.md")
            previous = "## 1.0\n\n### Added\n\n- Original.\n"
            current = updated_files()["CHANGELOG.md"].replace(
                "### Changed", "### Upgrading from 1.0\n\n1. Update the config.\n\n### Changed")
            log.write_text(current + "\n### Fixed\n\n- Earlier.\n\n" + previous)
            release.apply_notes(release.validate_notes({
                "Breaking": [{"change": "Paths changed.", "migration": "Set path."}],
                "Added": ["Visible matches."], "Fixed": ["Labels."],
            }))
            self.assertEqual(log.read_text(), current +
                             "- **Breaking:** Paths changed. Set path.\n\n### Fixed\n\n- Earlier.\n- Labels.\n\n"
                             "### Added\n\n- Visible matches.\n\n" + previous)
            self.assertNotIn("docs/upgrading.md", release.UPDATE_FILES)

    def test_inherited_changes_share_one_linked_requirement_across_bumps(self):
        with tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory):
            log = Path("CHANGELOG.md")
            current = updated_files()["CHANGELOG.md"]
            log.write_text(current)
            for impact in ("Both backends change cookie paths.", "Playwright changes locator waits."):
                release.apply_notes(release.validate_notes({"InheritedBreaking": impact}))
            self.assertEqual(log.read_text(), current.replace("- Requires", "- **Breaking:** Requires") +
                             "  Playwright changes locator waits.\n  Both backends change cookie paths.\n")

    def test_release_notes_reject_missing_migrations_and_extra_markdown_sections(self):
        for invalid in ({"Breaking": [{"change": "Paths changed."}]}, {"Added": ["x\n## Other"]},
                        {"Fixed": ["<img>"]}, {"InheritedBreaking": "x\n## Other"}, {"Other": []}):
            with self.assertRaises(ValueError):
                release.validate_notes(invalid)

    def test_claude_output_uses_physical_newlines_between_events(self):
        answer = {"members": {"Playwright.Page": {"method": ["unwrap", "First.\u2028Second."]}}}
        events = [
            {"type": "step_start", "timestamp": 1, "sessionID": "ses_fixture"},
            {"type": "tool_use", "timestamp": 2, "sessionID": "ses_fixture",
             "part": {"tool": structured_output.TOOL, "state": {"status": "completed", "input": answer}}},
            {"type": "step_finish", "timestamp": 3, "sessionID": "ses_fixture",
             "part": {"type": "step-finish", "reason": "stop"}},
        ]
        stdout = "".join(json.dumps(event, ensure_ascii=False) + "\n" for event in events)
        self.assertGreater(len(stdout.splitlines()), len(events))
        result = subprocess.CompletedProcess([], 0, stdout=stdout.encode())
        with (patch.dict(os.environ, CLAUDE_CODE_OAUTH_TOKEN="test"),
              patch.object(subprocess, "run", return_value=result)):
            self.assertEqual(release.classification_session("Return JSON."), answer)

    def test_failed_claude_process_reports_only_the_safe_upstream_category(self):
        result = subprocess.CompletedProcess([], 1, stdout=b'{"type":"error","error":'
                                             b'{"type":"provider.auth","message":"sensitive details"}}\n')
        with (patch.dict(os.environ, CLAUDE_CODE_OAUTH_TOKEN="test"),
              patch.object(subprocess, "run", return_value=result)):
            with self.assertRaisesRegex(ValueError, r"\[upstream_error\]: provider\.auth$"):
                release.classification_session("Return JSON.")

    def test_classifications_are_typed_data_and_cannot_replace_inventory_code(self):
        proposal = {"members": {"Playwright.Page": {"old_member": None, "new_member": ["unwrap", "gap"]}}}
        self.assertEqual(json.loads(release.update_classifications("{}", proposal)), proposal)
        for invalid in ({"patch": "arbitrary source"},
                        {"members": {"System": {"cmd": ["wrapped"]}}},
                        {"members": {"Playwright.Page": {"title": ["renamed", "System"]}}}):
            with self.assertRaises(ValueError):
                release.validate_classifications(invalid)
        files = {name: f'  "playwright": {{:hex, :playwright_ex, "{RELEASE}", ...}}\n' for name in release.LOCKFILES}
        files |= {"mix.exs": f'{{:playwright, "~> {RELEASE}", hex: :playwright_ex}}', "CHANGELOG.md": "Updated.\n"}
        with self.assertRaisesRegex(ValueError, "Unexpected update paths"):
            release.checked_files({"files": files | {release.INVENTORY: "arbitrary source"}, "body": release.BODY}, RELEASE)

    def test_lockfiles_and_dependency_floor_all_match(self):
        files = updated_files()
        release.validate_version(RELEASE, files)
        for file in (*release.LOCKFILES, "mix.exs"):
            with self.assertRaisesRegex(ValueError, file):
                release.validate_version(RELEASE, files | {file: files[file].replace(RELEASE, f"{RELEASE}-rc.6")})

    def test_artifact_must_match_the_run_base_and_exact_file(self):
        data = release.identity("verified", "9", BASE, RELEASE) | {"files": updated_files(), "body": "Updated."}
        record = {"expired": False, "size_in_bytes": 2048, "name": "playwright-verified-1",
                  "workflow_run": {"id": 9, "head_sha": BASE, "repository_id": 1, "head_repository_id": 1}}

        def archive(payload, extra=None):
            output = io.BytesIO()
            with zipfile.ZipFile(output, "w") as contents:
                contents.writestr("verified.json", json.dumps(payload))
                if extra:
                    contents.writestr(extra, "unexpected")
            return output.getvalue()

        with patch.object(run, "api", return_value=record):
            with patch.object(run, "gh", return_value=archive(data)):
                self.assertEqual(release.read_artifact("10", "verified", "9", BASE, RELEASE), data)
                with self.assertRaisesRegex(ValueError, "selected update run and base"):
                    release.read_artifact("10", "verified", "9", "d" * 40, RELEASE)
            with patch.object(run, "gh", return_value=archive(data | {"release": "1.2.3"})):
                with self.assertRaisesRegex(ValueError, "metadata does not match"):
                    release.read_artifact("10", "verified", "9", BASE, RELEASE)
            with patch.object(run, "gh", return_value=archive(data, ".git/config")):
                with self.assertRaisesRegex(ValueError, "Unexpected artifact files"):
                    release.read_artifact("10", "verified", "9", BASE, RELEASE)

    def test_cannot_publish_runner_scripts_executables_or_new_paths(self):
        for path in (".git/config", ".github/opencode/playwright_release.py", "lib/other.ex"):
            with self.assertRaisesRegex(ValueError, "Unexpected update paths"):
                release.checked_files({"files": updated_files() | {path: "new"}, "body": "Updated."}, RELEASE)

    def test_stage_replacements_without_touching_worktree(self):
        with tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory):
            run.git("init", "-q")
            inventory = Path(release.INVENTORY)
            inventory.parent.mkdir(parents=True)
            inventory.write_text("old\n")
            run.git("add", "-A")
            run.git("-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
                    "commit", "-qm", "base")
            parent = run.git("rev-parse", "HEAD")
            release.stage_replacements(parent, {release.INVENTORY: "new\n"})
            self.assertEqual(inventory.read_text(), "old\n")
            self.assertEqual(run.git("show", f":{release.INVENTORY}"), "new")
