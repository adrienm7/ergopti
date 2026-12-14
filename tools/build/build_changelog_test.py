# tools/build/build_changelog_test.py
"""Keep tool attribution and private agent session links out of release notes."""

import os
import subprocess
import tempfile
import unittest

from build_changelog import clean_body, previous_tag


class CleanBodyTests(unittest.TestCase):
    def test_tool_attribution_never_reaches_the_release_body(self):
        body = (
            "Explain why the change was needed.\n"
            "\n"
            "Co-Authored-By: Some Tool <noreply@example.invalid>\n"
            "co-authored-by: Other Tool <bot@example.invalid>\n"
            "Claude-Session: https://claude.ai/code/session_01ABCDEF\n"
            "See https://claude.ai/code/session_01ABCDEF for the transcript.\n"
        )
        self.assertEqual(clean_body(body), "  Explain why the change was needed.")

    def test_ordinary_body_lines_survive(self):
        body = "First line.\n\nSee https://claude.ai/ for the product.\n"
        self.assertEqual(
            clean_body(body),
            "  First line.\n  \n  See https://claude.ai/ for the product.",
        )


class PreviousTagTests(unittest.TestCase):
    def test_a_fast_prerelease_never_starts_the_next_release_changelog(self):
        with tempfile.TemporaryDirectory() as repo:
            env = {
                **os.environ,
                "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_CONFIG_GLOBAL": os.devnull,
                "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.invalid",
                "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.invalid",
            }

            def git(*args):
                subprocess.run(("git", *args), cwd=repo, env=env, check=True, capture_output=True)

            git("init", "--quiet")
            for message, tag in (
                ("first", "v1.1.6-dev.2"),
                ("fix", "v1.1.6-dev.2.fast.1"),
                ("next", None),
            ):
                git("commit", "--quiet", "--allow-empty", "-m", message)
                if tag:
                    git("tag", tag)
            previous = os.getcwd()
            os.chdir(repo)
            try:
                self.assertEqual(previous_tag("push", "v1.1.6-dev.3"), "v1.1.6-dev.2")
            finally:
                os.chdir(previous)


if __name__ == "__main__":
    unittest.main()
