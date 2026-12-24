"""Behaviour of the offline uv steps: child ownership, pinned Python, locked wheels.

uv itself is replaced at the process boundary, and the locked `packaging` wheel
by a small archive built here, so the module really imports what it downloaded.
"""

import copy
import io
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
import unittest
from unittest import mock
import zipfile

import managed_bootstrap_tree as fixture

DEADLINE = 200.0
IDLE = 7


class InstallCase(unittest.TestCase):
    def setUp(self):
        fixture.isolate(self)
        self.module = self.tree.load()

    def refuses(self, reason, call, *args):
        with self.assertRaises(self.module.BootstrapFailure) as caught:
            call(*args)
        self.assertEqual(caught.exception.reason, reason)
        return caught.exception

    def replace(self, **functions):
        for name, function in functions.items():
            patcher = mock.patch.object(self.module, name, function)
            patcher.start()
            self.addCleanup(patcher.stop)


# ====================
# ===== uv child =====
# ====================


class UvChild(InstallCase):
    def setUp(self):
        super().setUp()
        self.children = []
        real = subprocess.Popen

        def spawn(*args, **kwargs):
            child = real(*args, **kwargs)
            self.children.append(child)
            self.addCleanup(lambda: child.poll() is None and child.kill())
            return child

        patcher = mock.patch.object(self.module.subprocess, "Popen", spawn)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_child(self, code, seconds=60, **options):
        arguments = [sys.executable, "-I", "-c", code]
        return self.module._run_uv(arguments, time.monotonic() + seconds, **options)

    def assert_retired(self, returncode):
        (child,) = self.children
        self.assertEqual(child.returncode, returncode)
        self.assertTrue(child.stdout.closed)

    def test_the_whole_output_is_returned(self):
        code = "import sys; [sys.stdout.write(c * 70000) or sys.stdout.flush() for c in 'abc']"
        self.assertEqual(self.run_child(code), b"a" * 70000 + b"b" * 70000 + b"c" * 70000)
        self.assert_retired(0)

    def test_the_environment_is_the_given_one_or_inherited(self):
        code = "import os; print(os.environ.get('FIXTURE_CHILD'))"
        os.environ["FIXTURE_CHILD"] = "inherited"
        self.assertEqual(self.run_child(code), b"inherited\n")
        given = {**os.environ, "FIXTURE_CHILD": "given"}
        self.assertEqual(self.run_child(code, environment=given), b"given\n")

    def test_a_refusal_by_uv_is_a_dependency_failure(self):
        self.refuses("dependency", self.run_child, "print('text'); raise SystemExit(3)")
        self.assert_retired(3)

    def test_output_is_bounded_at_sixteen_mebibytes(self):
        code = "import sys; sys.stdout.buffer.write(b'x' * (16 * 1024 * 1024 + %d))"
        self.assertEqual(len(self.run_child(code % 0)), 16 * 1024 * 1024)
        self.refuses("dependency", self.run_child, code % 1)

    def test_a_silent_child_is_killed_at_the_deadline(self):
        self.refuses("deadline", self.run_child, "import time; time.sleep(60)", 0.3)
        self.assert_retired(-signal.SIGKILL)

    def test_a_child_that_outlives_its_output_is_killed_at_the_deadline(self):
        code = "import os, time; os.close(1); time.sleep(60)"
        failure = self.refuses("deadline", self.run_child, code, 1.0)
        self.assertIsNone(failure.__cause__)
        self.assertTrue(failure.__suppress_context__)
        self.assert_retired(-signal.SIGKILL)

    def test_a_missing_uv_keeps_its_own_error(self):
        with self.assertRaises(FileNotFoundError):
            self.module._run_uv([str(self.tree.root / "absent")], time.monotonic() + 5)


# =========================
# ===== Pinned Python =====
# =========================


def python_entry(architecture, patch=7, build="20260102"):
    """One release record and its key, as the upstream catalogue writes them."""
    version = f"3.11.{patch}"
    return f"cpython-{version}-darwin-{architecture}-none", {
        "name": "cpython",
        "arch": {"family": architecture, "variant": None},
        "os": "darwin",
        "libc": "none",
        "major": 3,
        "minor": 11,
        "patch": patch,
        "prerelease": "",
        "url": "https://forge.example/astral-sh/python-build-standalone/releases/download/"
        f"{build}/cpython-{version}%2B{build}-{architecture}"
        "-apple-darwin-install_only_stripped.tar.gz",
        "sha256": ("a" if architecture == "aarch64" else "b") * 64,
        "variant": None,
        "build": build,
    }


