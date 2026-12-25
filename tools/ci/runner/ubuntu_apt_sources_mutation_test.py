# tools/ci/runner/ubuntu_apt_sources_mutation_test.py

"""
==============================================================================
MODULE: Ubuntu Source Admission Mutation Tests
DESCRIPTION:
Admitted addresses, mirror lists, source stanzas, package arguments, private
copies and download plans of the CI acquisition, with their exact refusals.
==============================================================================
"""

import contextlib
import os
import stat
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ubuntu_apt as owner  # noqa: E402
import ubuntu_apt_mutation_test as base  # noqa: E402

VALID = base.VALID
NAME = base.NAME


class Addresses(unittest.TestCase):
    def test_only_the_plain_ubuntu_path_of_a_signed_host_is_admitted(self):
        for uri in (
            "http://archive.ubuntu.com/ubuntu",
            "https://fr.archive.ubuntu.com/ubuntu/",
            "http://security.ubuntu.com/ubuntu",
        ):
            self.assertTrue(owner.admitted_uri(uri), uri)
        for uri in (
            "ftp://archive.ubuntu.com/ubuntu",
            "http://u@archive.ubuntu.com/ubuntu",
            "http://:p@archive.ubuntu.com/ubuntu",
            "http://archive.ubuntu.com:80/ubuntu",
            "http://archive.ubuntu.com/ubuntu?a=1",
            "http://archive.ubuntu.com/ubuntu#f",
            "http://archive.ubuntu.com/ubuntuX",
            "http://archive.ubuntu.com/debian",
            "http://xarchive.ubuntu.com/ubuntu",
            "http:///ubuntu",
        ):
            self.assertFalse(owner.admitted_uri(uri), uri)


class Mirrors(base.Exact):
    LINE = b"http://archive.ubuntu.com/ubuntu/"

    def test_comments_blank_lines_and_an_unprioritised_mirror_are_admitted(self):
        for raw in (
            self.LINE,
            b"# mirrors\n\n" + self.LINE + b"\tpriority:12\n",
            (self.LINE + b"\n").ljust(65536, b"\n"),
        ):
            self.assertIs(owner.admitted_mirrors(raw), raw)

    def test_refusals_are_typed_by_cause(self):
        for raw, message in (
            (b"", "Ubuntu mirror source size refused"),
            ("text", "Ubuntu mirror source size refused"),
            (b"x" * 65537, "Ubuntu mirror source size refused"),
            (b"#", "Ubuntu mirror source is empty"),
            (self.LINE + b" priority:1 extra", "Foreign Ubuntu mirror authority refused"),
            (self.LINE + b" priority:0", "Foreign Ubuntu mirror authority refused"),
            (self.LINE + b"\n# c\nfile:/x\n", "Foreign Ubuntu mirror authority refused"),
        ):
            with self.subTest(raw=raw[:50]):
                with self.raisesExactly(ValueError, message):
                    owner.admitted_mirrors(raw)
        with self.assertRaises(UnicodeDecodeError):
            owner.admitted_mirrors(self.LINE + b"\n#\xff")


class Sources(base.Exact):
    def refused(self, raw, message):
        with self.subTest(raw=raw[:80]):
            with self.raisesExactly(ValueError, message):
                owner.source_records(raw)

    def test_size_grammar_and_emptiness_refusals(self):
        size = "Ubuntu archive source size refused"
        self.refused(b"", size)
        self.refused(VALID.decode(), size)
        self.refused(VALID + b"\n" * (65537 - len(VALID)), size)
        self.assertEqual(len(owner.source_records(VALID + b"\n" * (65536 - len(VALID)))), 1)
        record = "Ubuntu archive source record refused"
        self.refused(b" Types: deb\n", record)
        self.refused(VALID + b" URIs: x\n", record)
        self.refused(VALID + b"novalue\n", record)
        self.refused(b"# only a comment\n", "Ubuntu archive source is empty")
        self.refused(VALID + b"Trusted: yes\n", "Ubuntu archive source field refused")
        with self.assertRaises(UnicodeDecodeError):
            owner.source_records(VALID + b"#\xff\n")

    def test_optional_fields_are_admitted(self):
        records = owner.source_records(VALID + b"Architectures: amd64\nEnabled: yes\n")
        self.assertEqual(records[0]["Architectures"], "amd64")

    def test_each_part_of_the_signature_policy_is_required(self):
        lines = VALID.splitlines(keepends=True)
        cases = [b"".join(lines[:i] + lines[i + 1 :]) for i in range(len(lines))]
        cases += [
            VALID.replace(b"Types: deb", b"Types: deb-src"),
            VALID + b"Enabled: no\n",
            VALID.replace(b"Signed-By: ", b"Signed-By: /x"),
        ]
        for raw in cases:
            self.refused(raw, "Ubuntu archive signature policy refused")
        self.refused(
            VALID.replace(b"azure.archive.ubuntu.com", b"example.invalid"),
            "Foreign Ubuntu archive authority refused",
        )

    def test_package_arguments_are_refused_by_cause(self):
        for arguments, message in (
            (["", "x"], "APT package argument refused"),
            (["x\x00"], "APT package argument refused"),
            (["-q", "x"], "APT policy override refused"),
            (["-y"], "APT package selection is empty"),
        ):
            with self.subTest(arguments=arguments):
                with self.raisesExactly(ValueError, message):
                    owner.package_arguments(arguments)
        self.assertEqual(owner.package_arguments(("a", "b")), ["a", "b"])


