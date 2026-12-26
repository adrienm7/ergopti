# tools/build/remap-runtime/source/tests/remap_runtime_source_mutation_support.py
"""Shared fixtures of the mutation tests: decision logic of the owned source projection over a synthetic pinned factory."""

import hashlib
import importlib.util
from pathlib import Path
import sys
import tempfile
import time
import types
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))


from repo_paths import rel, repo_root  # noqa: E402


REPOSITORY = repo_root(Path(__file__).resolve().parent)


BUILD_REL = rel("tools.build")


DIAGNOSTICS_REL = rel("tools", "diagnostics")


# First folder of the upstream tree, not of this repository.
SRC = "src"


SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_source_mutation_subject",
    Path(__file__).resolve().parents[1] / "remap_runtime_source.py",
)


SUBJECT = importlib.util.module_from_spec(SPEC)


sys.modules[SPEC.name] = SUBJECT


SPEC.loader.exec_module(SUBJECT)


REAL = {
    name: getattr(SUBJECT, name)
    for name in (
        "DEPENDENCIES",
        "STREAM_HEADERS",
        "STREAM_INPUTS",
        "OWNED_INVENTORY_INPUTS",
        "AUTH_VENDOR_ORIGINAL_PREIMAGES",
        "VHD_DEPENDENCIES",
        "VHD_ORIGINAL_INPUTS",
        "VHD_NATIVE_HEADER",
        "SDK_SOURCE_PATH",
        "SDK_SOURCE_SHA256",
        "SDK_SOURCE_PREFIX",
        "VIRTUAL_HID_DRIVER_RESOURCES",
    )
}


CUS = SRC + "/apps/ConsoleUserServer/"


CORE = SRC + "/apps/CoreService/"


LIFECYCLE = SRC + "/share/process_lifecycle_manager.hpp"


RUNTIME_CPP = CUS + (SRC + "/runtime.cpp")


RECEIVER = CORE + "include/core_service/daemon/receiver.hpp"


DAEMON = CORE + "include/core_service/main/daemon.hpp"


GRABBER = CORE + "include/core_service/daemon/device_grabber.hpp"


UPPER = REAL["VHD_ORIGINAL_INPUTS"][1][0]


PEER = "vendor/vendor/include/pqrs/unix_domain_stream/impl/peer.hpp"


LOWER = "vendor/vendor/include/pqrs/unix_domain_stream/client.hpp"


REQUESTS = "vendor/vendor/include/pqrs/unix_domain_stream/impl/request_manager.hpp"


PARENT = (
    CUS + "include/console_user_server/components_manager.hpp",
    CUS + "include/console_user_server/runtime.h",
    CUS + "include/console_user_server/ui_bridge.h",
    CUS + "project.yml",
    RUNTIME_CPP,
    CUS + "swift/KarabinerConsoleUserServerApp.swift",
    CORE + "include/core_service/agent/permission_checker.hpp",
    RECEIVER,
    CORE + "include/core_service/main/agent.hpp",
    DAEMON,
    CORE + "project.yml",
    (SRC + "/bin/cli/project.yml"),
    (SRC + "/share/constants.hpp"),
)


PARENT_HEADERS = tuple(
    (SRC + "/share/remap_runtime_") + name + ".hpp"
    for name in ("identity", "parent", "parent_policy")
)


RECIPES = (CUS + "project.yml", CORE + "project.yml", (SRC + "/bin/cli/project.yml"))


RECIPE_NAMES = {
    CUS + "project.yml": "Console",
    CORE + "project.yml": "Core.Service_1",
    (SRC + "/bin/cli/project.yml"): "cli-tool",
    "vendor/duktape-src/project.yml": "duktape",
}


TEMPLATES = tuple(
    (SRC + "/share/generated/%s%d%s") % (stem, index, suffix)
    for index in range(3)
    for stem, suffix in (("a", ".hpp.in"), ("b", ".h.in"), ("c", ".plist.in"), ("d", ".xml.in"))
)


LINKS = {(SRC + "/link%d") % index: "target-%d" % index for index in range(4)}


EXECUTABLE = "scripts/tool.sh"


