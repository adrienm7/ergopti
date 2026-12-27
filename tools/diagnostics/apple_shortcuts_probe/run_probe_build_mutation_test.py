# tools/diagnostics/apple_shortcuts_probe/run_probe_build_mutation_test.py
"""Every file of the SDK build stays exactly the one that was leased."""

import stat
import unittest
from pathlib import Path
from unittest import mock

import run_probe as subject
import run_probe_main_mutation_test as main_controls
import test_probe


class Leased(unittest.TestCase):
    """The controlled compiler of the build controls, without rerunning those."""

    fixture = main_controls.Build.fixture
    build = main_controls.Build.build
    inventory = main_controls.Build.inventory

    def ownership(self, fixture):
        return test_probe.SDKConstantTransportControls.ownership(self, fixture)

    def after_compile(self, change):
        ownership = self.ownership(self.fx)
        real = ownership.acquire_owned

        def acquire(arguments, native, register, **options):
            group = real(arguments, native, register, **options)
            if "-o" in arguments:
                change(Path(arguments[arguments.index("-o") + 1]))
            return group

        ownership.acquire_owned = acquire
        return ownership

    def refused(self, ownership=None):
        with self.assertRaisesRegex(ValueError, "^probe_refused$"):
            self.build(ownership)

    def compiled(self):
        return any("-o" in call["argv"] for call in self.fx.calls)

    def rewrite(self, path):
        path.chmod(0o700)
        path.write_bytes(path.read_bytes() + b"changed")

    def test_each_lease_keeps_its_own_bound(self):
        fx = self.fixture()
        built = self.build()
        self.assertEqual(
            {name: lease[3] for name, lease in built["leases"].items()},
            {
                "source": 65536,
                "snapshot": 65536,
                "compiler": 1073741824,
                "sdk_settings": 1048576,
                "sdk_header": 1048576,
                "image": 67108864,
            },
        )
        self.assertEqual((built["compiler"], built["sdk"]), (fx.compiler, fx.sdk))

    def test_the_admitted_source_must_be_exact_bytes(self):
        fx = self.fixture()
        fx.source_bytes = bytearray(fx.source_bytes)
        self.refused()
        fx = self.fixture()
        real = Path.read_bytes
        admitted = fx.source_bytes
        fx.source.write_bytes(b"changed")
        with mock.patch.object(
            Path, "read_bytes", lambda path: admitted if path == fx.source else real(path)
        ):
            self.refused()
        self.assertEqual(fx.calls, [])

    def test_the_build_folder_is_new(self):
        fx = self.fixture()
        (fx.output / "sdk-build").mkdir()
        with self.assertRaises(FileExistsError):
            self.build()

    def test_the_sdk_must_be_a_folder_and_the_compiler_executable(self):
        fx = self.fixture()
        fx.sdk = fx.compiler
        self.refused()
        fx = self.fixture()
        fx.compiler.chmod(0o600)
        self.refused()
        self.assertFalse(self.compiled())

    def test_any_execute_bit_admits_the_compiler_and_the_image(self):
        fx = self.fixture()
        fx.compiler.write_bytes(b"ab")
        fx.compiler.chmod(0o601)
        ownership = self.after_compile(lambda image: image.chmod(0o601))
        self.assertTrue(self.build(ownership)["image"].is_file())

    def test_a_file_changed_before_compilation_stops_the_compiler(self):
        fx = self.fixture()
        real = subject.lease_file

        def lease(path, maximum):
            result = real(path, maximum)
            if Path(path).name == "CoreServices.h" and not fx.calls[2:]:
                self.rewrite(fx.compiler)
            return result

        with mock.patch.object(subject, "lease_file", lease):
            self.refused()
        self.assertFalse(self.compiled())

    def test_a_file_changed_during_compilation_is_refused(self):
        fx = self.fixture()
        self.refused(self.after_compile(lambda image: self.rewrite(fx.sdk / "SDKSettings.json")))

    def test_the_leased_image_is_the_one_made_private(self):
        fx = self.fixture()
        real = subject.lease_file

        def lease(path, maximum):
            if Path(path).name == "sdk_constants":
                other = fx.output / "other"
                other.write_bytes(b"other")
                other.replace(path)
            return real(path, maximum)

        with mock.patch.object(subject, "lease_file", lease):
            self.refused()


class Recorded(unittest.TestCase):
    """The command controls' harness, without rerunning those."""

    setUp = main_controls.Command.setUp
    git = main_controls.Command.git
    build = main_controls.Command.build
    capture = main_controls.Command.capture
    discover = main_controls.Command.discover
    executed = main_controls.Command.executed
    main = main_controls.Command.main

    def test_an_interrupted_run_records_an_unqualified_refusal(self):
        self.build_error = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            self.main()
        record = (self.base / "out/deep/observation.json").read_text()
        self.assertIn('"reason": "probe_refused"', record)

    def test_any_execute_bit_admits_a_system_tool(self):
        self.tool_mode = stat.S_IFREG | 0o601
        self.assertEqual(self.main(), 0)

    def test_a_late_refusal_withdraws_an_observed_discovery(self):
        self.fields = ({"discovery_observed": True, "reason": "none"}, False)
        changed = []
        real_discover = self.discover

        def discover(*arguments):
            changed.append(True)
            return real_discover(*arguments)

        self.discover = discover
        real = Path.read_bytes
        script = Path(subject.__file__).resolve()
        with mock.patch.object(
            Path,
            "read_bytes",
            lambda path: real(path) + (b"x" if changed and path == script else b""),
        ):
            self.assertEqual(self.main(), 1)
        self.assertIs(self.record["discovery_observed"], False)


if __name__ == "__main__":
    unittest.main()
