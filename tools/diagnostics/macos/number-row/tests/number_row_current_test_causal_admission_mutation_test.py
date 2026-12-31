# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_admission_mutation_test.py
"""Constants and source admission of the current-fixture causal owner."""

import shutil
import sys
import unittest
from types import ModuleType, SimpleNamespace
from unittest import mock

from number_row_current_test_causal_support import (
    CONTROLS,
    HEAD,
    REPOSITORY,
    ROOTS,
    TEST_PATH,
    Controlled,
    World,
    rel,
    sha,
    subject,
)

OWNER = rel("tools", "diagnostics/macos/number-row/number_row_current_test_causal.py")
NETWORK = rel("tools", "diagnostics/macos/number-row/number_row_current_network_causal.py")
ROSTER = rel("tools", "diagnostics/fixtures/number-row-current-test/build-inputs.json.raw")
STUB = b"""import sys

CONTROL = sys.modules["retained_control"]


def load_core(repo, head, digest):
    CONTROL.loads.append((__name__, __file__, repo, head, digest))
    return CONTROL.core, dict(CONTROL.images)


def source_frame(repo, head, digest):
    CONTROL.frames.append((repo, head, digest))
    return dict(CONTROL.images)
"""


class Constants(unittest.TestCase):
    def test_named_paths_are_the_reviewed_ones(self):
        self.assertEqual(subject.OWNER_PATH, OWNER)
        self.assertEqual(subject.NETWORK_PATH, NETWORK)
        self.assertEqual(subject.ROSTER_PATH, ROSTER)
        self.assertEqual(subject.TEST_PATH, TEST_PATH)
        self.assertEqual(subject.TARGET_ROOTS, ROOTS)
        self.assertEqual(subject.CONTROL_INPUTS, CONTROLS)

    def test_pins_match_the_committed_images(self):
        fixture = (REPOSITORY / TEST_PATH).read_bytes()
        self.assertEqual(subject.NETWORK_SHA, sha((REPOSITORY / NETWORK).read_bytes()))
        self.assertEqual(subject.ROSTER_SHA, sha((REPOSITORY / ROSTER).read_bytes()))
        self.assertEqual(subject.CURRENT_TEST_SHA, sha(fixture))
        self.assertEqual(subject.CURRENT_TEST_BLOB, World.blob(fixture))
        line = fixture.decode().split("\n")[subject.CURRENT_ASSERTION_LINE - 1]
        self.assertIn("XCTAssertThrowsError", line)
        self.assertEqual(subject.sha256(b"x"), sha(b"x"))


