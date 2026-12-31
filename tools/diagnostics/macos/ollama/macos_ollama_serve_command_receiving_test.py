# tools/diagnostics/macos/ollama/macos_ollama_serve_command_receiving_test.py
"""Receive the production Lua-emitted command with actual Python and guard."""

import os
import re
import shutil
import shlex
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

ROOT = Path(__file__).resolve().parents[4]
SOURCE = Path(os.environ.get("ERGOPTI_SOURCE_ROOT", ROOT))
# Mirrors REFUSAL_PATTERN in macos/ai/adapters/managed_ollama_daemon.lua, the line the driver logs.
REFUSAL_LINE = re.compile(r"Managed Ollama daemon admission refused: [\w.:=, -]+\.\n")


@unittest.skipUnless(os.name == "posix", "Actual foreground POSIX execution required")
class EmittedServeCommand(unittest.TestCase):
    def test_actual_emitted_foreground_python_guard_preserves_refusal_without_acquisition(self):
        emitted = subprocess.run(
            [
                "lua5.4",
                str(ROOT / "tools/test/managed_ollama_serve_command_test.lua"),
                str(ROOT),
                str(SOURCE),
                "emit",
                sys.executable,
            ],
            check=True,
            capture_output=True,
            text=True,
            timeout=30,
        )
        command = emitted.stdout.strip()
        self.assertTrue(command.startswith("exec "))
        self.assertEqual(shlex.split(command)[:3], ["exec", sys.executable, "-IB"])
        self.assertEqual(emitted.stderr, "")
        self.assertNotIn("apply_system_network", command)
        self.assertNotIn("while IFS=", command)
        with tempfile.TemporaryDirectory(prefix="ergopti-serve-guard-") as directory:
            environment = dict(os.environ)
            environment["HOME"] = directory
            result = subprocess.run(
                ["/bin/sh", "-c", command],
                env=environment,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(result.returncode, 78)
            self.assertEqual(result.stdout, "")
            self.assertIsNotNone(REFUSAL_LINE.fullmatch(result.stderr), result.stderr)
            self.assertEqual(list(Path(directory).iterdir()), [])

    def test_emitted_isolated_serve_does_not_write_source_payload_caches(self):
        with tempfile.TemporaryDirectory(prefix="ergopti-serve-source-copy-") as directory:
            copied = Path(directory) / "source"
            for relative in (
                rel("ai", "adapters/python"),
                "apps/ergoptia/src/common/core/network/adapters",
                "apps/ergoptia/src/macos/ai/engine",
                "apps/ergoptia/src/macos/ai/engine/bootstrap",
                "apps/ergoptia/src/macos/ai/engine/ollama",
                "apps/ergoptia/src/macos/platform",
                "apps/ergoptia/src/macos/tap_hold/engine",
                "apps/ergoptia/src/macos/keyboard/adapters/karabiner",
                "apps/ergoptia/src/macos/keyboard/adapters/runtime",
                "apps/ergoptia/src/macos/keyboard/engine",
                "apps/ergoptia/src/macos/ai/adapters",
                "apps/ergoptia/src/macos/core/network/adapters",
            ):
                for source in (ROOT / relative).glob("*.py"):
                    target = copied / relative / source.name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(source, target)
            for relative in (
                "apps/ergoptia/src/macos/ai/engine/ollama/server_command.lua",
                "apps/ergoptia/src/macos/ai/engine/ollama/binary.lua",
                "tools/test/managed_ollama_serve_command_test.lua",
                "tools/test/fixtures/managed_ollama_runtime_hint.lua",
                "manifest/_generated/paths.lua",
            ):
                target = copied / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / relative, target)
            emitted = subprocess.run(
                [
                    "lua5.4",
                    str(copied / "tools/test/managed_ollama_serve_command_test.lua"),
                    str(copied),
                    str(SOURCE),
                    "emit",
                    sys.executable,
                ],
                check=True,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(
                shlex.split(emitted.stdout.strip())[:3], ["exec", sys.executable, "-IB"]
            )
            environment = dict(os.environ)
            home = Path(directory) / "home"
            home.mkdir()
            environment["HOME"] = str(home)
            environment["PYTHONDONTWRITEBYTECODE"] = "1"
            result = subprocess.run(
                ["/bin/sh", "-c", emitted.stdout.strip()],
                env=environment,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(result.returncode, 78)
            self.assertEqual(result.stdout, "")
            self.assertIsNotNone(REFUSAL_LINE.fullmatch(result.stderr), result.stderr)
            self.assertEqual(list(home.iterdir()), [])
            self.assertEqual(list(copied.rglob("*.pyc")), [])


if __name__ == "__main__":
    unittest.main()
