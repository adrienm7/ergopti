"""Publisher refusals and receipts with Git, Swift, codesign and custody faked. Part: product."""

import contextlib
import io
import json
import os
import signal
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from automation_query_ci_publisher_mutation_support import (
    BUILDER,
    LAUNCHER,
    NATIVE,
    SELF,
    SHA,
    P,
    Product,
    sha,
)

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import DIAGNOSTICS, FORMER_STEM


class Compile(Product):
    def test_sealed_proof(self):
        printed = self.compile()
        package = self.directory / "package"
        product = package / ".build/release" / FORMER_STEM
        self.assertEqual(printed, f"{product}\n")
        common = [
            str(self.swift),
            "build",
            "-c",
            "release",
            "--arch",
            "arm64",
            "--arch",
            "x86_64",
            "--package-path",
            str(package),
            "--disable-automatic-resolution",
        ]
        self.assertEqual(self.runs[0], (common + ["--product", FORMER_STEM], sys.stderr, ()))
        self.assertEqual(self.runs[1][0], common + ["--show-bin-path"])
        self.assertEqual(self.runs[1][2], (30,))
        self.assertEqual(
            self.outputs,
            [
                (["/usr/bin/xcrun", "--find", "swift"], {"timeout": 10}),
                (["/usr/bin/lipo", "-archs", str(product)], {"timeout": 10}),
            ],
        )
        native = {name: sha((self.root / LAUNCHER / name).read_bytes()) for name in NATIVE}
        for name in NATIVE:
            self.assertEqual(
                (package / name).read_bytes(), (self.root / LAUNCHER / name).read_bytes()
            )
        self.assertFalse((package / "other").exists())
        self.assertEqual(self.directory.stat().st_mode & 0o777, 0o700)
        expected = {
            "schema": 1,
            "source_sha": SHA,
            "ci_run_id": "77",
            "ci_run_attempt": "1",
            "source_hashes": {n: sha((self.root / n).read_bytes()) for n in self.paths},
            "native_hashes": native,
            "product": str(product),
            "unsigned_sha256": sha(b"binary"),
            "compiler_path": str(self.swift),
            "compiler_target": str(self.swift),
            "compiler_sha256": sha(b"compiler"),
            "compiler_arguments": common + ["--product", FORMER_STEM],
            "publisher_sha256": sha((self.root / SELF).read_bytes()),
            "builder_sha256": sha((self.root / BUILDER).read_bytes()),
        }
        text = (self.directory / "automation-query-publisher.json").read_text()
        self.assertEqual(text, json.dumps(expected, sort_keys=True, separators=(",", ":")) + "\n")

    def test_native_host_required(self):
        for target, value in (("platform", "linux"), ("version_info", (3, 12, 9))):
            with mock.patch.object(P.sys, target, value):
                self.refused("native_ci_required", self.compile)
        self.assertFalse(self.directory.exists())

    def test_existing_directory_and_missing_parent(self):
        self.directory.mkdir()
        with self.assertRaises(FileExistsError):
            self.compile()
        self.directory = self.tmp / "a/b"
        with self.assertRaises(FileNotFoundError):
            self.compile()

    def test_bad_compiler_outputs(self):
        inside = self.directory / "package/.build"
        for output, reason in (
            (f"{inside}\n{inside}\n".encode(), "compiler_path_refused"),
            (str(inside).encode(), "compiler_path_refused"),
            (b"/" + b"x" * 4096 + b"\n", "compiler_path_refused"),
            (b"/" + b"x" * 4094 + b"\n", "compiler_path_refused"),
            (b"/usr/bin\n", "foreign_compiler_product"),
        ):
            with self.subTest(output=output[:20]):
                self.directory = self.tmp / f"d{len(output)}{reason[:3]}{output[-3:-1].hex()}"
                inside = self.directory / "package/.build"
                if reason == "compiler_path_refused" and b"package" in output:
                    output = output.replace(
                        str(self.tmp / "private").encode(), str(self.directory).encode()
                    )
                self.bin_path = output
                with self.assertRaises((P.Refused, OSError)) as caught:
                    self.compile()
                if len(output) != 4096:
                    self.assertEqual(str(caught.exception), reason)

    def test_changes_during_compilation(self):
        def retarget():
            self.swift.write_bytes(b"other compiler")

        self.after = retarget
        self.refused("compiler_source_changed", self.compile)

        def source():
            self.put("other/data.txt", b"new tracked content")

        self.directory = self.tmp / "second"
        self.after = source
        self.refused("compiler_source_changed", self.compile)

        def staged():
            (self.directory / "package/Package.swift").write_text("x")

        self.directory = self.tmp / "third"
        self.after = staged
        self.refused("compiler_input_changed", self.compile)

        def relink():
            other = self.tmp / "swift-other"
            other.write_bytes(b"compiler")
            self.swift.unlink()
            self.swift.symlink_to(other)

        self.directory = self.tmp / "fourth"
        self.swift.write_bytes(b"compiler")
        self.after = relink
        self.refused("compiler_source_changed", self.compile)

    def test_universal_product_required(self):
        for value in (b"arm64\n", b"arm64 x86_64 i386\n"):
            self.directory = self.tmp / f"d{len(value)}"
            self.architectures = value
            self.refused("nonuniversal_product", self.compile)


