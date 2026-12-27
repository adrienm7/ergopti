"""The installer keeps what find lists, however slowly find writes it.

Root cause encoded: ``find ... | grep -q .`` under ``set -o pipefail``. grep
leaves at the first line; a find that still has a line to write dies of SIGPIPE
and the installer reads « nothing found ». On Alpine, whose C library writes the
first line alone, a local run then downloaded the main branch now and then. The
find of these tests always writes its lines apart, so the fault cannot hide.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from installer_checkout import INSTALLER_DIR, repo  # noqa: E402

LAYOUT_DIR = repo("ergopti.linux")
TIMEOUT_SECONDS = 120

# Writes the first line, leaves its reader the time to go, then writes the rest.
SLOW_FIND = """#!/bin/sh
listed=$("{find}" "$@") || exit $?
[ -n "$listed" ] || exit 0
printf '%s\\n' "$listed" | {{
    IFS= read -r first
    printf '%s\\n' "$first"
    sleep 0.3
    exec cat
}}
"""


def run_installer(script: Path, sandbox: Path, *arguments: str) -> subprocess.CompletedProcess:
    """Runs an install.sh with the slow find and folders of its own."""
    binaries = sandbox / "bin"
    binaries.mkdir(parents=True)
    find = binaries / "find"
    find.write_text(SLOW_FIND.format(find=shutil.which("find")), encoding="utf-8")
    find.chmod(0o755)
    # No test here installs or removes anything, so none may gain privileges.
    for elevator in ("sudo", "doas", "pkexec"):
        refusal = binaries / elevator
        refusal.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
        refusal.chmod(0o755)
    home = sandbox / "home"
    home.mkdir()
    environment = {
        **os.environ,
        "PATH": f"{binaries}{os.pathsep}{os.environ['PATH']}",
        "HOME": str(home),
        "ERGOPTI_INSTALL_LOG": str(sandbox / "install.log"),
        "ERGOPTI_XKB_EXTENSIONS_ROOT": str(sandbox / "extensions"),
        "ERGOPTI_XKB_SYSTEM_ROOT": str(sandbox / "system"),
        "ERGOPTI_XKB_CACHE_DIR": str(sandbox / "cache"),
        "ERGOPTI_XKB_USER_HOME": str(home),
    }
    return subprocess.run(
        ["bash", str(script), *arguments],
        env=environment,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        encoding="utf-8",
        timeout=TIMEOUT_SECONDS,
        check=False,
    )


def local_files_line(folder: Path) -> str:
    """The line that names the folder of the local layouts, with or without bold."""
    return rf"Analyse des fichiers locaux dans : (\x1b\[1m)?{re.escape(str(folder))}\b"


class SlowFileListingTests(unittest.TestCase):
    """Each place where install.sh asks find whether something exists."""

    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="slow-listing-")
        self.addCleanup(temporary.cleanup)
        self.sandbox = Path(temporary.name)

    def test_a_packaged_copy_uses_the_versions_beside_it(self) -> None:
        packaged = self.sandbox / "packaged"
        for version in LAYOUT_DIR.glob("v*"):
            (packaged / version.name).mkdir(parents=True)
        self.assertGreater(len(list(packaged.iterdir())), 1, "one line cannot show the fault")
        shutil.copytree(INSTALLER_DIR, packaged / "xkb_installation")
        script = packaged / "xkb_installation" / "install.sh"
        # --offline refuses to go on when the local files are not seen.
        result = run_installer(script, self.sandbox / "run", "--offline", "--diagnose")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertRegex(result.stdout, local_files_line(packaged))

    def test_a_checkout_uses_its_own_versions(self) -> None:
        script = INSTALLER_DIR / "install.sh"
        result = run_installer(script, self.sandbox, "--offline", "--diagnose")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertRegex(result.stdout, local_files_line(LAYOUT_DIR))

    def test_an_uninstall_sees_the_links_of_a_former_installation(self) -> None:
        symbols = self.sandbox / "system" / "symbols"
        symbols.mkdir(parents=True)
        for name in ("ergopti", "ergopti_second"):
            (symbols / name).write_text("former\n", encoding="utf-8")
        # Files of both methods: the script lists them, then asks which to remove.
        (symbols / "fr").write_text('xkb_symbols "Ergopti_v2_2_1" {};\n', encoding="utf-8")
        (symbols / "fr.1").write_text("stock\n", encoding="utf-8")
        script = INSTALLER_DIR / "install.sh"
        result = run_installer(script, self.sandbox, "--offline", "--uninstall", "--yes")
        self.assertIn(f"{symbols}/*ergopti* (lien hérité)", result.stdout)
        self.assertIn("les deux méthodes", result.stdout)
        self.assertNotEqual(result.returncode, 0, result.stdout)


if __name__ == "__main__":
    unittest.main()
