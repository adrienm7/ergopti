# tools/ci/runner/ubuntu_apt_cases_test.py

"""
==============================================================================
MODULE: Ubuntu Acquisition Cases
DESCRIPTION:
What a failed CI job prints, what the signed index is asked, and how a cached
archive is read. No APT runs; files live in temp folders.
==============================================================================
"""

import contextlib
import io
import os
from pathlib import Path
import stat
import sys
import unittest
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ubuntu_apt as owner  # noqa: E402
import ubuntu_apt_mutation_test as base  # noqa: E402
import ubuntu_apt_test as ports  # noqa: E402


class Refusals(unittest.TestCase):
    def test_the_ownership_refusal_lists_its_facts_in_a_stable_order(self):
        with self.assertRaises(RuntimeError) as caught:
            owner.authority_refused("source", base.meta(stat.S_IFREG | 0o666, 1000))
        self.assertEqual(
            str(caught.exception),
            "Ubuntu archive authority ownership refused: "
            '{"kind": "regular", "mode": "0666", "role": "source", "uid": 1000}',
        )

    def test_an_index_stanza_without_a_file_name_names_no_archive(self):
        stanza = "Size: 5\nSHA256: " + "0" * 64
        self.assertEqual(owner.index_digests(stanza, [("mutated", 5)]), {})


class CachedArchive(unittest.TestCase):
    def read(self, chunks, size, declared=None):
        """Read a descriptor that answers `chunks`; return the result and what was asked."""
        asked, closed, answers = [], [], list(chunks)
        metadata = SimpleNamespace(st_mode=stat.S_IFREG, st_size=declared or size)

        def read(descriptor, count):
            asked.append(count)
            return answers.pop(0) if answers else b""

        with (
            patch.object(owner.os, "open", lambda path, flags: 71),
            patch.object(owner.os, "fstat", lambda descriptor: metadata),
            patch.object(owner.os, "read", read),
            patch.object(owner.os, "close", closed.append),
        ):
            result = owner.read_cached_archive(Path("cached.deb"), size)
        self.assertEqual(closed, [71])
        return result, asked

    def test_a_file_that_grew_after_its_size_was_checked_is_refused(self):
        self.assertEqual(self.read([b"abc", b"x"], 3)[0], None)

    def test_never_more_than_one_byte_past_the_planned_size_is_asked_for(self):
        self.assertEqual(self.read([b"abc"], 3), (b"abc", [4, 1]))

    def test_a_large_archive_is_read_one_mebibyte_at_a_time(self):
        block = bytes(1 << 20)
        result, asked = self.read([block, block, b"z"], 2 * (1 << 20) + 1)
        self.assertEqual(len(result), 2 * (1 << 20) + 1)
        self.assertEqual(asked, [1 << 20, 1 << 20, 2, 1])

    @unittest.skipIf(not hasattr(os, "geteuid") or os.geteuid() == 0, "needs an unreadable file")
    def test_a_file_the_index_does_not_name_is_not_even_opened(self):
        with base.temporary_directory() as folder:
            (folder / "archives").mkdir()
            unreadable = folder / "a_1_all.deb"
            unreadable.write_bytes(b"abc")
            unreadable.chmod(0)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                owner.import_cached_archives([("a_1_all.deb", 3)], {}, folder, folder / "archives")
            self.assertEqual(
                out.getvalue(), "Ubuntu archive cache: 0 of 1 planned archives reused\n"
            )
            self.assertEqual(list((folder / "archives").iterdir()), [])


class Acquisition(unittest.TestCase):
    def test_the_index_is_asked_with_the_same_isolated_options(self):
        captured, executed = [], []

        def capture(argv, **kwargs):
            captured.append(argv)
            return SimpleNamespace(stdout="'u' a_1_all.deb 3 MD5Sum:0a")

        def execute(argv, **kwargs):
            executed.append(argv)
            if "--download-only" in argv:
                cache_option = next(v for v in argv if v.startswith("Dir::Cache="))
                archives = Path(cache_option.split("=")[1]) / "archives"
                (archives / "a_1_all.deb").write_bytes(b"abc")

        with base.temporary_directory() as cache:
            (cache / "restored").mkdir()
            (cache / "used").mkdir()
            with contextlib.redirect_stdout(io.StringIO()):
                ports.acquire_as_root(
                    base.VALID,
                    ["a"],
                    execute,
                    keyring=base.CANONICAL,
                    deb_cache=cache,
                    capture=capture,
                )
        update = executed[0]
        self.assertEqual(captured[1], ["/usr/bin/apt-cache", *update[1:-1], "show", "a=1"])
        self.assertEqual(captured[1][1], "-o")

    def test_without_a_keyring_the_pinned_one_is_authenticated(self):
        seen = []

        class Stop(Exception):
            pass

        def authentic(keyring):
            seen.append(keyring)
            raise Stop

        with (
            patch.object(owner, "read_pinned_keyring", lambda: b"pinned"),
            patch.object(owner, "authentic_keyring", authentic),
        ):
            with self.assertRaises(Stop):
                owner.acquire(base.VALID, ["a"], lambda *a, **k: None)
        self.assertEqual(seen, [b"pinned"])


if __name__ == "__main__":
    unittest.main()
