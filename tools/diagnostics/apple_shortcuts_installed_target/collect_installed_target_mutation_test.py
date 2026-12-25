# tools/diagnostics/apple_shortcuts_installed_target/collect_installed_target_mutation_test.py
"""Retained source, directory and output custody controls on private temporary files."""

import hashlib
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import collect_installed_target as subject


class TemporaryCase(unittest.TestCase):
    """A private resolved directory and the exact refusal assertion."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def refused(self, reason, call, *args):
        with self.assertRaises(subject.MetadataRefused) as raised:
            call(*args)
        self.assertEqual(str(raised.exception), reason)


class Primitives(TemporaryCase):
    def test_digest_bounds_and_final_link(self):
        source = self.root / "s"
        source.write_bytes(b"x" * 65536)
        self.assertEqual(subject.digest(source), hashlib.sha256(b"x" * 65536).hexdigest())
        source.write_bytes(b"x" * 65537)
        self.refused("source_refused", subject.digest, source)
        self.assertEqual(subject.digest(source, 65537), hashlib.sha256(b"x" * 65537).hexdigest())
        (self.root / "alias").symlink_to(source)
        self.refused("source_refused", subject.digest, self.root / "alias", 10**9)

    def test_identities_name_exact_stat_fields(self):
        info = os.stat(self.root)
        self.assertEqual(
            subject.directory_identity(info),
            (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid),
        )
        self.assertEqual(
            subject.file_identity(info),
            (
                info.st_dev,
                info.st_ino,
                info.st_mode,
                info.st_size,
                info.st_mtime_ns,
                info.st_ctime_ns,
            ),
        )


class Directories(TemporaryCase):
    def setUp(self):
        super().setUp()
        self.leaf = self.root / "outer" / "leaf"
        self.leaf.mkdir(parents=True)

    def retained(self):
        directory = subject.RetainedDirectory(self.leaf)
        self.addCleanup(directory.close)
        return directory

    def test_every_component_is_opened_without_following_links(self):
        flags = []
        real = os.open

        def opening(name, value, *args, **kwargs):
            flags.append(value)
            return real(name, value, *args, **kwargs)

        with patch.object(subject.os, "open", opening):
            directory = self.retained()
        self.assertEqual(set(flags), {os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW})
        self.assertEqual(len(directory.descriptors), len(self.leaf.parts))
        self.assertEqual(os.fstat(directory.fd).st_ino, os.stat(self.leaf).st_ino)

    def test_unsafe_paths_are_refused_by_name(self):
        for path in ("/", f"{self.root}/outer/../outer", f"{self.root}/a\0b"):
            with self.subTest(path=path):
                self.refused("directory_path", subject.RetainedDirectory, path)

    def test_replaced_entry_and_root_are_refused(self):
        directory = self.retained()
        directory.check()
        outer = self.leaf.parent
        outer.rename(outer.with_name("moved"))
        outer.symlink_to(outer.with_name("moved"), target_is_directory=True)
        self.refused("directory_replaced", directory.check)
        outer.unlink()
        outer.with_name("moved").rename(outer)
        directory.check()
        directory.root_identity = ()
        self.refused("directory_replaced", directory.check)

    def test_changed_held_descriptor_is_refused(self):
        directory = self.retained()
        self.leaf.chmod(0o711)
        self.refused("directory_replaced", directory.check)

    def test_refused_acquisition_closes_what_it_opened(self):
        opened, closed = [], []
        real_open, real_close = os.open, os.close

        def opening(*args, **kwargs):
            opened.append(real_open(*args, **kwargs))
            return opened[-1]

        with (
            patch.object(subject.os, "open", opening),
            patch.object(subject.os, "close", lambda fd: closed.append(fd) or real_close(fd)),
        ):
            with self.assertRaises(FileNotFoundError):
                subject.RetainedDirectory(self.leaf / "absent")
        self.assertEqual(closed, opened[::-1])

    def test_close_releases_everything_and_raises_the_first_refusal(self):
        directory = subject.RetainedDirectory(self.leaf)
        held = list(directory.descriptors)
        real = os.close
        closed = []

        def closing(fd):
            real(fd)
            closed.append(fd)
            raise OSError(str(fd))

        with patch.object(subject.os, "close", closing):
            with self.assertRaises(OSError) as raised:
                directory.close()
        self.assertEqual(str(raised.exception), str(held[-1]))
        self.assertEqual(closed, held[::-1])
        self.assertEqual(directory.descriptors, [])
        directory.close()


class RetainedSources(TemporaryCase):
    def setUp(self):
        super().setUp()
        self.source = self.root / "folder" / "s.py"
        self.source.parent.mkdir()
        self.source.write_bytes(b"A = 1\n")

    def test_size_and_type_bounds(self):
        self.source.write_bytes(b"x" * 65536)
        self.assertEqual(subject.retained_source(self.source), b"x" * 65536)
        self.source.write_bytes(b"x")
        self.assertEqual(subject.retained_source(self.source), b"x")
        for data in (b"", b"x" * 65537):
            self.source.write_bytes(data)
            self.refused("source_refused", subject.retained_source, self.source)
        fifo = self.root / "folder" / "fifo"
        os.mkfifo(fifo)
        self.refused("source_refused", subject.retained_source, fifo)

    def test_opens_never_follow_or_block_and_reads_are_bounded(self):
        self.source.write_bytes(b"x" * 65536)
        flags, sizes = {}, []
        real_open, real_read = os.open, os.read

        def opening(name, value, *args, **kwargs):
            flags[name] = value
            return real_open(name, value, *args, **kwargs)

        def reading(fd, count):
            sizes.append(count)
            return real_read(fd, count)

        with (
            patch.object(subject.os, "open", opening),
            patch.object(subject.os, "read", reading),
        ):
            subject.retained_source(self.source)
        self.assertEqual(flags["s.py"], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        self.assertEqual(sizes, [8192] * 8 + [1])

    def during_read(self, act):
        real = os.read

        def reading(fd, count):
            raw = real(fd, count)
            if raw:
                act()
            return raw

        return patch.object(subject.os, "read", reading)

    def test_every_change_during_the_read_is_refused(self):
        def rewrite():
            os.utime(self.source, ns=(1, 1))

        def replace():
            other = self.source.with_name("other")
            other.write_bytes(b"A = 1\n")
            os.replace(other, self.source)

        for act in (rewrite, replace):
            with self.subTest(act=act.__name__), self.during_read(act):
                self.refused("source_changed", subject.retained_source, self.source)

    def test_short_read_and_growth_are_changes(self):
        with patch.object(subject.os, "read", return_value=b""):
            self.refused("source_changed", subject.retained_source, self.source)
        data = [b"x" * 65537, b""]
        with patch.object(subject.os, "read", lambda fd, count: data.pop(0)):
            self.refused("source_changed", subject.retained_source, self.source)

    def test_named_entry_is_judged_apart_from_the_held_file(self):
        real = os.stat
        other = self.root / "other"
        other.write_bytes(b"A = 1\n")

        def lying(name, *args, **kwargs):
            if name == "s.py":
                self.assertIs(kwargs["follow_symlinks"], False)
                return real(other)
            return real(name, *args, **kwargs)

        with patch.object(subject.os, "stat", lying):
            self.refused("source_changed", subject.retained_source, self.source)

    def test_moved_ancestor_is_refused_after_the_read(self):
        def move():
            folder = self.source.parent
            if folder.name == "folder" and folder.exists():
                folder.rename(folder.with_name("moved"))
                folder.mkdir()
                os.link(folder.with_name("moved") / "s.py", folder / "s.py")

        check = subject.RetainedDirectory.check
        calls = []

        def late(directory):
            calls.append(None)
            if len(calls) == 3:
                move()
            check(directory)

        with patch.object(subject.RetainedDirectory, "check", late):
            self.refused("directory_replaced", subject.retained_source, self.source)

    def failing_close(self, *failures):
        """Fail the source close and the directory close with the given errors."""
        real_close = os.close
        directory_close = subject.RetainedDirectory.close
        source = []
        real_open = os.open

        def opening(name, *args, **kwargs):
            fd = real_open(name, *args, **kwargs)
            if name == "s.py":
                source.append(fd)
            return fd

        def closing(fd):
            real_close(fd)
            if fd in source and failures[0]:
                source.clear()
                raise failures[0]

        def directory(held):
            directory_close(held)
            if failures[1]:
                raise failures[1]

        return (
            patch.object(subject.os, "open", opening),
            patch.object(subject.os, "close", closing),
            patch.object(subject.RetainedDirectory, "close", directory),
        )

    def test_cleanup_refusals_never_mask_the_primary_refusal(self):
        first, second = OSError("file"), OSError("directory")
        for failures, data, expected in (
            ((first, None), b"x", first),
            ((None, second), b"x", second),
            ((first, second), b"x", first),
            ((first, second), b"", None),
        ):
            self.source.write_bytes(data)
            opening, closing, directory = self.failing_close(*failures)
            with opening, closing, directory:
                if expected is None:
                    self.refused("source_refused", subject.retained_source, self.source)
                    continue
                with self.assertRaises(OSError) as raised:
                    subject.retained_source(self.source)
                self.assertIs(raised.exception, expected)


class Loading(TemporaryCase):
    def test_module_is_built_from_the_retained_bytes_only(self):
        source = b"NAME = __name__\nFILE = __file__\n"
        (self.root / "c.py").write_bytes(source)
        with patch.object(subject, "DEPENDENCIES", {"c.py": hashlib.sha256(source).hexdigest()}):
            module = subject.load_original(self.root, "c.py", "component")
        self.assertEqual((module.NAME, module.FILE), ("component", str(self.root / "c.py")))
        self.assertEqual(module.__package__, "")
        self.assertIsNone(module.__loader__)
        self.assertIsNone(module.__cached__)
        self.assertIsNone(module.__spec__)


class Outputs(TemporaryCase):
    def setUp(self):
        super().setUp()
        self.path = self.root / "out"

    def output(self):
        output = subject.OwnedOutput(self.path)
        self.addCleanup(output.close)
        return output

    def test_directory_and_files_are_private(self):
        output = self.output()
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o700)
        for name in ("Info.plist.source", "dictionary.source", "observation.json"):
            output.write(name, b"x")
            self.assertEqual((self.path / name).read_bytes(), b"x")
            self.assertEqual((self.path / name).stat().st_mode & 0o777, 0o600)

    def test_unsafe_names_are_refused(self):
        for path in ("/", f"{self.root}/..", f"{self.root}/a\0b"):
            with self.subTest(path=path):
                self.refused("output_path", subject.OwnedOutput, path)

    def test_write_name_and_bound(self):
        output = self.output()
        self.refused("output_name", output.write, "other", b"x")
        for raw in (b"", b"x" * 65537, bytearray(b"x"), "x"):
            self.refused("output_bound", output.write, "dictionary.source", raw)
        self.assertEqual(list(self.path.iterdir()), [])
        output.write("dictionary.source", b"x" * 65536)

    def test_replaced_directory_is_refused(self):
        output = self.output()
        self.path.rename(self.root / "moved")
        self.path.symlink_to(self.root / "moved", target_is_directory=True)
        self.refused("output_replaced", output.check)
        self.path.unlink()
        (self.root / "moved").rename(self.path)
        output.check()
        self.path.chmod(0o711)
        self.refused("output_replaced", output.check)

    def test_parent_replacement_is_refused_by_the_same_check(self):
        parent = self.root / "parent"
        parent.mkdir()
        self.path = parent / "out"
        output = self.output()
        parent.rename(self.root / "moved")
        parent.symlink_to(self.root / "moved", target_is_directory=True)
        self.refused("directory_replaced", output.check)

    def test_written_entry_must_still_be_the_written_file(self):
        output = self.output()
        real = os.stat
        other = self.root / "other"
        other.write_bytes(b"x")

        def lying(name, *args, **kwargs):
            if name == "dictionary.source":
                return real(other)
            return real(name, *args, **kwargs)

        with patch.object(subject.os, "stat", lying):
            self.refused("output_changed", output.write, "dictionary.source", b"x")

    def test_short_write_is_refused(self):
        output = self.output()
        real = os.fdopen

        def short(fd, *args, **kwargs):
            stream = real(fd, *args, **kwargs)
            write = stream.write
            stream.write = lambda raw: write(raw[:-1])
            return stream

        with patch.object(subject.os, "fdopen", short):
            self.refused("output_changed", output.write, "dictionary.source", b"xy")

    def test_exchanged_inode_after_writing_is_refused(self):
        output = self.output()
        real = os.fstat
        samples = []

        def fstat(fd):
            info = real(fd)
            if not os.path.isdir(f"/proc/self/fd/{fd}"):
                samples.append(None)
                if len(samples) == 1:
                    return os.stat(self.root)
            return info

        with patch.object(subject.os, "fstat", fstat):
            self.refused("output_changed", output.write, "dictionary.source", b"x")

    def test_directory_is_rechecked_after_writing(self):
        output = self.output()
        check, calls = output.check, []

        def late():
            calls.append(None)
            if len(calls) == 2:
                raise subject.MetadataRefused("output_replaced")
            check()

        output.check = late
        self.refused("output_replaced", output.write, "dictionary.source", b"x")

    def test_failed_creation_releases_the_parent(self):
        self.path.mkdir()
        closed = []
        real = os.close
        with patch.object(subject.os, "close", lambda fd: closed.append(fd) or real(fd)):
            with self.assertRaises(FileExistsError):
                subject.OwnedOutput(self.path)
        self.assertEqual(len(closed), len(self.root.parts))

    def test_close_releases_both_owners_and_raises_the_first_refusal(self):
        for fail_file, fail_directory in ((True, True), (True, False), (False, True)):
            with self.subTest(file=fail_file, directory=fail_directory):
                self.path = self.root / f"{fail_file}{fail_directory}"
                output = subject.OwnedOutput(self.path)
                directory_close = output.directory.close
                real, held = os.close, output.fd
                errors = {"file": OSError("file"), "directory": OSError("directory")}

                def closing(fd):
                    real(fd)
                    if fd == held and fail_file:
                        raise errors["file"]

                def directory():
                    with patch.object(subject.os, "close", real):
                        directory_close()
                    if fail_directory:
                        raise errors["directory"]

                output.directory.close = directory
                with patch.object(subject.os, "close", closing):
                    with self.assertRaises(OSError) as raised:
                        output.close()
                self.assertIs(raised.exception, errors["file" if fail_file else "directory"])
                self.assertIsNone(output.fd)
                self.assertEqual(output.directory.descriptors, [])


class FinalReceipt(unittest.TestCase):
    def run_finish(self, pending, write_error, close_error):
        written = []

        class Output:
            def write(self, name, raw):
                written.append((name, raw))
                if write_error:
                    raise write_error

            def close(self):
                written.append("closed")
                if close_error:
                    raise close_error

        try:
            subject.finish_observation(Output(), {"b": 1, "a": 2}, pending)
        finally:
            self.assertEqual(written, [("observation.json", b'{"a":2,"b":1}\n'), "closed"])

    def test_error_priority(self):
        primary, write, close = KeyboardInterrupt("p"), OSError("w"), OSError("c")
        for arguments, expected in (
            ((primary, write, close), primary),
            ((None, write, close), write),
            ((None, None, close), close),
            ((primary, None, None), primary),
        ):
            with self.assertRaises(BaseException) as raised:
                self.run_finish(*arguments)
            self.assertIs(raised.exception, expected)
        self.run_finish(None, None, None)


if __name__ == "__main__":
    unittest.main()