class PinnedPython(InstallCase):
    def setUp(self):
        super().setUp()
        self.downloads = []
        self.runs = []

        def download(*arguments):
            self.downloads.append(arguments)

        def run(arguments, deadline, environment):
            folder = Path(environment["UV_PYTHON_CACHE_DIR"])
            metadata = json.loads(Path(arguments[-1]).read_text(encoding="utf-8"))
            self.runs.append((arguments, deadline, environment, folder, metadata))

        self.replace(download=download, _run_uv=run)

    def release(self, *entries, **overrides):
        content = {"schema_version": 1, "downloads": dict(entries)} | overrides
        self.tree.write("ai/data/managed_python_release.json", content)

    def install(self, request="cpython-3.11-macos-aarch64-none"):
        return self.module.install_python("/opt/uv", request, DEADLINE, IDLE)

    def assert_refused(self, reason="integrity"):
        self.refuses(reason, self.install)
        self.assertEqual((self.downloads, self.runs), ([], []))

    def test_each_architecture_installs_its_own_archive_offline(self):
        entries = python_entry("aarch64"), python_entry("x86_64")
        self.release(*entries)
        for key, entry in entries:
            family = entry["arch"]["family"]
            with self.subTest(family=family):
                self.downloads.clear()
                self.runs.clear()
                self.install(f"cpython-3.11-macos-{family}-none")
                ((arguments, deadline, environment, folder, metadata),) = self.runs
                archive = (
                    entry["sha256"][:9]
                    + f"-cpython-3.11.7-20260102-{family}"
                    + "-apple-darwin-install_only_stripped.tar.gz"
                )
                self.assertEqual(
                    self.downloads,
                    [(entry["url"], folder / archive, entry["sha256"], None, DEADLINE, IDLE)],
                )
                self.assertEqual(
                    arguments,
                    [
                        "/opt/uv",
                        "python",
                        "install",
                        f"cpython-3.11.7-macos-{family}-none",
                        "--offline",
                        "--no-config",
                        "--python-downloads-json-url",
                        str(folder / "downloads.json"),
                    ],
                )
                self.assertEqual(deadline, DEADLINE)
                self.assertEqual(metadata, {key: entry})
                self.assertEqual(environment["UV_PYTHON_DOWNLOADS"], "manual")
                self.assertEqual(environment["FIXTURE_KEPT"], "yes")
                self.assertNotIn("UV_PYTHON_CACHE_DIR", os.environ)
                self.assertTrue(folder.name.startswith("ergopti-python-input-"))
                self.assertFalse(folder.exists())

    def test_an_undeclared_request_is_refused_before_the_release_is_read(self):
        self.refuses("dependency", self.install, "cpython-3.12-macos-aarch64-none")

    def test_the_first_patch_release_is_accepted(self):
        self.release(python_entry("aarch64", 0), python_entry("x86_64", 0))
        self.install()
        self.assertEqual(self.runs[0][0][3], "cpython-3.11.0-macos-aarch64-none")

    def test_the_release_document_shape(self):
        entries = dict((python_entry("aarch64"), python_entry("x86_64")))
        for content in (
            [],
            {"downloads": entries},
            {"schema_version": 2, "downloads": entries},
            {"schema_version": True, "downloads": entries},
            {"schema_version": 1},
            {"schema_version": 1, "downloads": list(entries)},
            {"schema_version": 1, "downloads": dict([python_entry("aarch64")])},
            {"schema_version": 1, "downloads": dict([python_entry("x86_64")])},
            {"schema_version": 1, "downloads": entries | dict([python_entry("aarch64", 8)])},
            {
                "schema_version": 1,
                "downloads": dict((python_entry("aarch64"), python_entry("aarch64", 8))),
            },
        ):
            with self.subTest(content=content):
                self.tree.write("ai/data/managed_python_release.json", content)
                self.assert_refused()

    def test_every_field_of_a_record_is_pinned(self):
        changes = {
            "name": ("pypy",),
            "os": ("linux",),
            "libc": ("gnu",),
            "variant": ("freethreaded",),
            "prerelease": ("rc1", None),
            "major": (2, 3.0),
            "minor": (12, 11.0),
            "build": (20260102, "2026010", "202601022", "2026010a"),
            "sha256": (None, "a" * 63, "a" * 65, "A" * 64),
            "arch": (
                "aarch64",
                ["family", "variant"],
                {"family": "aarch64"},
                {"family": "aarch64", "variant": "v2"},
                {"family": "aarch64", "variant": None, "extra": None},
                {"family": "armv7", "variant": None},
            ),
        }
        for field, values in changes.items():
            for value in values:
                with self.subTest(field=field, value=value):
                    key, entry = python_entry("aarch64")
                    self.release((key, entry | {field: value}), python_entry("x86_64"))
                    self.assert_refused()

    def test_a_patch_is_a_natural_number_even_when_key_and_url_agree(self):
        for patch in (-1, True, 7.0):
            with self.subTest(patch=patch):
                self.release(python_entry("aarch64", patch), python_entry("x86_64"))
                self.assert_refused()

    def test_a_build_is_eight_digits_even_when_the_url_agrees(self):
        for build in ("2026010", "202601022", "2026-1-2"):
            with self.subTest(build=build):
                self.release(python_entry("aarch64", 7, build), python_entry("x86_64"))
                self.assert_refused()

    def test_records_have_exactly_the_known_fields(self):
        key, entry = python_entry("aarch64")
        missing = {name: value for name, value in entry.items() if name != "libc"}
        for record in ([], list(entry), entry | {"extra": 1}, missing):
            with self.subTest(record=record):
                self.release((key, record), python_entry("x86_64"))
                self.assert_refused()

    def test_the_key_and_the_url_name_the_same_archive(self):
        key, entry = python_entry("aarch64")
        for name, record in (
            (key.replace("darwin", "linux"), entry),
            (key.replace("3.11.7", "3.11.8"), entry),
            (key, entry | {"url": entry["url"].replace("forge.example", "mirror.example")}),
            (key, entry | {"url": entry["url"] + "?"}),
        ):
            with self.subTest(name=name, url=record["url"]):
                self.release((name, record), python_entry("x86_64"))
                self.assert_refused()

    def test_the_architecture_not_asked_for_is_checked_too(self):
        key, entry = python_entry("x86_64")
        self.release(python_entry("aarch64"), (key, entry | {"os": "linux"}))
        self.assert_refused()


