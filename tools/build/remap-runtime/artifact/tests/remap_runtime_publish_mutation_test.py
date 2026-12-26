# tools/build/remap-runtime/artifact/tests/remap_runtime_publish_mutation_test.py
"""Edges of the owned runtime packager: every limit, refusal and written field."""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel, repo_root  # noqa: E402

REPOSITORY = repo_root(Path(__file__).resolve().parent)
SLUG = PRODUCTS["app.slug"]
APP = PRODUCTS["app.file_stem"]
MACOS = rel(SLUG + ".macos")

SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_publish_mutation_subject",
    Path(__file__).resolve().parents[1] / "remap_runtime_publish.py",
)
SUBJECT = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = SUBJECT
SPEC.loader.exec_module(SUBJECT)

TOP = APP + "-Runtime-Installer.app"
OWNED = TOP + "/Contents/Resources/OwnedRuntime"
MEMBERS = (
    TOP + ("/Contents/MacOS/" + APP + "-Runtime-Installer"),
    OWNED + ("/" + APP + "-Remap-Core.app/Contents/MacOS/" + APP + "-Remap-Core"),
    OWNED + ("/" + APP + "-Remap-Console.app/Contents/MacOS/" + APP + "-Remap-Console"),
    OWNED + ("/bin/" + SLUG + "_remap_cli"),
)


def make_tree(root):
    for relative in MEMBERS:
        path = Path(root) / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(relative.encode())
        path.chmod(0o755)
    for path in Path(root).rglob("*"):
        if path.is_dir():
            path.chmod(0o755)
    return Path(root)


