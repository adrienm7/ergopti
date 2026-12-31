# tools/build/remap-runtime/artifact/tests/remap_runtime_engine_folders_mutation_test.py
"""What the runtime published for macOS must know of the application, on small archives.

Covers: Judging, Pinned.
"""

import contextlib
import hashlib
import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import remap_runtime_engine_folders as FOLDERS

PROOF, KNOWN = FOLDERS.PATH_PROOF, FOLDERS.ENGINE_FOLDER.encode()


def archive(*members):
    """A gzipped tar of (name, bytes); None in place of the bytes is a folder."""
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:gz") as tree:
        for name, content in members:
            entry = tarfile.TarInfo(name)
            if content is None:
                entry.type = tarfile.DIRTYPE
            else:
                entry.size = len(content)
            tree.addfile(entry, None if content is None else io.BytesIO(content))
    return data.getvalue()


def complete(*contents):
    """Every program, the first ones with these bytes."""
    names = FOLDERS.PROGRAMS
    contents += (b"plain",) * (len(names) - len(contents))
    return [(f"runtime/bin/{name}", data) for name, data in zip(names, contents)]


class Case(unittest.TestCase):
    def setUp(self):
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        self.folder = Path(holder.name)

    def judge(self, *arguments):
        """The exit code and the output of one run."""
        with contextlib.redirect_stdout(io.StringIO()) as screen:
            return FOLDERS.main(list(arguments)), screen.getvalue()

    def judged(self, *contents):
        path = self.folder / "runtime.tar.gz"
        path.write_bytes(archive(*complete(*contents)))
        return self.judge(str(path))


class Judging(Case):
    def test_a_runtime_that_knows_the_engine_folder_is_accepted(self):
        code, said = self.judged(PROOF + b" " + KNOWN)
        self.assertEqual(code, 0)
        self.assertEqual(
            said, f"The runtime accepts {FOLDERS.ENGINE_FOLDER} (1 of 3 programs check it).\n"
        )

    def test_each_program_that_checks_another_folder_is_named(self):
        code, said = self.judged(PROOF + b" Former.app", PROOF + KNOWN, PROOF)
        self.assertEqual(code, 1)
        first, _, last = FOLDERS.PROGRAMS
        self.assertEqual(
            said,
            "".join(
                f"::error::{name} checks the engine folder and does not know "
                f"{FOLDERS.ENGINE_FOLDER}\n"
                for name in (first, last)
            ),
        )

    def test_an_archive_with_a_program_missing_or_twice_is_refused(self):
        name = FOLDERS.PROGRAMS[0]
        members = complete()
        with self.assertRaisesRegex(ValueError, f"^the artifact holds no {name}$"):
            FOLDERS.programs(archive((members[0][0], None), *members[1:]))
        with self.assertRaisesRegex(ValueError, f"^the artifact holds {name} twice$"):
            FOLDERS.programs(archive(*members, (f"other/{name}", b"")))


class Pinned(Case):
    def serve(self, data, **pinned):
        """Pins an archive in a manifest and answers its address with these bytes."""
        runtime = {
            "source_url": "https://runtime.example/runtime.tar.gz",
            "file_name": "runtime.tar.gz",
            "size": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
            **pinned,
        }
        manifest = self.folder / "manifest.json"
        manifest.write_text(json.dumps({"runtime": runtime}), encoding="utf-8")
        asked = []

        def urlopen(address, timeout):
            asked.append((address, timeout > 0))
            return contextlib.closing(io.BytesIO(data))

        for target, name, value in (
            (FOLDERS, "MANIFEST", manifest),
            (FOLDERS.urllib.request, "urlopen", urlopen),
        ):
            patcher = mock.patch.object(target, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        return asked

    def test_the_pinned_archive_is_downloaded_and_judged(self):
        asked = self.serve(archive(*complete()))
        code, said = self.judge("--pinned")
        self.assertEqual((code, asked), (0, [("https://runtime.example/runtime.tar.gz", True)]))
        self.assertIn("(0 of 3 programs check it)", said)

    def test_another_archive_than_the_pinned_one_is_refused(self):
        data = archive(*complete())
        for pinned in ({"size": len(data) + 1}, {"sha256": "0" * 64}):
            with self.subTest(pinned=pinned):
                self.serve(data, **pinned)
                with self.assertRaisesRegex(
                    ValueError, r"^the published runtime\.tar\.gz is not the pinned one$"
                ):
                    self.judge("--pinned")


if __name__ == "__main__":
    unittest.main()
