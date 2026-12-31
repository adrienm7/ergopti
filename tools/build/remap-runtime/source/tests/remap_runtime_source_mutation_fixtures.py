# tools/build/remap-runtime/source/tests/remap_runtime_source_mutation_fixtures.py
"""Shared fixtures of the mutation tests: decision logic of the owned source projection over a synthetic pinned factory."""

import os
from pathlib import Path
import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import (
    BUILD_REL,
    CORE,
    CUS,
    DAEMON,
    DIAGNOSTICS_REL,
    LIFECYCLE,
    PARENT,
    PARENT_HEADERS,
    REAL,
    RECEIVER,
    RUNTIME_CPP,
    SRC,
    write,
)


def expected_auth_outputs():
    """The projection stated path by path from the documented composition order."""

    def data(path, *tags):
        return S.WORLD.originals[path] + "".join("|" + tag for tag in tags).encode()

    tx = "tx:dep:" + BUILD_REL + "/remap-runtime/remap_runtime_auth.hpp"
    expected = {path: data(path, "ns") for path in PARENT}
    expected.update(
        {
            RUNTIME_CPP: data(RUNTIME_CPP, "ns", "bind", "auth", "cur"),
            LIFECYCLE: data(LIFECYCLE, "ns", "auth", "cur"),
            CUS + "project.yml": data(CUS + "project.yml", "ns", "link"),
            CORE + "project.yml": data(CORE + "project.yml", "ns", "link", "idle-project"),
            (SRC + "/bin/cli/project.yml"): data((SRC + "/bin/cli/project.yml"), "ns", "link"),
            RECEIVER: data(RECEIVER, "ns", tx, "stream_receiver", "idle"),
            DAEMON: data(DAEMON, "ns", "oshut"),
        }
    )
    for path, _ in REAL["AUTH_VENDOR_ORIGINAL_PREIMAGES"]:
        if path != RECEIVER:
            expected[path] = data(path, tx)
    inputs = [path for path, _ in REAL["STREAM_INPUTS"]]
    monitor, _, socket_ops, server, operations, _, entry, client, cli = inputs
    expected[monitor] = data(monitor, "stream_monitor", "om")
    expected[socket_ops] = data(socket_ops, "stream_socket_ops")
    expected[server] = data(server, tx, "stream_server")
    expected[operations] = data(operations, "stream_operations")
    expected[entry] = data(entry, "stream_entry")
    expected[client] = data(client, tx, "stream_client")
    expected[cli] = data(cli, "stream_cli")
    for (path, _), tag in zip(REAL["OWNED_INVENTORY_INPUTS"], ("osm", "ohm", "oivq")):
        expected[path] = data(path, tag)

    def dependency(relative):
        return (S.WORLD.repository / relative).read_bytes()

    for path in PARENT_HEADERS:
        expected[path] = dependency((BUILD_REL + "/remap-runtime/") + Path(path).name) + b"|hdr"
    for name in ("remap_runtime_auth.hpp", "remap_runtime_auth_policy.hpp"):
        expected[(SRC + "/share/") + name] = dependency((BUILD_REL + "/remap-runtime/") + name)
    expected[(SRC + "/share/ergopti-owned-native-inventory.hpp")] = dependency(
        (BUILD_REL + "/remap-runtime/remap_runtime_inventory.hpp")
    )
    expected[(SRC + "/share/ergopti-owned-queue-fence.hpp")] = dependency(
        (BUILD_REL + "/remap-runtime/remap_runtime_queue_fence.hpp")
    )
    owned = {
        "hs274-stream-runtime.hpp": b"|orun",
        "hs274-stream-source.hpp": b"|osrc",
        "hs274-stream-baseline-probe.hpp": b"|oprobe",
        "hs274-raw-capture.hpp": b"|orec",
    }
    for name in REAL["STREAM_HEADERS"]:
        expected[(SRC + "/share/") + name] = dependency(
            (DIAGNOSTICS_REL + "/hs274/native/") + name
        ) + owned.get(name, b"")
    return expected


def stage(root, projection):
    """Materialise the full expected tree of one projection."""
    replacements = dict(projection.replacements)
    for path, (data, mode) in S.WORLD.files.items():
        if path in replacements:
            continue
        if mode == "120000":
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            os.symlink(data.decode(), root / path)
        else:
            write(root / path, data, 0o755 if mode == "100755" else 0o644)
    for path, data in replacements.items():
        write(root / path, data)