TRANSPORT_PATH = BUILD_REL + "/remap-runtime/virtual-device/remap_runtime_vhd_transport.py"


TIMEOUT = 600


def sha(data):
    return hashlib.sha256(data).hexdigest()


def original(path):
    if path in RECIPE_NAMES:
        return ("name: " + RECIPE_NAMES[path] + "\n" + path).encode()
    return ("orig:" + path).encode()


def write(path, data, mode=0o644):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(mode)


PROVIDER = """
import sys
WORLD = sys.modules["owned_source_world"]
UPSTREAM, CPM, VHD = "up-pin", "cpm-pin", "vhd-pin"
MAX_SOURCE_BYTES = 8 * 1024 * 1024
PARENT_PREIMAGES = WORLD.PARENT_PREIMAGES
PARENT_LIFECYCLE_PREIMAGE = WORLD.PARENT_LIFECYCLE_PREIMAGE
PARENT_HEADER_PREIMAGES = WORLD.PARENT_HEADER_PREIMAGES
AUTH_FRAMEWORK_PREIMAGES = WORLD.pairs(WORLD.RUNTIME_CPP, WORLD.LIFECYCLE)
AUTH_CLEANUP_TRANSPORT_PREIMAGES = WORLD.pairs(WORLD.LIFECYCLE, WORLD.RUNTIME_CPP)
AUTH_RECIPE_PREIMAGES = WORLD.pairs(*WORLD.RECIPES)

def _inventory(root, relative, pin, deadline):
    WORLD.inventory_calls.append((root, str(relative), pin, deadline))
    return list(WORLD.inventory_rows)

def assemble_parent_lifecycle_namespace(inputs, headers, deadline):
    result = {path: data + b"|ns" for path, data in inputs.items()}
    result.update({path: data + b"|hdr" for path, data in headers.items()})
    return result

def assemble_auth_runtime_binding(data, deadline):
    return data + b"|bind"

def assemble_authenticated_framework_retirement(rows, deadline):
    return {path: data + b"|auth" for path, data in rows.items()}

def assemble_current_framework_retirement(rows, deadline):
    return {path: data + b"|cur" for path, data in rows.items()}

def assemble_auth_link_dependencies(rows, deadline):
    return {path: data + b"|link" for path, data in rows.items()}
"""


PRODUCER = """
def _tag(tag):
    return lambda source: source + "|" + tag

owned_stream_monitor = _tag("om")
owned_stream_shutdown = _tag("oshut")
owned_idle_receiver = _tag("idle")
owned_idle_core_project = _tag("idle-project")
owned_inventory_service_monitor = _tag("osm")
owned_inventory_hid_manager = _tag("ohm")
owned_input_values_queue_acquisition = _tag("oivq")
owned_inventory_grabber = _tag("grabber")
owned_stream_runtime = _tag("orun")
owned_inventory_source = _tag("osrc")
owned_stream_baseline_probe = _tag("oprobe")
owned_stream_record = _tag("orec")
"""


STREAM = "".join(
    'def %s(source):\n    return source + "|%s"\n' % (name, name)
    for name in (
        "stream_monitor",
        "stream_socket_ops",
        "stream_server",
        "stream_operations",
        "stream_receiver",
        "stream_entry",
        "stream_client",
        "stream_cli",
    )
)


AUTH_TRANSPORT = """
def assemble_owned_auth_transport(rows, header, deadline):
    return {path: data + b"|tx:" + header for path, data in rows.items()}
"""


VHD_TRANSPORT = """
import sys
WORLD = sys.modules["owned_source_world"]
PREIMAGES = WORLD.transport_preimages

def assemble_vhd_transport(rows, header, deadline):
    return WORLD.transport(rows, header)
"""


SDK_MODULE = """
import sys
WORLD = sys.modules["owned_source_world"]
ROWS = WORLD.sdk_rows

def compose(outputs, current, inputs):
    return WORLD.compose(outputs, current, inputs)
"""


