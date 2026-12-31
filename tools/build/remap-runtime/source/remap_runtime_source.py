"""Prepare a detached fixed owned source projection; no writes or native authority."""

from dataclasses import dataclass, replace
import hashlib
import importlib.util
import os
from pathlib import Path
import stat
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

# The final successor freezes all of these concrete reviewed dependencies.
# An incomplete preparation must refuse; it never loads mutable author drafts.
DEPENDENCIES = (
    (
        rel("tools.build", "remap-runtime/remap_runtime_auth.hpp"),
        "f6b921d8ce74938463b6d28dc50bda457755da1602f62c9e52e8bba760604a75",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_auth_policy.hpp"),
        "ae249e28e16805ca8502d4f11eccbbab972394f1a776b120442f200593698ff6",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_auth_transport.py"),
        "47c8ef77a3e6262d87daf447554429f7e06df82630edbf05d37d814930682067",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_identity.hpp"),
        "c80131954487b83c4942611468c28a5d06524f35bcd1b95946ea94da851583c5",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_inventory.hpp"),
        "5a033ca40c506b654f62fd3e1a0b9eee7a74396c8fd68f2319aba38173e92515",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_parent.hpp"),
        "04bd8cc05fa0eeb104a45ace09743d83f7acb2fe61485a31551187d9f82e4d61",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_parent_policy.hpp"),
        "813a111b62a1b96d05fc084f9977ae4a7e0d532563dc2ccf09111a743f94cd49",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_patch.py"),
        "58b7d57ce76029cf50f05961973faa7f7f278ff0171ced27dd5ceb0da33b2536",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_producer.py"),
        "af762af70a07fe78e5102e8d221c2df7f1718d4b0c5cb3c4d766f2a77aae4b24",
    ),
    (
        rel("tools.build", "remap-runtime/remap_runtime_queue_fence.hpp"),
        "fd8893ef0b9f954a7fcabc7aadf29815874c9cc2695dd3157916e2cea3bd3c97",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-key-element.hpp"),
        "4b6ae1b95a8291b659ef51deb580db505af5bf4581fd0c55139bb12c07b6be8f",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-key-state.hpp"),
        "24fee2a46ce5c09147e70dbb93a2c1fab436a3331e66a2e2c406e23182668e33",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-keyboard-type-observation.hpp"),
        "80055d7c2fd98391291373d1c4cdff22e9d87ee836199463d3720b241e1bc5c5",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-observation-control.hpp"),
        "f04c8a83d219e738c9c6c0651fd20dea9615d94507679a21dc80b0e2a7f93e75",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-raw-capture.hpp"),
        "a9c196cd92941b34defe5958bc533ee6a3d03ae0c1a21a4a6cf151f4eb747cf8",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-ack.hpp"),
        "56546b08290982c089011c7785645e280536faa0d3a1bf3726d273e18160cd2e",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-baseline-client.hpp"),
        "6c27aea80ea3e1336c976b7eab4f4a1c488d186b327a34cbede5640494fa3ad0",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-baseline-pages.hpp"),
        "daa994eba30dc7f185e1d6829ce1254885bc409fc8cb2bece4780fa015e2358c",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-baseline-probe.hpp"),
        "909be52acbfa699fb6a99179296de23698f302e560ecf5e72024b4ba57924f7a",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-cli.hpp"),
        "70551af3a98e47a738976aa1b52df817f3340f7ac2d7d1839b5428502d95f414",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-clock.hpp"),
        "103f83fa0efcc78c523866a843afbc8734a4c09be19b917be76973ec2501239f",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-input.hpp"),
        "9f0fed97f839db09b178146ec05c169b7ac3b01ec3034a6ce7e408c04be4a0f5",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-inventory.hpp"),
        "06f1e4d585ae3f25acb6450ab13dd3d008d3ab70583f47d7f9a42cd140e84629",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-key-policy.hpp"),
        "37e68f4e75bda3a720d64e0d768f4689dd52cdc315429af88b94a259b6824c57",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-native-binding.hpp"),
        "ead9f3113c8c606e25dc6709483f14d1f452f82da0b23e0f4f946fe81f052220",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-native-boundary.hpp"),
        "2771835578c9df7a0a593b8cbc36f2d0e9598ae6d6df5ff07d40e9091cd16a9d",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-native-control.hpp"),
        "e8dc5925cd9a5cd2e46b727e1f2e9bccde189e2e0c77bb8c64dd0d70764802fb",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-native-fault.hpp"),
        "589f4c5492e9f60d0a8b13b6a90626ace79af4b7a6cb7ddef21e597c771cb0d8",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-protocol.hpp"),
        "e8c094404c52f4153b9200736459240e35636ee2d7e898637746d31f73d6707a",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-readiness.hpp"),
        "0e676e74055b32677f4e701b9a7aa9f01b44306347c279633a723787fcc21b0e",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-runtime.hpp"),
        "352674e69f7fdd8d8078f28893bf9da0766afa81fc6fa9e4ddac107c999b7e97",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-session.hpp"),
        "1ba5ba646ca7e0c04198b7065901a209b83b0782f8e0ffd6ac9898a9d1db7983",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274-stream-source.hpp"),
        "a0683d92cfd08b2695492b1f7a40d7b5689e7c524623794a54f712db6a28e09f",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274_raw_patch.py"),
        "1d2562d0c563c5ad0c657bbccfe55ee02d66b8219386c76f1c750ccf98914ce4",
    ),
    (
        rel("tools", "diagnostics/hs274/native/hs274_stream_patch.py"),
        "e82320890282a0c3fc7b76d08a3459ebda83f83eb89b76277c0481295dc588ec",
    ),
)
STREAM_HEADERS = (
    "hs274-stream-baseline-client.hpp",
    "hs274-keyboard-type-observation.hpp",
    "hs274-observation-control.hpp",
    "hs274-stream-cli.hpp",
    "hs274-key-state.hpp",
    "hs274-stream-readiness.hpp",
    "hs274-stream-baseline-probe.hpp",
    "hs274-stream-ack.hpp",
    "hs274-stream-source.hpp",
    "hs274-stream-baseline-pages.hpp",
    "hs274-stream-native-boundary.hpp",
    "hs274-stream-session.hpp",
    "hs274-stream-native-binding.hpp",
    "hs274-stream-clock.hpp",
    "hs274-stream-protocol.hpp",
    "hs274-stream-runtime.hpp",
    "hs274-stream-inventory.hpp",
    "hs274-raw-capture.hpp",
    "hs274-stream-key-policy.hpp",
    "hs274-key-element.hpp",
    "hs274-stream-input.hpp",
    "hs274-stream-native-control.hpp",
    "hs274-stream-native-fault.hpp",
)
STREAM_INPUTS = (
    (
        "src/share/hid_device_events_monitor.hpp",
        "3ae0e95865894b55016dd58ef8a61e5fc40875c2a39bc3a6e0bf8ea1d5460873",
    ),
    (
        "src/apps/CoreService/include/core_service/main/daemon.hpp",
        "192288ef32b69095f128cbc3f42c6d508b4639c0ef90eec960e650c42a32bd70",
    ),
    (
        "vendor/vendor/include/asio/detail/impl/socket_ops.ipp",
        "50ad71f4af2924c2bf0e951e63a8dacb795307d9bb38e0154c69069eae6a578e",
    ),
    (
        "vendor/vendor/include/pqrs/unix_domain_stream/server.hpp",
        "048b635d6e3563ebf643ec77acd1eadd90b0005b824b24e74768a71b19e6f568",
    ),
    (
        "src/share/types/operation_type.hpp",
        "5fa6f28a5abee73f97f7dffad9f459543c6d93ad8ead70f2bdea0462569e766b",
    ),
    (
        "src/apps/CoreService/include/core_service/daemon/receiver.hpp",
        "575c7122a9a2448b81637bbfb50925cd3ff07f0613fcc09abbf1143d19de766d",
    ),
    (
        "src/apps/CoreService/include/core_service/daemon/device_grabber_details/entry.hpp",
        "ebbdaecb186f668a1da143791cb2c86a405bb244ebb014205d73a8b9a691f512",
    ),
    (
        "src/share/core_service_daemon_client.hpp",
        "a56443dd59876bfc05be9b221db1313abd0682d64acd4b1d523910f3da551f33",
    ),
    (
        "src/bin/cli/src/main.cpp",
        "b4e2ed11067107c6097ea2ca37bbdd50ec146954eef95dc8340cd5a082be8a53",
    ),
)
OWNED_INVENTORY_INPUTS = (
    (
        "vendor/vendor/include/pqrs/osx/iokit_service_monitor.hpp",
        "be44570d9a122d48dfe76ff784188989a7c6c6aae708638ab21237594fbcaa44",
    ),
    (
        "vendor/vendor/include/pqrs/osx/iokit_hid_manager.hpp",
        "18249036caf2ccf25e21023fa929a49687f45d333a671c2aa337c12d44aabc6b",
    ),
    (
        "vendor/vendor/include/pqrs/osx/iokit_hid_device_events_monitor.hpp",
        "f0071627fb9a38747ae5a9ac911dc3251cb7c39f095719920b26622f0f193ff7",
    ),
)