# =========================
# ===== Locked wheels =====
# =========================

# The part of the packaging API the module uses, with a fixed set of platform
# tags: the best tag comes first, as packaging.tags.sys_tags orders them.
PACKAGING = {
    "packaging/__init__.py": "",
    "packaging/requirements.py": """
class _Specifier:
    def __init__(self, text):
        self.operator, self.version = text[:2], text[2:]


class _Marker:
    def __init__(self, text):
        self.text = text

    def evaluate(self):
        return self.text == "always"


class Requirement:
    def __init__(self, text):
        text, _, marker = (part.strip() for part in text.partition(";"))
        self.marker = _Marker(marker) if marker else None
        text, _, url = (part.strip() for part in text.partition("@"))
        self.url = url or None
        cut = next((i for i, c in enumerate(text) if c in "=<>"), len(text))
        self.name = text[:cut]
        self.specifier = [_Specifier(part) for part in text[cut:].split(",") if part]
""",
    "packaging/tags.py": """
def sys_tags():
    yield from ("cp311-cp311-macos", "py3-none-macos", "py3-none-any")
""",
    "packaging/utils.py": """
class _Version:
    def __init__(self, text):
        self.text = text

    def __str__(self):
        return self.text


def canonicalize_name(name):
    return name.lower().replace("_", "-")


def parse_wheel_filename(filename):
    name, version, *build, python, abi, platform = filename.removesuffix(".whl").split("-")
    tags = frozenset(f"{tag}-{abi}-{platform}" for tag in python.split("."))
    return canonicalize_name(name), _Version(version), tuple(build), tags
""",
}


def packaging_archive():
    content = io.BytesIO()
    with zipfile.ZipFile(content, "w") as archive:
        for name, text in PACKAGING.items():
            archive.writestr(name, text)
    return content.getvalue()


def wheel(filename):
    return {
        "url": "https://files.example/x/" + filename,
        "hash": "sha256:" + format(len(filename), "064x"),
        "size": len(filename),
    }


def package(name, version, *filenames, source=("registry",)):
    return {
        "name": name,
        "version": version,
        "source": {key: "https://index.example" for key in source},
        "wheels": [wheel(filename) for filename in filenames],
    }


