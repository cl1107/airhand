"""Only disposable local repositories. No network, credentials, push or GitHub mutation."""
from pathlib import Path
import os
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parent


class MergeStable(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.cwd = Path(self.tmp.name)
        self.env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        self.call("git", "init", "-qb", "main")
        self.call("git", "config", "user.email", "test@example.invalid")
        self.call("git", "config", "user.name", "Test")
        ci = self.cwd / ".github/workflows/test.yml"
        ci.parent.mkdir(parents=True)
        ci.write_text("name: initial\n")
        self.write("0\n" * 20 + "middle\n" * 15 + "last\n")
        self.base = self.commit("base")
        self.call("git", "switch", "-qc", "personal/desktop")
        self.write("PERSONAL\n" + "0\n" * 19 + "middle\n" * 15 + "last\n")
        (self.cwd / "personal-only.txt").write_text("added\n")
        self.old = self.commit("private changes")

    def call(self, *args, check=True, env=None):
        return subprocess.run(args, cwd=self.cwd, env=env or self.env, capture_output=True, text=True, check=check)

    def sha(self, ref):
        return self.call("git", "rev-parse", ref).stdout.strip()

    def write(self, text):
        (self.cwd / "app").write_text(text)

    def commit(self, msg):
        self.call("git", "add", ".")
        self.call("git", "commit", "-qm", msg)
        return self.sha("HEAD")

    def start_upstream(self):
        self.call("git", "switch", "-qc", "incoming", self.base)

    def merge(self, new):
        return self.call("bash", str(SCRIPTS / "personal-merge-stable.sh"),
                         self.base, self.old, new, "v0.6.1", check=False)

    def test_merge_keeps_overlay_even_if_upstream_edits_same_file(self):
        self.start_upstream()
        p = self.cwd / "app"
        p.write_text(p.read_text().replace("last", "new ending"))
        new = self.commit("change separate lines")
        result = self.merge(new)
        self.assertEqual(result.returncode, 0, result.stderr)
        candidate = result.stdout.strip()
        self.assertEqual(self.sha(candidate + "^1"), self.old)
        self.assertEqual(self.sha(candidate + "^2"), new)
        self.assertEqual(self.sha("personal/desktop"), self.old)
        self.assertTrue(p.read_text().startswith("PERSONAL\n"))
        self.assertIn("new ending", p.read_text())
        self.assertEqual((self.cwd / "personal-only.txt").read_text(), "added\n")

    def test_conflict_does_not_move_branch(self):
        self.start_upstream()
        self.write("different rewrite\n")
        result = self.merge(self.commit("break compatibility"))
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.sha("personal/desktop"), self.old)

    def test_new_workflow_requires_manual_review_even_after_clean_merge(self):
        self.start_upstream()
        (self.cwd / ".github/workflows/new.yml").write_text("name: changed\n")
        result = self.merge(self.commit("add workflow"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("require owner review", result.stderr)
        self.assertEqual(self.sha("personal/desktop"), self.old)

    def test_absorbed_private_hunk_is_not_silently_retired(self):
        self.start_upstream()
        self.call("git", "checkout", self.old, "--", "personal-only.txt")
        result = self.merge(self.commit("adopt one personal change"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Personal changes differ", result.stderr)
        self.assertEqual(self.sha("personal/desktop"), self.old)

    def test_already_current_defers_to_owner_build_unless_explicit_rebuild(self):
        self.call("git", "tag", "v0.6.0", self.base)
        self.call("git", "remote", "add", "origin", str(self.cwd))
        self.call("git", "config", f"url.{self.cwd.as_uri()}.insteadOf", "https://github.com/sqlpxc/airhand.git")
        fake = self.cwd / "bin"
        fake.mkdir()
        gh = fake / "gh"
        gh.write_text("#!/bin/sh\nprintf 'v0.6.0\\n'\n")
        gh.chmod(0o755)
        for force in [False, True]:
            with self.subTest(force=force):
                out = self.cwd / ("outputs-" + str(force))
                env = dict(self.env, PATH=f"{fake}:{self.env['PATH']}", GITHUB_REPOSITORY="cl1107/airhand",
                           GITHUB_REF="refs/heads/main", GITHUB_ACTOR_ID="21985353", GITHUB_OUTPUT=str(out),
                           GITHUB_STEP_SUMMARY=str(self.cwd / "summary"), RUNNER_TEMP=str(self.cwd),
                           FORCE_BUILD=str(force).lower())
                result = self.call("bash", str(SCRIPTS / "personal-desktop-sync.sh"), env=env, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("build=" + str(force).lower(), out.read_text())
                self.assertEqual((self.cwd / "candidate.bundle").exists(), force)
                self.assertEqual(self.sha("personal/desktop"), self.old)


if __name__ == "__main__":
    unittest.main()
