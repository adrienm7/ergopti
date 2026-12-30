"""The release plan, the reused commit, the source hooks and the output path."""

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from stage_macos_managed_ollama_catalogue_mutation_support import (
    CATALOGUE,
    CHANNEL_OWNER_PATH,
    CHANNELS_PATH,
    DEFAULTS_PATH,
    HOOK,
    PREIMAGES,
    UPDATE_CHANNELS_PATH,
    WorldCase,
    commit,
    script,
    write,
)

PLAN = "The actual release plan fields were refused"
OWNER = "The canonical release repository was refused"
TAG = "The release plan tag and version differ"
CHANNEL = "The release plan channel differs from the canonical tag owner"
UNPUBLISHED = "An unpublished CI plan cannot advertise a release"
REUSE = "A stable release never reuses the archive of an earlier commit"
OUTPUT_NAME = "managed_ollama_release.json"


class Publication(WorldCase):
    def plan(self, release, tag, version, channel, inputs=None, **keywords):
        return CATALOGUE.publication(
            self.world.repository,
            inputs or CATALOGUE.Inputs(),
            release=release,
            tag=tag,
            version=version,
            channel=channel,
            **{"node": str(self.world.node), **keywords},
        )

    def test_the_plan_of_an_unpublished_build(self):
        inputs = CATALOGUE.Inputs()
        self.assertEqual(
            self.plan(False, "", "", "dev", inputs),
            {
                "mode": "unpublished-ci",
                "tag": "",
                "version": "",
                "channel": "dev",
                "repository": "own/repo",
            },
        )
        self.assertEqual(
            sorted(inputs.files),
            sorted([self.world.repository / DEFAULTS_PATH, self.world.repository / CHANNELS_PATH]),
        )

    def test_an_unpublished_build_names_no_release(self):
        for tag, version, channel in (("v1", "", "dev"), ("", "1", "dev"), ("", "", "main")):
            with self.subTest(tag=tag, version=version, channel=channel):
                self.refused(UNPUBLISHED, self.plan, False, tag, version, channel)

    def test_the_release_channel_is_asked_to_its_canonical_owner(self):
        log = self.tmp / "asked"
        port = script(
            self.tmp / "port",
            f'#!/bin/sh\nprintf "%s\\n" "$1" "$2" "$(pwd)" > {log}\necho main\n',
        )
        inputs = CATALOGUE.Inputs()
        plan = self.plan(True, "v1.0.0", "1.0.0", "main", inputs, node=str(port))
        self.assertEqual(
            plan,
            {
                "mode": "planned-release",
                "tag": "v1.0.0",
                "version": "1.0.0",
                "channel": "main",
                "repository": "own/repo",
            },
        )
        owner = self.world.repository / CHANNEL_OWNER_PATH
        self.assertEqual(
            log.read_text().splitlines(), [str(owner), "v1.0.0", str(self.world.repository)]
        )
        self.assertIn(owner, inputs.files)
        self.assertIn(self.world.repository / UPDATE_CHANNELS_PATH, inputs.files)
        self.refused(CHANNEL, self.plan, True, "v1.0.0", "1.0.0", "dev", node=str(port))

    def test_a_release_tag_is_the_version_after_a_v(self):
        for tag, version in (("", ""), ("v1", "2"), ("1", "1"), ("v1", "v1")):
            with self.subTest(tag=tag, version=version):
                self.refused(TAG, self.plan, True, tag, version, "main")

    def test_plan_fields_have_their_types(self):
        for fields in (
            (1, "", "", "dev"),
            (None, "", "", "dev"),
            (False, None, "", "dev"),
            (False, "", 3, "dev"),
            (False, "", "", None),
        ):
            with self.subTest(fields=fields):
                self.refused(PLAN, self.plan, *fields)

    def test_the_release_repository_is_a_plain_name(self):
        path = self.world.repository / DEFAULTS_PATH
        for bad in ("", "-a", ".a", "a/b", "a b", "a\n", 5, None):
            for key in ("owner", "repo"):
                with self.subTest(key=key, bad=bad):
                    write(path, {"github": {"owner": "o", "repo": "r", key: bad}})
                    self.refused(OWNER, self.plan, False, "", "", "dev")
        write(path, {"github": {"owner": "A0._-", "repo": "z"}})
        self.assertEqual(self.plan(False, "", "", "dev")["repository"], "A0._-/z")

    def test_node_defaults_to_the_one_on_the_path(self):
        with mock.patch.object(CATALOGUE, "run", return_value="main") as port:
            CATALOGUE.publication(
                self.world.repository,
                CATALOGUE.Inputs(),
                release=True,
                tag="v1",
                version="1",
                channel="main",
            )
        self.assertEqual(port.call_args.args[0][0], "node")


class Reuse(WorldCase):
    def admit(self, release, channel, reused):
        return CATALOGUE.admit_reuse(
            SimpleNamespace(release=release, release_channel=channel, reused_arm64_commit=reused)
        )

    def test_only_a_build_that_is_not_a_stable_release_reuses(self):
        commit_id = "a" * 40
        for release, channel in ((False, "dev"), (False, "main"), (True, "dev")):
            self.assertEqual(self.admit(release, channel, commit_id), commit_id)
        self.refused(REUSE, self.admit, True, "main", commit_id)
        for bad in ("a" * 39, "a" * 41, "A" * 40):
            self.refused(REUSE, self.admit, False, "dev", bad)
        self.assertEqual(self.admit(True, "main", ""), "")


