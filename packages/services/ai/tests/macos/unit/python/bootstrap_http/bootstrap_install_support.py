# packages/services/ai/tests/macos/unit/python/bootstrap_http/bootstrap_install_support.py

"""Hold the fixtures of the bootstrap install tests."""

import unittest
from unittest import mock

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


PACKAGING_WHEEL = "packaging-9.0-py3-none-any.whl"


CORE_WHEELS = (
    "mlx_core-1.2-py3-none-any.whl",
    "mlx_core-1.2-cp311-cp311-macos.whl",
    "mlx_core-1.2-py3-none-macos.whl",
    "mlx_core-1.2-cp311-cp311-linux.whl",
)