PACKAGING_WHEEL = "packaging-9.0-py3-none-any.whl"
CORE_WHEELS = (
    "mlx_core-1.2-py3-none-any.whl",
    "mlx_core-1.2-cp311-cp311-macos.whl",
    "mlx_core-1.2-py3-none-macos.whl",
    "mlx_core-1.2-cp311-cp311-linux.whl",
)


class LockedWheels(InstallCase):
    def setUp(self):
        super().setUp()
        for name in [name for name in sys.modules if name.split(".")[0] == "packaging"]:
            del sys.modules[name]
        self.packages = [
            package("packaging", "9.0", "packaging-9.0-cp311-cp311-macos.whl", PACKAGING_WHEEL),
            package("mlx-core", "1.2", *CORE_WHEELS),
            package("tool", "3", "tool-3-py2.py3-none-any.whl"),
        ]
        self.requirements = "mlx-core==1.2\n"
        self.downloads = []
        self.runs = []

        def download(url, output, digest, size, deadline, idle_timeout):
            self.downloads.append(output.name)
            self.last_download = (url, digest, size, deadline, idle_timeout)
            output.write_bytes(packaging_archive() if "packaging" in output.name else b"wheel")
            return output

        def run(arguments, deadline):
            self.runs.append((arguments, deadline))
            if arguments[1] == "export":
                return self.requirements.encode("utf-8")
            self.folder = Path(arguments[-1]).parent
            self.synced = {path.name: path.read_bytes() for path in self.folder.iterdir()}
            return b""

        self.replace(download=download, _run_uv=run, _read_lock=self.read_lock)

    def read_lock(self, project):
        self.assertEqual(project, "/project")
        return {"package": self.packages}

    def sync(self):
        self.module.sync_dependencies("/opt/uv", "/project", "/venv/python", DEADLINE, IDLE)

    def assert_refused(self, reason, downloads=(PACKAGING_WHEEL,)):
        self.refuses(reason, self.sync)
        self.assertEqual(self.downloads, list(downloads))
        self.assertNotIn("pip", [arguments[1] for arguments, _ in self.runs])

    def forget_import(self):
        """Let a second sync of the same test download and import packaging again."""
        for name in [name for name in sys.modules if name.split(".")[0] == "packaging"]:
            del sys.modules[name]
        self.downloads.clear()
        self.runs.clear()

    def test_the_best_wheel_is_synced_offline(self):
        self.sync()
        best = wheel(CORE_WHEELS[1])
        self.assertEqual(self.downloads, [PACKAGING_WHEEL, CORE_WHEELS[1]])
        self.assertEqual(
            self.last_download, (best["url"], best["hash"][7:], best["size"], DEADLINE, IDLE)
        )
        export, pip = self.runs
        self.assertEqual(
            export,
            (
                ["/opt/uv", "export", "--project", "/project", "--frozen", "--offline"]
                + ["--no-dev", "--no-emit-project", "--no-header", "--no-annotate"]
                + ["--format", "requirements-txt"],
                DEADLINE,
            ),
        )
        self.assertEqual(
            pip,
            (
                ["/opt/uv", "pip", "sync", "--offline", "--no-index", "--require-hashes"]
                + ["--find-links", str(self.folder), "--python", "/venv/python"]
                + [str(self.folder / "requirements.txt")],
                DEADLINE,
            ),
        )
        self.assertEqual(set(self.synced), {PACKAGING_WHEEL, CORE_WHEELS[1], "requirements.txt"})
        self.assertEqual(self.synced["requirements.txt"], b"mlx-core==1.2\n")
        self.assertTrue(self.folder.name.startswith("ergopti-mlx-input-"))
        self.assertFalse(self.folder.exists())
        self.assertEqual(sys.path[0], str(self.folder / PACKAGING_WHEEL))

    def test_the_export_is_read_line_by_line(self):
        self.requirements = (
            "# a comment\n"
            "\n"
            "  # an indented comment\n"
            "absent==1 ; never\n"
            "MLX_core==1.2 ; always \\\n"
            "    --hash=sha256:aa \\\n"
            "    --hash=sha256:bb\n"
            "tool==3 --hash=sha256:cc\n"
            "TOOL==3\n"
        )
        self.sync()
        self.assertEqual(
            self.downloads, [PACKAGING_WHEEL, CORE_WHEELS[1], "tool-3-py2.py3-none-any.whl"]
        )
        self.assertEqual(self.synced["requirements.txt"], self.requirements.encode())

    def test_the_first_of_two_equally_good_wheels_is_taken(self):
        rebuilt = "mlx_core-1.2-1-cp311-cp311-macos.whl"
        self.packages[1] = package("mlx-core", "1.2", CORE_WHEELS[0], rebuilt, CORE_WHEELS[1])
        self.sync()
        self.assertEqual(self.downloads, [PACKAGING_WHEEL, rebuilt])

    def test_the_packaging_wheel_is_not_downloaded_twice(self):
        self.packages[0]["wheels"].pop(0)
        self.requirements = "packaging==9.0\ntool==3\n"
        self.sync()
        self.assertEqual(self.downloads, [PACKAGING_WHEEL, "tool-3-py2.py3-none-any.whl"])

    def test_a_requirement_is_one_exact_registry_version(self):
        for requirement in (
            "mlx-core>=1.2",
            "mlx-core==1.2,==1.2",
            "mlx-core",
            "mlx-core @ https://files.example/x",
            "mlx-core==1.3",
            "unknown==1.2",
        ):
            with self.subTest(requirement=requirement):
                self.forget_import()
                self.requirements = requirement + "\n"
                self.assert_refused("dependency")

    def test_only_a_registry_source_is_accepted(self):
        for source in ((), ("git",), ("registry", "git")):
            with self.subTest(source=source):
                self.forget_import()
                self.packages[1] = package("mlx-core", "1.2", *CORE_WHEELS, source=source)
                self.assert_refused("dependency")
        self.forget_import()
        del self.packages[1]["source"]
        self.assert_refused("dependency")

    def test_an_empty_selection_is_refused(self):
        self.requirements = "# nothing\nabsent==1 ; never\n"
        self.assert_refused("dependency")

    def test_a_package_needs_a_wheel_for_this_platform(self):
        self.packages[1] = package("mlx-core", "1.2", CORE_WHEELS[3])
        self.assert_refused("dependency")
        self.forget_import()
        del self.packages[1]["wheels"]
        self.assert_refused("dependency")

    def test_every_listed_wheel_belongs_to_its_package(self):
        for foreign in ("other-1.2-py3-none-any.whl", "mlx_core-1.3-py3-none-any.whl"):
            with self.subTest(foreign=foreign):
                self.forget_import()
                self.packages[1] = package("mlx-core", "1.2", CORE_WHEELS[1], foreign)
                self.assert_refused("integrity")

    def test_the_lock_holds_one_pure_packaging_wheel(self):
        locked = self.packages[0]
        without_wheels = {key: value for key, value in locked.items() if key != "wheels"}
        for entries in (
            [],
            [locked, locked],
            [without_wheels],
            [package("packaging", "9.0", "packaging-9.0-cp311-cp311-macos.whl")],
            [package("packaging", "9.0", PACKAGING_WHEEL, "packaging-9.0-1-py3-none-any.whl")],
        ):
            with self.subTest(entries=entries):
                self.packages = entries + self.packages[-1:]
                self.assert_refused("dependency", ())

    def test_a_packaging_already_imported_is_refused(self):
        sys.modules["packaging"] = type(sys)("packaging")
        self.assert_refused("dependency", ())

    def test_only_a_sha256_lock_hash_is_accepted(self):
        locked = copy.deepcopy(self.packages[0])
        locked["wheels"][1]["hash"] = "sha512:" + "0" * 64
        self.packages[0] = locked
        self.assert_refused("integrity", ())


class LockReading(InstallCase):
    def test_the_project_lock_is_parsed(self):
        project = self.tree.root / "project"
        self.tree.write_file(project / "uv.lock", '[[package]]\nname = "é"\n')
        self.assertEqual(self.module._read_lock(str(project)), {"package": [{"name": "é"}]})

    def test_a_wheel_name_is_the_decoded_last_part_of_its_url(self):
        name = self.module._wheel_name({"url": "https://f.example/x/a-1%2Bb.whl?token=/c#d"})
        self.assertEqual(name, "a-1+b.whl")
        for filename in ("a-1.tar.gz", "a-1.whl.zip", "a%2Fb.whl", "a%20b.whl", ""):
            with self.subTest(filename=filename):
                url = {"url": "https://f.example/x/" + filename}
                self.refuses("integrity", self.module._wheel_name, url)


if __name__ == "__main__":
    unittest.main()
