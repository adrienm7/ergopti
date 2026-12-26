# tools/build/remap-runtime/product/tests/owned_runtime_product_build_mutation_support.py
"""Shared fixtures of the mutation tests: admission, custody and command planning of the owned runtime product build."""

import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))


from repo_paths import PRODUCTS, rel, repo_root  # noqa: E402


REPOSITORY = repo_root(Path(__file__).resolve().parent)


SLUG = PRODUCTS["app.slug"]


APP = PRODUCTS["app.file_stem"]


DNS = PRODUCTS["reverse_dns"]


MACOS = rel(SLUG + ".macos")


BUILD_REL = rel("tools.build")


SWIFT_FOLDER = json.loads((REPOSITORY / "manifest" / "products.json").read_text("utf-8"))[
    "products"
]["app"]["former"][0]["file_stem"]


SPEC = importlib.util.spec_from_file_location(
    "owned_runtime_product_build_mutation_subject",
    Path(__file__).resolve().parents[1] / "owned_runtime_product_build.py",
)


product = importlib.util.module_from_spec(SPEC)


sys.modules[SPEC.name] = product


SPEC.loader.exec_module(product)


Refusal = product.ProductBuildRefusal


ARCHS = ("arm64", "x86_64")


L = MACOS + "/launcher/Sources/"


BLOCKED = {signal.SIGINT, signal.SIGTERM, signal.SIGALRM}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def put(path, data, mode=0o644):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(mode)


def later():
    return time.monotonic() + 120


def git(repository, *arguments):
    subprocess.run(
        ["git", "-c", "core.hooksPath=/dev/null", "-c", "core.autocrlf=false", *arguments],
        cwd=repository,
        check=True,
        capture_output=True,
    )


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.addCleanup(
            signal.pthread_sigmask,
            signal.SIG_SETMASK,
            signal.pthread_sigmask(signal.SIG_BLOCK, set()),
        )

    def refused(self, reason, operation):
        with self.assertRaises(Refusal) as caught:
            operation()
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def fds(self):
        return set(os.listdir("/proc/self/fd"))


LUA_NAMES = ("lua.h", "luaconf.h", "lauxlib.h", "lualib.h")


def header_rows(contents):
    return tuple(
        (
            name,
            len(data),
            hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest(),
            sha(data),
        )
        for name, data in contents.items()
    )


HEADERS = {"lua.h": b"lua header", "lua.hpp": b"cpp header"}


BACKEND = """
import sys
STAND_IN = sys.modules["owned_product_stand_in"]

def run_phase(name, argv, work, owner, deadline):
    STAND_IN.run(name, list(argv), work, owner, deadline)
"""


class Toolchain:
    """Stand-in for every native tool the backend would launch."""

    def __init__(self, test):
        self.test = test
        self.calls = []
        self.hooks = {}
        self.sdk_output = None
        self.sdk_error = b""
        self.validator_output = {}

    def run(self, name, argv, work, owner, deadline):
        self.calls.append((name, argv, work, owner, deadline))
        if name.startswith("production_hammerspoon_"):
            path = Path(argv[argv.index("--output") + 1])
            put(path, HEADERS[path.name])
        elif name == "production_sdk":
            output = self.sdk_output
            if output is None:
                output = (str(self.test.sdk) + "\n").encode()
            put(owner / "production_sdk.stdout", output)
            put(owner / "production_sdk.stderr", self.sdk_error)
        elif "-o" in argv or "-output" in argv:
            flag = "-o" if "-o" in argv else "-output"
            path = Path(argv[argv.index(flag) + 1])
            put(path, ("built " + path.name).encode(), 0o755)
        elif name.endswith("_validate"):
            stdout, stderr = self.validator_output.get(name, (b"", b""))
            put(owner / (name + ".stdout"), stdout)
            put(owner / (name + ".stderr"), stderr)
        hook = self.hooks.get(name)
        if hook:
            hook()