class Phases(Product):
    def setUp(self):
        super().setUp()
        self.compile()
        self.app = self.tmp / "A.app"
        (self.app / "Contents/MacOS").mkdir(parents=True)
        self.helper = self.app / "Contents/MacOS/ErgoptiAutomationQuery"
        self.helper.write_bytes(b"binary")
        self.signed = []

        def run(argv, **options):
            self.signed.append((argv, options))

        patcher = mock.patch.object(P.subprocess, "run", run)
        patcher.start()
        self.addCleanup(patcher.stop)

    def sealed(self):
        P.copied(self.root, self.directory, self.app)
        P.seal(self.root, self.directory, self.app)

    def test_copy_seal_verify_receipts(self):
        P.copied(self.root, self.directory, self.app)
        self.assertEqual(
            json.loads((self.directory / "copied.json").read_text()),
            {"unsigned_sha256": sha(b"binary")},
        )
        self.helper.write_bytes(b"signed binary")
        P.seal(self.root, self.directory, self.app)
        receipt_path = self.app / "Contents/Resources/automation-query-build.json"
        packet = self.state_packet()
        self.assertEqual(
            json.loads(receipt_path.read_text()),
            {
                "schema": 1,
                "contract": "signed-native-query-build",
                "source_sha": SHA,
                "source_hashes": packet["source_hashes"],
                "helper_sha256": sha(b"signed binary"),
                "ci_run_id": "77",
                "ci_run_attempt": "1",
            },
        )
        sealed = {
            "helper_sha256": sha(b"signed binary"),
            "receipt_sha256": sha(receipt_path.read_bytes()),
        }
        self.assertEqual(json.loads((self.directory / "sealed.json").read_text()), sealed)
        P.verify_outer(self.root, self.directory, self.app)
        self.assertEqual(json.loads((self.directory / "outer-verified.json").read_text()), sealed)
        verify = ["/usr/bin/codesign", "--verify", "--strict", "--all-architectures"]
        self.assertEqual(
            self.signed,
            [
                (verify + [str(self.helper)], {"check": True, "timeout": 10}),
                (verify + ["--deep", str(self.app)], {"check": True, "timeout": 10}),
            ],
        )

    def test_outer_verification_rechecks_the_state(self):
        self.sealed()
        with mock.patch.dict(os.environ, {"GITHUB_RUN_ATTEMPT": "2"}):
            self.refused("stale_ci_state", P.verify_outer, self.root, self.directory, self.app)

    def test_resources_folder_may_exist(self):
        (self.app / "Contents/Resources").mkdir()
        self.sealed()

    def test_wrong_or_missing_copy(self):
        self.helper.write_bytes(b"other")
        self.refused("copied_product_mismatch", P.copied, self.root, self.directory, self.app)
        (self.directory / "copied.json").write_text('{"unsigned_sha256": "0"}')
        self.refused("copy_proof_missing", P.seal, self.root, self.directory, self.app)

    def test_outer_signing_must_not_change_bytes(self):
        self.sealed()
        receipt = self.app / "Contents/Resources/automation-query-build.json"
        original = receipt.read_bytes()
        receipt.write_bytes(original + b" ")
        self.refused(
            "outer_sign_changed_receipt", P.verify_outer, self.root, self.directory, self.app
        )
        receipt.write_bytes(original)
        self.helper.write_bytes(b"other")
        self.refused(
            "outer_sign_changed_helper", P.verify_outer, self.root, self.directory, self.app
        )
        self.helper.write_bytes(b"binary")
        with mock.patch.object(
            P.subprocess, "run", lambda *a, **k: self.helper.write_bytes(b"late")
        ):
            self.refused(
                "verification_changed_helper", P.verify_outer, self.root, self.directory, self.app
            )

    def test_stale_or_tampered_state(self):
        path = self.directory / "automation-query-publisher.json"
        original = path.read_text()

        def with_packet(reason, **changes):
            path.write_text(json.dumps({**json.loads(original), **changes}))
            self.refused(reason, P.state, self.root, self.directory)
            path.write_text(original)

        with_packet("stale_ci_state", ci_run_attempt="2")
        with_packet("source_changed", source_hashes={})
        with_packet("compiler_input_census_omitted", native_hashes={})
        product = Path(json.loads(original)["product"])
        product.write_bytes(b"changed")
        self.refused("compiler_product_changed", P.state, self.root, self.directory)
        product.write_bytes(b"binary")
        self.assertEqual(P.state(self.root, self.directory), json.loads(original))
        os.chmod(self.directory, 0o750)
        self.refused("state_custody", P.state, self.root, self.directory)
        os.chmod(self.directory, 0o700)
        link = self.tmp / "link"
        link.symlink_to(self.directory)
        self.refused("state_custody", P.state, self.root, link)


