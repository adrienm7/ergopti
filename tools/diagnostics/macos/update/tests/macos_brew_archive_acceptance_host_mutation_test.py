# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_host_mutation_test.py
"""Pin host preconditions, sandbox admission and compiler selection.

Every native tool is a fake; real macOS containment is not exercised.
"""

import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_app_dirs as app_dirs

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import done, Temporary, Scripted

IDENTIFIER = ".".join(("fr", "ergopti", app_dirs.XDG_FOLDER_NAME))


class PreconditionTests(Temporary):
    def results(self, *values):
        return mock.patch.object(probe.subprocess, "run", side_effect=list(values))

    PGREP = done([], 1, b"", b"")
    OSA = done([], 0, "0\n", "")

    def test_running_apps_are_refused(self):
        with self.results(self.PGREP, self.OSA) as run:
            probe.refuse_foreign_running_apps()
        first, second = run.call_args_list
        self.assertEqual(first.args[0], ["/usr/bin/pgrep", "-f", f"/{probe.BUNDLE}/Contents/"])
        self.assertEqual(first.kwargs, {"capture_output": True, "timeout": 10})
        self.assertEqual(second.args[0][:4], ["/usr/bin/osascript", "-l", "JavaScript", "-e"])
        script = second.args[0][4]
        self.assertIn(f'identifier === "{IDENTIFIER}"', script)
        self.assertIn(f'identifier === "{IDENTIFIER}.hammerspoon"', script)
        self.assertEqual(second.kwargs, {"capture_output": True, "text": True, "timeout": 10})
        for result in (done([], 1, b"", b"w"), done([], 1, b"1", b"")):
            with self.results(result, self.OSA):
                self.refuses("Foreign running app", probe.refuse_foreign_running_apps)
        for result in (done([], 1, "0\n", ""), done([], 0, "1\n", ""), done([], 0, "0\n", "w")):
            with self.results(self.PGREP, result):
                self.refuses("bundle identity", probe.refuse_foreign_running_apps)

    def install(self):
        """A minimal Homebrew layout with its portable Ruby."""
        host = self.root / "brewhost"
        (host / "bin").mkdir(parents=True)
        (host / "bin/brew").write_text("b")
        (host / "Library/Homebrew/vendor/portable-ruby/3.1/bin").mkdir(parents=True)
        (host / "Library/Homebrew/brew.sh").write_text("")
        vendor = host / "Library/Homebrew/vendor"
        (vendor / "portable-ruby-version").write_text("3.1\n")
        (vendor / "portable-ruby/3.1/bin/ruby").write_text("")
        (vendor / "portable-ruby/current").symlink_to("3.1")
        link = self.root / "prefix/bin"
        link.mkdir(parents=True)
        (link / "brew").symlink_to(host / "bin/brew")
        return host, link / "brew"

    def preconditions(self, brew, missing=None, node="/n", env_file=False):
        real = Path.is_file

        def is_file(path):
            if str(path).startswith("/usr/bin/"):
                return str(path) != missing
            if str(path) == "/etc/homebrew/brew.env":
                return env_file
            return real(path)

        exists = Path.exists

        def present(path):
            return env_file if str(path) == "/etc/homebrew/brew.env" else exists(path)

        with (
            mock.patch.object(probe.sys, "platform", "darwin"),
            mock.patch.object(probe.Path, "is_file", is_file),
            mock.patch.object(probe.Path, "exists", present),
            mock.patch.object(probe.os, "access", return_value=True),
            mock.patch.object(probe.shutil, "which", lambda name: node if name == "node" else brew),
            mock.patch.object(probe, "refuse_foreign_running_apps") as refuse,
        ):
            result = probe.native_preconditions()
        refuse.assert_called_once_with()
        return result

    def test_a_complete_host_is_admitted(self):
        host, link = self.install()
        self.assertEqual(
            self.preconditions(str(link)), (host / "bin/brew", host, self.root / "prefix")
        )

    def test_each_missing_requirement_is_refused(self):
        host, link = self.install()
        for tool in (
            "sandbox-exec",
            "codesign",
            "openssl",
            "curl",
            "git",
            "pgrep",
            "osascript",
            "xattr",
            "tar",
            "xcode-select",
        ):
            self.refuses(
                "native tool is missing", self.preconditions, str(link), missing="/usr/bin/" + tool
            )
        with mock.patch.object(probe.sys, "platform", "linux"):
            self.refuses("requires macOS", probe.native_preconditions)
        self.refuses("Node runtime", self.preconditions, str(link), node=None)
        self.refuses("Homebrew CLI", self.preconditions, None)
        self.refuses("environment override", self.preconditions, str(link), env_file=True)
        other = self.root / "other"
        other.mkdir()
        (other / "brew").write_text("")
        self.refuses("Unsupported actual Brew", self.preconditions, str(other / "brew"))
        (host / "bin/notbrew").write_text("")
        self.refuses("Unsupported actual Brew", self.preconditions, str(host / "bin/notbrew"))
        vendor = host / "Library/Homebrew/vendor"
        (vendor / "portable-ruby-version").write_text("3.2\n")
        self.refuses("requires upgrade", self.preconditions, str(link))
        (vendor / "portable-ruby/3.1/bin/ruby").unlink()
        self.refuses("portable Ruby is required", self.preconditions, str(link))
        (vendor / "portable-ruby-version").unlink()
        self.refuses("version declaration", self.preconditions, str(link))
        (host / "Library/Homebrew/brew.sh").unlink()
        self.refuses("library is missing", self.preconditions, str(link))