AUTH_VENDOR_ORIGINAL_PREIMAGES = (
    (
        "vendor/vendor/include/pqrs/unix_domain_stream/impl/peer.hpp",
        "bfe02a077e4804c99b8fabb5364da1cce9faadb1613b571ff8a81375f40f475a",
    ),
    (
        "vendor/vendor/include/pqrs/unix_domain_stream/client.hpp",
        "d6120091e024aa29228fb83378ba94cbbf2778218d8d429a9311ea4150080a4d",
    ),
    (
        "vendor/vendor/include/pqrs/unix_domain_stream/server.hpp",
        "048b635d6e3563ebf643ec77acd1eadd90b0005b824b24e74768a71b19e6f568",
    ),
    (
        "vendor/vendor/include/pqrs/unix_domain_stream/impl/request_manager.hpp",
        "84d5c5606e5eb87e0da0d9e427ddc4720bb79b53e5f5bd8b35b04409770eb4ba",
    ),
    (
        "vendor/vendor/include/pqrs/unix_domain_stream/types.hpp",
        "061ec3512ec605f4d7d2ecf5113d1e47ba6ef3109754f3a2276842b5be679242",
    ),
    (
        "src/apps/CoreService/include/core_service/daemon/receiver.hpp",
        "575c7122a9a2448b81637bbfb50925cd3ff07f0613fcc09abbf1143d19de766d",
    ),
    (
        "src/apps/CoreService/include/core_service/daemon/console_user_id_changed_receiver.hpp",
        "9bdd743310a881c948fc0f57e1d1b55e68654b55f64f7a2e085586520529a75e",
    ),
    (
        "src/apps/ConsoleUserServer/include/console_user_server/receiver.hpp",
        "07f57a8a1073551344cb555bf342e1b51fc861d6cce7e9f26b87eba01597f28a",
    ),
    (
        "src/apps/ConsoleUserServer/include/console_user_server/console_user_id_changed_client.hpp",
        "e58eac3f9f8a39c6e56ef22c8ac5f83c066bdfb96e6325d2ba71586b90ee4b74",
    ),
    (
        "src/share/core_service_daemon_client.hpp",
        "a56443dd59876bfc05be9b221db1313abd0682d64acd4b1d523910f3da551f33",
    ),
    (
        "src/share/console_user_server_client.hpp",
        "13ce02c4f966bf647b62b020834326a903064b25469d52a8e9a9ef79472cefc6",
    ),
)


class SourceRefusal(RuntimeError):
    def __init__(self, code, message):
        self.code = code
        super().__init__(message)


def require(condition, code, message):
    if not condition:
        raise SourceRefusal(code, message)


def deadline(value):
    require(
        type(value) in (int, float) and 0 < value < 10**20 and time.monotonic() < value,
        "deadline",
        "The original absolute source deadline expired",
    )


def identity(info):
    return (
        info.st_dev,
        info.st_ino,
        info.st_uid,
        info.st_mode,
        info.st_nlink,
        info.st_size,
        info.st_mtime_ns,
        info.st_ctime_ns,
    )


def root_identity(root):
    try:
        require(
            isinstance(root, Path) and root.is_absolute() and root.resolve(strict=True) == root,
            "unsafe_path",
            "Source root redirects or is relative",
        )
        info = root.lstat()
        require(
            stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid(),
            "unsafe_path",
            "Source root is not an owned directory",
        )
    except OSError as error:
        raise SourceRefusal("unsafe_path", "Actual source root is unavailable") from error
    return (info.st_dev, info.st_ino, info.st_uid, info.st_mode)


@dataclass(frozen=True, slots=True)
class SealedInput:
    path: str
    identity: tuple
    data: bytes


@dataclass(frozen=True, slots=True)
class PreparedSource:
    repository: Path
    repository_identity: tuple
    upstream: Path
    upstream_identity: tuple
    pins: tuple
    inventory: tuple
    source_inputs: tuple[SealedInput, ...]
    dependencies: tuple[SealedInput, ...]
    replacements: tuple[tuple[str, bytes], ...]
    sdk_dependencies: tuple[SealedInput, ...] = ()
    sdk_originals: tuple[SealedInput, ...] = ()


