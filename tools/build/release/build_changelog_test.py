# tools/build/release/build_changelog_test.py
"""Keep tool attribution and private agent session links out of release notes."""

import contextlib
import os
import pathlib
import subprocess
import tempfile
import unittest

from build_changelog import (
    HIGHLIGHTS_FILE,
    HIGHLIGHTS_HEADING,
    REPO_ROOT,
    clean_body,
    highlight_notes,
    highlights_base,
    new_highlights,
    previous_tag,
    render,
)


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


@contextlib.contextmanager
def repository():
    """A private repository as the working directory, and the way to run git in it."""
    env = {
        **os.environ,
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_AUTHOR_NAME": "Test",
        "GIT_AUTHOR_EMAIL": "test@example.invalid",
        "GIT_COMMITTER_NAME": "Test",
        "GIT_COMMITTER_EMAIL": "test@example.invalid",
    }
    previous = os.getcwd()
    with tempfile.TemporaryDirectory() as folder:

        def git(*args):
            subprocess.run(("git", *args), cwd=folder, env=env, check=True, capture_output=True)

        git("init", "--quiet")
        os.chdir(folder)
        try:
            yield git
        finally:
            os.chdir(previous)


class HighlightsTests(unittest.TestCase):
    def release(self, git, notes, tag=None):
        path = pathlib.Path(HIGHLIGHTS_FILE)
        path.parent.mkdir(exist_ok=True)
        path.write_text(
            f"# Title\n\n- a rule, not a note\n\n{HIGHLIGHTS_HEADING}\n\n"
            + "".join(f"- {n}\n" for n in notes),
            encoding="utf-8",
        )
        git("add", "--", HIGHLIGHTS_FILE)
        git("commit", "--quiet", "--allow-empty", "-m", "fix: change")
        if tag:
            git("tag", tag)

    def test_moved_lines_repeat_nothing_and_an_edited_one_replaces_the_former(self):
        with repository() as git:
            self.release(git, ["one", "two", "three"], "v1.0.0")
            self.release(git, ["three", "draft", "one", "two"])
            self.assertEqual(new_highlights("v1.0.0", "HEAD"), ["draft"])
            self.release(git, ["two", "final", "three", "one", "final"])
            self.assertEqual(new_highlights("v1.0.0", "HEAD"), ["final"])

    def test_a_stable_release_shows_what_its_prereleases_showed(self):
        with repository() as git:
            self.release(git, ["old"], "v1.0.0")
            self.release(git, ["old", "a"], "v2.0.0-dev.1")
            self.release(git, ["old", "a", "b"])
            self.assertEqual(highlights_base("push", "v2.0.0-dev.2"), "v2.0.0-dev.1")
            self.assertEqual(new_highlights(highlights_base("push", "v2.0.0-dev.2"), "HEAD"), ["b"])
            self.assertEqual(highlights_base("push", "v2.0.0"), "v1.0.0")
            self.assertEqual(new_highlights(highlights_base("push", "v2.0.0"), "HEAD"), ["a", "b"])

    def test_a_release_from_before_the_file_shows_every_note(self):
        with repository() as git:
            git("commit", "--quiet", "--allow-empty", "-m", "first")
            git("tag", "v1.0.0")
            self.release(git, ["one"])
            self.assertEqual(new_highlights("v1.0.0", "HEAD"), ["one"])

    def test_the_notes_open_the_changelog(self):
        commits = [{"sha": "1", "subject": "feat: change", "body": ""}]
        text = render("v1.0.0", commits, ["one"])
        self.assertLess(text.index("### Highlights\n\n- one\n"), text.index("### Features"))
        self.assertNotIn("Highlights", render("v1.0.0", commits, []))

    def test_the_tracked_notes_are_english_lines(self):
        text = (REPO_ROOT / HIGHLIGHTS_FILE).read_text(encoding="utf-8")
        written = [
            n for n in text.partition(f"\n{HIGHLIGHTS_HEADING}\n")[2].splitlines() if n.strip()
        ]
        self.assertTrue(written, "the file keeps its published notes")
        self.assertEqual(len(highlight_notes(text)), len(written), "each note is one list line")
        for note in written:
            # The fast prerelease's notice refuses the same letters and quotes.
            self.assertNotRegex(
                note, "[éèêëàâçîïôœùûÉÈÊÀÂÇÎÔŒÙ«»]", "release notes are written in English"
            )


class PreviousTagTests(unittest.TestCase):
    def test_a_fast_prerelease_never_starts_the_next_release_changelog(self):
        with repository() as git:
            for message, tag in (
                ("first", "v1.1.6-dev.2"),
                ("fix", "v1.1.6-dev.2.fast.1"),
                ("next", None),
            ):
                git("commit", "--quiet", "--allow-empty", "-m", message)
                if tag:
                    git("tag", tag)
            self.assertEqual(previous_tag("push", "v1.1.6-dev.3"), "v1.1.6-dev.2")

    def test_only_a_release_starts_the_changelog_of_the_next_one(self):
        # The notes of v2.0.0-dev.1 began at a build of the remap runtime: 2,300 commits
        # and the highlights written before it were missing.
        with repository() as git:
            for message, tag in (
                ("first", "v1.2.1-dev.7"),
                ("runtime", "remap-runtime-v16.3.0-app.11"),
                ("seed", "ci-seed/macos-personal-files-v0.0.0-dev.24"),
                ("next", None),
            ):
                git("commit", "--quiet", "--allow-empty", "-m", message)
                if tag:
                    git("tag", tag)
            self.assertEqual(previous_tag("push", "v2.0.0-dev.1"), "v1.2.1-dev.7")


if __name__ == "__main__":
    unittest.main()
