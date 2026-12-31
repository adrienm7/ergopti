"""The release changelog end to end on a literal, faked Git history."""

import contextlib
import importlib.util
import io
import os
import runpy
import subprocess
import sys
import unittest
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE

TOOL = HERE / "release/build_changelog.py"
SPEC = importlib.util.spec_from_file_location("build_changelog_mutation", TOOL)
CHANGELOG = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHANGELOG)

NOTE = "\n\n> _(Changelog truncated — too many commits to display in full on this release page.)_\n\n---\n\n"
ENV = {"EVENT": "release", "TAG": "v2.0.0", "SHA": "abc", "GITHUB_REPOSITORY": "o/r"}


def record(sha, subject, body=""):
    return f"{sha}\x1f{subject}\x1f{body}\x1e\n"


class Git:
    """Answers the exact commands of a release; anything else is empty."""

    def __init__(self, answers):
        self.answers, self.calls = answers, []

    def __call__(self, *args):
        self.calls.append(args)
        return self.answers.get(args, "")


TAGS = ("tag", "--list", "v[0-9]*.[0-9]*.[0-9]*", "--sort=-v:refname")


def log(end):
    return ("log", f"v1.0.0..{end}", "--no-merges", "--pretty=format:%H%x1f%s%x1f%b%x1e")


class Tags(unittest.TestCase):
    def previous(self, listed, current):
        with mock.patch.object(CHANGELOG, "run_git", Git({TAGS: listed})):
            return CHANGELOG.previous_tag("release", current)

    def test_newest_other_tag(self):
        self.assertEqual(self.previous(" v2.0.0 \n\n v1.0.0 \nv0.9.0\n", "v2.0.0"), "v1.0.0")
        self.assertIsNone(self.previous("v2.0.0\n\n", "v2.0.0"))

    def test_no_reachable_tag(self):
        with mock.patch.object(CHANGELOG, "run_git", Git({})):
            self.assertIsNone(CHANGELOG.previous_tag("push", "x"))
            self.assertIsNone(CHANGELOG.highlights_base("push", "v1.0.0"))

    def test_git_failure_reads_as_empty(self):
        with mock.patch.object(
            CHANGELOG.subprocess,
            "check_output",
            side_effect=subprocess.CalledProcessError(1, "git"),
        ):
            self.assertEqual(CHANGELOG.run_git("x"), "")


class Commits(unittest.TestCase):
    def test_records_with_multiline_bodies(self):
        out = record("1", "feat: a", "l1\nl2\x1fkeptZ\n") + "junk\x1ftwo\x1e\n" + record("2", "b")
        git = Git({log("abc"): out})
        with mock.patch.object(CHANGELOG, "run_git", git):
            commits = CHANGELOG.collect_commits("v1.0.0", "abc")
        self.assertEqual(
            commits,
            [
                {"sha": "1", "subject": "feat: a", "body": "l1\nl2\x1fkeptZ"},
                {"sha": "2", "subject": "b", "body": ""},
            ],
        )
        self.assertEqual(git.calls, [log("abc")])

    def test_highlight_spacing_is_normalised(self):
        text = "x\n## Notes\n- a   b \nplain\n"
        self.assertEqual(CHANGELOG.highlight_notes(text), ["a b"])


class Rendering(unittest.TestCase):
    def test_bodies_lose_outer_blank_lines_only(self):
        self.assertEqual(CHANGELOG.clean_body("\n \none\n\ntwo\n\n"), "  one\n  \n  two")
        self.assertEqual(CHANGELOG.clean_body("\n\n"), "")

    def test_bullets(self):
        def classify(subject):
            return CHANGELOG.classify({"subject": subject})

        self.assertEqual(classify("plain words"), (None, "- plain words"))
        self.assertEqual(classify("feat: add x"), ("feat", "- **Add x**"))
        self.assertEqual(classify("fix(menu): crash"), ("fix", "- **Menu: Crash**"))
        self.assertEqual(classify("feat!: drop"), ("feat", "- **⚠️ Drop**"))
        self.assertEqual(classify("feat(api)!: drop"), ("feat", "- **⚠️ Api: Drop**"))

    def test_sections_in_the_fixed_order(self):
        kinds = ["chore", "test", "docs", "style", "refactor", "perf", "fix", "feat"]
        commits = [{"subject": f"{kind}: {kind}", "body": ""} for kind in kinds]
        commits[-1]["body"] = "why"
        commits += [{"subject": "wip: odd", "body": ""}, {"subject": "loose", "body": ""}]
        with mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": "o/r"}):
            text = CHANGELOG.render("v1.0.0", commits, ["note"])
        headings = [
            ("Features", "- **Feat**\n  why"),
            ("Fix", "- **Fix**"),
            ("Performance", "- **Perf**"),
            ("Refactoring", "- **Refactor**"),
            ("Style", "- **Style**"),
            ("Documentation", "- **Docs**"),
            ("Tests", "- **Test**"),
            ("Chores", "- **Chore**"),
        ]
        expected = (
            "## Changelog\n\n"
            "_Commits since [`v1.0.0`](https://github.com/o/r/releases/tag/v1.0.0)._\n\n"
            "### Highlights\n\n- note\n\n"
            + "".join(f"### {title}\n\n{entry}\n" for title, entry in headings)
            + "### Other\n\n- **Odd**\n- loose\n---\n"
        )
        self.assertEqual(text, expected)

    def test_bare_render(self):
        self.assertEqual(CHANGELOG.render(None, []), "## Changelog\n\n---\n")

    def test_truncation(self):
        self.assertEqual(CHANGELOG.truncate_changelog("abc", 3), "abc")
        self.assertEqual(CHANGELOG.truncate_changelog("ab\ncd\nef", 6), "ab\ncd" + NOTE)
        self.assertEqual(CHANGELOG.truncate_changelog("abcdef", 4), "abcd" + NOTE)
        self.assertEqual(CHANGELOG.truncate_changelog("\nabcdef", 4), "" + NOTE)

    def test_release_body_margin(self):
        # GitHub caps a release body at 125 000; 30 000 are left to the workflow.
        self.assertEqual(CHANGELOG.CHANGELOG_MAX_CHARS, 95000)

    def test_first_release(self):
        git = Git(
            {
                ("log", "-1", "--pretty=format:%s", "abc"): "Start\n",
                ("log", "-1", "--pretty=format:%b", "abc"): "Why\n",
            }
        )
        with mock.patch.object(CHANGELOG, "run_git", git):
            self.assertEqual(
                CHANGELOG.render_first_release("abc"), "## Changelog\n\n### Start\n\nWhy\n\n---\n"
            )
        with mock.patch.object(CHANGELOG, "run_git", Git({})):
            self.assertEqual(CHANGELOG.render_first_release("abc"), "## Changelog\n\n### \n\n---\n")


