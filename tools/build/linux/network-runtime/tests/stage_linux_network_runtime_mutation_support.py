"""Fakes and fixtures shared by the mutation tests of stage_linux_network_runtime."""

import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE

TOOL = HERE / "linux/network-runtime/stage-linux-network-runtime.py"


SPEC = importlib.util.spec_from_file_location("linux_network_runtime", TOOL)


STAGER = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(STAGER)


PYTHON = sys.executable


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.tmp = Path(owner.name).resolve()

    def refused(self, reason, call, *arguments, **options):
        with self.assertRaises(STAGER.RuntimeRefused) as caught:
            call(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def patch(self, name, value):
        patcher = mock.patch.object(STAGER, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)
        return value

    def file(self, name, data=b"x", mode=0o644):
        path = self.tmp / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        os.chmod(path, mode)
        return path


def stat_line(pid=7, state="S", parent=2, group=3, session=4, birth=99):
    fields = [state, str(parent), str(group), str(session)] + ["0"] * 15 + [str(birth)]
    return f"{pid} (a) b) ".encode() + " ".join(fields).encode()


LDD = """\
\tlinux-vdso.so.1 (0x00007ffd)

\tlibfoo.so.1 => /usr/lib/libfoo.so.1 (0x00007f0A)
\t/lib64/ld-linux-x86-64.so.2 (0x00007f22)
"""


TRAY = [
    "libayatana-appindicator3.so.1",
    "libayatana-indicator3.so.7",
    "libayatana-ido3-0.4.so.0",
    "libdbusmenu-glib.so.4",
    "libdbusmenu-gtk3.so.4",
]


ADMITTED = {
    "ok": True,
    "acknowledgement": "native-runtime",
    "schema_available": True,
    "schema_required": True,
    "selection_scope": "native-selection",
}


CURL = "curl 8.0\nProtocols: ftp http https\nFeatures: AsynchDNS SSL\n"