class Admission(Controlled):
    """A plain folder standing for the repository; Git facts come from a table."""

    def setUp(self):
        super().setUp()
        self.root = self.folder()
        self.repo = self.fresh(self.root, "repo")
        self.owner = b"# owner\n"
        self.roster = b"{}\n"
        for path, data in ((NETWORK, STUB), (OWNER, self.owner), (ROSTER, self.roster)):
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / path).write_bytes(data)
        self.images = {"a": b"a"}
        self.table = {
            OWNER: [self.owner, "blob", "100644"],
            ROSTER: [self.roster, "blob", "100644"],
        }
        self.control = SimpleNamespace(
            images=self.images,
            loads=[],
            frames=[],
            core=SimpleNamespace(_git_input=lambda repo, head, path: tuple(self.table[path])),
        )
        patch = mock.patch.dict(sys.modules, {"retained_control": self.control})
        patch.start()
        self.addCleanup(patch.stop)
        self.patch(subject, "NETWORK_SHA", sha(STUB))
        self.patch(subject, "ROSTER_SHA", sha(self.roster))
        self.git = self.patch(subject.subprocess, "check_output", return_value=HEAD + "\n")
        self.retained = {**self.images, OWNER: self.owner, ROSTER: self.roster}

    def frame(self, repo=None, head=HEAD, owner_sha=None, retained=None):
        network = ModuleType("network")
        network.source_frame = lambda *a: self.control.frames.append(a) or dict(self.images)
        subject.verify_source_frame(
            network,
            self.control.core,
            repo or self.repo,
            head,
            owner_sha or sha(self.owner),
            retained or self.retained,
        )

    def load(self, repo=None, owner_sha=None):
        return subject.load_dependencies(
            repo or self.repo, HEAD, sha(self.owner) if owner_sha is None else owner_sha
        )

    def aliases(self, path, data):
        """Each way the named file can stop being a regular file of the repository."""
        item = self.repo / path
        twin = self.repo / "twin"
        twin.write_bytes(data)
        item.unlink()
        item.symlink_to(twin)
        yield "linked file"
        item.unlink()
        outside = self.fresh(self.root, "outside")
        parent = item.parent
        shutil.move(str(parent), str(outside / "parent"))
        parent.symlink_to(outside / "parent", target_is_directory=True)
        item.write_bytes(data)
        yield "outside parent"

    def test_load_returns_the_owner_the_core_and_every_admitted_image(self):
        relative = self.repo / ".." / "repo"
        network, core, retained = self.load(relative)
        self.assertIs(core, self.control.core)
        self.assertEqual(retained, self.retained)
        self.assertEqual(network.__file__, str(self.repo / NETWORK))
        name = "retained_number_row_network_owner"
        self.assertEqual(self.control.loads, [(name, network.__file__, self.repo, HEAD, sha(STUB))])
        self.assertEqual(self.control.frames, [(self.repo, HEAD, sha(STUB))])

    def test_load_refuses_a_changed_or_linked_companion(self):
        item = self.repo / NETWORK
        item.write_bytes(STUB + b"# changed\n")
        self.refused("unchanged network companion required", self.load)
        for case in self.aliases(NETWORK, STUB):
            with self.subTest(case=case):
                self.refused("unchanged network companion required", self.load)
                return

    def test_load_refuses_a_companion_that_is_not_a_file(self):
        item = self.patch(subject.Path, "is_file", return_value=False)
        self.refused("unchanged network companion required", self.load)
        item.assert_called()

    def test_load_refuses_an_unbound_owner(self):
        message = "independently bound committed current-test owner required"
        for digest in (7, "", "0" * 63, sha(self.owner).upper(), "0" * 64):
            with self.subTest(digest=digest):
                self.refused(message, self.load, owner_sha=digest)
        self.table[OWNER][2] = "100755"
        self.refused(message, self.load)
        self.table[OWNER][2] = "100644"
        (self.repo / OWNER).write_bytes(b"# edited\n")
        self.refused(message, self.load)

    def test_load_refuses_an_unbound_roster(self):
        message = "independently bound committed current-build roster required"
        self.table[ROSTER][2] = "100755"
        self.refused(message, self.load)
        self.table[ROSTER] = [b"other", "blob", "100644"]
        (self.repo / ROSTER).write_bytes(b"other")
        self.refused(message, self.load)
        self.table[ROSTER][0] = self.roster
        self.refused(message, self.load)

    def test_load_refuses_an_aliased_owner(self):
        for case in self.aliases(OWNER, self.owner):
            with self.subTest(case=case):
                self.refused("independently bound committed current-test owner required", self.load)

    def test_load_refuses_an_aliased_roster(self):
        for case in self.aliases(ROSTER, self.roster):
            with self.subTest(case=case):
                self.refused(
                    "independently bound committed current-build roster required", self.load
                )

    def test_frame_accepts_the_unchanged_sources(self):
        self.frame()
        self.assertEqual(self.control.frames, [(self.repo, HEAD, sha(STUB))])
        self.git.assert_called_once_with(["git", "rev-parse", "HEAD"], cwd=self.repo, text=True)

    def test_frame_refuses_every_changed_fact(self):
        message = "current-test source frame changed"
        for path in (OWNER, ROSTER):
            with self.subTest(mode=path):
                self.table[path][2] = "100755"
                self.refused(message, self.frame)
                self.table[path][2] = "100644"
            with self.subTest(bytes=path):
                image = (self.repo / path).read_bytes()
                (self.repo / path).write_bytes(b"edited")
                self.refused(message, self.frame)
                (self.repo / path).write_bytes(image)
        self.refused(message, self.frame, owner_sha="0" * 64)
        self.refused(message, self.frame, retained={**self.retained, "a": b"b"})
        self.table[ROSTER][0] = b"other"
        (self.repo / ROSTER).write_bytes(b"other")
        self.refused(message, self.frame, retained={**self.retained, ROSTER: b"other"})

    def test_frame_refuses_a_member_that_is_not_a_file(self):
        real = subject.Path.is_file
        for path in (OWNER, ROSTER):
            with (
                self.subTest(path=path),
                mock.patch.object(
                    subject.Path,
                    "is_file",
                    lambda item, path=path: item != self.repo / path and real(item),
                ),
            ):
                self.refused("current-test source frame changed", self.frame)

    def test_frame_refuses_an_aliased_owner(self):
        for case in self.aliases(OWNER, self.owner):
            with self.subTest(case=case):
                self.refused("current-test source frame changed", self.frame)

    def test_frame_refuses_an_aliased_roster(self):
        for case in self.aliases(ROSTER, self.roster):
            with self.subTest(case=case):
                self.refused("current-test source frame changed", self.frame)

    def test_frame_refuses_a_moved_head(self):
        self.git.return_value = "b" * 40 + "\n"
        self.refused("current-test source commit changed after owner admission", self.frame)


if __name__ == "__main__":
    unittest.main()