def read_input(root, relative, limit, absolute_deadline):
    deadline(absolute_deadline)
    require(
        type(relative) is str
        and relative
        and str(Path(relative)) == relative
        and not Path(relative).is_absolute()
        and ".." not in Path(relative).parts,
        "unsafe_path",
        "Relative source path expands or aliases its owner",
    )
    path = root / relative
    try:
        before = path.lstat()
        require(
            path.resolve(strict=True) == path and path.parent.resolve(strict=True) == path.parent,
            "unsafe_path",
            "Source input redirects",
        )
        require(
            stat.S_ISREG(before.st_mode) and before.st_nlink == 1 and before.st_uid == os.getuid(),
            "unsafe_path",
            "Source input is not an ordinary singly linked owned file",
        )
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as stream:
            opened = os.fstat(stream.fileno())
            require(
                identity(opened) == identity(before) and opened.st_size <= limit,
                "source_changed",
                "Retained source descriptor differs or exceeds its bound",
            )
            data = stream.read(limit + 1)
            final = os.fstat(stream.fileno())
            after = path.lstat()
            require(
                len(data) == opened.st_size
                and identity(opened) == identity(final) == identity(after)
                and path.resolve(strict=True) == path,
                "source_changed",
                "Source descriptor or selected path changed during read",
            )
    except OSError as error:
        raise SourceRefusal("unsafe_path", "Actual source input is unavailable") from error
    deadline(absolute_deadline)
    return SealedInput(relative, identity(opened), data)


def load_fixed(name, input_file):
    # Execute exactly the retained verified bytes, not a second path read.
    spec = importlib.util.spec_from_loader(name, loader=None)
    module = importlib.util.module_from_spec(spec)
    module.__file__ = input_file.path
    sys.modules[name] = module
    exec(compile(input_file.data, input_file.path, "exec"), module.__dict__)
    return module


def capture_dependencies(repository, absolute_deadline):
    require(
        type(DEPENDENCIES) is tuple
        and len(DEPENDENCIES) == 35
        and tuple(path for path, _ in DEPENDENCIES)
        == tuple(
            sorted(
                (
                    rel("tools.build", "remap-runtime/remap_runtime_patch.py"),
                    rel("tools.build", "remap-runtime/remap_runtime_producer.py"),
                    rel("tools.build", "remap-runtime/remap_runtime_queue_fence.hpp"),
                    rel("tools.build", "remap-runtime/remap_runtime_auth_transport.py"),
                    rel("tools", "diagnostics/hs274/native/hs274_raw_patch.py"),
                    rel("tools", "diagnostics/hs274/native/hs274_stream_patch.py"),
                    rel("tools.build", "remap-runtime/remap_runtime_parent.hpp"),
                    rel("tools.build", "remap-runtime/remap_runtime_identity.hpp"),
                    rel("tools.build", "remap-runtime/remap_runtime_inventory.hpp"),
                    rel("tools.build", "remap-runtime/remap_runtime_parent_policy.hpp"),
                    rel("tools.build", "remap-runtime/remap_runtime_auth.hpp"),
                    rel("tools.build", "remap-runtime/remap_runtime_auth_policy.hpp"),
                )
                + tuple(rel("tools", "diagnostics/hs274/native/") + name for name in STREAM_HEADERS)
            )
        ),
        "dependency_unreleased",
        "Actual reviewed parent/auth composition is incomplete",
    )
    rows = []
    for relative, expected in DEPENDENCIES:
        row = read_input(repository, relative, 8 * 1024 * 1024, absolute_deadline)
        require(
            hashlib.sha256(row.data).hexdigest() == expected,
            "dependency_changed",
            "Actual fixed executable source dependency changed",
        )
        rows.append(row)
    return tuple(rows)


