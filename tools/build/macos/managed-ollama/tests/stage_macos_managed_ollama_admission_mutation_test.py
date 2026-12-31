"""Files, identities and metadata the catalogue owner admits or refuses."""

import hashlib
import json
import os
import stat
import sys
import unittest
from pathlib import Path
from unittest import mock

from stage_macos_managed_ollama_catalogue_mutation_support import CATALOGUE, Case, write

PATH = "An archive/source path was refused"
CHANGED = "An input changed during admission"
UNKNOWN = "A missing or unknown metadata field was refused"
HASHES = "A source/runtime hash map was refused"


class Files(Case):
    def test_the_digest_covers_every_byte_of_a_long_file(self):
        data = bytes(range(256)) * 9000 + b"tail"
        path = write(self.tmp / "long", data)
        self.assertEqual(CATALOGUE.digest(path), hashlib.sha256(data).hexdigest())
        self.assertEqual(
            CATALOGUE.digest(write(self.tmp / "empty", b"")), hashlib.sha256(b"").hexdigest()
        )

    def test_only_an_ordinary_file_is_an_input(self):
        path = write(self.tmp / "file", b"abc")
        self.assertEqual(CATALOGUE.ordinary(path).st_size, 3)
        link = self.tmp / "link"
        link.symlink_to(path)
        for candidate in (link, self.tmp):
            self.refused("An ordinary input file is required", CATALOGUE.ordinary, candidate)

    def test_only_a_canonical_relative_posix_path_is_accepted(self):
        for value in ("a", "a/b.go", "a b", "..a", "a..", ".hidden"):
            with self.subTest(value=value):
                self.assertEqual(CATALOGUE.relative(value), value)
        for value in ("", None, 3, b"a", "a\\b", "a\x1f", "a\nb", "/a", "../a", "a/..", "a/../b"):
            with self.subTest(value=value):
                self.refused(PATH, CATALOGUE.relative, value)
        for value in ("a//b", "a/./b", "./a", "a/"):
            with self.subTest(value=value):
                self.refused(PATH, CATALOGUE.relative, value)

    def test_a_source_input_is_reached_through_physical_folders(self):
        path = write(self.tmp / "a" / "b" / "c.go", b"x")
        self.assertEqual(CATALOGUE.source_file(self.tmp, "a/b/c.go"), path)
        (self.tmp / "alias").symlink_to(self.tmp / "a")
        (self.tmp / "leaf.go").symlink_to(path)
        parent = "A source input parent is not a physical directory"
        leaf = "A source input is not an ordinary file"
        self.refused(parent, CATALOGUE.source_file, self.tmp, "alias/b/c.go")
        self.refused(parent, CATALOGUE.source_file, self.tmp, "a/b/c.go/d")
        self.refused(leaf, CATALOGUE.source_file, self.tmp, "leaf.go")
        self.refused(leaf, CATALOGUE.source_file, self.tmp, "a/b")
        self.refused(PATH, CATALOGUE.source_file, self.tmp, "a/../a/b/c.go")
        with self.assertRaises(FileNotFoundError):
            CATALOGUE.source_file(self.tmp, "a/missing")

    def test_a_physical_directory_is_resolved_and_a_link_refused(self):
        folder = self.tmp / "folder"
        folder.mkdir()
        relative = Path(os.path.relpath(folder))
        self.assertEqual(CATALOGUE.physical_directory(relative), folder)
        link = self.tmp / "link"
        link.symlink_to(folder)
        for candidate in (link, write(self.tmp / "file", b"x")):
            self.refused(
                "A physical input directory is required", CATALOGUE.physical_directory, candidate
            )


