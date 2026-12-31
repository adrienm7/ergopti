# tools/build/remap_runtime_build_sink_export_mutation_test.py
"""The TEST-ONLY export continuation inside the original signed claim.

The distribution source the sink pins was never tracked, so each test plants a
stand-in in a private repository beside copies of the real pinned sources. The
signing continuation is the real one; only what the sink hands over, refuses
and retires is observed.

Covers: HandOver, Refusals, Changes, Rows.
"""

import contextlib
import hashlib
import io
import shutil
import stat
import time
import types
import unittest
from unittest.mock import patch

from remap_runtime_build_signing_mutation_support import BUILD, CLI, REPOSITORY, SigningCase, put
from repo_paths import rel

STAND_IN = b"class DistributionRefusal(RuntimeError):\n    pass\n"
PROVIDERS = (
    rel("tools.build", "remap_runtime_build.py"),
    rel("tools.build", "remap_runtime_source.py"),
    rel("tools", "diagnostics/hs274_native_build.py"),
)
OBSERVED = ("xcode_version", "xcodegen_version", "sdk_path")
RETIRED = "The original signed claim is absent or retired"
PINS = {"upstream": "a", "cpm": "b", "vhd": "c"}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def row(path, data):
    return {"path": path, "bytes": len(data), "sha256": sha(data)}


class ExportCase(SigningCase):
    sink_class = BUILD._DistributionSink

    def setUp(self):
        super().setUp()
        self.repository = self.base / "repository"
        for relative in (BUILD.ARTIFACT_RELATIVE, BUILD.MACHO_RELATIVE, *PROVIDERS):
            (self.repository / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPOSITORY / relative, self.repository / relative)
        put(self.repository / BUILD.DISTRIBUTION_RELATIVE, STAND_IN, 0o644)
        for phase in OBSERVED:
            put(self.owner / (phase + ".stdout"), phase.encode(), 0o600)
            put(self.owner / (phase + ".stderr"), b"", 0o600)
        self.exports = []
        self.validated = []
        self.during_export = lambda: None
        self.dependencies = (BUILD.InputFile("lib/one.hpp", (), b"one"),)
        self.links = (BUILD.InputFile("lib/link", (), b"../elsewhere"),)

    def make_sink(self, deadline, **credentials):
        sink = super().make_sink(deadline, **credentials)
        sink.distribution_module.export_live = self.export
        return sink

    def export(self, *arguments):
        self.exports.append(arguments)
        self.during_export()
        return "exported by the stand-in"

    def distribute(self, **credentials):
        """Sign, then export, and return the CompilationDistribution."""
        deadline = time.monotonic() + 120
        screen = io.StringIO()
        with (
            contextlib.redirect_stderr(screen),
            patch.object(BUILD, "DISTRIBUTION_SHA256", sha(STAND_IN)),
            patch.object(BUILD, "_observed_run_phase", self.run_phase),
            patch.object(BUILD, "_current_build_inputs", lambda *_: None),
            patch.object(BUILD, "validate_current_owned_record", self.validated.append),
        ):
            self.sink = self.make_sink(deadline, **credentials)
            digest = sha(b"retained input\n")
            inputs = BUILD.snapshot_inputs(self.source_root, {"input.txt": digest}, deadline)
            image = types.SimpleNamespace(
                projection=types.SimpleNamespace(dependencies=self.dependencies), links=self.links
            )
            self.record = {"pins": PINS}
            self.deadline = deadline
            result = self.sink.prepare(self.record, inputs, image, [], deadline)
        self.log = screen.getvalue()
        return result

    def refused_export(self, code, signing="prepared_signed_snapshot"):
        result = self.distribute()
        self.assertIs(type(result.distribution), BUILD.DistributionFailure, self.log)
        self.assertEqual((result.distribution.code, result.distribution.status), (code, "refused"))
        self.assertEqual(getattr(result.signing, "code", result.signing.status), signing, self.log)
        return result