class World(types.ModuleType):
    """A temporary repository and upstream that satisfy the closed factory."""

    def __init__(self, base):
        super().__init__("owned_source_world")
        self.base = base
        self.repository = base / "repository"
        self.upstream = base / "upstream"
        self.RUNTIME_CPP, self.LIFECYCLE, self.RECIPES = RUNTIME_CPP, LIFECYCLE, RECIPES
        self.inventory_calls = []
        self.PARENT_PREIMAGES = self.pairs(*PARENT)
        self.PARENT_LIFECYCLE_PREIMAGE = (LIFECYCLE, sha(original(LIFECYCLE)))
        self.PARENT_HEADER_PREIMAGES = tuple((path, "unused") for path in PARENT_HEADERS)
        self.transport_preimages = self.pairs(LOWER, PEER, REQUESTS, GRABBER, UPPER)
        self.deadline = time.monotonic() + TIMEOUT
        self.patches = {}
        self._dependencies()
        self._originals()

    @staticmethod
    def pairs(*paths):
        return tuple((path, sha(original(path))) for path in paths)

    def transport(self, rows, header):
        return {path: data + b"|vhd:" + header for path, data in rows.items()}

    def compose(self, outputs, current, inputs):
        result = dict(outputs)
        for row in self.sdk_rows:
            relative = row[0]
            result[relative] = current.get(relative, b"") + b"|sdk:" + inputs[relative]
        return tuple(sorted(result.items()))

    def _dependencies(self):
        sources = {
            (BUILD_REL + "/remap-runtime/remap_runtime_patch.py"): PROVIDER,
            (BUILD_REL + "/remap-runtime/remap_runtime_producer.py"): PRODUCER,
            (DIAGNOSTICS_REL + "/hs274/native/hs274_stream_patch.py"): STREAM,
            (BUILD_REL + "/remap-runtime/remap_runtime_auth_transport.py"): AUTH_TRANSPORT,
            TRANSPORT_PATH: VHD_TRANSPORT,
            (DIAGNOSTICS_REL + "/hs274/native/hs274_raw_patch.py"): "RAW = True\n",
        }
        pinned = {}
        for name in ("DEPENDENCIES", "VHD_DEPENDENCIES"):
            rows = []
            for path, _ in REAL[name]:
                data = sources.get(path, "dep:" + path).encode()
                write(self.repository / path, data)
                rows.append((path, sha(data)))
            pinned[name] = tuple(rows)
        self.patches.update(pinned)

    def _originals(self):
        def repin(rows):
            return tuple((path, sha(original(path))) for path, _ in rows)

        for name in (
            "STREAM_INPUTS",
            "OWNED_INVENTORY_INPUTS",
            "AUTH_VENDOR_ORIGINAL_PREIMAGES",
            "VHD_ORIGINAL_INPUTS",
        ):
            self.patches[name] = repin(REAL[name])
        wanted = list(PARENT) + [LIFECYCLE]
        for name in self.patches:
            if name not in ("DEPENDENCIES", "VHD_DEPENDENCIES"):
                wanted += [path for path, _ in self.patches[name]]
        self.wanted = tuple(dict.fromkeys(wanted))
        self.originals = {path: original(path) for path in self.wanted}
        for path, data in self.originals.items():
            write(self.upstream / path, data)

    def build_sdk(self, base_paths):
        """53 supplier rows: 28 new leaves, 8 upstream-only and 17 projected ones."""
        self.new_rows = tuple("sdk/new%02d.hpp" % index for index in range(28))
        self.upstream_rows = tuple("sdk/upstream%d.hpp" % index for index in range(8))
        self.projected_rows = tuple(sorted(base_paths))[:17]
        rows = []
        for relative in self.new_rows + self.upstream_rows + self.projected_rows:
            data = ("supplier:" + relative).encode()
            write(self.repository / (REAL["SDK_SOURCE_PREFIX"] + relative), data)
            if relative in self.new_rows:
                pre = None
            elif relative in self.upstream_rows:
                pre = sha(original(relative))
                write(self.upstream / relative, original(relative))
            else:
                pre = sha(base_paths[relative])
            rows.append((relative, pre, sha(data), len(data)))
        self.sdk_rows = tuple(rows)
        module = SDK_MODULE.encode()
        write(self.repository / REAL["SDK_SOURCE_PATH"], module)
        self.patches["SDK_SOURCE_SHA256"] = sha(module)

    def build_inventory(self, base_paths):
        files = {path: (original(path), "100644") for path in self.wanted}
        for path in self.upstream_rows:
            files[path] = (original(path), "100644")
        for path in TEMPLATES:
            files[path] = (("template " + path + " @VERSION@").encode(), "100644")
        files["version"] = (b" 16.3.0 \nsecond line\n", "100644")
        files["vendor/duktape-src/project.yml"] = (
            original("vendor/duktape-src/project.yml"),
            "100644",
        )
        files["vendor/skipped.hpp.in"] = (b"@VERSION@", "100644")
        files[EXECUTABLE] = (b"#!/bin/sh\n", "100755")
        for path, target in LINKS.items():
            files[path] = (target.encode(), "120000")
        for relative, _, expected, size in REAL["VIRTUAL_HID_DRIVER_RESOURCES"]:
            files[relative] = (("resource " + relative).encode(), "100644")
        total = set(files) | set(base_paths) - {REAL["VHD_NATIVE_HEADER"]}
        for index in range(4532 - len(total)):
            files["filler/%02d/%04d" % (index % 40, index)] = (b"filler", "100644")
        self.files = files
        self.inventory_rows = [
            types.SimpleNamespace(path=path, mode=mode, git_oid="oid", sha256=sha(data))
            for path, (data, mode) in files.items()
        ]
        self.inventory_rows.append(
            types.SimpleNamespace(path="module", mode="160000", git_oid="oid", sha256="")
        )