class Identities(Case):
    def admitted(self):
        path = write(self.tmp / "input", b"first")
        inputs = CATALOGUE.Inputs()
        self.assertEqual(inputs.admit(path), hashlib.sha256(b"first").hexdigest())
        return path, inputs

    def test_an_unchanged_input_is_admitted_again(self):
        path, inputs = self.admitted()
        self.assertEqual(inputs.admit(path), hashlib.sha256(b"first").hexdigest())
        inputs.current()
        self.assertEqual(list(inputs.files), [path])

    def test_new_content_under_the_same_times_is_refused(self):
        path, inputs = self.admitted()
        fact = path.stat()
        path.write_bytes(b"other")
        os.utime(path, ns=(fact.st_atime_ns, fact.st_mtime_ns))
        self.refused(CHANGED, inputs.admit, path)
        self.refused(CHANGED, inputs.current)

    def test_a_new_mode_time_or_file_is_refused(self):
        def mode(path):
            path.chmod(stat.S_IMODE(path.stat().st_mode) ^ 0o100)

        def time(path):
            os.utime(path, ns=(1, 1))

        def replace(path):
            fact = path.stat()
            twin = write(path.with_name("twin"), b"first")
            twin.chmod(stat.S_IMODE(fact.st_mode))
            os.utime(twin, ns=(fact.st_atime_ns, fact.st_mtime_ns))
            os.replace(twin, path)

        for change in (mode, time, replace):
            with self.subTest(change=change.__name__):
                path, inputs = self.admitted()
                change(path)
                self.refused(CHANGED, inputs.current)

    def test_the_device_and_size_are_part_of_the_identity(self):
        path, inputs = self.admitted()
        real = CATALOGUE.ordinary
        fields = ("st_dev", "st_ino", "st_size", "st_mode", "st_mtime_ns")
        for field in ("st_dev", "st_size"):

            def moved(target, field=field):
                fact = real(target)
                values = {name: getattr(fact, name) for name in fields}
                values[field] += 1
                return mock.Mock(**values)

            with self.subTest(field=field), mock.patch.object(CATALOGUE, "ordinary", moved):
                self.refused(CHANGED, inputs.admit, path)

    def test_current_rechecks_every_input(self):
        path, inputs = self.admitted()
        second = write(self.tmp / "second", b"second")
        inputs.admit(second)
        second.write_bytes(b"changed")
        self.refused(CHANGED, inputs.current)

    def test_a_link_is_never_an_input(self):
        link = self.tmp / "link"
        link.symlink_to(write(self.tmp / "file", b"x"))
        self.refused("An ordinary input file is required", CATALOGUE.Inputs().admit, link)

    def test_json_is_read_once_admitted_and_without_duplicates(self):
        path = write(self.tmp / "data.json", '{"a":{"b":"é"},"c":[1]}')
        inputs = CATALOGUE.Inputs()
        self.assertEqual(inputs.read_json(path), {"a": {"b": "é"}, "c": [1]})
        self.assertIn(path, inputs.files)
        for text in ('{"a":1,"a":2}', '{"a":{"b":1,"b":1}}'):
            path = write(self.tmp / "duplicate.json", text)
            self.refused("Duplicate JSON keys were refused", CATALOGUE.Inputs().read_json, path)
        with self.assertRaises(json.JSONDecodeError):
            CATALOGUE.Inputs().read_json(write(self.tmp / "broken.json", "{"))


class Metadata(Case):
    def test_keys_are_exactly_the_named_ones(self):
        CATALOGUE.exact_keys({"a": 1, "b": 2}, ["b", "a"])
        for value in ({"a": 1}, {"a": 1, "b": 2, "c": 3}, ["a", "b"], "ab", None):
            with self.subTest(value=value):
                self.refused(UNKNOWN, CATALOGUE.exact_keys, value, ["a", "b"])

    def test_a_hash_map_is_non_empty_and_complete(self):
        digest = "0123456789abcdef" * 4
        CATALOGUE.hash_map({"a": digest})
        CATALOGUE.hash_map({"a": digest, "b": digest}, ["b", "a"])
        for value, names in (
            ({}, None),
            ({}, []),
            ([("a", digest)], None),
            ({"a": digest}, ["b"]),
            ({"a": digest}, []),
        ):
            with self.subTest(value=value, names=names):
                self.refused(HASHES, CATALOGUE.hash_map, value, names)


class Commands(Case):
    def test_git_variables_are_replaced_by_closed_ones(self):
        report = "import json, os; print(json.dumps(dict(os.environ)))"
        ambient = {"GIT_DIR": "/foreign", "GIT_CONFIG_GLOBAL": "/foreign", "KEPT": "yes"}
        with mock.patch.dict(os.environ, ambient):
            seen = json.loads(CATALOGUE.run([sys.executable, "-c", report]))
        self.assertNotIn("GIT_DIR", seen)
        self.assertEqual(seen["KEPT"], "yes")
        self.assertEqual(
            {name: seen[name] for name in seen if name.startswith(("GIT_", "GOTOOL"))},
            {
                "GIT_CONFIG_GLOBAL": os.devnull,
                "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_OPTIONAL_LOCKS": "0",
                "GOTOOLCHAIN": "local",
            },
        )

    def test_output_is_stripped_and_runs_in_the_folder_asked(self):
        code = "import os; print('  ' + os.getcwd() + '  ')"
        self.assertEqual(CATALOGUE.run([sys.executable, "-c", code], cwd=self.tmp), str(self.tmp))

    def test_a_failure_is_raised_with_its_captured_text(self):
        code = "import sys; sys.stderr.write('why'); sys.exit(7)"
        with self.assertRaises(CATALOGUE.subprocess.CalledProcessError) as caught:
            CATALOGUE.run([sys.executable, "-c", code])
        self.assertEqual(
            (caught.exception.returncode, caught.exception.stderr, caught.exception.stdout),
            (7, "why", ""),
        )

    def test_a_command_is_bounded_to_one_minute(self):
        done = mock.Mock(stdout="x\n")
        with mock.patch.object(CATALOGUE.subprocess, "run", return_value=done) as port:
            self.assertEqual(CATALOGUE.run(["anything"]), "x")
        self.assertEqual(port.call_args.kwargs["timeout"], 60)


if __name__ == "__main__":
    unittest.main()
