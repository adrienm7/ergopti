# packages/services/ai/tests/macos/unit/python/bootstrap_http/test_managed_bootstrap_http_wheels_mutation.py

"""Pin the locked wheels and the lock reading of the bootstrap install."""

import copy
import io
from pathlib import Path
import sys
import unittest
import zipfile

from bootstrap_install_support import (
    CORE_WHEELS,
    DEADLINE,
    IDLE,
    PACKAGING,
    PACKAGING_WHEEL,
    InstallCase,
)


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

    def test_a_continued_line_separates_its_two_halves(self):
        self.requirements = "tool==3\\\n--hash=sha256:aa\n"
        self.sync()
        self.assertEqual(self.downloads, [PACKAGING_WHEEL, "tool-3-py2.py3-none-any.whl"])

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
        self.refuses("integrity", self.module._wheel_name, {"url": "https://f.example"})


if __name__ == "__main__":
    unittest.main()