class Main(unittest.TestCase):
    def run_main(self, answers, environment=ENV):
        git = Git(answers)
        out = io.StringIO()
        with (
            mock.patch.object(CHANGELOG, "run_git", git),
            mock.patch.dict(os.environ, environment, clear=True),
            contextlib.redirect_stdout(out),
        ):
            status = CHANGELOG.main()
        return status, out.getvalue(), git.calls

    def test_release_range_and_highlights(self):
        notes = CHANGELOG.HIGHLIGHTS_FILE
        answers = {
            TAGS: "v2.0.0\nv1.0.0\n",
            log("abc"): record("1", "feat: a"),
            (
                "describe",
                "--tags",
                "--abbrev=0",
                "--match=v*",
                "--exclude=*-*",
                "HEAD^",
            ): "v1.0.0\n",
            ("show", f"v1.0.0:{notes}"): "\n## Notes\n- old\n",
            ("show", f"abc:{notes}"): "\n## Notes\n- old\n- new\n",
        }
        status, text, _ = self.run_main(answers)
        self.assertEqual(status, 0)
        self.assertIn("### Highlights\n\n- new\n\n### Features", text)
        self.assertNotIn("old", text)

    def test_a_push_asks_for_the_nearest_tag(self):
        nearest = (
            "describe",
            "--tags",
            "--abbrev=0",
            "--match=v*",
            "--exclude=v*-dev.*.fast.*",
            "HEAD^",
        )
        status, text, calls = self.run_main(
            {nearest: "v1.0.0\n", log("abc"): record("1", "fix: b")}, {**ENV, "EVENT": "push"}
        )
        self.assertEqual(calls[0], nearest)
        self.assertIn("- **B**", text)

    def test_without_sha_the_tag_ends_the_range(self):
        environment = {k: v for k, v in ENV.items() if k != "SHA"}
        status, text, calls = self.run_main(
            {TAGS: "v1.0.0\n", log("v2.0.0"): record("1", "fix: b")}, environment
        )
        self.assertEqual(status, 0)
        self.assertIn("- **B**", text)
        self.assertIn(log("v2.0.0"), calls)

    def test_empty_range_and_first_release(self):
        self.assertEqual(self.run_main({TAGS: "v1.0.0\n"})[:2], (0, ""))
        status, text, calls = self.run_main({("log", "-1", "--pretty=format:%s", "abc"): "First"})
        self.assertEqual((status, text), (0, "## Changelog\n\n### First\n\n---\n"))
        self.assertEqual([call for call in calls if call[0] == "log" and call[1] != "-1"], [])

    def test_long_output_is_truncated_to_the_margin(self):
        answers = {TAGS: "v1.0.0\n", log("abc"): record("1", "fix: b", "x\n" * 60000)}
        text = self.run_main(answers)[1]
        self.assertTrue(text.endswith(NOTE))
        self.assertLessEqual(len(text), 95000 + len(NOTE))
        self.assertGreater(len(text), 94000)

    def test_script_without_environment_is_silent_on_no_history(self):
        with (
            mock.patch.object(subprocess, "check_output", return_value=""),
            mock.patch.dict(os.environ, {}, clear=True),
            mock.patch.object(sys, "path", list(sys.path)),
            contextlib.redirect_stdout(io.StringIO()) as out,
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 0)
        self.assertEqual(out.getvalue(), "## Changelog\n\n### \n\n---\n")

    def test_the_shared_identifiers_are_imported_without_a_bytecode_cache(self):
        seen = []

        class Watch:
            def find_spec(self, name, path=None, target=None):
                if name == "identifiers":
                    seen.append(sys.dont_write_bytecode)

        with (
            mock.patch.dict(sys.modules),
            mock.patch.object(sys, "path", list(sys.path)),
            mock.patch.object(sys, "meta_path", [Watch(), *sys.meta_path]),
            mock.patch.object(sys, "dont_write_bytecode", False),
        ):
            sys.modules.pop("identifiers", None)
            runpy.run_path(str(TOOL))
            restored = sys.dont_write_bytecode
        self.assertEqual((seen, restored), ([True], False))


if __name__ == "__main__":
    unittest.main()