def _assemble_outputs(originals, dependencies, absolute_deadline):
    """Recompute fixed pure source bytes; caller replacement metadata is never authority."""
    require(
        tuple((row.path, hashlib.sha256(row.data).hexdigest()) for row in dependencies)
        == DEPENDENCIES,
        "dependency_changed",
        "Retained dependency inventory differs from the closed factory",
    )
    by_path = {row.path: row for row in dependencies}
    provider = load_fixed(
        "fixed_owned_source_provider",
        by_path[rel("tools.build", "remap-runtime/remap_runtime_patch.py")],
    )
    load_fixed(
        "hs274_raw_patch", by_path[rel("tools", "diagnostics/hs274/native/hs274_raw_patch.py")]
    )
    producer = load_fixed(
        "fixed_owned_producer",
        by_path[rel("tools.build", "remap-runtime/remap_runtime_producer.py")],
    )
    stream = load_fixed(
        "fixed_owned_source_stream",
        by_path[rel("tools", "diagnostics/hs274/native/hs274_stream_patch.py")],
    )
    transport = load_fixed(
        "fixed_owned_source_transport",
        by_path[rel("tools.build", "remap-runtime/remap_runtime_auth_transport.py")],
    )
    wanted = dict(provider.PARENT_PREIMAGES)
    wanted[provider.PARENT_LIFECYCLE_PREIMAGE[0]] = provider.PARENT_LIFECYCLE_PREIMAGE[1]
    for path, expected in AUTH_VENDOR_ORIGINAL_PREIMAGES:
        require(
            path not in wanted or wanted[path] == expected,
            "preimage",
            "Source scopes disagree on genuine bytes",
        )
        wanted[path] = expected
    for path, expected in (*STREAM_INPUTS, *OWNED_INVENTORY_INPUTS):
        require(
            path not in wanted or wanted[path] == expected,
            "preimage",
            "Stream original overlaps disagree",
        )
        wanted[path] = expected
    require(set(originals) == set(wanted), "inventory", "Original source inventory differs")
    for path, expected in wanted.items():
        require(
            type(originals[path]) is bytes
            and hashlib.sha256(originals[path]).hexdigest() == expected,
            "preimage",
            "Retained actual upstream byte preimage differs",
        )
    parent_inputs = {
        path: originals[path]
        for path, _ in (*provider.PARENT_PREIMAGES, provider.PARENT_LIFECYCLE_PREIMAGE)
    }
    headers = {
        path: by_path[rel("tools.build", "remap-runtime/") + Path(path).name].data
        for path, _ in provider.PARENT_HEADER_PREIMAGES
    }
    prepared = provider.assemble_parent_lifecycle_namespace(
        parent_inputs, headers, absolute_deadline
    )
    prepared["src/apps/ConsoleUserServer/src/runtime.cpp"] = provider.assemble_auth_runtime_binding(
        prepared["src/apps/ConsoleUserServer/src/runtime.cpp"], absolute_deadline
    )
    prepared.update(
        provider.assemble_authenticated_framework_retirement(
            {path: prepared[path] for path, _ in provider.AUTH_FRAMEWORK_PREIMAGES},
            absolute_deadline,
        )
    )
    prepared.update(
        provider.assemble_current_framework_retirement(
            {path: prepared[path] for path, _ in provider.AUTH_CLEANUP_TRANSPORT_PREIMAGES},
            absolute_deadline,
        )
    )
    vendor_inputs = {
        path: prepared.get(path, originals[path]) for path, _ in AUTH_VENDOR_ORIGINAL_PREIMAGES
    }
    prepared.update(
        transport.assemble_owned_auth_transport(
            vendor_inputs,
            by_path[rel("tools.build", "remap-runtime/remap_runtime_auth.hpp")].data,
            absolute_deadline,
        )
    )
    prepared.update(
        provider.assemble_auth_link_dependencies(
            {path: prepared[path] for path, _ in provider.AUTH_RECIPE_PREIMAGES},
            absolute_deadline,
        )
    )
    prepared["src/share/remap_runtime_auth.hpp"] = by_path[
        rel("tools.build", "remap-runtime/remap_runtime_auth.hpp")
    ].data
    prepared["src/share/remap_runtime_auth_policy.hpp"] = by_path[
        rel("tools.build", "remap-runtime/remap_runtime_auth_policy.hpp")
    ].data
    functions = (
        lambda source: producer.owned_stream_monitor(stream.stream_monitor(source)),
        producer.owned_stream_shutdown,
        stream.stream_socket_ops,
        stream.stream_server,
        stream.stream_operations,
        lambda source: producer.owned_idle_receiver(stream.stream_receiver(source)),
        stream.stream_entry,
        stream.stream_client,
        stream.stream_cli,
    )
    for (path, _), transform in zip(STREAM_INPUTS, functions, strict=True):
        deadline(absolute_deadline)
        prepared[path] = transform(prepared.get(path, originals[path]).decode("utf-8")).encode(
            "utf-8"
        )
    idle_core_project = "src/apps/CoreService/project.yml"
    prepared[idle_core_project] = producer.owned_idle_core_project(
        prepared[idle_core_project].decode("utf-8")
    ).encode("utf-8")
    for (path, _), transform in zip(
        OWNED_INVENTORY_INPUTS,
        (
            producer.owned_inventory_service_monitor,
            producer.owned_inventory_hid_manager,
            producer.owned_input_values_queue_acquisition,
        ),
        strict=True,
    ):
        deadline(absolute_deadline)
        prepared[path] = transform(originals[path].decode("utf-8")).encode("utf-8")
    prepared["src/share/ergopti-owned-native-inventory.hpp"] = by_path[
        rel("tools.build", "remap-runtime/remap_runtime_inventory.hpp")
    ].data
    prepared["src/share/ergopti-owned-queue-fence.hpp"] = by_path[
        rel("tools.build", "remap-runtime/remap_runtime_queue_fence.hpp")
    ].data
    for name in STREAM_HEADERS:
        path = "src/share/" + name
        source = by_path[rel("tools", "diagnostics/hs274/native/") + name].data
        owned_projection = {
            "hs274-stream-runtime.hpp": producer.owned_stream_runtime,
            "hs274-stream-source.hpp": producer.owned_inventory_source,
            "hs274-stream-baseline-probe.hpp": producer.owned_stream_baseline_probe,
            "hs274-raw-capture.hpp": producer.owned_stream_record,
        }.get(name)
        prepared[path] = (
            owned_projection(source.decode("utf-8")).encode("utf-8")
            if owned_projection is not None
            else source
        )
    expected_outputs = (
        set(wanted)
        | set(headers)
        | {
            "src/share/remap_runtime_auth.hpp",
            "src/share/remap_runtime_auth_policy.hpp",
        }
        | {"src/share/" + name for name in STREAM_HEADERS}
        | {
            "src/share/ergopti-owned-native-inventory.hpp",
            "src/share/ergopti-owned-queue-fence.hpp",
        }
    )
    require(
        set(prepared) == expected_outputs
        and len(prepared) == 62
        and all(type(data) is bytes for data in prepared.values()),
        "inventory",
        "Complete actual owned output inventory differs from the fixed original 61 leaves plus one queue fence",
    )
    deadline(absolute_deadline)
    return tuple(sorted(prepared.items()))


# The retained official-broker prerequisite is a following, separately closed
# projection. The original 32-input/57-output auth renderer remains intact.
VHD_DEPENDENCIES = (
    (
        rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd.hpp"),
        "7ee00c0419f08e3930fa0a1e58b84bf9af808f26458074ee6e3fd0bc354cd91b",
    ),
    (
        rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd_transport.py"),
        "109dd254c01a0ae649b8a52b651ada507aaf51ba0500137ce090dbc1805a753a",
    ),
)
VHD_ORIGINAL_INPUTS = (
    (
        "src/apps/CoreService/include/core_service/daemon/device_grabber.hpp",
        "9aa96f3ce8e2cc8c07a08f4c0d4630d6a70f82d7959030289b7b0e21c6e7a43a",
    ),
    (
        "vendor/Karabiner-DriverKit-VirtualHIDDevice/include/pqrs/karabiner/driverkit/virtual_hid_device_service/client.hpp",
        "0e590ff9f652a92dd40fb9c47dd0d61e98f4eb14f0983918a29b223f9c27a8c7",
    ),
)
VHD_NATIVE_HEADER = "src/share/remap_runtime_vhd.hpp"


def capture_vhd_dependencies(repository, absolute_deadline):
    require(
        type(VHD_DEPENDENCIES) is tuple
        and tuple(path for path, _ in VHD_DEPENDENCIES)
        == (
            rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd.hpp"),
            rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd_transport.py"),
        ),
        "dependency_unreleased",
        "Official broker dependency scope differs",
    )
    rows = []
    for relative, expected in VHD_DEPENDENCIES:
        row = read_input(repository, relative, 8 * 1024 * 1024, absolute_deadline)
        require(
            hashlib.sha256(row.data).hexdigest() == expected,
            "dependency_changed",
            "Actual official broker source dependency changed",
        )
        rows.append(row)
    return tuple(rows)