class SourceOutputs(WorldCase):
    def outputs(self, inputs=None, go=None):
        return CATALOGUE.source_outputs(
            self.world.repository,
            self.world.source,
            self.world.contract,
            inputs or CATALOGUE.Inputs(),
            go or self.world.go,
        )

    def test_hooks_are_rebuilt_on_a_private_copy_with_the_pinned_formatter(self):
        temporary = self.tmp / "scratch"
        temporary.mkdir()
        inputs = CATALOGUE.Inputs()
        with mock.patch.object(CATALOGUE.tempfile, "tempdir", str(temporary)):
            fingerprint, hooks, capability = self.outputs(inputs)
        self.assertEqual(fingerprint, self.world.fingerprint())
        self.assertEqual(hooks, self.world.hooks())
        self.assertEqual(capability, self.world.capability_hash())
        self.assertEqual(list(temporary.iterdir()), [])
        self.assertEqual((self.world.source / HOOK).read_bytes(), PREIMAGES[HOOK])
        expected = [self.world.source / name for name in [*PREIMAGES, "LICENSE"]]
        expected += [
            self.world.repository / name for name in self.world.contract["source_fingerprint_paths"]
        ]
        expected += [self.world.go, self.world.go.with_name("gofmt")]
        self.assertEqual(sorted(inputs.files), sorted(expected))

    def test_the_private_copy_is_named_after_its_owner(self):
        seen = []
        real = CATALOGUE.digest

        def digest(path):
            seen.append(path)
            return real(path)

        with mock.patch.object(CATALOGUE, "digest", digest):
            self.outputs()
        private = [path for path in seen if path.name == Path(HOOK).name][-1]
        self.assertTrue(private.parents[1].name.startswith("managed-ollama-catalogue-"))

    @unittest.skipIf(
        sys.version_info < (3, 13), "the standard library tells a loop of links another way"
    )
    def test_a_go_that_links_to_itself_is_an_operating_system_failure(self):
        loop = self.tmp / "go"
        loop.symlink_to(loop)
        with self.assertRaises(OSError):
            self.outputs(go=loop)

    def test_a_linked_go_is_followed_to_the_formatter_beside_it(self):
        link = self.tmp / "elsewhere" / "go"
        link.parent.mkdir()
        link.symlink_to(self.world.go)
        self.assertEqual(self.outputs(go=link)[1], self.world.hooks())

    def test_another_commit_is_refused(self):
        commit(self.world.source)
        self.refused("The upstream source checkout commit differs", self.outputs)

    def test_a_dirty_checkout_is_refused(self):
        write(self.world.source / "untracked", b"x")
        self.refused("The upstream source checkout is not clean", self.outputs)

    def test_another_preimage_is_refused(self):
        self.world.contract["upstream_preimages"]["go.mod"] = "0" * 64
        self.refused("An upstream source preimage differs", self.outputs)

    def test_another_go_version_is_refused(self):
        self.world.contract["go_version"] = "go9.9.9"
        self.refused("The source verifier requires the pinned Go formatter", self.outputs)


class Output(WorldCase):
    def output(self, requested):
        return CATALOGUE.catalogue_output(self.world.repository, self.world.source, requested)

    def test_the_output_is_absolute_resolved_and_not_created(self):
        real = self.tmp / "real"
        real.mkdir()
        (self.tmp / "alias").symlink_to(real)
        self.assertEqual(self.output(self.tmp / "alias" / OUTPUT_NAME), real / OUTPUT_NAME)
        relative = Path("nowhere") / OUTPUT_NAME
        self.assertEqual(self.output(relative), Path.cwd().resolve() / relative)
        self.assertFalse((Path.cwd() / "nowhere").exists())

    def test_only_the_catalogue_name_is_written(self):
        self.refused("The catalogue output basename was refused", self.output, self.tmp / "a.json")

    def test_the_checkouts_are_protected_but_for_the_build_folder(self):
        inside = self.world.repository / "build" / "x" / OUTPUT_NAME
        self.assertEqual(self.output(inside), inside)
        checkout = "A generated catalogue cannot replace source/runtime checkout files"
        for folder in ("", "data", "builds", "a/build"):
            with self.subTest(folder=folder):
                self.refused(checkout, self.output, self.world.repository / folder / OUTPUT_NAME)
        upstream = "A generated catalogue cannot modify the upstream source checkout"
        self.refused(upstream, self.output, self.world.source / "build" / OUTPUT_NAME)

    def test_an_existing_file_or_dangling_link_is_kept(self):
        owned = "The catalogue output is already owned"
        path = write(self.tmp / "a" / OUTPUT_NAME, b"kept")
        self.refused(owned, self.output, path)
        self.assertEqual(path.read_bytes(), b"kept")
        dangling = self.tmp / "b" / OUTPUT_NAME
        dangling.parent.mkdir()
        dangling.symlink_to(self.tmp / "missing")
        self.refused(owned, self.output, dangling)


if __name__ == "__main__":
    unittest.main()
