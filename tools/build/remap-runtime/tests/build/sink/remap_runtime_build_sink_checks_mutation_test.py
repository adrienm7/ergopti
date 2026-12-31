# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_checks_mutation_test.py
"""Each recheck of the preparation and signing sinks, alone against one change.

A change is made between two checks, so that only the later one can see it.

Covers: PreparationChecks, SigningChecks, Records.
"""

import contextlib
import hashlib
import io
import shutil
import time
import unittest
from pathlib import Path
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, REPOSITORY, SigningCase, put


class Clock:
    """The real monotonic clock until a test lets every deadline expire."""

    def __init__(self):
        self.real = time.monotonic
        self.late = 0

    def __call__(self):
        return self.real() + self.late

    def expire(self):
        self.late = 100000


class PreparationChecks(SigningCase):
    def copied_repository(self):
        repository = self.base / "repository"
        artifact = repository / BUILD.ARTIFACT_RELATIVE
        artifact.parent.mkdir(parents=True)
        shutil.copyfile(REPOSITORY / BUILD.ARTIFACT_RELATIVE, artifact)
        return repository, artifact

    def sink(self, repository=REPOSITORY, captured=True):
        info = self.owner.lstat()
        stamp = (info.st_dev, info.st_ino, info.st_uid, info.st_mode)
        deadline = time.monotonic() + 120
        sink = BUILD._PreparationSink(repository, self.owner, deadline, stamp)
        if captured:
            for target in ("core", "console", "cli"):
                sink.capture(target, self.stage, deadline)
        return sink, deadline

    def code_of(self, operation):
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            with contextlib.redirect_stderr(io.StringIO()):
                operation()
        return caught.exception.code

    def prepare(self, sink, deadline, retained=()):
        digest = hashlib.sha256(b"retained input\n").hexdigest()
        inputs = BUILD.snapshot_inputs(self.source_root, {"input.txt": digest}, deadline)
        with contextlib.redirect_stderr(io.StringIO()):
            return sink.prepare({}, inputs, None, list(retained), deadline).preparation

    def test_an_owner_changed_while_the_sink_is_built_refuses_it(self):
        load = BUILD._load_artifact

        def loading(*arguments):
            module = load(*arguments)
            capture = module.capture_owner

            def captured(owner, deadline):
                held = capture(owner, deadline)
                self.owner.chmod(0o755)
                return held

            module.capture_owner = captured
            return module

        with patch.object(BUILD, "_load_artifact", loading):
            self.assertEqual(self.code_of(lambda: self.sink(captured=False)), "identity_changed")

    def test_the_fixed_source_is_judged_before_the_owner(self):
        repository, artifact = self.copied_repository()
        sink, deadline = self.sink(repository, captured=False)
        artifact.write_bytes(b"altered")
        self.owner.chmod(0o755)
        self.assertEqual(self.code_of(lambda: sink.current(deadline)), "source_identity")

    def test_a_source_altered_during_the_snapshot_checks_is_still_seen(self):
        repository, artifact = self.copied_repository()
        sink, deadline = self.sink(repository)
        sink.module.current_shipping = lambda *_: artifact.write_bytes(b"altered")
        self.assertEqual(self.code_of(lambda: sink.current(deadline)), "source_identity")

    def test_no_product_is_captured_under_a_changed_owner(self):
        sink, deadline = self.sink(captured=False)
        sink.module.capture_shipping = lambda *_, **__: self.fail("captured")
        self.owner.chmod(0o755)
        self.assertEqual(
            self.code_of(lambda: sink.capture("core", self.stage, deadline)), "identity_changed"
        )

    def test_an_owner_changed_during_a_capture_refuses_that_capture(self):
        sink, deadline = self.sink(captured=False)
        capture = sink.module.capture_shipping

        def captured(*arguments, **keywords):
            snapshot = capture(*arguments, **keywords)
            self.owner.chmod(0o755)
            return snapshot

        sink.module.capture_shipping = captured
        self.assertEqual(
            self.code_of(lambda: sink.capture("core", self.stage, deadline)), "identity_changed"
        )

    def test_an_owner_changed_during_the_copy_refuses_the_copy(self):
        sink, deadline = self.sink()
        prepare = sink.module.prepare_unsigned

        def prepared(*arguments):
            outcome = prepare(*arguments)
            self.owner.chmod(0o755)
            return outcome

        sink.module.prepare_unsigned = prepared
        self.assertEqual(self.prepare(sink, deadline), BUILD.PreparationFailure("identity_changed"))

    def test_a_deadline_passed_in_the_last_check_refuses_the_copy(self):
        sink, deadline = self.sink()
        clock, check, calls = Clock(), sink.current, []

        def current(limit):
            check(limit)
            calls.append(limit)
            if len(calls) == 2:
                clock.expire()

        sink.current = current
        with patch.object(BUILD.time, "monotonic", clock):
            self.assertEqual(
                self.prepare(sink, deadline), BUILD.PreparationFailure("phase_deadline")
            )