class Native(unittest.TestCase):
    def setUp(self):
        self.acquired, self.group, self.sleeps = [], Group(), []
        for sig in (signal.SIGINT, signal.SIGTERM):
            self.addCleanup(signal.signal, sig, signal.getsignal(sig))
        self.during = None

        def acquire(arguments, native, register, **options):
            self.acquired.append((arguments, native, options))
            if self.group is not None:
                register(self.group)
            if self.during:
                self.during()

        def load(path, name):
            self.loaded = (path, name)
            return SimpleNamespace(NativeProcessGroups=lambda: "native", acquire_owned=acquire)

        for target, value in (("load_module", load),):
            patcher = mock.patch.object(P, target, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        patcher = mock.patch.object(P.time, "sleep", self.sleeps.append)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_native(self, *timeout):
        error = io.StringIO()
        with contextlib.redirect_stderr(error):
            P.native_run(Path("/r"), ["swift"], "out", *timeout)
        return error.getvalue()

    def refused(self, reason):
        with self.assertRaises(P.Refused) as caught:
            self.run_native()
        self.assertEqual(str(caught.exception), reason)

    def test_success_restores_handlers_and_releases(self):
        before = [signal.getsignal(s) for s in (signal.SIGINT, signal.SIGTERM)]
        self.assertEqual(self.run_native(), "")
        self.assertEqual([signal.getsignal(s) for s in (signal.SIGINT, signal.SIGTERM)], before)
        self.assertEqual(self.group.waits, [600])
        self.assertEqual(P._RETAINED_COMPILERS, {})
        self.assertEqual(
            self.loaded,
            (
                Path("/r") / DIAGNOSTICS / "macos/processes/macos_owned_process.py",
                "query_compiler_custody",
            ),
        )
        ((arguments, native, options),) = self.acquired
        self.assertEqual((arguments, native, options["stdout"]), (["swift"], "native", "out"))
        self.assertIn("stderr", options)
        self.group = Group()
        self.run_native(30)
        self.assertEqual(self.group.waits, [30])

    def test_signals_interrupt_the_compile_and_still_retire(self):
        for sig in (signal.SIGINT, signal.SIGTERM):
            self.group = Group()
            self.during = lambda: signal.getsignal(sig)(sig, None)
            self.refused("compiler_interrupted")
            self.assertEqual(self.group.settles, 1)

    def test_no_acquired_group(self):
        self.group = None
        self.refused("compiler_acquisition_refused")

    def test_exit_status(self):
        self.group = Group(code=1)
        self.refused("compiler_failed")

    def test_unsettled_group_is_retained_until_closed(self):
        self.group = Group(script=(False, RuntimeError("x"), True))
        warning = self.run_native()
        self.assertEqual(
            warning,
            "Automation query publisher retains unknown compiler custody; no product admitted\n",
        )
        self.assertEqual(self.sleeps, [0.1, 0.1])
        self.assertEqual(P._RETAINED_COMPILERS, {})

    def test_lost_reservation_is_never_signalled(self):
        for flag in ("reservation_lost", "reap_started"):
            group = self.group = Group()
            setattr(group, flag, True)

            waits = []

            def reap(_, group=group, waits=waits):
                waits.append(1)
                group.reaped = True

            with mock.patch.object(P.time, "sleep", reap):
                self.run_native()
            self.assertEqual((group.settles, waits), (0, [1]))


class Group:
    def __init__(self, script=(True,), code=0):
        self.script, self.process = list(script), SimpleNamespace(returncode=code)
        self.reservation_lost = self.reap_started = self.reaped = False
        self.waits, self.settles = [], 0

    def wait_for_exit(self, timeout):
        self.waits.append(timeout)

    def settle(self):
        self.settles += 1
        value = self.script.pop(0)
        if isinstance(value, BaseException):
            raise value
        return value


if __name__ == "__main__":
    unittest.main()
