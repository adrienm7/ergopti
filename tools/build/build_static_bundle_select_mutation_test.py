"""What the Windows bundle holds: the files a manifest selects, or a refusal."""

import unittest

from build_static_bundle_mutation_support import BUNDLE, RepoCase, entry, manifest

GROUP = {"name": "tests", "globs": ["**/*.test"], "why": "fixtures"}


class Selecting(RepoCase):
    def test_folders_and_files_ship_at_their_destination_and_groups_are_counted(self):
        for name in ("app/b.txt", "app/sub/a.txt", "app/1.test", "app/sub/2.test", "one.dll"):
            self.file(name)
        idle = {"name": "idle", "globs": ["nothing"], "why": "w"}
        selection = self.resolved(
            manifest(
                include=[entry("app", "x"), entry("one.dll", "v/one.dll")], exclude=[GROUP, idle]
            )
        )
        self.assertEqual(self.arcnames(selection), ["x/b.txt", "x/sub/a.txt", "v/one.dll"])
        self.assertEqual(selection.excluded, {"tests": 2, "idle": 0})
        self.assertEqual(selection.unbuilt, ())

    def test_a_missing_include_stops_the_build(self):
        self.refusal(manifest(), "include source 'app' does not exist")

    def test_a_not_shipped_path_stops_the_build_but_its_neighbours_ship(self):
        self.file("app/secretly.txt")
        blocked = [{"path": "app/secret", "why": "w"}]
        self.assertEqual(
            self.arcnames(self.resolved(manifest(not_shipped=blocked))), ["app/secretly.txt"]
        )
        self.file("app/secret/key")
        self.refusal(manifest(not_shipped=blocked), "'app/secret/key' is declared not_shipped")
        single = [{"path": "app/secretly.txt", "why": "w"}]
        self.refusal(manifest(not_shipped=single), "'app/secretly.txt'", "not_shipped")

    def test_two_sources_for_one_destination_stop_the_build(self):
        self.file("app/a")
        self.file("other/a")
        self.refusal(
            manifest(include=[entry("app", "d"), entry("other", "d")]),
            "'d/a' is shipped from both 'app/a' and 'other/a'",
        )


class Required(RepoCase):
    def setUp(self):
        super().setUp()
        self.file("app/a")
        self.file("build.ps1")

    def test_a_required_asset_must_exist_and_ship_where_it_says(self):
        self.assertEqual(len(self.resolved(manifest(required=[entry("app/a")])).files), 1)
        self.refusal(manifest(required=[entry("app/gone")]), "'app/gone' does not exist")
        self.refusal(
            manifest(required=[entry("app/a", "elsewhere")]),
            "'app/a' is not shipped at 'elsewhere'",
        )
        self.file("loose")
        self.refusal(manifest(required=[entry("loose")]), "'loose' is not shipped at 'loose'")

    def test_an_unbuilt_asset_is_refused_when_writing_and_listed_otherwise(self):
        data = manifest(required=[entry("app/built.dll", built_by="build.ps1")])
        self.refusal(data, "'app/built.dll' does not exist")
        selection = self.resolved(data, require_built=False)
        self.assertEqual([asset.source for asset in selection.unbuilt], ["app/built.dll"])
        self.assertEqual(self.arcnames(selection), ["app/a"])

    def test_a_built_asset_is_not_reported_as_unbuilt(self):
        self.file("app/built.dll")
        data = manifest(required=[entry("app/built.dll", built_by="build.ps1")])
        selection = self.resolved(data, require_built=False)
        self.assertEqual(selection.unbuilt, ())
        self.assertIn("app/built.dll", self.arcnames(selection))

    def test_listing_still_refuses_a_missing_asset_nobody_builds(self):
        self.refusal(manifest(required=[entry("app/gone")]), "does not exist", require_built=False)

    def test_the_builder_must_exist_even_for_a_present_asset(self):
        self.refusal(
            manifest(required=[entry("app/a", built_by="gone.ps1")]),
            "'app/a' names the missing builder 'gone.ps1'",
        )

    def test_an_unbuilt_asset_must_be_covered_by_an_include_at_its_destination(self):
        for required, excludes in (
            (entry("app/built.dll", "app/other.dll", built_by="build.ps1"), []),
            (entry("out/built.dll", "app/built.dll", built_by="build.ps1"), []),
            (entry("app/x.test", built_by="build.ps1"), [GROUP]),
        ):
            self.refusal(
                manifest(required=[required], exclude=excludes),
                f"'{required['source']}' would not be shipped at '{required['dest']}'",
                require_built=False,
            )


class BuiltOutputs(RepoCase):
    """A single-file include of a build output (a worker's assembly)."""

    def setUp(self):
        super().setUp()
        self.file("build.ps1")
        self.data = manifest(
            include=[entry("w.dll")], required=[entry("w.dll", built_by="build.ps1")]
        )

    def test_absent_it_is_listed_but_cannot_be_written(self):
        selection = self.resolved(self.data, require_built=False)
        self.assertEqual(selection.files, ())
        self.assertEqual([asset.dest for asset in selection.unbuilt], ["w.dll"])
        self.refusal(self.data, "include source 'w.dll' does not exist")

    def test_present_it_ships(self):
        self.file("w.dll")
        for built in (True, False):
            self.assertEqual(
                self.arcnames(self.resolved(self.data, require_built=built)), ["w.dll"]
            )

    def test_an_absent_include_no_builder_makes_is_refused_even_when_listing(self):
        data = manifest(include=[entry("w.dll")], required=[entry("w.dll")])
        self.refusal(data, "include source 'w.dll' does not exist", require_built=False)
        other = dict(self.data, include=[entry("w.dll", "elsewhere.dll")])
        self.refusal(other, "include source 'w.dll' does not exist", require_built=False)


class Compacting(RepoCase):
    def rule(self, *globs):
        return BUNDLE.CompactRule(tuple(map(BUNDLE.glob_to_regex, globs)), ())

    def test_only_the_shipped_sources_the_rule_covers_are_compacted(self):
        self.file("app/a.js")
        self.file("app/a.txt")
        selection = self.resolved(manifest())
        self.assertEqual(BUNDLE.compactable(selection, None, self.tmp), [])
        self.assertEqual(
            BUNDLE.compactable(selection, self.rule("**.js"), self.tmp), [self.tmp / "app/a.js"]
        )
        with self.assertRaises(BUNDLE.BundleError) as raised:
            BUNDLE.compactable(selection, self.rule("**.css"), self.tmp)
        self.assertIn("matches no shipped file", str(raised.exception))


if __name__ == "__main__":
    unittest.main()
