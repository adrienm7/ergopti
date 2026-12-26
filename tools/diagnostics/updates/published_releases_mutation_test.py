#!/usr/bin/env python3
# tools/diagnostics/updates/published_releases_mutation_test.py
"""Pin the boundaries of published_releases.py: which releases, from which pages."""

import json
import unittest
from types import SimpleNamespace
from unittest import mock

import published_releases as subject


def release(tag, *, prerelease=False, draft=False, names=("a.zip",)):
    return {
        "tag_name": tag,
        "prerelease": prerelease,
        "draft": draft,
        "assets": [{"name": name} for name in names],
    }


class Choice(unittest.TestCase):
    """Which published releases an update proof starts from."""

    def test_only_the_newest_stable_and_the_newest_prerelease_are_taken(self):
        releases = [
            release("v3.0.0-rc.2", prerelease=True),
            release("v3.0.0-rc.1", prerelease=True),
            release("v2.0.0"),
            release("v1.9.0"),
            release("v1.1.5"),
        ]
        self.assertEqual(
            subject.choose_releases(releases, ["a.zip"]),
            [
                {"tag": "v1.1.5", "archive": "a.zip"},
                {"tag": "v2.0.0", "archive": "a.zip"},
                {"tag": "v3.0.0-rc.2", "archive": "a.zip"},
            ],
        )

    def test_the_oldest_release_is_listed_once_when_it_is_also_the_last_stable(self):
        self.assertEqual(
            subject.choose_releases([release("v1.1.5")], ["a.zip"]),
            [{"tag": "v1.1.5", "archive": "a.zip"}],
        )

    def test_the_first_listed_name_wins_over_the_former_one(self):
        releases = [release("v1.1.5", names=("old.zip", "new.zip"))]
        self.assertEqual(
            subject.choose_releases(releases, ["new.zip", "old.zip"])[0]["archive"], "new.zip"
        )

    def test_drafts_the_published_tag_and_releases_without_the_package_are_skipped(self):
        releases = [
            release("v5", draft=True),
            release("v4"),
            release("v3", names=("other.zip",)),
            release("v2"),
            release("v1.1.5"),
        ]
        tags = [e["tag"] for e in subject.choose_releases(releases, ["a.zip"], excluded="v4")]
        self.assertEqual(tags, ["v1.1.5", "v2"])

    def test_the_oldest_and_a_stable_release_are_both_required(self):
        for releases in (
            [release("v2.0.0")],
            [release("v1.1.5", prerelease=True), release("v1.0.0", prerelease=True)],
        ):
            with self.subTest(releases=releases), self.assertRaises(RuntimeError) as caught:
                subject.choose_releases(releases, ["a.zip"])
            self.assertEqual(
                str(caught.exception), "v1.1.5 or the last stable release is not published."
            )


class Reading(unittest.TestCase):
    """The GitHub API is read through gh, three pages of thirty."""

    def test_three_pages_are_joined_in_order(self):
        calls = []

        def gh(command, **options):
            calls.append((command, options))
            return SimpleNamespace(returncode=0, stdout=json.dumps([len(calls)]), stderr="")

        with (
            mock.patch.dict(subject.os.environ, {"GITHUB_REPOSITORY": "o/r"}),
            mock.patch.object(subject.subprocess, "run", side_effect=gh),
        ):
            self.assertEqual(subject.published_releases(), [1, 2, 3])
        self.assertEqual(
            [command for command, _ in calls],
            [["gh", "api", f"repos/o/r/releases?per_page=30&page={n}"] for n in (1, 2, 3)],
        )
        self.assertEqual(calls[0][1], {"capture_output": True, "encoding": "utf-8", "check": False})

    def test_a_refusal_stops_at_once_with_the_tool_error(self):
        refused = SimpleNamespace(returncode=4, stdout="[]", stderr=" denied \n")
        with (
            mock.patch.dict(subject.os.environ, {"GITHUB_REPOSITORY": "o/r"}),
            mock.patch.object(subject.subprocess, "run", return_value=refused) as run,
            self.assertRaises(RuntimeError) as caught,
        ):
            subject.published_releases()
        self.assertEqual(str(caught.exception), "gh failed (4): denied")
        self.assertEqual(run.call_count, 1)


if __name__ == "__main__":
    unittest.main()