def _assemble_vhd_outputs(originals, dependencies, absolute_deadline):
    require(
        type(originals) is dict
        and type(dependencies) is tuple
        and tuple((row.path, hashlib.sha256(row.data).hexdigest()) for row in dependencies)
        == DEPENDENCIES + VHD_DEPENDENCIES,
        "dependency_changed",
        "Complete official broker source inventory differs",
    )
    base_originals = dict(originals)
    for path, expected in VHD_ORIGINAL_INPUTS:
        require(
            path in base_originals
            and type(base_originals[path]) is bytes
            and hashlib.sha256(base_originals[path]).hexdigest() == expected,
            "preimage",
            "Actual official broker caller preimage differs",
        )
        del base_originals[path]
    base = dict(_assemble_outputs(base_originals, dependencies[:35], absolute_deadline))
    require(len(base) == 62, "inventory", "Original auth projection scope differs")
    by_path = {row.path: row for row in dependencies}
    transport = load_fixed(
        "fixed_official_vhd_source_transport",
        by_path[rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd_transport.py")],
    )
    require(
        tuple(path for path, _ in transport.PREIMAGES)
        == (
            "vendor/vendor/include/pqrs/unix_domain_stream/client.hpp",
            "vendor/vendor/include/pqrs/unix_domain_stream/impl/peer.hpp",
            "vendor/vendor/include/pqrs/unix_domain_stream/impl/request_manager.hpp",
            *tuple(path for path, _ in VHD_ORIGINAL_INPUTS),
        ),
        "inventory",
        "Official broker following projection scope differs",
    )
    selected = {
        path: base[path] if path in base else originals[path] for path, _ in transport.PREIMAGES
    }
    changed = transport.assemble_vhd_transport(
        selected,
        by_path[rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd.hpp")].data,
        absolute_deadline,
    )
    require(
        set(changed) == set(selected),
        "inventory",
        "Official broker output scope differs",
    )
    old_unchanged = {path: data for path, data in base.items() if path not in changed}
    require(len(old_unchanged) == 59, "inventory", "Original auth conserved scope differs")
    base.update(changed)
    grabber = "src/apps/CoreService/include/core_service/daemon/device_grabber.hpp"
    producer = load_fixed(
        "fixed_owned_inventory_producer",
        by_path[rel("tools.build", "remap-runtime/remap_runtime_producer.py")],
    )
    base[grabber] = producer.owned_inventory_grabber(base[grabber].decode("utf-8")).encode("utf-8")
    require(
        VHD_NATIVE_HEADER not in base,
        "inventory",
        "Official broker header already owned",
    )
    base[VHD_NATIVE_HEADER] = by_path[
        rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd.hpp")
    ].data
    require(
        len(base) == 65 and all(base[path] == data for path, data in old_unchanged.items()),
        "inventory",
        "Complete following projection or conserved auth bytes differ",
    )
    return tuple(sorted(base.items()))


def prepare_owned_source(repository, upstream, absolute_deadline):
    """Return immutable exact changes only after all real pins/preimages revalidate."""
    deadline(absolute_deadline)
    repository, upstream = Path(repository), Path(upstream)
    repo_id, source_id = root_identity(repository), root_identity(upstream)
    dependencies = capture_dependencies(repository, absolute_deadline) + capture_vhd_dependencies(
        repository, absolute_deadline
    )
    by_path = {row.path: row for row in dependencies}
    provider = load_fixed(
        "fixed_owned_source_provider",
        by_path[rel("tools.build", "remap-runtime/remap_runtime_patch.py")],
    )
    inventory = tuple(
        (row.path, row.mode, row.git_oid, row.sha256)
        for row in provider._inventory(upstream, Path(), provider.UPSTREAM, absolute_deadline)
    )
    wanted = dict(provider.PARENT_PREIMAGES)
    wanted[provider.PARENT_LIFECYCLE_PREIMAGE[0]] = provider.PARENT_LIFECYCLE_PREIMAGE[1]
    for path, expected in AUTH_VENDOR_ORIGINAL_PREIMAGES:
        require(
            path not in wanted or wanted[path] == expected,
            "preimage",
            "Source scopes disagree on genuine bytes",
        )
        wanted[path] = expected
    for path, expected in (*STREAM_INPUTS, *OWNED_INVENTORY_INPUTS):
        require(
            path not in wanted or wanted[path] == expected,
            "preimage",
            "Stream original overlaps disagree",
        )
        wanted[path] = expected
    for path, expected in VHD_ORIGINAL_INPUTS:
        require(path not in wanted, "inventory", "Official broker original scope overlaps")
        wanted[path] = expected
    original_rows = []
    for path, expected in wanted.items():
        row = read_input(upstream, path, provider.MAX_SOURCE_BYTES, absolute_deadline)
        require(
            hashlib.sha256(row.data).hexdigest() == expected,
            "preimage",
            "Genuine upstream preimage drifted",
        )
        original_rows.append(row)
    originals = {row.path: row.data for row in original_rows}
    replacements = _assemble_vhd_outputs(originals, dependencies, absolute_deadline)
    for path, _ in replacements:
        if path not in wanted:
            require(
                not (upstream / path).exists() and not (upstream / path).is_symlink(),
                "inventory",
                "Generated source header already exists",
            )
    projection = PreparedSource(
        repository,
        repo_id,
        upstream,
        source_id,
        (("upstream", provider.UPSTREAM), ("cpm", provider.CPM), ("vhd", provider.VHD)),
        inventory,
        tuple(original_rows),
        dependencies,
        replacements,
    )
    revalidate_owned_source(projection, absolute_deadline)
    return projection


SDK_SOURCE_PATH = rel("tools.build", "core_sdk/sdk_source.py")
SDK_SOURCE_SHA256 = "54ab2ce2b532eb620ed06885523de904a6af820355814e9057f0c70badab59a9"
SDK_SOURCE_PREFIX = rel("tools.build", "core_sdk/source/")


def capture_sdk_dependencies(repository, absolute_deadline):
    """Capture the single pure supplier and all 53 fixed ordinary input leaves."""
    module = read_input(repository, SDK_SOURCE_PATH, 8 * 1024 * 1024, absolute_deadline)
    require(
        hashlib.sha256(module.data).hexdigest() == SDK_SOURCE_SHA256,
        "dependency_changed",
        "Fixed SDK source supplier changed",
    )
    provider = load_fixed("fixed_owned_sdk_source_supplier", module)
    require(
        type(provider.ROWS) is tuple
        and len(provider.ROWS) == 53
        and len({row[0] for row in provider.ROWS}) == 53,
        "inventory",
        "Fixed SDK source roster differs",
    )
    rows = [module]
    for relative, _, expected, size in provider.ROWS:
        row = read_input(
            repository, SDK_SOURCE_PREFIX + relative, 8 * 1024 * 1024, absolute_deadline
        )
        require(
            len(row.data) == size and hashlib.sha256(row.data).hexdigest() == expected,
            "dependency_changed",
            "Fixed SDK input changed",
        )
        rows.append(row)
    require(
        _staged_inventory(Path(repository) / SDK_SOURCE_PREFIX, absolute_deadline)
        == {row[0] for row in provider.ROWS},
        "inventory",
        "SDK supplier contains missing or extra source leaves",
    )
    return tuple(rows)


def _compose_sdk_outputs(projection, absolute_deadline):
    """Retain native-source preimages and compose through the one pure supplier."""
    require(
        type(projection.sdk_dependencies) is tuple
        and type(projection.sdk_originals) is tuple
        and capture_sdk_dependencies(projection.repository, absolute_deadline)
        == projection.sdk_dependencies,
        "dependency_changed",
        "Retained SDK supplier inputs differ",
    )
    provider = load_fixed("fixed_owned_sdk_projection", projection.sdk_dependencies[0])
    base = _assemble_vhd_outputs(
        {row.path: row.data for row in projection.source_inputs},
        projection.dependencies,
        absolute_deadline,
    )
    base_projection = replace(projection, replacements=base, sdk_dependencies=(), sdk_originals=())
    expected = _staged_expectations(base_projection, absolute_deadline)
    outputs = dict(base)
    originals = {row.path: row for row in projection.sdk_originals}
    wanted_originals = {
        relative
        for relative, pre, _, _ in provider.ROWS
        if pre is not None and relative not in outputs
    }
    require(
        len(originals) == len(projection.sdk_originals) and set(originals) == wanted_originals,
        "inventory",
        "SDK original input scope differs",
    )
    current = {}
    for relative, pre, _, _ in provider.ROWS:
        if pre is None:
            require(
                relative not in expected
                and not (projection.upstream / relative).exists()
                and not (projection.upstream / relative).is_symlink(),
                "inventory",
                "New SDK source already exists",
            )
            continue
        require(
            relative in expected
            and expected[relative][0] != "120000"
            and expected[relative][1] == pre,
            "preimage",
            "SDK preimage is not the genuine canonical source",
        )
        if relative in outputs:
            data = outputs[relative]
        else:
            retained = originals[relative]
            require(
                read_input(projection.upstream, relative, 8 * 1024 * 1024, absolute_deadline)
                == retained,
                "source_changed",
                "Retained SDK native input changed",
            )
            data = retained.data
        require(hashlib.sha256(data).hexdigest() == pre, "preimage", "SDK original bytes differ")
        current[relative] = data
    inputs = {
        row.path.removeprefix(SDK_SOURCE_PREFIX): row.data
        for row in projection.sdk_dependencies[1:]
    }
    try:
        return provider.compose(outputs, current, inputs)
    except ValueError as error:
        raise SourceRefusal("source_changed", "Fixed SDK source composition refused") from error


def prepare_sdk_owned_source(repository, upstream, absolute_deadline):
    """Issue an SDK projection before staging; never adopt a detached SDK image."""
    canonical = prepare_owned_source(repository, upstream, absolute_deadline)
    dependencies = capture_sdk_dependencies(canonical.repository, absolute_deadline)
    provider = load_fixed("fixed_owned_sdk_preparation", dependencies[0])
    base = dict(canonical.replacements)
    original_rows = tuple(
        read_input(canonical.upstream, relative, 8 * 1024 * 1024, absolute_deadline)
        for relative, pre, _, _ in provider.ROWS
        if pre is not None and relative not in base
    )
    pending = replace(canonical, sdk_dependencies=dependencies, sdk_originals=original_rows)
    projection = replace(pending, replacements=_compose_sdk_outputs(pending, absolute_deadline))
    revalidate_owned_source(projection, absolute_deadline)
    return projection


def revalidate_owned_source(projection, absolute_deadline):
    """Recheck exact descriptor incarnations and full Git inventory before staging."""
    require(
        type(projection) is PreparedSource,
        "source_changed",
        "Projection is not the actual immutable source type",
    )
    deadline(absolute_deadline)
    require(
        root_identity(projection.repository) == projection.repository_identity
        and root_identity(projection.upstream) == projection.upstream_identity,
        "source_changed",
        "Actual source/dependency owner changed",
    )
    for root, rows in (
        (projection.repository, projection.dependencies),
        (projection.upstream, projection.source_inputs),
    ):
        for old in rows:
            require(
                read_input(root, old.path, 8 * 1024 * 1024, absolute_deadline) == old,
                "source_changed",
                "Retained source input changed before publication",
            )
    require(
        capture_dependencies(projection.repository, absolute_deadline)
        + capture_vhd_dependencies(projection.repository, absolute_deadline)
        == projection.dependencies,
        "dependency_changed",
        "Retained executable dependencies differ from the closed factory",
    )
    provider_row = next(
        row
        for row in projection.dependencies
        if row.path == rel("tools.build", "remap-runtime/remap_runtime_patch.py")
    )
    provider = load_fixed("fixed_owned_source_revalidation_provider", provider_row)
    require(
        tuple(
            (row.path, row.mode, row.git_oid, row.sha256)
            for row in provider._inventory(
                projection.upstream, Path(), provider.UPSTREAM, absolute_deadline
            )
        )
        == projection.inventory,
        "inventory",
        "Complete pinned source changed before publication",
    )
    require(
        projection.pins
        == (
            ("upstream", provider.UPSTREAM),
            ("cpm", provider.CPM),
            ("vhd", provider.VHD),
        ),
        "pin",
        "Retained source projection pins differ",
    )
    require(
        type(projection.sdk_dependencies) is tuple and type(projection.sdk_originals) is tuple,
        "source_changed",
        "SDK input descriptor types differ",
    )
    require(
        bool(projection.sdk_dependencies) or not projection.sdk_originals,
        "inventory",
        "SDK originals have no fixed supplier owner",
    )
    require(
        (
            _compose_sdk_outputs(projection, absolute_deadline)
            if projection.sdk_dependencies
            else _assemble_vhd_outputs(
                {row.path: row.data for row in projection.source_inputs},
                projection.dependencies,
                absolute_deadline,
            )
        )
        == projection.replacements,
        "source_changed",
        "Caller replacement bytes differ from the actual fixed source generator",
    )
    deadline(absolute_deadline)


@dataclass(frozen=True, slots=True)
class SealedLink:
    path: str
    identity: tuple
    data: bytes


@dataclass(frozen=True, slots=True)
class StagedSource:
    """Retain the actual full staged tree; no native/signing/activation authority."""

    projection: PreparedSource
    root: Path
    root_identity: tuple
    files: tuple[SealedInput, ...]
    links: tuple[SealedLink, ...]


def _staged_expectations(projection, absolute_deadline=None):
    if projection.sdk_dependencies:
        deadline(absolute_deadline)
        base = _assemble_vhd_outputs(
            {row.path: row.data for row in projection.source_inputs},
            projection.dependencies,
            absolute_deadline,
        )
        canonical = replace(projection, replacements=base, sdk_dependencies=(), sdk_originals=())
        rows = _staged_expectations(canonical, absolute_deadline)
        require(len(projection.replacements) == 101, "inventory", "SDK replacement scope differs")
        for relative, data in projection.replacements:
            rows[relative] = (
                rows.get(relative, ("100644", ""))[0],
                hashlib.sha256(data).hexdigest(),
            )
        require(len(rows) == 4561, "inventory", "Complete genuine SDK source inventory differs")
        return rows
    rows = {
        path: (mode, digest) for path, mode, _, digest in projection.inventory if mode != "160000"
    }
    for path, data in projection.replacements:
        if path == VHD_NATIVE_HEADER:
            continue
        rows[path] = (
            rows.get(path, ("100644", ""))[0],
            hashlib.sha256(data).hexdigest(),
        )
    require(len(rows) == 4532, "inventory", "Actual full staged source inventory differs")
    header = next(
        (
            row
            for row in projection.dependencies
            if row.path == rel("tools.build", "remap-runtime/virtual-device/remap_runtime_vhd.hpp")
        ),
        None,
    )
    require(
        header is not None
        and dict(projection.replacements).get(VHD_NATIVE_HEADER) == header.data
        and VHD_NATIVE_HEADER not in rows,
        "inventory",
        "Actual official broker header ownership differs",
    )
    rows[VHD_NATIVE_HEADER] = ("100644", hashlib.sha256(header.data).hexdigest())
    require(
        len(rows) == 4533,
        "inventory",
        "Actual official broker full staged source inventory differs",
    )
    return rows


def _staged_link(root, relative, absolute_deadline):
    deadline(absolute_deadline)
    path = root / relative
    try:
        require(
            path.parent.resolve(strict=True) == path.parent,
            "unsafe_path",
            "Source link ancestor redirects",
        )
        before = path.lstat()
        require(
            stat.S_ISLNK(before.st_mode) and before.st_uid == os.getuid() and before.st_nlink == 1,
            "unsafe_path",
            "Actual source link is not singly linked and owned",
        )
        data = os.fsencode(os.readlink(path))
        after = path.lstat()
        require(
            identity(before) == identity(after)
            and len(data) <= 4096
            and os.fsencode(os.readlink(path)) == data,
            "source_changed",
            "Actual staged link changed during observation",
        )
    except OSError as error:
        raise SourceRefusal("unsafe_path", "Actual staged source link is unavailable") from error
    deadline(absolute_deadline)
    return SealedLink(relative, identity(before), data)


def _staged_inventory(root, absolute_deadline, output_directories=()):
    leaves = set()
    pending = [root]
    while pending:
        deadline(absolute_deadline)
        directory = pending.pop()
        try:
            require(
                directory.resolve(strict=True) == directory,
                "unsafe_path",
                "Staged directory redirects",
            )
            with os.scandir(directory) as entries:
                for entry in entries:
                    deadline(absolute_deadline)
                    info = entry.stat(follow_symlinks=False)
                    require(
                        info.st_uid == os.getuid(),
                        "unsafe_path",
                        "Staged source belongs to another owner",
                    )
                    path = Path(entry.path)
                    if stat.S_ISDIR(info.st_mode):
                        if str(path.relative_to(root)) not in output_directories:
                            pending.append(path)
                    else:
                        leaves.add(str(path.relative_to(root)))
        except OSError as error:
            raise SourceRefusal("unsafe_path", "Actual staged tree is unavailable") from error
    return leaves


def validate_staged_source(projection, staging_root, absolute_deadline):
    """Validate actual complete pinned materialization before version generation."""
    revalidate_owned_source(projection, absolute_deadline)
    root = Path(staging_root)
    root_id = root_identity(root)
    require(
        root != projection.upstream and not root.is_relative_to(projection.upstream),
        "unsafe_path",
        "Staging must preserve the separate pristine upstream",
    )
    expected = _staged_expectations(projection, absolute_deadline)
    require(
        _staged_inventory(root, absolute_deadline) == set(expected),
        "inventory",
        "Staged tree contains missing or extra leaves",
    )
    files, links = [], []
    for path, (mode, wanted) in sorted(expected.items()):
        if mode == "120000":
            row = _staged_link(root, path, absolute_deadline)
            links.append(row)
        else:
            require(mode in ("100644", "100755"), "inventory", "Unknown staged source mode")
            row = read_input(root, path, 8 * 1024 * 1024, absolute_deadline)
            require(
                bool(row.identity[3] & 0o111) == (mode == "100755"),
                "source_changed",
                "Actual executable source mode differs",
            )
            files.append(row)
        require(
            hashlib.sha256(row.data).hexdigest() == wanted,
            "source_changed",
            "Actual full staged source bytes differ",
        )
    image = StagedSource(projection, root, root_id, tuple(files), tuple(links))
    current_staged_source(image, absolute_deadline)
    return image


def current_staged_source(image, absolute_deadline):
    """Recheck every retained staged physical leaf; generated output needs its owner."""
    require(
        type(image) is StagedSource,
        "source_changed",
        "Actual staged image type differs",
    )
    revalidate_owned_source(image.projection, absolute_deadline)
    require(
        root_identity(image.root) == image.root_identity,
        "source_changed",
        "Actual staged source root changed",
    )
    expected = _staged_expectations(image.projection, absolute_deadline)
    require(
        len(image.files) == (4557 if image.projection.sdk_dependencies else 4529)
        and len(image.links) == 4
        and {row.path for row in image.files}
        == {path for path, (mode, _) in expected.items() if mode != "120000"}
        and {row.path for row in image.links}
        == {path for path, (mode, _) in expected.items() if mode == "120000"},
        "inventory",
        "Caller staged image inventory differs from genuine source",
    )
    for old in image.files:
        wanted = expected[old.path]
        require(
            hashlib.sha256(old.data).hexdigest() == wanted[1]
            and bool(old.identity[3] & 0o111) == (wanted[0] == "100755")
            and read_input(image.root, old.path, 8 * 1024 * 1024, absolute_deadline) == old,
            "source_changed",
            "Retained staged descriptor or source bytes changed",
        )
    for old in image.links:
        require(
            hashlib.sha256(old.data).hexdigest() == expected[old.path][1]
            and _staged_link(image.root, old.path, absolute_deadline) == old,
            "source_changed",
            "Retained staged source link changed",
        )
    require(
        root_identity(image.root) == image.root_identity,
        "source_changed",
        "Staged owner changed during currentness check",
    )
    output_directories, generated = _staged_generator_outputs(image)
    actual_paths = _staged_inventory(image.root, absolute_deadline, output_directories)
    require(
        set(expected) <= actual_paths and actual_paths <= set(expected) | set(generated),
        "inventory",
        "Actual staged tree gained an unowned source leaf",
    )
    for path in actual_paths - set(expected):
        row = read_input(image.root, path, 8 * 1024 * 1024, absolute_deadline)
        require(
            row.data == generated[path],
            "source_changed",
            "Actual version-generated source differs",
        )
    deadline(absolute_deadline)


def _staged_generator_outputs(image):
    # Derive the output namespace from the already verified real recipes and
    # templates; this introduces no second product/role identity mapping.
    files = {row.path: row for row in image.files}
    recipe_paths = {
        path for path, _ in image.projection.replacements if path.endswith("/project.yml")
    } | {"vendor/duktape-src/project.yml"}
    require(len(recipe_paths) == 4, "inventory", "Actual native recipe inventory differs")
    if image.projection.sdk_dependencies:
        observer_recipe = "src/apps/CoreService/observer-project.yml"
        require(observer_recipe in files, "inventory", "Fixed SDK observer recipe is absent")
        recipe_paths.add(observer_recipe)
        require(len(recipe_paths) == 5, "inventory", "Actual SDK recipe inventory differs")
    directories = set()
    for path in recipe_paths:
        lines = files[path].data.decode("utf-8").splitlines()
        require(
            lines and lines[0].startswith("name: "),
            "inventory",
            "Actual native recipe name is missing",
        )
        name = lines[0][6:]
        require(
            name and all(c.isascii() and (c.isalnum() or c in "._-") for c in name),
            "inventory",
            "Actual native recipe name is malformed",
        )
        parent = Path(path).parent
        directories.add(str(parent / "build"))
        directories.add(str(parent / (name + ".xcodeproj")))
    version = files["version"].data.decode("utf-8").splitlines()[0].strip()
    generated = {}
    for path, row in files.items():
        if "vendor" not in Path(path).parts and path.endswith(
            (".hpp.in", ".h.in", ".plist.in", ".xml.in")
        ):
            generated[path[:-3]] = (
                row.data.decode("utf-8").replace("@VERSION@", version).encode("utf-8")
            )
    require(len(generated) == 12, "inventory", "Actual version template inventory differs")
    return directories, generated


def expected_generated_outputs(image):
    """Return pure template bytes; the builder owns output FD/currentness checks."""
    require(
        type(image) is StagedSource,
        "source_changed",
        "Actual staged image type differs",
    )
    _, generated = _staged_generator_outputs(image)
    return tuple(sorted(generated.items()))


VIRTUAL_HID_DRIVER_RESOURCES = (
    (
        "vendor/Karabiner-DriverKit-VirtualHIDDevice/dist/Karabiner-DriverKit-VirtualHIDDevice-8.5.0.pkg",
        "Karabiner-DriverKit-VirtualHIDDevice-8.5.0.pkg",
        "d73d6d9428f0f80b87b8a8ba8a1031f2cbc3bc1fa6b74842d1f1b764b2916fc9",
        2089117,
    ),
    (
        "vendor/Karabiner-DriverKit-VirtualHIDDevice/files/LaunchDaemons/org.pqrs.service.daemon.Karabiner-VirtualHIDDevice-Daemon.plist",
        "org.pqrs.service.daemon.Karabiner-VirtualHIDDevice-Daemon.plist",
        "4431ec6b5d220004bfa947cb9c069de34365b5ec4f5fd0cf674a74c8e7923659",
        653,
    ),
)


@dataclass(frozen=True, slots=True)
class StagedVirtualHIDDriverPayload:
    """Fixed resource bytes within one genuine current SDK source image; no install grant."""

    image: StagedSource
    files: tuple[SealedInput, ...]
    resources: tuple[tuple[str, bytes], ...]


def capture_virtual_hid_driver_payload(image, absolute_deadline):
    """Select only authenticated vendor package/plist members of the actual staged source."""
    current_staged_source(image, absolute_deadline)
    require(bool(image.projection.sdk_dependencies), "source_changed", "SDK payload source absent")
    members = {row.path: row for row in image.files}
    files, resources = [], []
    for relative, name, expected, size in VIRTUAL_HID_DRIVER_RESOURCES:
        row = members.get(relative)
        require(
            type(row) is SealedInput
            and len(row.data) == size
            and hashlib.sha256(row.data).hexdigest() == expected
            and not row.identity[3] & 0o111,
            "source_changed",
            "Fixed VirtualHID vendor resource differs",
        )
        files.append(row)
        resources.append((name, row.data))
    payload = StagedVirtualHIDDriverPayload(image, tuple(files), tuple(resources))
    current_virtual_hid_driver_payload(payload, absolute_deadline)
    return payload


def current_virtual_hid_driver_payload(payload, absolute_deadline):
    """Retain the exact source image and its original resource member identities."""
    require(
        type(payload) is StagedVirtualHIDDriverPayload, "source_changed", "Payload issuer differs"
    )
    current_staged_source(payload.image, absolute_deadline)
    require(
        bool(payload.image.projection.sdk_dependencies), "source_changed", "SDK payload revoked"
    )
    members = {row.path: row for row in payload.image.files}
    require(
        type(payload.files) is tuple and len(payload.files) == 2,
        "source_changed",
        "Payload resource roster differs",
    )
    expected_resources = []
    for row, (relative, name, expected, size) in zip(payload.files, VIRTUAL_HID_DRIVER_RESOURCES):
        require(
            type(row) is SealedInput
            and row is members.get(relative)
            and len(row.data) == size
            and hashlib.sha256(row.data).hexdigest() == expected
            and not row.identity[3] & 0o111,
            "source_changed",
            "Original payload member changed",
        )
        expected_resources.append((name, row.data))
    require(
        payload.resources == tuple(expected_resources), "source_changed", "Payload bytes detached"
    )
    deadline(absolute_deadline)
