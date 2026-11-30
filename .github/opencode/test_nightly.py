from contextlib import chdir, nullcontext, redirect_stdout
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import nightly
import run


REPO = "ftes/fluffy"
SOURCE = "lib/example.ex"
BEFORE = "defmodule Example do\n  def value, do: 1 + 1\nend\n"
AFTER = BEFORE.replace("1 + 1", "2")
UNFORMATTED = AFTER.replace("do: 2", "do:\n    2")
TITLE = f"Simplify {SOURCE}"
BODY = "Share the conversion path to keep cookie fields consistent."


def pr(branch, *, repo=REPO, draft=True):
    return {"head": {"ref": branch, "repo": {"full_name": repo}}, "draft": draft}


class NightlyTest(unittest.TestCase):
    def test_normalization_describes_only_files_that_remain(self):
        identity = {"base": "parent"}
        files = {SOURCE: AFTER, "lib/formatting.ex": UNFORMATTED}
        with (tempfile.TemporaryDirectory() as tmp,
              patch.object(nightly, "check_verifier"),
              patch.object(nightly.update, "blob", return_value=BEFORE),
              patch.object(run, "capture", side_effect=[AFTER.encode(), BEFORE.encode()]),
              patch.object(nightly, "stage", return_value="tree"),
              patch.object(nightly, "output")):
            directory = Path(tmp)
            (directory / "proposal").mkdir()
            nightly.write_proposal(directory / "proposal" / "proposal.json",
                                   identity | {"files": files, "title": "Simplify both files", "body": BODY})
            nightly.normalize("parent", directory, identity)
            self.assertEqual(nightly.read_proposal(directory / "normalized" / "proposal.json", identity),
                             ({SOURCE: AFTER}, TITLE, f"Changed: `{SOURCE}`."))

    def test_initial_schedule_and_original_manual_dispatch_keep_their_rules(self):
        with (tempfile.TemporaryDirectory() as directory,
              patch.object(nightly.playwright_pilot, "check_actor") as actor,
              patch.object(nightly.publish, "remote_head", return_value="base"),
              patch.object(nightly, "list_prs", return_value=[]),
              patch.object(nightly, "output") as output):
            for event in ("schedule", "workflow_dispatch"):
                actor.reset_mock()
                output.reset_mock()
                with patch.dict(os.environ, GITHUB_EVENT_NAME=event, GITHUB_RUN_ATTEMPT="1"):
                    nightly.select("main", "base", Path(directory))
                self.assertEqual(actor.call_count, int(event == "workflow_dispatch"))
                output.assert_called_once_with("eligible", "true")

    def test_scheduled_rerun_checks_the_actual_triggerer_before_inference_or_publication(self):
        with (tempfile.TemporaryDirectory() as directory,
              patch.dict(os.environ, GITHUB_EVENT_NAME="schedule", GITHUB_RUN_ATTEMPT="2",
                         GITHUB_ACTOR="original-owner", TRIGGERING_ACTOR="rerun-user"),
              patch.object(run, "api", return_value={"role_name": "write"}) as api,
              patch.object(nightly.publish, "remote_head", return_value="base") as remote,
              patch.object(nightly.publish, "pull_requests", return_value=[{}]) as prs,
              patch.object(nightly, "list_prs", return_value=[]),
              patch.object(nightly, "output") as output,
              patch.object(run, "app_token") as app, redirect_stdout(io.StringIO())):
            with self.assertRaisesRegex(ValueError, "maintain or admin"):
                nightly.select("main", "base", Path(directory))
            with self.assertRaisesRegex(ValueError, "maintain or admin"):
                nightly.publish_pr("main", "base", "99", {SOURCE: AFTER}, TITLE, BODY)
            self.assertEqual([call.args for call in api.call_args_list],
                             [("collaborators/rerun-user/permission",)] * 2)
            remote.assert_not_called()
            prs.assert_not_called()
            app.assert_not_called()
            api.return_value = {"role_name": "maintain"}
            nightly.select("main", "base", Path(directory))
            nightly.publish_pr("main", "base", "99", {SOURCE: AFTER}, TITLE, BODY)
            self.assertEqual([call.args for call in api.call_args_list],
                             [("collaborators/rerun-user/permission",)] * 4)
            output.assert_called_once_with("eligible", "true")
            prs.assert_called_once_with("opencode/nightly-99")

    def test_existing_publication_branch_without_a_pr_is_an_error(self):
        with (patch.dict(os.environ, GITHUB_EVENT_NAME="schedule", GITHUB_RUN_ATTEMPT="1"),
              patch.object(nightly.publish, "pull_requests", return_value=[]),
              patch.object(nightly.publish, "remote_head", return_value="orphan"),
              patch.object(run, "app_token") as token):
            with self.assertRaisesRegex(ValueError, "Publication incomplete.*exists without a PR"):
                nightly.publish_pr("main", "base", "99", {SOURCE: AFTER}, TITLE, BODY)
        token.assert_not_called()

    def test_ignores_forks_and_legacy_ready_prs_but_waits_for_an_open_nightly(self):
        with patch.object(run, "REPO", REPO):
            self.assertFalse(nightly.has_nightly([pr("opencode/nightly-1", repo="fork/fluffy"),
                                                  pr("claude/nightly-2", draft=False)]))
            self.assertTrue(nightly.has_nightly([pr("opencode/nightly-1", draft=False)]))
            self.assertTrue(nightly.has_nightly([pr("claude/nightly-2")]))

    def test_git_workspace_to_exact_checked_tree(self):
        with tempfile.TemporaryDirectory() as directory, chdir(directory):
            directory = Path(directory)
            run.git("init", "-q")
            Path("lib").mkdir()
            Path(SOURCE).write_text(BEFORE)
            Path("mix.exs").write_text("# trusted project config\n")
            Path("lib/link.ex").symlink_to("/outside")
            run.git("add", "-A")
            run.git("-c", "user.name=Test", "-c", "user.email=test@example.net", "commit", "-qm", "base")
            parent = run.git("rev-parse", "HEAD")
            identity = {"repository": REPO, "run": "99", "base": parent}
            (directory / "context.json").write_text(json.dumps({"focus": nightly.FOCUS[0]}))
            subprocess_run = nightly.subprocess.run

            def model(args, **kwargs):
                if list(args[:3]) == ["opencode", "--standalone", "auth"]:
                    return nightly.subprocess.CompletedProcess(args, 0)
                if list(args[:3]) != ["opencode", "--standalone", "run"]:
                    return subprocess_run(args, **kwargs)
                workspace = kwargs["cwd"]
                settings = json.loads(kwargs["env"]["OPENCODE_CONFIG_CONTENT"])
                self.assertFalse((workspace / ".git").exists())
                self.assertFalse((workspace / "lib/link.ex").is_symlink())
                self.assertEqual(settings["providers"]["claude-agent"]["models"][nightly.OPUS]["modelID"], nightly.OPUS)
                self.assertEqual(args[-2:], ["--model", f"claude-agent/{nightly.OPUS}"])
                primary = settings["agents"]["ci"]
                self.assertEqual(primary["steps"], nightly.STEP_LIMIT)
                self.assertIn(run.permission("edit", "lib/*.ex"), primary["permissions"])
                self.assertIn(run.permission("edit", run.PLAYWRIGHT_MEMBERS, "deny"), primary["permissions"])
                self.assertIn(run.permission("subagent", "survey"), primary["permissions"])
                self.assertEqual(settings["agents"]["survey"]["mode"], "subagent")
                self.assertNotIn("permissions", settings["agents"]["survey"])
                self.assertEqual({rule["action"] for rule in settings["permissions"] if rule["effect"] == "allow"},
                                 {"read", "glob", "grep"})
                self.assertIn(run.permission("tool.use", "shell:*", "deny"), settings["policies"])
                self.assertIn(run.permission("external_directory", effect="deny"), settings["permissions"])
                if model.edits:
                    (workspace / SOURCE).write_text(UNFORMATTED)
                return nightly.subprocess.CompletedProcess(
                    args, model.returncode, stdout="\n".join(map(json.dumps, model.events)).encode(),
                )

            start = {"type": "step_start"}
            stop = {"type": "step_finish", "part": {"reason": "stop"}}
            prose = {"type": "text", "part": {"text": "I simplified the example."}}
            tool_calls = {"type": "step_finish", "part": {"reason": "tool-calls"}}
            model.edits = False
            model.returncode = 0
            model.events = [start, stop]
            with (patch.dict(os.environ, CLAUDE_CODE_OAUTH_TOKEN="sensitive-token"),
                  patch.object(nightly.subprocess, "run", side_effect=model),
                  patch.object(nightly, "output") as output, redirect_stdout(io.StringIO()) as logs):
                nightly.infer(parent, identity, directory)
                read = {"type": "tool_use", "part": {"tool": "read", "state": {
                    "status": "completed", "output": "private tool result",
                }}}
                failed_edit = {"type": "tool_use", "part": {"tool": "edit", "state": {
                    "status": "error", "error": "private tool error",
                }}}
                no_edit = {"type": "text", "part": {
                    "text": "Skipped: the best candidate is too broad.\n::warning::sensitive-token ##[error]",
                }}
                survey = {"type": "tool_use", "part": {"tool": "subagent", "state": {"status": "completed"}}}
                model.events = [start, prose, read, failed_edit, survey, {"type": "tool_use"},
                                tool_calls, start, no_edit, stop]
                nightly.infer(parent, identity, directory)
                log = logs.getvalue()
                self.assertIn(f"Nightly focus: {nightly.FOCUS[0]}", log)
                self.assertIn("Claude's no-edit summary: (no final text)", log)
                counts = {"edit:error": 1, "other:unknown": 1, "read:completed": 1, "subagent:completed": 1}
                self.assertIn(f"2 completed steps; tools={json.dumps(counts, sort_keys=True)}", log)
                self.assertIn(r'Skipped: the best candidate is too broad.\n::warning::', log)
                self.assertIn("[redacted]", log)
                for private in ("I simplified", "private tool", "sensitive-token", "##[error]"):
                    self.assertNotIn(private, log)
                output.assert_not_called()
                self.assertFalse((directory / "proposal.json").exists())

                model.edits = True
                failures = (
                    ([start, prose], "not_final"),
                    ([start, prose, stop, {"type": "error", "error": {"type": "provider.auth"}}], "upstream_error"),
                    ([start, tool_calls] * (nightly.STEP_LIMIT - 1) + [start, prose, stop], "step_limit"),
                )
                for records, category in failures:
                    model.events = records
                    with self.subTest(category=category), self.assertRaisesRegex(ValueError, rf"\[{category}\]"):
                        nightly.infer(parent, identity, directory)
                    self.assertFalse((directory / "proposal.json").exists())
                model.events = [start, prose, stop]
                model.returncode = 130
                with self.assertRaises(nightly.subprocess.CalledProcessError):
                    nightly.infer(parent, identity, directory)
                output.assert_not_called()

                model.returncode = 0
                model.events = [start, {"type": "text", "part": {"text": BODY}}, stop]
                nightly.infer(parent, identity, directory)
                output.assert_called_once_with("proposed", "true")
            proposal = directory / "proposal"
            proposal.mkdir()
            (directory / "proposal.json").rename(proposal / "proposal.json")
            raw = proposal / "proposal.json"
            self.assertEqual(nightly.read_proposal(raw, identity), ({SOURCE: UNFORMATTED}, TITLE, BODY))
            with self.assertRaisesRegex(ValueError, "another run or base"):
                nightly.read_proposal(raw, identity | {"run": "100"})

            # Keep real Git subprocesses and check both Mix invocations' inputs.
            def mix_process(args, **kwargs):
                if args == ("mix", "format", "--stdin-filename", SOURCE, "-"):
                    self.assertEqual(Path(SOURCE).read_text(), BEFORE)
                    self.assertEqual(run.git("diff", "--cached", "--name-only"), "")
                    self.assertEqual(kwargs["input"], UNFORMATTED.encode())
                    return nightly.subprocess.CompletedProcess(args, 0, stdout=mix_process.formatted.encode())
                if args == ["mix", "check"]:
                    self.assertEqual(Path(SOURCE).read_text(), AFTER)
                    self.assertEqual(run.git("diff", "--name-only"), "")
                    return
                return subprocess_run(args, **kwargs)

            sealed = directory / "normalized" / "proposal.json"
            with (patch.object(nightly.subprocess, "run", side_effect=mix_process),
                  patch.object(nightly, "output") as checked, redirect_stdout(io.StringIO())):
                mix_process.formatted = BEFORE
                nightly.normalize(parent, directory, identity)
                self.assertFalse(sealed.exists())
                checked.assert_not_called()

                mix_process.formatted = AFTER
                nightly.normalize(parent, directory, identity)
                files, title, body = nightly.read_proposal(sealed, identity)
                self.assertEqual((files, title, body), ({SOURCE: AFTER}, TITLE, BODY))
                tree = run.git("write-tree")
                checked.assert_called_once_with("tree", tree)
                with patch.dict(os.environ, CHECKED_TREE=tree):
                    with self.assertRaisesRegex(ValueError, "sealed tree"):
                        nightly.verify(parent, {SOURCE: UNFORMATTED})
                    nightly.verify(parent, files)

            branch = "opencode/nightly-99"
            opened = pr(branch, draft=False) | {"base": {"sha": parent, "ref": "main"}, "state": "open",
                                  "user": {"login": run.BOT}, "html_url": "https://example.test/pr"}
            opened["head"]["sha"] = "published"
            with (patch.dict(os.environ, GITHUB_EVENT_NAME="schedule", GITHUB_RUN_ATTEMPT="1", CHECKED_TREE=tree),
                  patch.object(run, "REPO", REPO), patch.object(nightly, "list_prs", return_value=[]),
                  patch.object(nightly.publish, "remote_head",
                               side_effect=[None, parent, parent, parent, "published"] * 2),
                  patch.object(nightly.publish, "pull_requests", return_value=[]),
                  patch.object(nightly.publish, "commit", return_value="published"),
                  patch.object(nightly.publish, "push") as push, patch.object(run, "api", return_value=opened) as api,
                  patch.object(run, "app_token", return_value=nullcontext("app")), redirect_stdout(io.StringIO())):
                nightly.publish_pr("main", parent, "99", files, title, body)
                push.assert_called_once_with(branch, "app", "")
                payload = {"head": branch, "base": "main", "title": TITLE, "draft": False,
                           "body": f"## Summary\n\n{BODY}\n\n## Verification\n\n`mix check` passed."}
                api.assert_called_once_with("pulls", token="app", payload=payload)

                api.reset_mock()
                api.return_value = opened | {"base": {"sha": "moved", "ref": "main"}}
                with self.assertRaisesRegex(ValueError, "base moved during publication.*close https://example.test/pr"):
                    nightly.publish_pr("main", parent, "99", files, title, body)
                api.assert_called_once_with("pulls", token="app", payload=payload)

    def test_rejects_control_files_and_refuses_to_publish_a_different_tree(self):
        for filename in ("mix.exs", ".github/workflows/ci.yml", run.PLAYWRIGHT_MEMBERS, "lib/../outside.ex"):
            with self.subTest(filename=filename), self.assertRaises(ValueError):
                nightly.validate({"files": {filename: AFTER}, "title": TITLE, "body": BODY})
        with (patch.dict(os.environ, GITHUB_EVENT_NAME="schedule", GITHUB_RUN_ATTEMPT="1", CHECKED_TREE="checked"),
              patch.object(nightly.publish, "remote_head", return_value=None),
              patch.object(nightly.publish, "pull_requests", return_value=[]),
              patch.object(nightly, "list_prs", return_value=[]),
              patch.object(nightly, "stage", return_value="different"),
              patch.object(run, "app_token") as token):
            with self.assertRaisesRegex(ValueError, "checked tree"):
                nightly.publish_pr("main", "base", "99", {SOURCE: AFTER}, TITLE, BODY)
        token.assert_not_called()
