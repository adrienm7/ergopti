"""Admission of the two native producer inputs before the catalogue owner runs."""

import contextlib
import importlib.util
import io
import os
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import BUILD, HERE, ROOT

TOOL = HERE / "macos/managed-ollama/stage-macos-managed-ollama-inputs.py"
SPEC = importlib.util.spec_from_file_location("managed_inputs", TOOL)
INPUTS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(INPUTS)

CONTRACT = {
    "assets": {"macos-arm64": {"filename": "arm.tgz"}, "macos-amd64": {"filename": "x.tgz"}}
}
NAMES = ["arm.tgz", "arm.tgz.provenance.json", "x.tgz", "x.tgz.provenance.json"]
REQUIRED = "Both exact native producer archives and receipts are required"
ALIASES = "Native producer input links or aliases were refused"


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name).resolve() / "inputs"
        self.root.mkdir()
        for name in NAMES:
            (self.root / name).write_bytes(name.encode())

    def refused(self, reason, root=None):
        with self.assertRaises(ValueError) as caught:
            INPUTS.physical_inputs(root or self.root, CONTRACT)
        self.assertEqual(str(caught.exception), reason)


class Physical(Base):
    def test_pairs_in_host_order(self):
        expected = [
            (self.root / "arm.tgz", self.root / "arm.tgz.provenance.json"),
            (self.root / "x.tgz", self.root / "x.tgz.provenance.json"),
        ]
        self.assertEqual(INPUTS.physical_inputs(self.root, CONTRACT), expected)
        relative = Path(os.path.relpath(self.root))
        self.assertEqual(
            [tuple(map(Path.resolve, pair)) for pair in INPUTS.physical_inputs(relative, CONTRACT)],
            expected,
        )
        (self.root / NAMES[0]).write_bytes(b"1")
        self.assertEqual(INPUTS.physical_inputs(self.root, CONTRACT), expected)
        self.assertTrue(all(p.is_absolute() for p in INPUTS.physical_inputs(relative, CONTRACT)[0]))

    def test_roster_is_exact(self):
        (self.root / "extra").write_text("x")
        self.refused(REQUIRED)
        (self.root / "extra").unlink()
        (self.root / NAMES[3]).unlink()
        self.refused(REQUIRED)

    def test_links_aliases_and_empties(self):
        target = self.root / NAMES[0]
        for make in (
            lambda path: path.write_bytes(b""),
            lambda path: path.mkdir(),
            lambda path: path.symlink_to(self.root / NAMES[1]),
            lambda path: os.link(self.root / NAMES[1], path),
        ):
            target.unlink()
            make(target)
            self.refused(ALIASES)
            if target.is_dir() and not target.is_symlink():
                target.rmdir()
                target.write_bytes(b"x")
        target.unlink()
        target.write_bytes(b"x")
        outside = self.root.parent / "outside"
        os.link(target, outside)
        self.refused(ALIASES)

    def test_parents_must_be_physical_directories(self):
        link = self.root.parent / "link"
        link.symlink_to(self.root)
        self.refused("Native producer inputs require physical directories", link)
        self.refused("Native producer inputs require physical directories", self.root / NAMES[0])

    def test_alias_of_one_inode_is_refused_without_link_count(self):
        # A filesystem may report one inode for two names with a link count of 1.
        real = Path.lstat

        def lstat(path):
            fact = real(path)
            if path.name in NAMES:
                return SimpleNamespace(
                    st_dev=1, st_ino=2, st_mode=fact.st_mode, st_nlink=1, st_size=1
                )
            return fact

        with mock.patch.object(Path, "lstat", lstat):
            self.refused(ALIASES)


class Stage(Base):
    def test_delegates_guarded_inputs_to_the_owner(self):
        events = []

        class Guard:
            def admit(self, path):
                events.append(("admit", path.name))

            def current(self):
                events.append(("current",))

        def stage(options):
            events.append(("stage", list(options.archive), list(options.producer_receipt)))
            return "catalogue"

        owner = SimpleNamespace(
            physical_directory=lambda path: ("physical", path),
            read_contract=lambda repository, inputs: (
                CONTRACT,
                events.append(("contract", repository)),
            ),
            Inputs=Guard,
            stage=stage,
        )
        options = SimpleNamespace(go=Path("/go"), repository="repo", inputs=self.root)
        with mock.patch.object(INPUTS, "OWNER", owner):
            self.assertEqual(INPUTS.stage(options), "catalogue")
        archives = [self.root / "arm.tgz", self.root / "x.tgz"]
        receipts = [self.root / NAMES[1], self.root / NAMES[3]]
        self.assertEqual(
            events,
            [("contract", ("physical", "repo"))]
            + [("admit", name) for name in NAMES]
            + [("stage", archives, receipts), ("current",)],
        )

        # The folder is checked again once the owner has finished.
        def intrude(options):
            (self.root / "late").write_text("x")

        owner.stage = intrude
        with mock.patch.object(INPUTS, "OWNER", owner), self.assertRaises(ValueError):
            INPUTS.stage(options)

    def test_relative_go_is_refused_first(self):
        with self.assertRaisesRegex(
            ValueError, "^The pinned Go executable must have an absolute path$"
        ):
            INPUTS.stage(SimpleNamespace(go=Path("go")))

    def test_the_owner_is_the_canonical_catalogue(self):
        self.assertEqual(
            Path(INPUTS.OWNER.__file__), TOOL.with_name("stage-macos-managed-ollama-catalogue.py")
        )
        self.assertEqual(
            INPUTS.OWNER.PRODUCER, f"{BUILD}/macos/managed-ollama/build-macos-managed-ollama.py"
        )


class Command(unittest.TestCase):
    REQUIRED = [
        "--inputs",
        "--source",
        "--official-archive",
        "--go",
        "--release",
        "--release-channel",
        "--output",
    ]

    def parse(self, arguments):
        seen = []
        out = io.StringIO()
        with (
            mock.patch.object(sys, "argv", [str(TOOL), *arguments]),
            mock.patch.object(INPUTS, "stage", lambda options: seen.append(options) or "done"),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            INPUTS.main()
        return seen[0], out.getvalue()

    def arguments(self, release="true"):
        values = ["/i", "/s", "/o.tgz", "/go", release, "dev", "/out"]
        return [item for pair in zip(self.REQUIRED, values) for item in pair]

    def test_defaults_and_release_flag(self):
        options, printed = self.parse(self.arguments())
        self.assertEqual(printed, "done\n")
        self.assertIs(options.release, True)
        self.assertEqual(
            (options.repository, options.node, options.release_tag, options.release_version),
            (ROOT, "node", "", ""),
        )
        for name in ("inputs", "source", "official_archive", "go", "output"):
            self.assertIsInstance(getattr(options, name), Path, name)
        self.assertEqual(options.release_channel, "dev")
        self.assertIs(self.parse(self.arguments("false"))[0].release, False)

    def test_required_and_closed_options(self):
        full = self.arguments()
        for index in range(0, len(full), 2):
            with self.assertRaises(SystemExit):
                self.parse(full[:index] + full[index + 2 :])
        with self.assertRaises(SystemExit):
            self.parse(self.arguments("yes"))

    def test_script_runs_main(self):
        with mock.patch.object(sys, "argv", [str(TOOL)]):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as stop:
                runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
