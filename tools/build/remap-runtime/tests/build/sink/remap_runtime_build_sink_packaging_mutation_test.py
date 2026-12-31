# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_packaging_mutation_test.py
"""The native packaging continuation inside the original signed claim.

The signing continuation is the real one; the packager and the source factory
are finite stand-ins, so only what the sink hands over and refuses is observed.

Covers: HandOver, Refusals, Retirement.
"""

import contextlib
import hashlib
import io
import sys
import time
import types
import unittest
from unittest.mock import patch
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, PRODUCTS, SigningCase


class SourceRefusal(RuntimeError):
    code = "source_retired"


class Image:
    def __init__(self, root, repository, sdk):
        self.root = root
        self.projection = types.SimpleNamespace(repository=repository, sdk_dependencies=sdk)


class PackagingCase(SigningCase):
    PROFILE = BUILD.LIVE_OWNED_SOURCE_PROFILE

    def setUp(self):
        super().setUp()
        self.events = []
        self.packager_calls = []
        self.validated = []
        self.results = []
        self.during_package = None
        self.image_changes = {}
        self.payload = None
        self.payload_image = None
        self.source_retired = False
        self.sink_class = lambda *arguments: BUILD._ProductionSink(
            *arguments, self.repository.joinpath("build", "macos", "luasocket-build")
        )

    def factory(self):
        def current_staged(image, deadline):
            if self.source_retired:
                raise SourceRefusal("retired")
            self.events.append("source")

        def capture_payload(image, deadline):
            self.payload = types.SimpleNamespace(image=self.payload_image or image)
            return self.payload

        def current_payload(payload, deadline):
            self.events.append(("payload", payload))

        return types.SimpleNamespace(
            StagedSource=Image,
            SourceRefusal=SourceRefusal,
            current_staged_source=current_staged,
            capture_virtual_hid_driver_payload=capture_payload,
            current_virtual_hid_driver_payload=current_payload,
        )

    def package(self, *arguments, **keywords):
        self.packager_calls.append((arguments, keywords))
        # The packager checks the claim and the sources around each of its tools.
        arguments[9]()
        keywords["source_current"]()
        if keywords["driver_payload_current"] is not None:
            keywords["driver_payload_current"]()
        if self.during_package:
            self.during_package(arguments, keywords)
        return "packaged by the stand-in"

    def make_sink(self, deadline, **credentials):
        sink = super().make_sink(deadline, **credentials)
        sink.production_module._package_live = self.package
        return sink

    def produce(self, expected="prepared_signed_snapshot"):
        """Sign, then package, and return the CompilationSigning."""
        deadline = time.monotonic() + 120
        screen = io.StringIO()
        factory = self.factory()
        with (
            contextlib.redirect_stderr(screen),
            patch.object(BUILD, "_observed_run_phase", self.run_phase),
            patch.object(BUILD, "_source_factory", lambda: factory),
            patch.object(BUILD, "validate_current_owned_record", self.validated.append),
        ):
            sink = self.make_sink(deadline)
            digest = hashlib.sha256(b"retained input\n").hexdigest()
            inputs = BUILD.snapshot_inputs(self.source_root, {"input.txt": digest}, deadline)
            details = {
                "root": inputs.root,
                "repository": self.repository,
                "sdk": self.PROFILE == BUILD.SDK_OWNED_SOURCE_PROFILE,
                **self.image_changes,
            }
            self.record = {"source_profile": self.PROFILE}
            self.image = Image(**details)
            self.inputs = inputs
            self.sink = sink
            result = sink.prepare(self.record, inputs, self.image, [], deadline)
        self.log = screen.getvalue()
        status = getattr(result.signing, "code", result.signing.status)
        self.assertEqual(status, expected, self.log)
        return result

    def refused_packaging(self, code):
        self.produce()
        self.assertIs(type(self.sink.packaged), BUILD.ProductionFailure, self.log)
        self.assertEqual((self.sink.packaged.code, self.sink.packaged.status), (code, "refused"))
        return self.sink.packaged


