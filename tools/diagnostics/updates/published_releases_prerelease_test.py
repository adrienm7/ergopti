#!/usr/bin/env python3
# tools/diagnostics/updates/published_releases_prerelease_test.py
"""A prerelease older than the last stable release is still a release to update from."""

import unittest

import published_releases as subject
from published_releases_mutation_test import release


class Prerelease(unittest.TestCase):
    def test_the_last_prerelease_is_taken_even_behind_a_newer_stable(self):
        releases = [
            release("v3.0.0"),
            release("v2.0.0-rc.1", prerelease=True),
            release("v1.1.5"),
        ]
        self.assertEqual(
            [entry["tag"] for entry in subject.choose_releases(releases, ["a.zip"])],
            ["v1.1.5", "v3.0.0", "v2.0.0-rc.1"],
        )


if __name__ == "__main__":
    unittest.main()
