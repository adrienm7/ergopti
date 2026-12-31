"""The installed CLI transform, against the genuine legacy source."""

import hashlib
import importlib.util
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE

CORE = HERE / "core_sdk"
SPEC = importlib.util.spec_from_file_location(
    "installed_frontend", CORE / "installed_cli_frontend.py"
)
FRONTEND = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(FRONTEND)

COMPOSED = (CORE / "source/src/bin/cli/src/main.cpp").read_bytes()


def legacy():
    """Cut the three installed blocks back out of the committed composed CLI."""
    text = COMPOSED.decode()
    text = text.replace('#include "hs274-installed-cli.hpp"\n', "")
    for start, end in (
        (
            '  options.add_options()("installed-physical-capture",',
            '  options.add_options()("hs274-capture",',
        ),
        (
            '    if (parse_result.count("installed-physical-capture")) {',
            '    if (parse_result.count("hs274-clock")) {',
        ),
    ):
        head, _, tail = text.partition(start)
        text = head + end + tail.partition(end)[2]
    return text.encode()


class Render(unittest.TestCase):
    def test_composed_source_is_reproduced_byte_for_byte(self):
        original = legacy()
        self.assertEqual(hashlib.sha256(original).hexdigest(), FRONTEND.LEGACY_CLI_SHA256)
        self.assertEqual(FRONTEND.render(original), COMPOSED)

    def test_only_the_genuine_bytes_are_accepted(self):
        for value in (COMPOSED, bytearray(legacy()), legacy().decode()):
            with self.assertRaisesRegex(ValueError, "^The genuine source factory CLI changed$"):
                FRONTEND.render(value)

    def test_each_anchor_must_be_unique(self):
        anchors = (
            b'#include "hs274-stream-cli.hpp"\n',
            b'  options.add_options()("hs274-capture",\n',
            b'    if (parse_result.count("hs274-clock")) {\n',
        )
        for anchor in anchors:
            for body in (legacy().replace(anchor, b""), legacy() + anchor):
                digest = hashlib.sha256(body).hexdigest()
                with mock.patch.object(FRONTEND, "LEGACY_CLI_SHA256", digest):
                    with self.assertRaisesRegex(
                        ValueError, "^The fixed CLI source anchor changed$"
                    ):
                        FRONTEND.render(body)

    def test_contract_names(self):
        upstream = "src"  # the upstream Karabiner folder, not one of this repository
        self.assertEqual(FRONTEND.CLI_PATH, f"{upstream}/bin/cli/{upstream}/main.cpp")
        self.assertEqual(FRONTEND.INSTALLED_OPTION, "installed-physical-capture")
        self.assertIn(f'"{FRONTEND.INSTALLED_OPTION}",'.encode(), COMPOSED)


if __name__ == "__main__":
    unittest.main()