class SigningChecks(SigningCase):
    def make(self):
        with contextlib.redirect_stderr(io.StringIO()):
            return self.make_sink(time.monotonic() + 120)

    def code_of_construction(self):
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            self.make()
        return caught.exception.code, str(caught.exception)

    def test_the_comparator_is_the_fixed_file_under_its_own_name(self):
        self.assertEqual(self.make().macho.__name__, "four_target_fixed_macho_comparator")

    def test_an_owner_changed_while_the_comparator_loads_refuses_the_sink(self):
        load = BUILD._load

        def loading(name, *arguments):
            module = load(name, *arguments)
            if name == "four_target_fixed_macho_comparator":
                self.owner.chmod(0o755)
            return module

        info = self.owner.lstat()
        stamp = (info.st_dev, info.st_ino, info.st_uid, info.st_mode)
        # The sink alone: a later capture would refuse the changed owner too.
        with patch.object(BUILD, "_load", loading):
            with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
                BUILD._SigningSink(
                    REPOSITORY, self.owner, time.monotonic() + 120, stamp, None, None, None
                )
        self.assertEqual(caught.exception.code, "identity_changed")

    def test_a_comparator_snapshot_of_another_path_is_never_loaded(self):
        snapshot = BUILD.snapshot_inputs

        def redirected(repository, pins, deadline, **keywords):
            if BUILD.MACHO_RELATIVE in pins:
                pins = {BUILD.ARTIFACT_RELATIVE: BUILD.ARTIFACT_SHA256}
            return snapshot(repository, pins, deadline, **keywords)

        with patch.object(BUILD, "snapshot_inputs", redirected):
            self.assertEqual(
                self.code_of_construction(), ("source_identity", "Fixed comparator changed")
            )

    def test_an_input_that_vanishes_is_named_in_the_log(self):
        def vanish():
            shutil.rmtree(self.source_root)

        self.refused("source_identity", before=vanish)
        self.assertIn("Original retained compilation source became unavailable", self.log)

    def test_a_deadline_passed_in_the_last_check_signs_nothing_qualified(self):
        total = self.run_with_clock(expire_at=0)
        self.setUp()
        clock_run = self.run_with_clock(expire_at=total[1])
        self.assertEqual(total[0].signing.status, "prepared_signed_snapshot", self.log)
        self.assertEqual(clock_run[0].signing, BUILD.SigningFailure("deadline"), self.log)

    def run_with_clock(self, expire_at):
        clock, calls = Clock(), []
        build = BUILD._SigningSink

        def counted(*arguments):
            sink = build(*arguments)
            check = sink.current

            def current(limit):
                check(limit)
                calls.append(limit)
                if len(calls) == expire_at:
                    clock.expire()

            sink.current = current
            return sink

        self.sink_class = counted
        with patch.object(BUILD.time, "monotonic", clock):
            result = self.sign()
        return result, len(calls)

    def test_a_credential_too_deep_is_named_a_credential_refusal(self):
        folder = self.base / "deep"
        while len((folder / "k").parents) < 65:
            folder /= "d"
        self.keychain = folder / "k"
        put(self.keychain, b"keychain bytes", 0o600)
        self.refused("signing_credentials")

    def test_a_certificate_reached_through_a_linked_folder_is_refused(self):
        real = self.base / "real/inner"
        put(real / "leaf.cer", self.public_leaf.read_bytes(), 0o644)
        (self.base / "linked").symlink_to(self.base / "real")
        self.public_leaf = self.base / "linked/inner/leaf.cer"
        self.refused("signing_credentials")
        self.assertEqual(self.calls, [])

    def test_a_folder_linked_after_the_certificate_was_read_is_a_credential_refusal(self):
        folder = self.base / "certificates"
        put(folder / "leaf.cer", self.public_leaf.read_bytes(), 0o644)
        self.public_leaf = folder / "leaf.cer"
        ordinary, done = BUILD._ordinary, []

        def read(path, *arguments, **keywords):
            row = ordinary(path, *arguments, **keywords)
            if path == self.public_leaf and not done:
                done.append(path)
                folder.rename(folder.with_name("moved"))
                folder.symlink_to(folder.with_name("moved"))
            return row

        with patch.object(BUILD, "_ordinary", read):
            self.refused("signing_credentials")
        self.assertEqual(self.calls, [])


class Records(unittest.TestCase):
    def test_signing_records_carry_only_their_declared_fields(self):
        records = (
            BUILD.SigningFailure("code"),
            BUILD.SignedPreparationOutcome(Path("root"), ()),
            BUILD.CompilationSigning({}, None, None),
            BUILD.ProductionFailure("code"),
            BUILD.CompilationProduction({}, None, None, None),
        )
        for record in records:
            with self.subTest(record=type(record).__name__):
                self.assertFalse(hasattr(record, "__dict__"))


if __name__ == "__main__":
    unittest.main()