class PrivateFiles(base.Exact):
    def test_relocation_refuses_a_second_signer_part_and_bad_utf8(self):
        with self.raisesExactly(ValueError, "Ubuntu private signer relocation refused"):
            owner.private_sources(VALID.strip() + b":extra\n", Path("/p"))
        with self.assertRaises(UnicodeDecodeError):
            owner.private_sources(b"#\xff\n", Path("/p"))

    def write(self, path, raw=b"data"):
        roles = []
        with patch.object(owner, "require_owned", lambda facts, role: roles.append(role)):
            owner.write_private(path, raw, "private-source")
        return roles

    def test_the_file_is_read_only_synced_and_checked(self):
        with base.temporary_directory() as folder:
            path = folder / "f"
            synced = []
            native = os.fsync

            def fsync(descriptor):
                synced.append(path.read_bytes())
                native(descriptor)

            with patch.object(owner.os, "fsync", fsync):
                self.assertEqual(self.write(path), ["private-source"])
            self.assertEqual(synced, [b"data"])
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o444)
            with self.assertRaises(FileExistsError):
                self.write(path)

    def test_a_short_write_or_changed_bytes_are_refused(self):
        stream = SimpleNamespace(write=lambda raw: len(raw) - 1)
        with patch.object(Path, "open", lambda path, mode: contextlib.nullcontext(stream)):
            with self.raisesExactly(OSError, "Incomplete Ubuntu private authority write"):
                self.write(Path("/nowhere"))
        with base.temporary_directory() as folder:
            with patch.object(Path, "read_bytes", return_value=b"other"):
                with self.raisesExactly(ValueError, "Ubuntu private authority bytes changed"):
                    self.write(folder / "f")


class Plans(base.Exact):
    def test_blank_lines_do_not_end_the_plan(self):
        line = "'http://x/a.deb' a_1_all.deb 3 MD5Sum:0a"
        self.assertEqual(
            owner.planned_archives("\n" + line + "\n\n" + line + "\n"), [("a_1_all.deb", 3)] * 2
        )
        with self.raisesExactly(ValueError, "APT download plan line refused"):
            owner.planned_archives("nonsense")

    def test_selectors_unquote_the_version_and_need_three_name_parts(self):
        self.assertEqual(
            owner.index_selectors([(NAME, 1), ("a_2_all.deb", 1)]), ["xdotool=1:3.2", "a=2"]
        )
        with self.raisesExactly(ValueError, "APT archive name refused"):
            owner.index_selectors([("a_1.deb", 1)])

    def test_only_a_stanza_matching_name_size_and_hash_field_counts(self):
        def stanza(name, size="3", sha="ab"):
            text = f"Filename: {name}\nSize: {size}"
            return text + (f"\nSHA256: {sha}" if sha else "")

        plan = [("a.deb", 3), ("b.deb", 3), ("c.deb", 3)]
        text = "\n\n".join(
            [
                stanza("a.deb"),
                stanza("pool/b.deb", size="4"),
                stanza("pool/c.deb", sha=""),
                stanza("pool/z.deb"),
            ]
        )
        self.assertEqual(owner.index_digests(text, plan), {"a.deb": "ab"})


if __name__ == "__main__":
    unittest.main()
