#!/usr/bin/env python3
# tools/diagnostics/updates/published_releases_test.py
"""Check which published releases an update proof starts from."""

import unittest

from published_releases import OLDEST_TAG, choose_releases

ARCHIVES = ("current.zip", "former.zip")


def release(tag, prerelease=False, draft=False, assets=ARCHIVES):
    """Return one release as GitHub's API describes it."""
    return {
        "tag_name": tag,
        "prerelease": prerelease,
        "draft": draft,
        "assets": [{"name": name} for name in assets],
    }


class ReleaseChoice(unittest.TestCase):
    """Which published releases a proof starts from."""

    def tags(self, releases, excluded=None):
        return [entry["tag"] for entry in choose_releases(releases, ARCHIVES, excluded)]

    def test_the_oldest_the_last_stable_and_the_last_prerelease_are_chosen(self):
        releases = [
            release("v1.2.1-dev.7", prerelease=True),
            release("v1.2.1-dev.6", prerelease=True),
            release("v1.2.0"),
            release(OLDEST_TAG),
        ]
        self.assertEqual(self.tags(releases), [OLDEST_TAG, "v1.2.0", "v1.2.1-dev.7"])

    def test_the_release_being_published_and_drafts_are_skipped(self):
        releases = [
            release("v1.3.0"),
            release("v1.2.9", draft=True),
            release("v1.2.0"),
            release(OLDEST_TAG),
        ]
        self.assertEqual(self.tags(releases, "v1.3.0"), [OLDEST_TAG, "v1.2.0"])

    def test_a_release_with_only_the_former_name_uses_it(self):
        chosen = choose_releases([release(OLDEST_TAG, assets=ARCHIVES[1:])], ARCHIVES)
        self.assertEqual(chosen, [{"tag": OLDEST_TAG, "archive": ARCHIVES[1]}])

    def test_a_missing_oldest_release_is_an_error(self):
        with self.assertRaises(RuntimeError):
            choose_releases([release("v1.2.0")], ARCHIVES)


if __name__ == "__main__":
    unittest.main()
