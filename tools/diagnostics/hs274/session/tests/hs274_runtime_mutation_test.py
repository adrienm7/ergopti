"""Pin the exact component paths and failures of runtime selection."""

from pathlib import Path
import unittest
from unittest.mock import patch

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hs274_runtime import runtime_paths

OFFICIAL = "/Library/Application Support/org.pqrs/Karabiner-Elements"
CORE = "/Contents/MacOS/Karabiner-Core-Service"
CONSOLE = "/Contents/MacOS/Karabiner-Console-User-Server"


class RuntimeMutationTests(unittest.TestCase):
    def select(self, environment, present=lambda path: True):
        with (
            patch.dict("os.environ", environment, clear=True),
            patch.object(Path, "is_file", lambda path: present(path)),
        ):
            return {name: str(value) for name, value in runtime_paths().items()}

    def test_official_layout(self):
        app = OFFICIAL + "/Karabiner-Core-Service.app"
        self.assertEqual(
            self.select({}),
            {
                "core_app": app,
                "core": app + CORE,
                "console": OFFICIAL + "/Karabiner-Console-User-Server.app" + CONSOLE,
                "cli": OFFICIAL + "/bin/karabiner_cli",
            },
        )

    def test_development_layout(self):
        app = "/art/src/apps/CoreService/build/Release/Karabiner-Core-Service.app"
        console = "/art/src/apps/ConsoleUserServer/build/Release/Karabiner-Console-User-Server.app"
        self.assertEqual(
            self.select({"HS274_DEVELOPMENT_ROOT": "/art"}),
            {
                "core_app": app,
                "core": app + CORE,
                "console": console + CONSOLE,
                "cli": "/art/src/bin/cli/build/Release/karabiner_cli",
            },
        )

    def test_relative_development_root_is_refused(self):
        with self.assertRaisesRegex(
            RuntimeError, "^Development runtime requires an absolute artifact root$"
        ):
            self.select({"HS274_DEVELOPMENT_ROOT": "art"})

    def test_each_executable_is_required(self):
        for suffix in (CORE, CONSOLE, "/bin/karabiner_cli"):
            with self.subTest(suffix):
                with self.assertRaisesRegex(
                    RuntimeError, "^Selected runtime component is missing: /.*" + suffix + "$"
                ):
                    self.select({}, lambda path: not str(path).endswith(suffix))


if __name__ == "__main__":
    unittest.main()
