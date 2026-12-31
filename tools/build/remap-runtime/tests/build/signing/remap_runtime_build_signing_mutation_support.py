# tools/build/remap-runtime/tests/build/signing/remap_runtime_build_signing_mutation_support.py
"""A real signing sink over a synthetic compiler stage, with macOS tools faked.

The unsigned artifact custody and the Mach-O comparator are the real pinned
modules; only `codesign` and `security` are stand-ins that write what the real
ones would, so a test can tamper with the signed tree between two commands.
"""

import contextlib
import hashlib
import importlib.util
import io
import os
from pathlib import Path
import plistlib
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[5] / "lib" / "_generated"))

from repo_paths import repo_root  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "source/tests"))
from remap_runtime_macho_mutation_support import X86_64, adhoc, fat, signed, unsigned  # noqa: E402

HERE = Path(__file__).resolve().parents[4]
REPOSITORY = repo_root(HERE)
# First folder of the upstream tree, not of this repository.
SRC = "src"

SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_build_signing_subject", HERE / "remap-runtime/remap_runtime_build.py"
)
BUILD = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = BUILD
SPEC.loader.exec_module(BUILD)

PRODUCTS = BUILD._SIGNED_PRODUCTS
STAGED = {
    target: SRC + folder + "/build/Release/" + destination.rsplit("/", 1)[1]
    for target, folder, (destination, _, _) in zip(
        ("core", "console", "cli"),
        ("/apps/CoreService", "/apps/ConsoleUserServer", "/bin/cli"),
        PRODUCTS,
    )
}
UNSIGNED_IMAGE = fat([unsigned(cpu=X86_64), adhoc()])
SIGNED_IMAGE = fat([signed(cpu=X86_64), signed()])
RESOURCES = plistlib.dumps({"files": {}})
# A property list cut off in the middle: the XML parser refuses it with an error of its own.
BROKEN_XML_PLIST = b"<?xml version='1.0'?><plist><dict>"
CORE = PRODUCTS[0][0]
CORE_PRIMARY = CORE + "/Contents/MacOS/" + PRODUCTS[0][2]
CORE_PLIST = CORE + "/Contents/Info.plist"
CORE_SIGNATURE = CORE + "/Contents/_CodeSignature"
CORE_RESOURCE = CORE + "/Contents/Resources/ordinary.txt"
CLI = PRODUCTS[2][0]
PHASES = [
    "signing_identity",
    *(
        "signing_%d_%d_%s" % (index, level, step)
        for index, levels in enumerate((2, 2, 1))
        for level in range(levels)
        for step in (
            "sign",
            "verify",
            "x86_64_requirement",
            "x86_64_leaf",
            "arm64_requirement",
            "arm64_leaf",
        )
    ),
]


def plist_for(identifier, executable):
    return plistlib.dumps(
        {
            "CFBundleIdentifier": identifier,
            "CFBundleExecutable": executable,
            "CFBundlePackageType": "APPL",
        }
    )


