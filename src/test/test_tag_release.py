import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / ".github/scripts"))
import select_apk


class TagReleaseTests(unittest.TestCase):
    sha = "a" * 40

    def select(self, runs, assets, artifact_id="", *, tag_ref=None):
        def pages(endpoint):
            if "/workflows/" in endpoint:
                return [{"workflow_runs": runs}]
            return [{"artifacts": assets}]

        environment = SimpleNamespace(environ={"GITHUB_REPOSITORY": "team/app"})
        with patch.object(select_apk, "os", environment), patch.object(select_apk, "pages", pages):
            if tag_ref:
                return select_apk.select_for_tag(self.sha, tag_ref)
            return select_apk.select(self.sha, artifact_id)

    def run_info(self, **changes):
        return dict(dict(id=101, head_sha=self.sha, head_branch="main", event="push",
                         conclusion="success", run_attempt=1), **changes)

    def asset(self, **changes):
        return dict(dict(id=42, expired=False, name=f"signed-apk-{self.sha}-1"), **changes)

    def test_unique_artifact(self):
        self.assertEqual(self.select([self.run_info()], [self.asset()]), (101, 42))

    def test_explicit_selection_required_for_ambiguous_builds(self):
        assets = [self.asset(), self.asset(id=43)]
        with self.assertRaises(ValueError):
            self.select([self.run_info()], assets)
        self.assertEqual(self.select([self.run_info()], assets, "43"), (101, 43))
        with self.assertRaises(ValueError):
            self.select([self.run_info()], assets, "44")

    def test_recovers_annotated_tag_after_checkout_replaces_local_ref(self):
        with tempfile.TemporaryDirectory() as directory:
            origin = Path(directory) / "origin"
            checkout = Path(directory) / "checkout"
            tag_ref = "refs/tags/v1.2.0"
            self.git(directory, "init", str(origin))
            self.git(origin, "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgSign=false",
                     "commit", "--allow-empty", "-m", "release candidate")
            self.sha = self.git(origin, "rev-parse", "HEAD")
            self.git(origin, "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "tag.gpgSign=false",
                     "tag", "-a", "v1.2.0", "-m", "Release", "-m", "Artifact-ID: 43")
            tag_object = self.git(origin, "rev-parse", tag_ref)
            lightweight_ref = "refs/tags/v1.2.1"
            self.git(origin, "update-ref", lightweight_ref, self.sha)
            self.git(directory, "clone", "--quiet", str(origin), str(checkout))
            self.git(checkout, "update-ref", tag_ref, self.sha)
            self.assertEqual(self.git(checkout, "cat-file", "-t", tag_ref), "commit")

            run = subprocess.run

            def run_in_checkout(args, **kwargs):
                return run(args, cwd=checkout, **kwargs)

            with patch.object(select_apk.subprocess, "run", run_in_checkout):
                self.assertEqual(
                    self.select([self.run_info()], [self.asset(), self.asset(id=43)], tag_ref=tag_ref),
                    (101, 43, tag_object),
                )
                with self.assertRaisesRegex(ValueError, "does not point to"):
                    select_apk.select_for_tag("0" * 40, tag_ref)

                self.assertEqual(
                    self.select([self.run_info()], [self.asset()], tag_ref=lightweight_ref),
                    (101, 42, self.sha),
                )

    def git(self, directory, *args):
        result = subprocess.run(["git", *args], cwd=directory, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_reject_untrusted_or_unavailable_artifacts(self):
        for changes in [dict(event="pull_request"), dict(conclusion="failure"), dict(head_branch="devops"),
                        dict(head_sha="b" * 40), dict(run_attempt=2)]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.select([self.run_info(**changes)], [self.asset()])
        with self.assertRaises(ValueError):
            self.select([self.run_info()], [self.asset(expired=True)])