class Native(Base):
    """A tracked throwaway repository with the full roster and a fake toolchain."""

    REPORT = False

    def setUp(self):
        if os.getuid() == 0:
            self.skipTest("native custody refuses root by design")
        super().setUp()
        self.repository = self.root / "repo"
        for path in product.REPORT_SOURCE_PATHS:
            put(self.repository / path, ("source " + path).encode())
        backend = BACKEND.encode()
        put(self.repository / product.NATIVE_BACKEND, backend)
        git(self.repository, "init", "-q")
        git(self.repository, "add", "-A")
        self.owner = self.root / "owner"
        self.owner.mkdir(mode=0o700)
        self.owner.chmod(0o700)
        self.sdk = self.root / "MacOSX.sdk"
        self.sdk.mkdir()
        self.lua = self.root / "lua"
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
            for name in LUA_NAMES:
                info = tarfile.TarInfo("lua-5.4.7/src/" + name)
                info.size = 1
                archive.addfile(info, io.BytesIO(b"h"))
                put(self.lua / "lua-5.4.7/src" / name, b"h")
        put(self.lua / "lua.tar.gz", buffer.getvalue())
        self.tools = Toolchain(self)
        sys.modules["owned_product_stand_in"] = self.tools
        self.addCleanup(sys.modules.pop, "owned_product_stand_in")
        for target, name, value in (
            (product, "NATIVE_BACKEND_SHA256", sha(backend)),
            (product, "LUA_ARCHIVE_SHA256", sha(buffer.getvalue())),
            (product, "HAMMERSPOON_HEADERS", header_rows(HEADERS)),
            (product.sys, "platform", "darwin"),
        ):
            patcher = patch.object(target, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def names(self):
        return [call[0] for call in self.tools.calls]


def mask():
    return signal.pthread_sigmask(signal.SIG_BLOCK, set())


class ScopeFixture(Base):
    def refuse_close(self):
        actual = os.close

        def close(descriptor):
            actual(descriptor)
            raise OSError("unacknowledged")

        return patch.object(product.os, "close", close)

    def mask_fault(self, fail_on, restore=True):
        """pthread_sigmask that raises on chosen call numbers."""
        actual = signal.pthread_sigmask
        calls = []

        def sigmask(how, signals):
            calls.append(how)
            if len(calls) in fail_on:
                if how == signal.SIG_SETMASK and restore:
                    actual(how, signals)
                raise KeyboardInterrupt("call %d" % len(calls))
            return actual(how, signals)

        return patch.object(product.signal, "pthread_sigmask", sigmask), calls

    def source(self, refuse=False):
        source = SimpleNamespace(descriptor=os.open(self.root, os.O_RDONLY), closed=0)

        def close():
            source.closed += 1
            os.close(source.descriptor)
            if refuse:
                raise OSError("source close")

        source.close = close
        return source


LEAF = b"certificate"


class PackageFixture(Native):
    """The packaging continuation over fake compiled parts and native tools."""

    def setUp(self):
        super().setUp()
        self.keychain = self.root / "signing.keychain"
        put(self.keychain, b"k")
        resources = self.repository / ("build/macos/" + APP + ".app/Contents/Resources")
        (resources / (MACOS + "/adapters")).mkdir(parents=True)
        self.app = self.repository / ("build/macos/" + APP + ".app")
        self.claims = []
        self.record = {"source_factory_sha256": product.CORE_IDLE_FACTORY_SHA256}
        self.directories = {
            ".": self.stamp(0o755),
            "Runtime": self.stamp(0o755),
            "Runtime/bin": self.stamp(0o700),
            "Runtime/Core.app": self.stamp(0o755),
            "Runtime/Core.app/Contents": self.stamp(0o755),
        }
        self.files = {
            "Runtime/bin/cli": SimpleNamespace(data=b"cli", identity=(0, 0, 0, 0o100755)),
            "Runtime/Core.app/Contents/Info.plist": SimpleNamespace(
                data=b"plist", identity=(0, 0, 0, 0o100644)
            ),
        }

    @staticmethod
    def stamp(mode):
        return (0, 0, 0, stat.S_IFDIR | mode)

    def claim(self):
        self.claims.append(None)

    def package(self, **changes):
        arguments = dict(
            repository=self.repository,
            owner=self.owner,
            lua_build=self.lua,
            record=self.record,
            directories=self.directories,
            files=self.files,
            leaf=LEAF,
            signing_identity="0123456789ABCDEF" * 2 + "01234567",
            keychain=self.keychain,
            claim_current=self.claim,
            deadline=later(),
        )
        arguments.update(changes)
        return (
            product._package_live(*arguments.values())
            if not any(
                key in changes
                for key in (
                    "source_current",
                    "staged_source",
                    "driver_payload",
                    "driver_payload_current",
                    "daemon_report",
                )
            )
            else self.keywords(arguments)
        )

    def keywords(self, arguments):
        optional = {
            key: arguments.pop(key)
            for key in (
                "source_current",
                "staged_source",
                "driver_payload",
                "driver_payload_current",
                "daemon_report",
            )
            if key in arguments
        }
        return product._package_live(*arguments.values(), **optional)

    def staged_paths(self):
        """The packaged installer, its copy in the app and the native module."""
        name = APP + "-Runtime-Installer.app"
        stage = self.owner / "production_runtime_package"
        helper = self.app / "Contents/Resources/OwnedRuntimeInstaller" / name
        native = self.app / ("Contents/Resources/" + MACOS + "/adapters/native")
        return stage / name, helper, native / "installed_physical_source.so"

    def signature(self, identifier, target):
        return [
            "/usr/bin/codesign",
            "--force",
            "--sign",
            "0123456789ABCDEF" * 2 + "01234567",
            "--keychain",
            str(self.keychain),
            "--timestamp=none",
            "--identifier",
            identifier,
            str(target),
        ]

    def expected_tools(self):
        installer, helper, module = self.staged_paths()
        stage = self.owner / "production_runtime_package"
        work = self.owner / "native_production_parts"
        products = installer / "Contents/Resources/OwnedRuntime"
        thin = stage / "installed_physical_source.so"

        def validate(option, target):
            return [
                str(work / "validator"),
                option,
                str(target),
                str(work / "approved_publisher.der"),
            ]

        identity = DNS + "." + SLUG
        return (
            ("installer_sign", self.signature(identity + ".runtime-installer", installer)),
            ("module_sign", self.signature(identity + ".installed-physical-source", thin)),
            ("products_validate", validate("--products", products)),
            ("installer_validate", validate("--installer", installer)),
            ("module_validate", validate("--installed-source", thin)),
            ("staged_installer_validate", validate("--installer", helper)),
            ("staged_module_validate", validate("--installed-source", module)),
        )

    def sdk_arguments(self, payload_checks):
        image = object()
        rows = tuple(zip(product.VIRTUAL_HID_RESOURCE_NAMES, (b"package", b"plist")))
        return dict(
            record={
                "schema": 3,
                "source_factory_sha256": product.CURRENT_SOURCE_FACTORY_SHA256,
                "source_profile": "owned_installed_sdk_source_v1",
                "sdk_supplier_sha256": product.SDK_SOURCE_SUPPLIER_SHA256,
            },
            source_current=lambda: None,
            staged_source=image,
            driver_payload=SimpleNamespace(image=image, resources=rows),
            driver_payload_current=lambda: payload_checks.append(None),
        )

    def reset(self):
        shutil.rmtree(self.owner)
        self.owner.mkdir(mode=0o700)
        self.tools.calls.clear()
        self.tools.hooks.clear()
        self.tools.validator_output.clear()
        shutil.rmtree(self.app / "Contents/Resources/OwnedRuntimeInstaller", ignore_errors=True)
        shutil.rmtree(
            self.app / ("Contents/Resources/" + MACOS + "/adapters/native"),
            ignore_errors=True,
        )