def pin_of(data):
    return {"size": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def tar_of(entries):
    """A gzip tar of (name, type) rows."""
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
        for name, kind in entries:
            member = tarfile.TarInfo(name)
            member.type = kind
            if kind == tarfile.SYMTYPE:
                member.linkname = "elsewhere"
            archive.addfile(member, io.BytesIO(b"") if kind == tarfile.REGTYPE else None)
    return buffer.getvalue()


class Base(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.base = Path(scratch.name)

    def refused(self, message, operation):
        with self.assertRaises(SUBJECT.PublishRefusal) as caught:
            operation()
        self.assertEqual(str(caught.exception), message)


class Declarations(Base):
    def test_published_names_and_limits(self):
        products = json.loads(
            (REPOSITORY / rel("updater") / "data/defaults.json").read_text("utf-8")
        )["github"]
        self.assertEqual(SUBJECT.DEFAULT_REPOSITORY, products["owner"] + "/" + products["repo"])
        self.assertEqual(SUBJECT.GITHUB_HOST, "github.com")
        self.assertEqual(SUBJECT.RUNTIME_REVISION, 11)
        self.assertEqual(SUBJECT.RUNTIME_VERSION, ("16.3.0-" + SLUG + ".11"))
        self.assertEqual(
            SUBJECT.file_name(), (APP + "-Remap-Runtime-16.3.0-" + SLUG + ".11.tar.gz")
        )
        self.assertEqual(SUBJECT.RELEASE_TAG_PREFIX, "remap-runtime-v")
        self.assertEqual((SUBJECT.TOP, SUBJECT.PRODUCTS), (TOP, OWNED))
        self.assertEqual(SUBJECT.REQUIRED_MEMBERS, MEMBERS)
        self.assertEqual(SUBJECT.ALLOWED_MODES, (0o755, 0o644))
        self.assertEqual(SUBJECT.ALLOWED_DIRECTORY_MODES, (0o755, 0o700))
        self.assertEqual(SUBJECT.MAX_MEMBERS, 2048)
        self.assertEqual(SUBJECT.MAX_TOTAL_BYTES, 536870912)
        self.assertEqual(
            SUBJECT.MANIFEST_RELATIVE,
            (MACOS + "/vendor/remap-runtime/manifest.json"),
        )
        self.assertEqual(SUBJECT.PIN_KEYS, ("version", "file_name", "source_url", "sha256", "size"))

    def test_release_address(self):
        self.assertEqual(
            SUBJECT.source_url("owner/name", "1.2.3"),
            (
                "https://github.com/owner/name/releases/download/remap-runtime-v1.2.3/"
                + APP
                + "-Remap-Runtime-1.2.3.tar.gz"
            ),
        )
        for repository in ("name", "a/b/c", "/name", "owner/", "/"):
            with self.subTest(repository=repository):
                self.refused(
                    "repository must be owner/name", lambda: SUBJECT.source_url(repository)
                )


class Inventory(Base):
    def test_rows_are_the_sorted_bundle(self):
        tree = make_tree(self.base)
        rows = SUBJECT.inventory(tree)
        expected = sorted(
            path.relative_to(tree).as_posix() for path in [tree / TOP, *(tree / TOP).rglob("*")]
        )
        self.assertEqual([row[0] for row in rows], expected)
        for relative, path, info in rows:
            self.assertEqual(path, tree / relative)
            self.assertEqual(info.st_ino, path.lstat().st_ino)

    def test_top_must_be_a_real_directory(self):
        message = "the signed tree has no " + TOP
        self.refused(message, lambda: SUBJECT.inventory(self.base))
        real = make_tree(self.base / "real")
        linked = self.base / "linked"
        linked.mkdir()
        (linked / TOP).symlink_to(real / TOP, target_is_directory=True)
        self.refused(message, lambda: SUBJECT.inventory(linked))

    def test_links_and_special_files_are_named(self):
        tree = make_tree(self.base)
        extra = tree / TOP / "extra"
        os.mkfifo(extra)
        self.refused(
            "neither a directory nor a regular file: " + TOP + "/extra",
            lambda: SUBJECT.inventory(tree),
        )
        extra.unlink()
        os.link(tree / MEMBERS[0], extra)
        with self.assertRaisesRegex(SUBJECT.PublishRefusal, "^hard-linked file: "):
            SUBJECT.inventory(tree)

    def test_member_and_byte_limits_are_inclusive(self):
        tree = make_tree(self.base)
        rows = SUBJECT.inventory(tree)
        count = len(rows)
        total = sum(len(member.encode()) for member in MEMBERS)
        with patch.object(SUBJECT, "MAX_MEMBERS", count):
            SUBJECT.inventory(tree)
        with patch.object(SUBJECT, "MAX_MEMBERS", count - 1):
            self.refused("too many members in the signed tree", lambda: SUBJECT.inventory(tree))
        with patch.object(SUBJECT, "MAX_TOTAL_BYTES", total):
            SUBJECT.inventory(tree)
        with patch.object(SUBJECT, "MAX_TOTAL_BYTES", total - 1):
            self.refused("the signed tree is too large", lambda: SUBJECT.inventory(tree))

    def test_mode_refusals_name_the_member(self):
        tree = make_tree(self.base)
        (tree / MEMBERS[3]).chmod(0o700)
        self.refused(
            "file mode is not 0755 or 0644: " + MEMBERS[3], lambda: SUBJECT.inventory(tree)
        )
        (tree / MEMBERS[3]).chmod(0o755)
        (tree / OWNED / "bin").chmod(0o750)
        self.refused(
            "directory mode is not 0755 or 0700: " + OWNED + "/bin",
            lambda: SUBJECT.inventory(tree),
        )

    def test_every_product_is_required(self):
        for member in MEMBERS:
            with self.subTest(member=member):
                tree = make_tree(self.base / member.rsplit("/", 1)[1])
                (tree / member).unlink()
                self.refused("missing signed product: " + member, lambda: SUBJECT.inventory(tree))


class Archive(Base):
    def test_members_carry_type_mode_and_no_identity(self):
        tree = make_tree(self.base)
        (tree / MEMBERS[3]).chmod(0o644)
        data = SUBJECT.archive_bytes(tree)
        self.assertEqual(data[:2], b"\x1f\x8b")
        self.assertEqual(data[3], 0, "gzip header carries no name")
        self.assertEqual(data[4:8], bytes(4))
        self.assertEqual(data[8], 2, "maximum compression")
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
            self.assertEqual(archive.format, tarfile.PAX_FORMAT)
            members = {member.name: member for member in archive.getmembers()}
            self.assertEqual(archive.extractfile(MEMBERS[3]).read(), MEMBERS[3].encode())
        self.assertTrue(members[TOP].isdir())
        self.assertTrue(members[MEMBERS[3]].isreg())
        self.assertEqual(members[MEMBERS[3]].mode, 0o644)
        for member in members.values():
            self.assertEqual(
                (member.uid, member.gid, member.uname, member.gname, member.mtime),
                (0, 0, "", "", 0),
            )

    def test_a_file_changing_while_packaged_is_refused(self):
        tree = make_tree(self.base)
        rows = SUBJECT.inventory(tree)
        (tree / MEMBERS[0]).write_bytes(b"longer than it was when listed" * 8)
        with patch.object(SUBJECT, "inventory", lambda root: rows):
            self.refused(
                "file changed while packaging: " + MEMBERS[0],
                lambda: SUBJECT.archive_bytes(tree),
            )


class Verify(Base):
    def good(self, *extra):
        return tar_of(
            [(TOP, tarfile.DIRTYPE)] + [(name, tarfile.REGTYPE) for name in MEMBERS] + list(extra)
        )

    def test_returns_the_member_names(self):
        data = self.good()
        self.assertEqual(SUBJECT.verify_archive(data, pin_of(data)), [TOP, *MEMBERS])

    def test_size_and_digest_come_first(self):
        data = self.good()
        pin = pin_of(data)
        self.refused(
            "size differs from the pin",
            lambda: SUBJECT.verify_archive(data, dict(pin, size=len(data) + 1)),
        )
        self.refused(
            "digest differs from the pin",
            lambda: SUBJECT.verify_archive(data, dict(pin, sha256="0" * 64)),
        )

    def test_member_paths_and_types(self):
        for name in ("/" + TOP + "/x", TOP + "/../x", "Other.app/x", "x"):
            data = self.good((name, tarfile.REGTYPE))
            with self.subTest(name=name):
                with self.assertRaisesRegex(SUBJECT.PublishRefusal, "^member outside " + TOP):
                    SUBJECT.verify_archive(data, pin_of(data))
        data = self.good((TOP + "/link", tarfile.SYMTYPE))
        self.refused(
            "member is neither a directory nor a file: " + TOP + "/link",
            lambda: SUBJECT.verify_archive(data, pin_of(data)),
        )

    def test_every_product_is_required_in_the_archive(self):
        for missing in MEMBERS:
            data = tar_of([(name, tarfile.REGTYPE) for name in MEMBERS if name != missing])
            with self.subTest(missing=missing):
                self.refused(
                    "missing signed product: " + missing,
                    lambda: SUBJECT.verify_archive(data, pin_of(data)),
                )


class Publish(Base):
    def test_package_writes_into_a_new_and_an_existing_folder(self):
        tree = make_tree(self.base / "tree")
        output = self.base / "a/b"
        pin = SUBJECT.package(tree, output, "owner/name", "9.9.9")
        self.assertEqual(SUBJECT.package(tree, output, "owner/name", "9.9.9"), pin)
        self.assertEqual(pin["version"], "9.9.9")
        self.assertEqual(pin["file_name"], (APP + "-Remap-Runtime-9.9.9.tar.gz"))
        self.assertEqual(pin["source_url"], SUBJECT.source_url("owner/name", "9.9.9"))
        self.assertEqual(
            sorted(path.name for path in output.iterdir()),
            [pin["file_name"], "runtime-pin.json"],
        )

    def test_json_is_indented_utf8_with_one_final_newline(self):
        path = self.base / "value.json"
        SUBJECT.write_json(path, {"name": "é", "size": 1})
        self.assertEqual(path.read_bytes(), '{\n  "name": "é",\n  "size": 1\n}\n'.encode("utf-8"))

    def manifest(self, value):
        path = self.base / "manifest.json"
        path.write_text(json.dumps(value), encoding="utf-8")
        return path

    def pin(self):
        return {key: key.upper() for key in SUBJECT.PIN_KEYS}

    def test_pin_and_schema_refusals_leave_the_manifest(self):
        path = self.manifest({"schema": 2, "runtime": {}})
        before = path.read_bytes()
        self.refused("unknown manifest schema", lambda: SUBJECT.apply_pin(path, self.pin()))
        short = self.pin()
        del short["size"]
        self.refused(
            "the pin must carry exactly version, file_name, source_url, sha256, size",
            lambda: SUBJECT.apply_pin(path, short),
        )
        self.assertEqual(path.read_bytes(), before)

    def test_applied_pin_is_written(self):
        path = self.manifest({"schema": 1, "runtime": {"other": True}})
        result = SUBJECT.apply_pin(path, self.pin())
        self.assertEqual(result["runtime"], dict(self.pin(), other=True))
        self.assertEqual(json.loads(path.read_text("utf-8")), result)


class CommandLine(Base):
    def run_main(self, *arguments):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                status = SUBJECT.main([str(item) for item in arguments])
            except SystemExit as exit_:
                status = ("exit", exit_.code)
        return status, out.getvalue(), err.getvalue()

    def test_package_and_apply(self):
        tree = make_tree(self.base / "tree")
        status, out, err = self.run_main(
            "package", tree, self.base / "out", "--repository", "owner/name"
        )
        self.assertEqual((status, err), (0, ""))
        written = json.loads((self.base / "out/runtime-pin.json").read_text("utf-8"))
        self.assertEqual(out, json.dumps(written, sort_keys=True) + "\n")
        self.assertIn("/owner/name/", written["source_url"])
        manifest = self.base / "manifest.json"
        manifest.write_text('{"schema": 1, "runtime": {}}', encoding="utf-8")
        status, out, _ = self.run_main(
            "apply", self.base / "out/runtime-pin.json", "--manifest", manifest
        )
        self.assertEqual((status, out), (0, "Pinned the owned runtime in " + str(manifest) + "\n"))
        self.assertEqual(json.loads(manifest.read_text("utf-8"))["runtime"], written)

    def test_default_repository_and_manifest(self):
        tree = make_tree(self.base / "tree")
        self.run_main("package", tree, self.base / "out")
        written = json.loads((self.base / "out/runtime-pin.json").read_text("utf-8"))
        self.assertEqual(written["source_url"], SUBJECT.source_url())
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.base)
        manifest = self.base / SUBJECT.MANIFEST_RELATIVE
        manifest.parent.mkdir(parents=True)
        manifest.write_text('{"schema": 1, "runtime": {}}', encoding="utf-8")
        status, _, _ = self.run_main("apply", self.base / "out/runtime-pin.json")
        self.assertEqual(status, 0)
        self.assertEqual(json.loads(manifest.read_text("utf-8"))["runtime"], written)

    def test_refusals_are_reported_without_a_traceback(self):
        for arguments in (
            ("package", self.base, self.base / "out"),  # PublishRefusal
            ("apply", self.base / "absent.json"),  # OSError
        ):
            with self.subTest(arguments=arguments[0]):
                status, out, err = self.run_main(*arguments)
                self.assertEqual((status, out), (1, ""))
                self.assertTrue(err.startswith("Owned runtime publication refused: "), err)
        bad = self.base / "bad.json"
        bad.write_text("{", encoding="utf-8")  # ValueError
        self.assertEqual(self.run_main("apply", bad)[0], 1)
        pin = self.base / "pin.json"
        pin.write_text(json.dumps({key: 1 for key in SUBJECT.PIN_KEYS}), encoding="utf-8")
        manifest = self.base / "manifest.json"
        manifest.write_text('{"schema": 1}', encoding="utf-8")  # KeyError
        self.assertEqual(self.run_main("apply", pin, "--manifest", manifest)[0], 1)
        with patch.object(SUBJECT, "package", side_effect=tarfile.TarError("broken")):
            status, _, err = self.run_main("package", self.base, self.base)
        self.assertEqual((status, err), (1, "Owned runtime publication refused: broken\n"))

    def test_usage(self):
        wide = patch.dict(os.environ, COLUMNS="200")
        wide.start()
        self.addCleanup(wide.stop)
        status, _, err = self.run_main()
        self.assertEqual(status, ("exit", 2))
        self.assertIn("command", err)
        for arguments, expected in (
            (("--help",), ["Package the signed owned runtime reproducibly", "package", "apply"]),
            (("package", "--help"), ["signed_root", "directory that holds the signed " + TOP]),
        ):
            status, out, _ = self.run_main(*arguments)
            self.assertEqual(status, ("exit", 0))
            for text in expected:
                self.assertIn(text, " ".join(out.split()))
        out = self.run_main("--help")[1]
        flat = " ".join(out.split())
        self.assertIn("build the artifact and runtime-pin.json", flat)
        self.assertIn("write runtime-pin.json into the manifest", flat)


if __name__ == "__main__":
    unittest.main()