WORLD = None


PATCHER = None


SCRATCH = None


PROJECTION = None


SDK_PROJECTION = None


def setUpModule():
    global WORLD, PATCHER, SCRATCH, PROJECTION, SDK_PROJECTION
    SCRATCH = tempfile.TemporaryDirectory()
    WORLD = World(Path(SCRATCH.name).resolve())
    sys.modules["owned_source_world"] = WORLD
    PATCHER = patch.multiple(SUBJECT, **WORLD.patches)
    PATCHER.start()
    # The canonical outputs only depend on the originals, so they size the rest.
    dependencies = SUBJECT.capture_dependencies(
        WORLD.repository, WORLD.deadline
    ) + SUBJECT.capture_vhd_dependencies(WORLD.repository, WORLD.deadline)
    base = dict(SUBJECT._assemble_vhd_outputs(WORLD.originals, dependencies, WORLD.deadline))
    WORLD.build_sdk(base)
    PATCHER.stop()
    PATCHER = patch.multiple(SUBJECT, **WORLD.patches)
    PATCHER.start()
    WORLD.build_inventory(base)
    PROJECTION = SUBJECT.prepare_owned_source(WORLD.repository, WORLD.upstream, WORLD.deadline)
    SDK_PROJECTION = SUBJECT.prepare_sdk_owned_source(
        WORLD.repository, WORLD.upstream, WORLD.deadline
    )


def refresh(path):
    """Rebuild the sealed projections after a shared file got a new identity."""
    global PROJECTION, SDK_PROJECTION
    PROJECTION = SUBJECT.prepare_owned_source(WORLD.repository, WORLD.upstream, WORLD.deadline)
    SDK_PROJECTION = SUBJECT.prepare_sdk_owned_source(
        WORLD.repository, WORLD.upstream, WORLD.deadline
    )


def tearDownModule():
    PATCHER.stop()
    sys.modules.pop("owned_source_world", None)
    SCRATCH.cleanup()


class Base(unittest.TestCase):
    def refused(self, code, message, operation):
        with self.assertRaises(SUBJECT.SourceRefusal) as caught:
            operation()
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        return caught.exception

    def scratch(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        return Path(temporary.name).resolve()

    def keep(self, path):
        """Restore one file of the shared world after the test."""
        data = path.read_bytes() if path.exists() else None
        mode = path.stat().st_mode & 0o777 if path.exists() else None

        def restore():
            path.unlink(missing_ok=True)
            if data is not None:
                write(path, data, mode)

        if path.exists() and path.is_relative_to(WORLD.base):
            if not path.is_relative_to(WORLD.base / "stage"):
                self.addCleanup(refresh, path)
        self.addCleanup(restore)
        return path