class HandOver(PackagingCase):
    def test_the_packager_receives_the_signed_members_and_the_admitted_credentials(self):
        self.produce()
        self.assertEqual(self.sink.packaged, "packaged by the stand-in", self.log)
        self.assertEqual(self.validated, [self.record])
        arguments, keywords = self.packager_calls[0]
        self.assertEqual(
            arguments[:4],
            (
                self.sink.source.root,
                self.owner,
                self.repository.joinpath("build", "macos", "luasocket-build"),
                self.record,
            ),
        )
        directories, files = arguments[4], arguments[5]
        self.assertIn(PRODUCTS[0][0], directories)
        self.assertIn(PRODUCTS[2][0], files)
        self.assertEqual(
            arguments[6:9], (self.public_leaf.read_bytes(), self.identity, self.keychain)
        )
        self.assertIs(keywords["daemon_report"], True)
        self.assertIsNone(keywords["staged_source"])
        self.assertIsNone(keywords["driver_payload"])
        self.assertIsNone(keywords["driver_payload_current"])
        self.assertIsNone(self.payload)

    def test_an_installed_sdk_source_brings_its_image_and_driver_payload(self):
        self.PROFILE = BUILD.SDK_OWNED_SOURCE_PROFILE
        self.produce()
        self.assertEqual(self.sink.packaged, "packaged by the stand-in", self.log)
        _, keywords = self.packager_calls[0]
        self.assertIs(keywords["daemon_report"], False)
        self.assertIs(keywords["staged_source"], self.image)
        self.assertIs(keywords["driver_payload"], self.payload)
        self.assertIs(self.payload.image, self.image)
        self.assertIn(("payload", self.payload), self.events)

    def test_the_source_is_checked_again_after_the_packager_returns(self):
        self.during_package = lambda *_: self.events.append("packaged")
        self.produce()
        self.assertIn("source", self.events[self.events.index("packaged") :], self.log)


class Refusals(PackagingCase):
    def test_a_packager_refusal_keeps_the_signature_and_names_packaging(self):
        def refuse(*_):
            raise self.sink.production_module.ProductBuildRefusal("no notary")

        self.during_package = refuse
        packaged = self.refused_packaging("production_packaging")
        self.assertIsNone(packaged.resource_failure)
        self.assertIn("[owned-build] packaging", self.log)

    def test_an_error_with_resource_custody_is_retained_whole(self):
        primary = OSError("still open")
        primary._resource_custody = object()

        def refuse(*_):
            raise primary

        self.during_package = refuse
        self.assertIs(self.refused_packaging("production_packaging").resource_failure, primary)

    def test_a_loaded_backend_refusal_keeps_its_own_code(self):
        class BackendError(RuntimeError):
            code = "backend_said_no"

        def refuse(*_):
            raise BackendError("refused")

        backend = types.SimpleNamespace(NativeBuildError=BackendError)
        self.during_package = refuse
        with patch.dict(sys.modules, {BUILD.PRODUCTION_BACKEND_MODULES[0]: backend}):
            self.refused_packaging("backend_said_no")

    def check_image_refused(self):
        self.refused_packaging("source_identity")
        self.assertEqual(self.packager_calls, [])

    def test_an_image_of_another_source_is_never_packaged(self):
        for changes in (
            {"root": "/elsewhere"},
            {"repository": "/elsewhere"},
            {"sdk": True},
        ):
            with self.subTest(changes=changes):
                self.setUp()
                self.image_changes = changes
                self.check_image_refused()

    def test_an_sdk_record_needs_an_image_with_sdk_dependencies(self):
        self.PROFILE = BUILD.SDK_OWNED_SOURCE_PROFILE
        self.image_changes = {"sdk": False}
        self.check_image_refused()

    def test_a_lookalike_of_the_factory_image_is_refused(self):
        class Lookalike(Image):
            pass

        export = BUILD._ProductionSink.export_signed

        def substituted(sink, record, inputs, image, *rest):
            image.__class__ = Lookalike
            return export(sink, record, inputs, image, *rest)

        with patch.object(BUILD._ProductionSink, "export_signed", substituted):
            self.check_image_refused()

    def test_nothing_but_the_claimed_objects_themselves_is_packaged(self):
        for position in range(5):
            with self.subTest(position=position):
                self.setUp()
                export = BUILD._ProductionSink.export_signed

                def detached(sink, *arguments, position=position, export=export):
                    changed = list(arguments)
                    # record, inputs, image, directories, files
                    changed[position] = (
                        dict(changed[position]) if isinstance(changed[position], dict) else object()
                    )
                    return export(sink, *changed)

                with patch.object(BUILD._ProductionSink, "export_signed", detached):
                    self.refused_packaging("handoff_required")
                self.assertEqual((self.packager_calls, self.validated), ([], []))

    def test_a_payload_captured_for_another_image_is_refused(self):
        self.PROFILE = BUILD.SDK_OWNED_SOURCE_PROFILE
        self.payload_image = object()
        self.refused_packaging("source_identity")

    def test_a_claim_other_than_the_one_held_is_refused(self):
        export = BUILD._ProductionSink.export_signed

        def impostor(sink, *arguments):
            changed = list(arguments)
            held = changed[7]
            changed[7] = types.SimpleNamespace(
                current=held.current, members=held.members, inputs=held.inputs
            )
            return export(sink, *changed)

        with patch.object(BUILD._ProductionSink, "export_signed", impostor):
            self.refused_packaging("handoff_required")
        self.assertEqual((self.packager_calls, self.validated), ([], []))
        self.assertIn("Original production signing scope absent or retired", self.log)

    def test_no_claim_at_all_is_refused_rather_than_used(self):
        export = BUILD._ProductionSink.export_signed

        def without(sink, *arguments):
            changed = list(arguments)
            changed[7] = None
            held, sink._distribution_claim = sink._distribution_claim, None
            try:
                return export(sink, *changed)
            finally:
                sink._distribution_claim = held

        with patch.object(BUILD._ProductionSink, "export_signed", without):
            self.refused_packaging("handoff_required")
        self.assertEqual(self.packager_calls, [])

    def test_each_refusal_of_the_hand_over_says_why_on_the_log(self):
        self.image_changes = {"root": "/elsewhere"}
        self.refused_packaging("source_identity")
        self.assertIn("Production source is not the original factory-issued image", self.log)
        self.setUp()
        self.PROFILE = BUILD.SDK_OWNED_SOURCE_PROFILE
        self.payload_image = object()
        self.refused_packaging("source_identity")
        self.assertIn("Original SDK payload image detached", self.log)
        self.setUp()
        export = BUILD._ProductionSink.export_signed

        def detached(sink, record, *arguments):
            return export(sink, dict(record), *arguments)

        with patch.object(BUILD._ProductionSink, "export_signed", detached):
            self.refused_packaging("handoff_required")
        self.assertIn("Detached production input cannot replace original live claim", self.log)

    def test_a_source_retired_while_packaging_returns_refuses_both(self):
        def retire(*_):
            self.source_retired = True

        self.during_package = retire
        self.produce("source_retired")
        self.assertEqual(self.sink.packaged.code, "source_retired", self.log)