def put(path, data, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(mode)


class SigningCase(unittest.TestCase):
    sink_class = None
    # The unsigned custody recaptures the whole stage at every boundary. That
    # is its own module's subject; most cases here skip it to stay fast.
    deep = False

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name).resolve()
        self.owner = self.base / "owner"
        self.owner.mkdir(mode=0o700)
        self.stage = self.owner / "stage"
        self.stage.mkdir(mode=0o700)
        self.make_stage()
        self.public_leaf = self.base / "credentials/leaf.cer"
        put(self.public_leaf, b"public certificate bytes", 0o644)
        self.keychain = self.base / "credentials/signing.keychain"
        put(self.keychain, b"keychain bytes", 0o600)
        self.identity = hashlib.sha1(self.public_leaf.read_bytes()).hexdigest().upper()
        self.source_root = self.base / "source"
        put(self.source_root / "input.txt", b"retained input\n", 0o644)
        self.calls = []
        self.hooks = {}
        self.skipped = set()
        self.outputs = {}
        self.log = ""
        self.repository = REPOSITORY

    def make_stage(self):
        for target, (destination, identifier, executable) in zip(STAGED, PRODUCTS):
            product = self.stage / STAGED[target]
            if executable is None:
                put(product, UNSIGNED_IMAGE, 0o755)
                continue
            put(product / "Contents/MacOS" / executable, UNSIGNED_IMAGE, 0o755)
            put(product / "Contents/Info.plist", plist_for(identifier, executable), 0o644)
            put(product / "Contents/Resources/ordinary.txt", b"resource\n", 0o644)
        for path in self.stage.rglob("*"):
            if path.is_dir():
                path.chmod(0o755)

    @property
    def tree(self):
        return self.owner / ".signed-runtime-preparation"

    @property
    def work(self):
        return self.owner / ".signed-runtime-verification"

    def requirement_text(self, identifier):
        return 'designated => identifier "%s" and certificate leaf = H"%s"\n' % (
            identifier,
            self.identity,
        )

    def codesign(self, name, command, target):
        """What the real tool would leave behind for one fixed command."""
        out = b""
        if name == "signing_identity":
            listed = '  1) %s "Ergo" (CSSMERR_TP_NOT_TRUSTED)\n' % self.identity
            out = listed.encode()
        elif name.endswith("_sign"):
            path = Path(target)
            identifier = command[command.index("--identifier") + 1]
            executable = next(row[2] for row in PRODUCTS if row[1] == identifier)
            bundle = path if path.is_dir() else path.parent.parent.parent if executable else None
            primary = bundle / "Contents/MacOS" / executable if executable else path
            primary.write_bytes(SIGNED_IMAGE)
            if executable:
                seal = bundle / "Contents/_CodeSignature/CodeResources"
                seal.parent.mkdir(mode=0o755, exist_ok=True)
                seal.parent.chmod(0o755)
                put(seal, RESOURCES, 0o644)
        elif name.endswith("_requirement"):
            index = int(name.split("_")[1])
            out = ("Executable=x\n" + self.requirement_text(PRODUCTS[index][1])).encode()
        elif name.endswith("_leaf"):
            option = next(word for word in command if word.startswith("--extract-certificates="))
            put(Path(option.split("=", 1)[1] + "0"), self.public_leaf.read_bytes(), 0o644)
        return out

    def run_phase(self, name, command, cwd, owner, deadline):
        self.calls.append((name, command, cwd))
        out = b"" if name in self.skipped else self.codesign(name, command, command[-1])
        put(owner / (name + ".stdout"), self.outputs.get(name, out), 0o600)
        put(owner / (name + ".stderr"), b"", 0o600)
        if name in self.hooks:
            self.hooks[name]()

    def make_sink(self, deadline, **credentials):
        owner_info = self.owner.lstat()
        owner_identity = (owner_info.st_dev, owner_info.st_ino, owner_info.st_uid)
        sink_class = self.sink_class or BUILD._SigningSink
        sink = sink_class(
            self.repository,
            self.owner,
            deadline,
            owner_identity + (owner_info.st_mode,),
            credentials.get("identity", self.identity),
            credentials.get("keychain", self.keychain),
            credentials.get("public_leaf", self.public_leaf),
        )
        for target in ("duktape", "core", "console", "cli"):
            sink.capture(target, self.stage, deadline)
        if not self.deep:
            sink.module.current_shipping = lambda snapshot, deadline: None
        return sink

    def sign(self, before=None, retained_products=(), **credentials):
        """Run the whole continuation and return its CompilationSigning."""
        deadline = time.monotonic() + 120
        screen = io.StringIO()
        with (
            contextlib.redirect_stderr(screen),
            patch.object(BUILD, "_observed_run_phase", self.run_phase),
        ):
            sink = self.make_sink(deadline, **credentials)
            expected = hashlib.sha256(b"retained input\n").hexdigest()
            inputs = BUILD.snapshot_inputs(self.source_root, {"input.txt": expected}, deadline)
            if before:
                before()
            self.sink = sink
            result = sink.prepare({"record": 1}, inputs, None, list(retained_products), deadline)
        self.log = screen.getvalue()
        return result

    def refused(self, code, **options):
        result = self.sign(**options)
        self.assertEqual((result.signing.code, result.signing.status), (code, "refused"), self.log)
        return result

    def rewrite(self, relative, data=b"tampered", mode=None):
        path = self.tree / relative
        path.write_bytes(data)
        if mode is not None:
            path.chmod(mode)

    def replace_file(self, path):
        """Same bytes and mode under a new inode."""
        replacement = path.with_name(path.name + ".new")
        replacement.write_bytes(path.read_bytes())
        replacement.chmod(path.stat().st_mode & 0o7777)
        os.replace(replacement, path)
