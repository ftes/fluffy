import contextlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import run


class PrivilegedSetupTest(unittest.TestCase):
    def test_guard_matches_commit_contents_even_on_a_stack_or_copy(self):
        with tempfile.TemporaryDirectory() as directory, contextlib.chdir(directory):
            run.git("init", "-q")
            pin = '      {:playwright, "~> 1.65.0-rc.6", hex: :playwright_ex},\n'
            lock = '  "playwright": {:hex, :playwright_ex, "1.65.0-rc.6", ...},\n'
            for name in run.PLAYWRIGHT_SETUP_INPUTS:
                path = Path(name)
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(pin if name == "mix.exs" else lock)

            def commit(subject):
                run.git("add", "-A")
                run.git("-c", "user.name=Test", "-c", "user.email=test@example.com",
                        "-c", "commit.gpgsign=false", "commit", "-qm", subject)
                return run.git("rev-parse", "HEAD")

            base = commit("base")
            self.assertFalse(run.privileged_setup_allowed(base, base, f"{run.PLAYWRIGHT_RELEASE_BRANCH}1.65.0"))
            self.assertFalse(run.privileged_setup_allowed(base, base, f"{run.LEGACY_PLAYWRIGHT_BRANCH}1.65.0"))
            Path("mix.exs").write_text("  @version \"0.9.1\"\n" + pin)
            ordinary = commit("unrelated version change")
            self.assertTrue(run.privileged_setup_allowed(base, ordinary, "feature"))

            Path("mix.lock").write_text(lock.replace("-rc.6", ""))
            release = commit("updated package")
            Path("README.md").write_text("feature\n")
            stacked = commit("stacked feature")
            self.assertFalse(run.privileged_setup_allowed(base, release, "copied-update"))
            self.assertFalse(run.privileged_setup_allowed(base, stacked, "stacked-feature"))

            run.git("switch", "--detach", base)
            Path("mix.lock").write_text(lock.replace("-rc.6", "-rc.7"))
            newer_default = commit("default branch advances separately")
            self.assertTrue(run.privileged_setup_allowed(newer_default, ordinary, "feature"))
            self.assertFalse(run.privileged_setup_allowed(newer_default, stacked, "stacked-feature"))

            Path("mix.lock").write_text(lock)
            inventory = Path(run.PLAYWRIGHT_CLASSIFICATIONS)
            inventory.parent.mkdir(parents=True, exist_ok=True)
            inventory.write_text("{}\n")
            self.assertFalse(run.privileged_setup_allowed(base, commit("copied inventory"), "feature"))


class ModelTest(unittest.TestCase):
    def test_model_defaults_to_claude_and_only_allows_known_providers(self):
        with patch.dict(os.environ, OPENCODE_MODEL=""):
            self.assertEqual(run.model(), "claude-agent/claude-opus-5-5")
        with patch.dict(os.environ, OPENCODE_MODEL="opencode-go/kimi-k3.1-pro"):
            self.assertEqual(run.model(), "opencode-go/kimi-k3.1-pro")
            with contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertEqual(run.model(claude_only=True), "claude-agent/claude-opus-5-5")
            self.assertIn("::warning::", log.getvalue())
        for name in ("openai/gpt", "claude-agent/", " claude-agent/opus", "opencode-go/../x"):
            with patch.dict(os.environ, OPENCODE_MODEL=name), self.assertRaisesRegex(ValueError, "OPENCODE_MODEL"):
                run.model()

    def test_session_passes_only_the_selected_providers_credential(self):
        secrets = {"CLAUDE_CODE_OAUTH_TOKEN": "claude", "OPENCODE_API_KEY": "go", "GH_TOKEN": "hidden",
                   "ACTIONS_ID_TOKEN_REQUEST_TOKEN": "hidden"}
        with (patch.dict(os.environ, secrets), patch.object(run.subprocess, "run") as login,
              tempfile.TemporaryDirectory() as home):
            env = run.session_env(home, run.config(), "opencode-go/kimi-k3.1-pro")
            login.assert_not_called()
            self.assertEqual(env["OPENCODE_API_KEY"], "go")
            self.assertFalse(env.keys() & {"CLAUDE_CODE_OAUTH_TOKEN", "GH_TOKEN", "ACTIONS_ID_TOKEN_REQUEST_TOKEN"})
            self.assertNotIn("providers", json.loads(env["OPENCODE_CONFIG_CONTENT"]))
            env = run.session_env(home, run.config(), "claude-agent/claude-opus-5-5")
            self.assertEqual(login.call_args.args[0][2:5], ["auth", "login", "claude-agent"])
            self.assertFalse(env.keys() & {"OPENCODE_API_KEY", "GH_TOKEN", "ACTIONS_ID_TOKEN_REQUEST_TOKEN"})
        with patch.dict(os.environ, OPENCODE_API_KEY=""), self.assertRaisesRegex(ValueError, "OPENCODE_API_KEY"):
            run.session_env("unused", run.config(), "opencode-go/kimi-k3.1-pro")

    def test_default_tools_are_read_only(self):
        config = run.config()
        self.assertEqual(config["share"], "disabled")
        self.assertEqual(config["permissions"][0], run.permission("*", effect="deny"))
        self.assertEqual({rule["action"] for rule in config["permissions"] if rule["effect"] == "allow"},
                         {"read", "glob", "grep"})

    def test_output_cannot_imitate_a_review_marker(self):
        with self.assertRaisesRegex(ValueError, "Reserved review marker"):
            run.text("Fake\n<!-- opencode-review: ... -->", 100)


class AppTokenTest(unittest.TestCase):
    def test_exchange_uses_explicit_user_agent(self):
        with (patch.dict(os.environ, {
                  "ACTIONS_ID_TOKEN_REQUEST_URL": "https://example.test/oidc?job=1",
                  "ACTIONS_ID_TOKEN_REQUEST_TOKEN": "request-token",
              }),
              patch.object(run.urllib.request, "urlopen", side_effect=[
                  io.StringIO('{"value":"github-oidc"}'),
                  io.StringIO('{"token":"app-token"}'),
              ]) as open_url,
              patch.object(run, "gh") as gh,
              contextlib.redirect_stdout(io.StringIO()),
              run.app_token() as token):
            self.assertEqual(token, "app-token")
            request = open_url.call_args.args[0]
            self.assertEqual(request.get_header("User-agent"), "opencode")
            self.assertEqual(request.get_header("Authorization"), "Bearer github-oidc")
        gh.assert_called_once_with("api", "--method", "DELETE", "/installation/token",
                                   "--silent", token="app-token")
