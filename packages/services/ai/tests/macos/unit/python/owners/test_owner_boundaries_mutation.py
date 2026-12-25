# packages/services/ai/tests/macos/unit/python/owners/test_owner_boundaries_mutation.py

"""Pin refusal order, cleanup debt and dependency identity of the macOS owners."""

import importlib.util
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

from daemon_authority_support import AUTH, Fixture
from mounted_tree import load_subject, shared_tree
from source_alias_owner_support import OWNER, REFUSAL, Layout

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
try:
    from suspended_image_host import Host
finally:
    sys.path.pop(0)

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "common/integration/python"))
try:
    from source_alias_support import buried_runtime, root_swapped_for_link
finally:
    sys.path.pop(0)

BOOTSTRAP = load_subject("ollama_bootstrap_owner")
HINTS = load_subject("ollama_hint_metadata")
GUARDIAN = load_subject("trusted_native_guardian")


class DependencyIdentity(unittest.TestCase):
    def test_every_loaded_dependency_keeps_a_name_for_its_tracebacks(self):
        actual = importlib.util.spec_from_file_location

        def stand_in(name, _, *arguments, **options):
            # The engine lives in the driver tree; only its given name matters here.
            return actual(name, __file__.replace("test_owner_boundaries_mutation", "mounted_tree"))

        with patch.object(importlib.util, "spec_from_file_location", stand_in):
            engine = GUARDIAN.load_engine()
        for module in (
            AUTH.OWNER,
            AUTH.POLICY,
            BOOTSTRAP.OWNER,
            BOOTSTRAP.POLICY,
            OWNER.POLICY,
            engine,
        ):
            with self.subTest(module=module):
                self.assertTrue(module.__name__)

    def test_the_default_guardian_module_keeps_a_name(self):
        owner = Host(self).build(outgoing=False)
        self.assertTrue(type(owner._default_guardian).__module__)

    def test_a_refusal_built_by_keyword_still_states_its_reason(self):
        for refusal in (HINTS.MetadataRefusal, AUTH.ImageRefusal, GUARDIAN.GuardianRefusal):
            with self.subTest(refusal=refusal.__name__):
                self.assertEqual(str(refusal(reason="cleanup")), "cleanup")


class GuardianGrammar(unittest.TestCase):
    def test_a_refusal_line_after_the_image_proof_is_a_protocol_fault(self):
        host = Host(self)
        owner = host.build()
        owner.image_ready = True
        with self.assertRaises(host.module.ImageRefusal) as caught:
            owner._parse(b"V1 REFUSED 0")
        self.assertEqual(str(caught.exception), "protocol")
        self.assertIsNone(owner.public_receipt()["refused"])


class AuthorityRereading(Fixture):
    def test_a_file_swapped_for_a_link_to_itself_after_opening_is_refused(self):
        self.publish()
        actual = os.open
        name = self.session.name
        moved = self.session.directory / "moved"

        def fake(path, *arguments, **options):
            descriptor = actual(path, *arguments, **options)
            if path == name and not moved.exists():
                self.session.path.rename(moved)
                self.session.path.symlink_to(moved)
            return descriptor

        with patch.object(os, "open", fake), shared_tree():
            self.assert_refusal(
                "session",
                AUTH.read_pair,
                self.session.directory,
                name,
                self.policy,
                os.geteuid(),
                progress=lambda: None,
            )


class AliasAcquisition(Layout):
    def test_a_root_replaced_by_a_link_is_refused_before_any_name_is_made(self):
        moved = self.anchor / "moved"
        with root_swapped_for_link(self.root, moved):
            with patch.object(os, "mkdir", wraps=os.mkdir) as mkdir:
                self.refused()
        mkdir.assert_not_called()

    def test_the_climb_to_the_anchor_is_bounded_by_the_named_path(self):
        self.build(buried_runtime(self.anchor))
        self.refused_before_the_lease()

    def test_a_name_that_is_not_the_retained_source_states_an_admission_refusal(self):
        self.binary.rename(self.root / "kept")
        self.binary.write_bytes(self.content)
        self.refused()

    def test_an_image_of_another_file_states_an_admission_refusal(self):
        actual = os.mkdir

        def mkdir(*arguments, **options):
            actual(*arguments, **options)
            # The retained source keeps two links while its name moves to a copy.
            os.link(self.binary, self.anchor / "first")
            os.link(self.binary, self.anchor / "second")
            self.binary.unlink()
            self.binary.write_bytes(self.content)
            self.binary.chmod(0o755)

        with patch.object(os, "mkdir", mkdir):
            self.refused()
        self.assert_clean()

    def test_a_lease_replaced_by_a_file_fails_as_not_a_directory(self):
        actual = os.mkdir

        def mkdir(name, *arguments, **options):
            actual(name, *arguments, **options)
            os.rmdir(name, dir_fd=options["dir_fd"])
            os.close(os.open(name, os.O_CREAT | os.O_WRONLY, 0o600, dir_fd=options["dir_fd"]))

        with patch.object(os, "mkdir", mkdir):
            error = self.refused("operation")
        self.assertIsInstance(error.primary, NotADirectoryError)

    def test_an_image_that_never_opened_is_reported_as_cleanup_debt(self):
        actual = os.open

        def fake(path, *arguments, **options):
            if str(path).startswith(".ergopti-image-"):
                raise PermissionError("image")
            return actual(path, *arguments, **options)

        with patch.object(os, "open", fake):
            error = self.refused("operation")
        self.assertIsInstance(error.cleanup, REFUSAL)
        self.assertEqual(str(error.cleanup), "cleanup")

    def test_the_unlinked_marker_is_closed_even_when_its_lease_cannot_be_removed(self):
        value = self.acquire()
        marker = value._fds["marker"]
        (self.root / value.lease_name / "stranger").touch()
        with self.assertRaises(OSError):
            value.retire()
        with self.assertRaises(OSError):
            os.fstat(marker)


class CancelledOwnership(unittest.TestCase):
    """A failure between the native open and its registration must not leak."""

    def read(self, close):
        opened = []
        actual = os.open

        def fake(*arguments, **options):
            descriptor = actual(*arguments, **options)
            opened.append(descriptor)
            return descriptor

        def interrupt(frame, event, called):
            if (
                event == "c_call"
                and frame.f_code.co_name == "owned_open"
                and called.__name__ == "append"
            ):
                raise MemoryError("registration")

        previous = sys.getprofile()
        try:
            with patch.object(os, "open", fake), patch.object(os, "close", close), shared_tree():
                sys.setprofile(interrupt)
                AUTH.read_pair(
                    Path(__file__).parent,
                    "daemon-" + "a" * 32 + ".json",
                    None,
                    os.geteuid(),
                    progress=lambda: None,
                )
        finally:
            sys.setprofile(previous)
            self.opened = opened

    def test_the_unregistered_descriptor_is_closed_and_the_failure_kept(self):
        with self.assertRaises(MemoryError):
            self.read(os.close)
        self.assertEqual(len(self.opened), 1)
        with self.assertRaises(OSError):
            os.fstat(self.opened[0])

    def test_a_failed_close_keeps_both_causes(self):
        actual = os.close
        failure = OSError("close")

        def close(descriptor):
            actual(descriptor)
            raise failure

        with self.assertRaises(AUTH.ImageRefusal) as caught:
            self.read(close)
        self.assertEqual(str(caught.exception), "operation")
        self.assertIsInstance(caught.exception.primary, MemoryError)
        self.assertIs(caught.exception.cleanup, failure)


if __name__ == "__main__":
    unittest.main()