class AfterPackaging(PackagingCase):
    def test_a_tree_changed_after_the_packager_still_refuses_the_signature(self):
        export = BUILD._ProductionSink.export_signed

        def tampering(sink, *arguments):
            export(sink, *arguments)
            self.rewrite(PRODUCTS[2][0])

        with patch.object(BUILD._ProductionSink, "export_signed", tampering):
            result = self.produce("signed_content")
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")
        self.assertIn("[owned-build] signing", self.log)

    def test_an_input_changed_as_the_claim_is_dropped_refuses_the_signature(self):
        held = {}

        def change(sink, claim):
            if claim is None and held.get(sink) is not None:
                (self.source_root / "input.txt").write_bytes(b"edited")
            held[sink] = claim

        claim = property(lambda sink: held.get(sink), change)
        with patch.object(BUILD._ProductionSink, "_distribution_claim", claim, create=True):
            self.produce("source_identity")

    def test_a_failure_without_a_code_is_an_inventory_refusal(self):
        def broken(*_):
            raise OSError("disk")

        self.hooks["signing_identity"] = broken
        result = self.produce("signed_inventory")
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")

    def test_an_expired_phase_is_reported_as_the_deadline(self):
        def expired(*_):
            raise BUILD.BASE.NativeBuildError("phase_deadline", "expired")

        self.hooks["signing_identity"] = expired
        self.produce("deadline")


class Retirement(PackagingCase):
    def test_the_claim_and_the_packager_closures_end_with_the_signed_scope(self):
        kept = {}
        export = BUILD._ProductionSink.export_signed

        def keeping(sink, *arguments):
            kept["claim"] = arguments[7]
            return export(sink, *arguments)

        def keep(arguments, keywords):
            kept["retained"] = arguments[9]
            kept["claim_members"] = kept["claim"].members()
            kept["claim_inputs"] = kept["claim"].inputs()

        self.during_package = keep
        with patch.object(BUILD._ProductionSink, "export_signed", keeping):
            self.produce()
        directories, files = kept["claim_members"]
        self.assertIn(PRODUCTS[2][0], files)
        self.assertIn(PRODUCTS[0][0], directories)
        self.assertEqual(kept["claim_inputs"], (self.record, self.inputs, self.image))
        self.assertIsNone(self.sink._distribution_claim)
        self.sink._distribution_claim = kept["claim"]
        for name, code in (("retained", "handoff_required"), ("claim", "handoff_required")):
            call = kept[name] if name == "retained" else kept[name].current
            with self.subTest(name=name), self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
                call()
            self.assertEqual(caught.exception.code, code)

    def test_a_claim_withdrawn_during_packaging_stops_it(self):
        def withdraw(arguments, keywords):
            self.sink._distribution_claim = None
            arguments[9]()

        self.during_package = withdraw
        self.refused_packaging("handoff_required")

    def test_a_tree_tampered_during_packaging_refuses_the_signature(self):
        def tamper(arguments, keywords):
            self.rewrite(PRODUCTS[2][0])
            arguments[9]()

        self.during_package = tamper
        with self.assertRaisesRegex(AssertionError, "refused"):
            self.produce()


if __name__ == "__main__":
    unittest.main()