class HandOver(ExportCase):
    def test_the_four_outcomes_stay_apart(self):
        result = self.distribute()
        self.assertIs(type(result), BUILD.CompilationDistribution)
        self.assertIs(result.compilation, self.record)
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")
        self.assertEqual(result.signing.status, "prepared_signed_snapshot")
        self.assertEqual(result.distribution, "exported by the stand-in")
        self.assertEqual(self.validated, [self.record])

    def test_the_exporter_gets_the_signed_tree_member_by_member(self):
        seen = {}

        def look():
            found = {str(path.relative_to(self.tree)): path for path in self.tree.rglob("*")}
            seen["files"] = {
                (name, stat.S_IMODE(path.stat().st_mode), path.read_bytes())
                for name, path in found.items()
                if path.is_file()
            }
            seen["directories"] = {
                (name, stat.S_IMODE(path.stat().st_mode))
                for name, path in found.items()
                if path.is_dir()
            }

        self.during_export = look
        self.distribute()
        [(owner, directories, files, _, deadline, _)] = self.exports
        self.assertEqual((owner, deadline), (self.owner, self.deadline))
        self.assertEqual(
            {row for row in directories if row[0] not in ("", ".")}, seen["directories"]
        )
        self.assertEqual(set(files), seen["files"])
        self.assertEqual(len(files), len(seen["files"]))
        self.assertIn(CLI, {name for name, _, _ in files})

    def test_the_provenance_names_every_source_and_claims_nothing_more(self):
        self.distribute()
        owned = {
            path: (self.repository / path).read_bytes()
            for path in (
                BUILD.ARTIFACT_RELATIVE,
                BUILD.MACHO_RELATIVE,
                BUILD.DISTRIBUTION_RELATIVE,
                *PROVIDERS,
            )
        }
        owned["lib/one.hpp"] = b"one"
        empty = {"stderr_bytes": 0, "stderr_sha256": sha(b"")}
        self.assertEqual(
            self.exports[0][3],
            {
                "schema": 1,
                "scope": "captured_live_export_inputs",
                "test_only": True,
                "pins": PINS,
                "identity": {
                    "certificate_sha1": self.identity,
                    "public_leaf_sha256": sha(self.public_leaf.read_bytes()),
                },
                "sources": {
                    "owned_inputs": [row(path, owned[path]) for path in sorted(owned)],
                    "staged_inputs": [row("input.txt", b"retained input\n")],
                    "staged_links": [row("lib/link", b"../elsewhere")],
                },
                "native_observations": [
                    {
                        "phase": phase,
                        "stdout_bytes": len(phase),
                        "stdout_sha256": sha(phase.encode()),
                        **empty,
                    }
                    for phase in OBSERVED
                ],
                "shipping_qualified": False,
                "installation_qualified": False,
                "authentication_qualified": False,
            },
        )

    def test_the_claim_answers_during_the_export_and_never_after(self):
        answers = []
        self.during_export = lambda: answers.append(self.exports[0][5]())
        self.distribute()
        self.assertEqual(answers, [True])
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            self.exports[0][5]()
        self.assertEqual(
            (caught.exception.code, str(caught.exception)), ("handoff_required", RETIRED)
        )


class Refusals(ExportCase):
    def raising(self, make):
        def refuse():
            raise make()

        self.during_export = refuse

    def test_a_refused_export_keeps_the_signature_and_its_own_code(self):
        def refusal():
            error = self.sink.distribution_module.DistributionRefusal("no room")
            error.code = "destination_exists"
            return error

        self.raising(refusal)
        self.refused_export("destination_exists")
        self.setUp()
        self.raising(lambda: OSError("no room"))
        self.refused_export("io")

    def test_a_refused_signature_exports_nothing_and_gives_its_code(self):
        result = self.distribute(identity="not an identity")
        self.assertEqual(result.signing.code, "signing_credentials")
        self.assertEqual(result.distribution, BUILD.DistributionFailure("signing_credentials"))
        self.assertEqual(self.exports, [])

    def test_only_the_objects_of_the_claim_are_exported(self):
        export = BUILD._DistributionSink.export_signed

        def copied(index):
            def substituted(sink, *arguments):
                given = list(arguments)
                given[index] = object()
                return export(sink, *given)

            return substituted

        for index in range(5):
            with (
                self.subTest(index=index),
                patch.object(BUILD._DistributionSink, "export_signed", copied(index)),
            ):
                self.setUp()
                self.refused_export("handoff_required")
                self.assertEqual((self.exports, self.validated), ([], []))

    def test_a_claim_of_another_run_exports_nothing(self):
        export = BUILD._DistributionSink.export_signed

        for claim in (None, object()):

            def substituted(sink, *arguments, claim=claim):
                return export(sink, *arguments[:7], claim, arguments[8])

            with (
                self.subTest(claim=claim),
                patch.object(BUILD._DistributionSink, "export_signed", substituted),
            ):
                self.setUp()
                self.refused_export("handoff_required")
                self.assertEqual(self.exports, [])

    def test_a_missing_tool_observation_is_a_refusal(self):
        (self.owner / "sdk_path.stderr").unlink()
        self.distribute()
        self.assertIs(type(self.sink.exported), BUILD.DistributionFailure)
        self.assertEqual(self.exports, [])


class Changes(ExportCase):
    """What moves while the exporter works refuses the signature with it."""

    def refused_change(self, path, message):
        self.during_export = lambda: path.write_bytes(b"edited")
        self.refused_export("source_identity", signing="source_identity")
        self.assertEqual(len(self.exports), 1)
        self.assertIn(message, self.log)

    def test_each_captured_provider_is_held(self):
        for relative in PROVIDERS:
            with self.subTest(relative=relative):
                self.setUp()
                self.refused_change(self.repository / relative, "An actual export source changed")

    def test_the_export_source_itself_is_held(self):
        self.refused_change(self.repository / BUILD.DISTRIBUTION_RELATIVE, "source_identity")

    def test_each_tool_observation_is_held(self):
        for name in ("xcode_version.stdout", "sdk_path.stderr"):
            with self.subTest(name=name):
                self.setUp()
                self.refused_change(
                    self.owner / name, "An original tool observation changed during export"
                )


class Rows(ExportCase):
    def test_a_source_captured_twice_is_named_once(self):
        self.dependencies *= 2
        self.distribute()
        paths = [entry["path"] for entry in self.exports[0][3]["sources"]["owned_inputs"]]
        self.assertEqual(paths.count("lib/one.hpp"), 1)

    def test_two_contents_under_one_name_are_refused(self):
        self.dependencies += (BUILD.InputFile("lib/one.hpp", (), b"two"),)
        self.refused_export("source_identity")
        self.assertEqual(self.exports, [])


if __name__ == "__main__":
    unittest.main()
