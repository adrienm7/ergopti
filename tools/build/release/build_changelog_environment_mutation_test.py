"""The release changelog with parts of its environment missing."""

import contextlib
import io
import os
import unittest
from unittest import mock

from build_changelog_mutation_test import CHANGELOG, TAGS, Git, log, record


class Environment(unittest.TestCase):
    def run_main(self, answers, environment):
        git = Git(answers)
        with (
            mock.patch.object(CHANGELOG, "run_git", git),
            mock.patch.dict(os.environ, environment, clear=True),
            contextlib.redirect_stdout(io.StringIO()) as out,
        ):
            CHANGELOG.main()
        return out.getvalue(), git.calls

    def test_without_a_repository_name_the_link_leaves_it_blank(self):
        with mock.patch.dict(os.environ, {}, clear=True):
            text = CHANGELOG.render("v1.0.0", [])
        self.assertIn("(https://github.com//releases/tag/v1.0.0)", text)

    def test_without_tag_nor_commit_the_range_stays_open(self):
        _, calls = self.run_main({TAGS: "v1.0.0\n", log(""): record("1", "fix: b")}, {})
        self.assertIn(log(""), calls)

    def test_without_an_earlier_release_every_note_is_new(self):
        notes = CHANGELOG.HIGHLIGHTS_FILE
        answers = {
            # A tag may well be called "None": it is not the absent base.
            ("show", f"None:{notes}"): "\n## Notes\n- first\n",
            ("show", f"abc:{notes}"): "\n## Notes\n- first\n",
        }
        with mock.patch.object(CHANGELOG, "run_git", Git(answers)):
            self.assertEqual(CHANGELOG.new_highlights(None, "abc"), ["first"])


if __name__ == "__main__":
    unittest.main()