class SandboxAdmissionTests(Temporary):
    def children(self, **faults):
        def answer(arguments, options):
            last = arguments[-1]
            policy = options.get("policy")
            if arguments[0] == "/usr/bin/touch":
                if last.endswith("sandbox-owned"):
                    return 0, "", ""
                if last.endswith("-forbidden"):
                    if faults.get("escape"):
                        Path(last).write_text("")
                    return faults.get("outside", 1), "", ""
                if faults.get("link_write"):
                    Path(last).write_text("")
                return faults.get("symlink", 1), "", ""
            if last.endswith("sandbox-network.py"):
                return faults.get("network", 73), "", ""
            if last == "/usr/bin/true":
                return faults.get("nested_brew", 0) if policy else faults.get("nested", 1), "", ""
            return faults.get("pty_brew", 0) if policy else faults.get("pty", 73), "", ""

        folder = self.root / ("r" + str(len(list(self.root.iterdir()))))
        folder.mkdir()
        return Scripted(folder, answer)

    def test_every_probe_runs_confined(self):
        children = self.children()
        probe.admit_sandbox(children)
        root = children.root
        self.assertEqual((root / "sandbox.sb").read_text(), probe.sandbox_profile(root))
        self.assertEqual((root / "sandbox-brew.sb").read_text(), probe.brew_sandbox_profile(root))
        self.assertTrue(all(options["confined"] for _, options in children.calls))
        self.assertEqual(children.external_owned, [])
        self.assertFalse((root.parent / (root.name + "-sandbox-canary")).exists())
        self.assertEqual(
            [options.get("policy") for _, options in children.calls],
            [None, None, None, None, None, "sandbox-brew.sb", None, "sandbox-brew.sb"],
        )
        self.assertIn("192.0.2.1", (root / "sandbox-network.py").read_text())
        self.assertIn("os.openpty()", (root / "sandbox-pty.py").read_text())
        self.assertEqual([o.get("timeout") for _, o in children.calls][3::3], [10, 10])

    def test_each_failed_containment_is_refused(self):
        for faults, reason in (
            ({"outside": 0}, "file-write containment"),
            ({"escape": True}, "file-write containment"),
            ({"symlink": 0}, "read-only external reference"),
            ({"link_write": True}, "read-only external reference"),
            ({"network": 74}, "EPERM"),
            ({"nested": 0}, "allowed a nested sandbox"),
            ({"nested_brew": 1}, "refused Homebrew\x27s nested"),
            ({"pty": 0}, "did not refuse a pseudo-terminal"),
            ({"pty_brew": 1}, "refused Homebrew\x27s pseudo"),
        ):
            with self.subTest(faults=faults):
                children = self.children(**faults)
                self.refuses(reason, probe.admit_sandbox, children)
                if "escape" in faults:
                    self.assertEqual(children.debt[0]["kind"], "sandbox-escape")
                if "symlink" in faults or "link_write" in faults:
                    self.assertEqual(children.debt[0]["kind"], "sandbox-symlink-escape")

    def test_a_taken_probe_path_is_refused(self):
        children = self.children()
        (self.root / (children.root.name + "-forbidden")).write_text("")
        self.refuses("already owned", probe.admit_sandbox, children)


class CompilerTests(Temporary):
    def developer(self):
        base = self.root / "dev"
        (base / "usr/bin").mkdir(parents=True)
        (base / "SDKs/MacOSX.sdk").mkdir(parents=True)
        for name in ("clang", "ld"):
            (base / "usr/bin" / name).write_text("")
            (base / "usr/bin" / name).chmod(0o755)
        return base

    def select(self, output):
        root = self.root / "r"
        root.mkdir(exist_ok=True)
        children = Scripted(root, lambda a, o: (0, output, ""))
        return children, probe.native_compiler(children)

    def test_the_command_line_tools_layout(self):
        base = self.developer()
        children, command = self.select(str(base) + "\n")
        self.assertEqual(
            children.calls, [(["/usr/bin/xcode-select", "--print-path"], {"confined": True})]
        )
        cache = self.root / "r/native-compiler-cache"
        self.assertEqual(
            command,
            [
                str(base / "usr/bin/clang"),
                "-isysroot",
                str(base / "SDKs/MacOSX.sdk"),
                "-B",
                str(base / "usr/bin"),
                "-fmodules-cache-path=" + str(cache),
            ],
        )
        self.assertEqual(cache.stat().st_mode & 0o777, 0o700)

    def test_malformed_receipts(self):
        base = self.developer()
        for output in (
            str(base),
            "\n" + str(base) + "\n",
            str(base) + "\r\n",
            "",
            "/" + "a" * 4095 + "\n",
            str(base) + "\0\n",
        ):
            self.refuses("receipt refused", self.select, output)
        self.refuses("must be absolute", self.select, "dev\n")

    def test_missing_or_non_executable_tools(self):
        base = self.developer()
        (base / "usr/bin/ld").chmod(0o644)
        self.refuses("escaped its developer", self.select, str(base) + "\n")
        (base / "usr/bin/ld").unlink()
        self.refuses("unavailable or ambiguous", self.select, str(base) + "\n")
        (base / "usr/bin/ld").write_text("")
        (base / "usr/bin/clang").unlink()
        self.refuses("unavailable or ambiguous", self.select, str(base) + "\n")


if __name__ == "__main__":
    unittest.main()
