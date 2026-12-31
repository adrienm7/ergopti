# tools/test/macos_managed_http_test_deps_refusals_test.py
"""What the exporter of the locked test packages refuses, and how it is run.

The Mac job installs what this program writes, with its digests required. A package
read from the wrong place, or one entry left out, would install something nobody
locked: each refusal is held here by its sentence, and the program by its output.
"""

import importlib.util
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TOOL = Path(__file__).with_name("export-macos-managed-http-test-deps.py")
SPEC = importlib.util.spec_from_file_location("locked_test_packages", TOOL)
export = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(export)

HEAD = "# Exported from the existing uv.lock; install with --require-hashes --only-binary=:all:.\n"
SOURCE = 'source = { registry = "https://pypi.org/simple" }\n'


def digest(letter):
    """A digest as the lock writes it."""
    return "sha256:" + letter * 64


def package(name, more="", version='"1.0"', wheels=("a",), source=SOURCE):
    """One package of the lock."""
    files = ", ".join(f'{{ hash = "{digest(letter)}" }}' for letter in wheels)
    name = f'name = "{name}"\n' if name else ""
    return f"[[package]]\n{name}version = {version}\n{source}wheels = [{files}]\n{more}"


def lock(*packages, version="1"):
    """A lock with the three packages asked for, unless given, and these ones."""
    given = "".join(packages)
    roots = "".join(package(name) for name in export.ROOTS if f'name = "{name}"\n' not in given)
    return f"version = {version}\n" + roots + given


class Refusals(unittest.TestCase):
    """Each lock that is refused, by its sentence."""

    def refuses(self, sentence, source):
        with self.assertRaises(ValueError) as refusal:
            export.requirements(source)
        self.assertEqual(str(refusal.exception), sentence)

    def test_a_lock_of_another_form_is_refused(self):
        for version in ("2", "true", "1.0"):
            self.refuses("Unsupported locked client dependency schema", lock(version=version))
        self.refuses("Unsupported locked client dependency schema", "")
        for source in (lock(package("")), "version = 1\npackage = [1]\n"):
            self.refuses("Invalid locked client package", source)

    def test_a_package_is_the_only_one_of_its_name(self):
        for source in (lock(package("httpx2"), package("httpx2")), "version = 1\n"):
            self.refuses("Ambiguous or missing locked client dependency", source)

    def test_a_package_has_a_plain_version_from_the_public_index(self):
        for version in ("1", '"1 0"', '""'):
            self.refuses("Invalid locked client identity", lock(package("httpx2", version=version)))
        with mock.patch.object(export, "ROOTS", ("Bad Name",)):
            self.refuses("Invalid locked client identity", lock())
        for source in ("", 'source = { registry = "https://other.example" }\n'):
            self.refuses("Unqualified locked client source", lock(package("httpx2", source=source)))

    def test_a_dependency_names_a_package_and_its_version(self):
        needs = "dependencies = [{}]\n".format
        for edge in ('"child"', "{ name = 1 }", '{ name = "Bad Name" }', "{}"):
            self.refuses(
                "Invalid locked client dependency edge", lock(package("httpx2", needs(edge)))
            )
        named = package("httpx2", needs('{ name = "child", version = "1.0" }'))
        self.assertIn("child==1.0", export.requirements(lock(named, package("child"))))
        for children in (
            [package("child", version='"2.0"')],
            [package("child"), package("child")],
            [],
        ):
            self.refuses("Ambiguous locked client dependency version", lock(named, *children))

    def test_a_package_has_digests_and_each_is_one(self):
        self.refuses(
            "Missing locked client distribution hashes", lock(package("httpx2", wheels=()))
        )
        for files in ('"text"', '{ hash = "sha256:short" }', "{ hash = 1 }", "{}"):
            self.refuses(
                "Invalid locked client distribution hash",
                lock(package("httpx2").replace("wheels = [", f"wheels = [{files}, ")),
            )


class Written(unittest.TestCase):
    """What is written, and by the program itself."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "uv.lock"

    def run_tool(self, *arguments):
        """The program's status, what it writes and what it says."""
        done = subprocess.run(
            [sys.executable, "-B", str(TOOL), *map(str, arguments)],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )
        return done.returncode, done.stdout, done.stderr

    def test_packages_that_need_each_other_come_once_with_all_their_digests(self):
        circle = 'dependencies = [{ name = "truststore" }]\n'
        back = 'dependencies = [{ name = "httpx2" }]\n'
        source = lock(
            package("httpx2", circle + f'sdist = {{ hash = "{digest("0")}" }}\n', wheels="cba"),
            package("truststore", back, version='"2.0"'),
        )
        wanted = (
            HEAD
            + "httpx2==1.0 \\\n"
            + "".join(f"    --hash={digest(letter)} \\\n" for letter in "0ab")
            + f"    --hash={digest('c')}\n"
            + f"huggingface-hub==1.0 \\\n    --hash={digest('a')}\n"
            + f"truststore==2.0 \\\n    --hash={digest('a')}\n"
        )
        self.assertEqual(export.requirements(source), wanted)
        self.path.write_text("# é\n" + source, encoding="utf-8")
        self.assertEqual(self.run_tool(self.path), (0, wanted, ""))

    def test_the_program_says_how_it_is_run_and_what_it_refused(self):
        usage = "Usage: export-macos-managed-http-test-deps.py <existing-uv.lock>\n"
        for words in ((), (self.path, self.path)):
            self.assertEqual(self.run_tool(*words), (1, "", usage))
        refused = "Locked native-client test dependency export refused\n"
        self.assertEqual(self.run_tool(self.path), (1, "", refused))
        self.path.write_text("version = 2\n", encoding="utf-8")
        self.assertEqual(self.run_tool(self.path), (1, "", refused))


if __name__ == "__main__":
    unittest.main()
