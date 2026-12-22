# ai/engine/ollama/managed_ollama_runtime.py
"""Native ports for a source-qualified, runtime-only Ollama installation."""

import argparse
import errno
import hashlib
import importlib.util
import json
import os
import traceback
import re
from pathlib import Path
import platform
import secrets
import select
import signal
import subprocess
import sys
import tarfile
import tempfile
import time
import functools
from urllib.parse import urlsplit

DRIVER = Path(__file__).resolve().parents[3]
SHARED = DRIVER.parent / "_shared"


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    sys.modules[name] = module
    specification.loader.exec_module(module)
    return module


POLICY = load(
    "ergopti_managed_ollama_policy", SHARED / "ai/adapters/python/managed_ollama_runtime.py"
)
BOOTSTRAP = load("ergopti_managed_ollama_bootstrap", DRIVER / "ai/engine/managed_bootstrap_http.py")
PROXY = load(
    "ergopti_managed_ollama_proxy", SHARED / "core/network/adapters/python_network_proxy_policy.py"
)
ALIASES = load(
    "ergopti_managed_source_alias", SHARED / "ai/adapters/python/managed_source_alias.py"
)


class CurlResponse:
    """Stream one explicit relay request; close and reap before its successor."""

    def __init__(
        self,
        url,
        *,
        headers,
        timeout,
        idle_timeout,
        direct,
        proxy,
        connect_timeout,
        minimum_bytes_per_second,
    ):
        self.child = None
        self._header_fd = None
        self._header_eof = self._body_eof = self._complete = False
        self._header_count = 0
        self._pending_headers = bytearray()
        self._deadline = time.monotonic() + timeout
        self._idle_timeout = idle_timeout
        writer = None
        try:
            environment = dict(os.environ)
            scheme = urlsplit(url).scheme
            environment[scheme + "_proxy"] = proxy
            # Only the canonical policy decides the bypass for this exact hop.
            environment["no_proxy"] = environment["NO_PROXY"] = ""

            def quoted(value):
                if not isinstance(value, str) or any(ord(c) < 32 or ord(c) == 127 for c in value):
                    raise BOOTSTRAP.BootstrapFailure("protocol")
                return value.replace("\\", "\\\\").replace('"', '\\"')

            configuration = ['url = "' + quoted(url) + '"']
            for name, value in headers:
                if not name or any(
                    c
                    not in "!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
                    for c in name
                ):
                    raise BOOTSTRAP.BootstrapFailure("protocol")
                configuration.append('header = "' + quoted(name + ": " + value) + '"')
            data = ("\n".join(configuration) + "\n").encode("utf-8")
            if len(data) > 65536:
                raise BOOTSTRAP.BootstrapFailure("protocol")
            self._header_fd, writer = os.pipe()
            self.child = subprocess.Popen(
                [
                    "/usr/bin/curl",
                    "-q",
                    "--silent",
                    "--fail",
                    "--config",
                    "-",
                    "--connect-timeout",
                    str(min(connect_timeout, self._remaining())),
                    "--max-time",
                    str(self._remaining()),
                    "--speed-limit",
                    str(minimum_bytes_per_second),
                    "--speed-time",
                    str(max(1, int(idle_timeout))),
                    "--suppress-connect-headers",
                    "--no-buffer",
                    "--output",
                    "-",
                    "--dump-header",
                    "/dev/fd/" + str(writer),
                ],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                pass_fds=(writer,),
                env=environment,
            )
            os.close(writer)
            writer = None
            self._send(data)
            while True:
                self._wait([self._header_fd])
                self._headers_chunk()
                while b"\r\n\r\n" in self._pending_headers:
                    block, _, rest = self._pending_headers.partition(b"\r\n\r\n")
                    self._pending_headers = bytearray(rest)
                    lines = block.split(b"\r\n")
                    tokens = lines[0].split(b" ")
                    if (
                        len(tokens) < 2
                        or not tokens[0].startswith(b"HTTP/")
                        or len(tokens[1]) != 3
                        or not tokens[1].isdigit()
                    ):
                        raise BOOTSTRAP.BootstrapFailure("protocol")
                    status = int(tokens[1])
                    if 100 <= status < 200:
                        continue
                    if not 200 <= status <= 599:
                        raise BOOTSTRAP.BootstrapFailure("protocol")
                    self.status, self.headers = status, []
                    for line in lines[1:]:
                        name, separator, value = line.partition(b":")
                        if (
                            not separator
                            or not name
                            or any(byte < 33 or byte >= 127 for byte in name)
                        ):
                            raise BOOTSTRAP.BootstrapFailure("protocol")
                        self.headers.append((name.decode("ascii"), value.decode("latin-1").strip()))
                    return
                if self._header_eof:
                    raise self._curl_failure()
        except BaseException:
            self.close()
            raise
        finally:
            if writer is not None:
                os.close(writer)

    def _curl_failure(self):
        """The connect refusal of an ended curl, carrying its exit status.

        The status is curl's own typed fact (curl_exit), which the driver maps
        to a managed-network receipt; curl's message is never read.
        """
        failure = BOOTSTRAP.BootstrapFailure("connect")
        try:
            code = self.child.wait(timeout=self._remaining())
        except (subprocess.TimeoutExpired, BOOTSTRAP.BootstrapFailure):
            return failure
        if type(code) is int and 0 < code < 256:
            failure.curl_exit = code
        return failure

    def _remaining(self):
        remaining = self._deadline - time.monotonic()
        if remaining <= 0:
            raise BOOTSTRAP.BootstrapFailure("deadline")
        return remaining

    def _wait(self, descriptors, *, writable=False):
        budget = min(self._remaining(), self._idle_timeout)
        ready = select.select(
            [] if writable else descriptors, descriptors if writable else [], [], budget
        )
        selected = ready[1] if writable else ready[0]
        if not selected:
            raise BOOTSTRAP.BootstrapFailure("deadline")
        return selected

    def _send(self, data):
        descriptor = self.child.stdin.fileno()
        os.set_blocking(descriptor, False)
        offset = 0
        while offset < len(data):
            self._wait([descriptor], writable=True)
            try:
                offset += os.write(descriptor, data[offset : offset + 4096])
            except BlockingIOError:
                continue
        self.child.stdin.close()

    def _headers_chunk(self):
        chunk = os.read(self._header_fd, 4096)
        self._header_count += len(chunk)
        if self._header_count > 65536:
            raise BOOTSTRAP.BootstrapFailure("protocol")
        self._pending_headers.extend(chunk)
        self._header_eof = not chunk

    def read(self, maximum=65535):
        if self._complete:
            return b""
        if type(maximum) is not int or not 1 <= maximum <= 65535:
            raise BOOTSTRAP.BootstrapFailure("protocol")
        try:
            while not self._body_eof or not self._header_eof:
                descriptors = []
                if not self._header_eof:
                    descriptors.append(self._header_fd)
                if not self._body_eof:
                    descriptors.append(self.child.stdout.fileno())
                selected = self._wait(descriptors)
                if self._header_fd in selected:
                    self._headers_chunk()
                if self.child.stdout.fileno() in selected:
                    chunk = os.read(self.child.stdout.fileno(), maximum)
                    self._body_eof = not chunk
                    if chunk:
                        return chunk
            if self.child.wait(timeout=self._remaining()) != 0:
                raise self._curl_failure()
            self._complete = True
            self.close()
            return b""
        except BaseException:
            self.close()
            raise

    def close(self):
        if self.child is not None:
            if self.child.poll() is None:
                self.child.kill()
            self.child.wait()
            for stream in (self.child.stdin, self.child.stdout):
                if stream is not None and not stream.closed:
                    stream.close()
        if self._header_fd is not None:
            descriptor, self._header_fd = self._header_fd, None
            os.close(descriptor)

    def __enter__(self):
        return self

    def __exit__(self, *arguments):
        self.close()


def runtime_request(
    url,
    *,
    headers,
    timeout,
    idle_timeout,
    direct,
    connect_timeout,
    minimum_bytes_per_second,
):
    mode, proxy = PROXY.ProxyPolicy().route(url, dict(os.environ))
    if mode == "environment":
        return CurlResponse(
            url,
            headers=headers,
            timeout=timeout,
            idle_timeout=idle_timeout,
            direct=False,
            proxy=proxy,
            connect_timeout=connect_timeout,
            minimum_bytes_per_second=minimum_bytes_per_second,
        )
    return BOOTSTRAP._native_request(
        url,
        headers=headers,
        timeout=timeout,
        idle_timeout=idle_timeout,
        direct=mode == "direct",
    )


class MissingReleaseCatalogue(POLICY.RuntimeRefusal):
    """Closed missing-metadata result from the original installer input read."""


def inputs():
    if sys.platform != "darwin":
        raise POLICY.RuntimeRefusal("unavailable")
    architecture = {"arm64": "arm64", "x86_64": "amd64"}.get(platform.machine())
    if architecture is None:
        raise POLICY.RuntimeRefusal("unavailable")
    host = "macos-" + architecture
    contract_bytes = (SHARED / "ai/data/managed_ollama_runtime.json").read_bytes()
    try:
        catalogue_bytes = (SHARED / "ai/data/managed_ollama_release.json").read_bytes()
    except FileNotFoundError as error:
        raise MissingReleaseCatalogue("missing-catalogue") from error
    contract, asset = POLICY.select_asset(contract_bytes, catalogue_bytes, host)
    return contract_bytes, catalogue_bytes, host, contract, asset


def developer_archive(catalogue_bytes, asset):
    """Return the asset a developer clone built from its pinned sources, or None.

    Only an unpublished catalogue, which names no download URL, may point here:
    tools/dev/stage-macos-dev-ollama-catalogue.py generated it with the release
    producer and kept the archive in the clone. A sealed bundle has no such
    folder, so its unpublished catalogue stays unavailable. The bytes are still
    admitted against the catalogue's SHA-256 and size before extraction.
    """
    if POLICY.metadata_bytes(catalogue_bytes)["publication"].get("mode") != "unpublished-ci":
        return None
    path = SHARED.parents[2] / POLICY.DEVELOPER_ASSET_DIRECTORY / asset["filename"]
    if path.is_symlink() or not path.is_file():
        return None
    return path


def copy_verified(source, destination, expected_sha256, expected_bytes, deadline):
    """Copy a local asset, refusing any byte count or digest the catalogue does not pin."""
    digest = hashlib.sha256()
    size = 0
    with source.open("rb") as reader, destination.open("xb") as writer:
        while chunk := reader.read(1024 * 1024):
            if deadline - time.monotonic() <= 0:
                raise POLICY.RuntimeRefusal("deadline")
            size += len(chunk)
            if size > expected_bytes:
                raise POLICY.RuntimeRefusal("checksum")
            digest.update(chunk)
            writer.write(chunk)
    if size != expected_bytes or digest.hexdigest() != expected_sha256:
        raise POLICY.RuntimeRefusal("checksum")


def free_space_margin():
    """Return the registry's free-space margin, [limits] of the shared timings.

    _shared/ai/data/ollama_install_errors.json states the rule: the pinned
    archive, its unpacked runtime and this margin must be free before the
    download starts (OLL-04, OLL-14).
    """
    import tomllib

    registry = tomllib.loads(
        (SHARED / "core/timing/data/constants.toml").read_text(encoding="utf-8")
    )
    margin = registry["limits"]["ollama_install_free_space_margin_bytes"]
    if type(margin) is not int or margin < 0:
        raise POLICY.RuntimeRefusal("registry")
    return margin


def fits(asset_bytes, unpacked_bytes, margin_bytes, free_bytes):
    """Tell whether the archive may start downloading; the rule of the shared corpus.

    The archive stays in its temporary folder until the extraction ends, so the
    archive and the runtime it unpacks to are both on the volume at once.
    """
    for value in (asset_bytes, unpacked_bytes, margin_bytes, free_bytes):
        if type(value) is not int or value < 0:
            raise POLICY.RuntimeRefusal("free_space")
    return free_bytes >= asset_bytes + unpacked_bytes + margin_bytes


def free_bytes(path):
    """Return the bytes free for the user on the volume of path's nearest existing folder."""
    current = Path(path)
    while not current.exists():
        if current.parent == current:
            raise POLICY.RuntimeRefusal("free_space")
        current = current.parent
    status = os.statvfs(current)
    return status.f_bavail * status.f_frsize


def require_free_space(directory, asset_bytes, unpacked_bytes):
    """Refuse the install before its download when the volume cannot hold it."""
    available = free_bytes(directory)
    margin = free_space_margin()
    if not fits(asset_bytes, unpacked_bytes, margin, available):
        print(
            "Managed Ollama runtime needs %d free bytes, %d are free."
            % (asset_bytes + unpacked_bytes + margin, available),
            file=sys.stderr,
        )
        raise POLICY.RuntimeRefusal("install_disk_full")


_EVIDENCE_WORD = re.compile(r"[a-z][a-z0-9_]{0,63}")


def install_failure_evidence(error):
    """Name a failed install with closed words only, never a path or a URL.

    The driver reads the line after OLLAMA_INSTALL_FAILURE and classifies it
    with _shared/ai/data/ollama_install_errors.json: `phase` is `download`
    while the archive transfers, `reason` the refusal's fixed word, `errno`
    the symbolic name of an operating-system error (ENOSPC, EACCES).
    """
    phase = getattr(error, "ergopti_install_phase", "install")
    if isinstance(error, OSError):
        reason = "oserror"
    elif isinstance(error, subprocess.TimeoutExpired):
        reason = "deadline"
    else:
        reason = getattr(error, "reason", None)
        if reason is None and error.args:
            reason = error.args[0]
    if type(reason) is not str or _EVIDENCE_WORD.fullmatch(reason) is None:
        reason = "unavailable"
    words = ["phase=" + phase, "reason=" + reason]
    if isinstance(error, OSError) and error.errno in errno.errorcode:
        words.append("errno=" + errno.errorcode[error.errno])
    return " ".join(words)


def native_request_errors():
    """The signed native session's error class, once a request loaded it.

    Its reason is a closed word the session derived from the NSURLSession
    error code (core/network/adapters/native_http.py REASONS).
    """
    native = sys.modules.get("_ergopti_native_http")
    error = getattr(native, "NativeHTTPError", None)
    return (error,) if isinstance(error, type) and issubclass(error, Exception) else ()


def install_network_fact(error):
    """The closed network fact of a failed download, or None.

    The driver maps it to the managed-network receipt it proves
    (core/network/engine/managed_http_protocol.lua fact_receipt), so a missing
    network is named from a typed fact, never from a message: `native:<reason>`
    for the signed native session's terminal reason, `curl:<exit>` for the
    proxy relay's curl status. Printed after OLLAMA_INSTALL_NETWORK.
    """
    if getattr(error, "ergopti_install_phase", None) != "download":
        return None
    curl_exit = getattr(error, "curl_exit", None)
    if type(curl_exit) is int and 0 < curl_exit < 256:
        return "curl:%d" % curl_exit
    if native_request_errors() and isinstance(error, native_request_errors()):
        reason = getattr(error, "reason", None)
        if type(reason) is str and _EVIDENCE_WORD.fullmatch(reason) is not None:
            return "native:" + reason
    return None


def owned_directory():
    home = os.environ.get("HOME", "")
    if not home.startswith("/"):
        raise POLICY.RuntimeRefusal("runtime")
    return Path(home) / "Library/Application Support/Ergoptia/ollama-native-http"


def native_verify(
    root,
    contract,
    asset,
    expected_receipt,
    deadline,
    *,
    source_alias=None,
    source_identity=None,
):
    if source_alias is None:
        if source_identity is not None:
            raise POLICY.RuntimeRefusal("runtime")
        return _native_verify(root, contract, asset, expected_receipt, deadline)

    def progress():
        if deadline - time.monotonic() <= 0:
            raise POLICY.RuntimeRefusal("deadline")

    try:
        with ALIASES.AliasContext(
            root,
            source_alias,
            source_identity,
            asset["binary_sha256"],
            progress=progress,
        ) as alias_context:
            return _native_verify(
                root,
                contract,
                asset,
                expected_receipt,
                deadline,
                alias_context=alias_context,
            )
    except ALIASES.AliasRefusal as error:
        raise POLICY.RuntimeRefusal("runtime") from error


def _native_verify(root, contract, asset, expected_receipt, deadline, *, alias_context=None):
    binary = POLICY.verify_directory(
        root, contract, asset, expected_receipt, alias_context=alias_context
    )
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise POLICY.RuntimeRefusal("deadline")
    # Same signing policy as the existing release: configured certificate or
    # genuine ad-hoc signature. Catalogue bytes remain the artifact identity.
    process = subprocess.Popen(
        ["/usr/bin/codesign", "--verify", "--strict", str(binary)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        if process.wait(timeout=remaining) != 0:
            raise POLICY.RuntimeRefusal("signature")
    finally:
        if process.poll() is None:
            process.kill()
        process.wait()
    with binary.open("rb") as stream:
        header = stream.read(32)
    import struct

    expected_cpu = {"arm64": 0x0100000C, "amd64": 0x01000007}[asset["architecture"]]
    if (
        len(header) != 32
        or header[:4] != b"\xcf\xfa\xed\xfe"
        or struct.unpack_from("<I", header, 4)[0] != expected_cpu
    ):
        raise POLICY.RuntimeRefusal("architecture")
    return binary


# renameatx_np flags (<stdio.h>): RENAME_SWAP exchanges two existing entries,
# RENAME_EXCL refuses an existing destination. AT_FDCWD is -2 on Darwin.
RENAME_SWAP = 0x00000002
RENAME_EXCL = 0x00000004
AT_FDCWD = -2


def rename_at(source, destination, flags):
    """Call macOS renameatx_np: one kernel step, so no reader sees a half state.

    Only Darwin has renameatx_np, and inputs() already refuses every other
    platform: the owned runtime is a macOS-only install.
    """
    import ctypes

    libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
    libc.renameatx_np.argtypes = [
        ctypes.c_int,
        ctypes.c_char_p,
        ctypes.c_int,
        ctypes.c_char_p,
        ctypes.c_uint,
    ]
    libc.renameatx_np.restype = ctypes.c_int
    return (
        libc.renameatx_np(AT_FDCWD, os.fsencode(source), AT_FDCWD, os.fsencode(destination), flags)
        == 0
    )


def directory_identity(path):
    status = os.stat(path, follow_symlinks=False)
    return status.st_dev, status.st_ino


def earlier_owned_install(target, contract, host, expected_receipt):
    """Admit the target as an intact runtime an earlier Ergopti install published.

    A new catalogue (an upgrade, or a developer clone whose ad hoc signed
    rebuild has a new archive digest) binds another receipt, and install()
    refused such a runtime for good: every bootstrap ended with exit 78. Its
    own receipt still proves what Ergopti installed there, so it may be
    replaced. Anything that receipt does not vouch for stays where it is: a
    symlink, a folder of another user, a missing or foreign receipt, a binary
    whose digest differs from its receipt, a link out of the folder, or the
    image and lease files of a live operation.
    Returns the folder's (device, inode), checked again before the swap.
    """
    if target.is_symlink() or not target.is_dir():
        raise POLICY.RuntimeRefusal("runtime")
    status = os.stat(target, follow_symlinks=False)
    if status.st_uid != os.geteuid():
        raise POLICY.RuntimeRefusal("runtime")
    receipt_path = target / POLICY.RECEIPT_BASENAME
    if receipt_path.is_symlink() or not receipt_path.is_file():
        raise POLICY.RuntimeRefusal("runtime")
    earlier = POLICY.metadata_bytes(receipt_path.read_bytes())
    if (
        set(earlier) != set(expected_receipt)
        or earlier == expected_receipt
        or earlier.get("schema_version") != 1
        or earlier.get("host") != host
        or not isinstance(earlier.get("binary_sha256"), str)
    ):
        raise POLICY.RuntimeRefusal("runtime")
    binary = target / contract["binary_path"]
    if binary.is_symlink() or not binary.is_file():
        raise POLICY.RuntimeRefusal("runtime")
    if POLICY.sha256(binary.read_bytes()) != earlier["binary_sha256"]:
        raise POLICY.RuntimeRefusal("runtime")
    resolved = target.resolve(strict=True)
    for path in target.rglob("*"):
        name = path.relative_to(target).as_posix()
        if name.split("/", 1)[0].startswith(".ergopti-") and name != POLICY.RECEIPT_BASENAME:
            raise POLICY.RuntimeRefusal("runtime")
        try:
            path.resolve(strict=True).relative_to(resolved)
        except (ValueError, OSError) as error:
            raise POLICY.RuntimeRefusal("runtime") from error
        if not (path.is_dir() or path.is_file()):
            raise POLICY.RuntimeRefusal("runtime")
    return directory_identity(target)


def install(
    deadline,
    idle_timeout,
    fixture_url=None,
    connect_timeout=None,
    minimum_bytes_per_second=None,
):
    """Download actual catalogue bytes and publish a new owned directory.

    An intact runtime an earlier catalogue installed is exchanged for the new
    one (earlier_owned_install); any other existing folder is never displaced.

    A manual native receiver may inject its own exact loopback fixture URL;
    hashes and source qualification always come from the unchanged catalogue.
    The production command exposes no fixture URL option. An unpublished
    catalogue of a developer clone installs the archive that clone built
    (developer_archive), admitted against the same pinned digest and size.
    """
    contract_bytes, catalogue_bytes, host, contract, asset = inputs()
    url = asset["url"]
    if fixture_url is not None:
        publication = POLICY.metadata_bytes(catalogue_bytes)["publication"]
        parsed = urlsplit(fixture_url)
        if (
            url
            or publication.get("mode") != "unpublished-ci"
            or parsed.scheme != "http"
            or parsed.hostname != "127.0.0.1"
            or not parsed.port
            or parsed.username
            or parsed.password
            or parsed.fragment
            or parsed.path.rsplit("/", 1)[-1] != asset["filename"]
        ):
            raise POLICY.RuntimeRefusal("unavailable")
        url = fixture_url
    local_archive = None
    if not url:
        local_archive = developer_archive(catalogue_bytes, asset)
        if local_archive is None:
            raise POLICY.RuntimeRefusal("unavailable")
    target = owned_directory()
    expected_receipt = POLICY.receipt(contract_bytes, catalogue_bytes, host, asset)
    replaced = None
    if target.exists() or target.is_symlink():
        receipt_path = target / POLICY.RECEIPT_BASENAME
        current = None
        if receipt_path.is_file() and not receipt_path.is_symlink():
            try:
                current = POLICY.metadata_bytes(receipt_path.read_bytes())
            except (POLICY.RuntimeRefusal, OSError, ValueError):
                current = None
        if current == expected_receipt or target.is_symlink() or not target.is_dir():
            # The current install, or a foreign/modified runtime: never displaced.
            return native_verify(target, contract, asset, expected_receipt, deadline)
        replaced = earlier_owned_install(target, contract, host, expected_receipt)
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if target.parent.is_symlink():
        raise POLICY.RuntimeRefusal("runtime")
    require_free_space(target.parent, asset["bytes"], asset["unpacked_bytes"])
    with tempfile.TemporaryDirectory(prefix=".ollama-native-http-", dir=target.parent) as temporary:
        root = Path(temporary)
        archive = root / asset["filename"]
        if (
            connect_timeout is None
            or type(minimum_bytes_per_second) is not int
            or minimum_bytes_per_second <= 0
        ):
            raise POLICY.RuntimeRefusal("protocol")
        try:
            if local_archive is not None:
                copy_verified(local_archive, archive, asset["sha256"], asset["bytes"], deadline)
            else:
                request = functools.partial(
                    runtime_request,
                    connect_timeout=connect_timeout,
                    minimum_bytes_per_second=minimum_bytes_per_second,
                )
                BOOTSTRAP.download(
                    url,
                    archive,
                    asset["sha256"],
                    asset["bytes"],
                    deadline,
                    idle_timeout,
                    request=request,
                )
        except BaseException as error:
            # Names the transfer in the failure evidence (install_failure_evidence).
            error.ergopti_install_phase = "download"
            raise
        stage = root / "runtime"
        stage.mkdir(mode=0o700)
        with tarfile.open(archive) as source:
            source.extractall(stage, filter="data")
        native_verify(stage, contract, asset, None, deadline)
        receipt_path = stage / POLICY.RECEIPT_BASENAME
        with receipt_path.open("x", encoding="utf-8") as stream:
            os.chmod(receipt_path, 0o600)
            stream.write(json.dumps(expected_receipt, sort_keys=True) + "\n")
            stream.flush()
            os.fsync(stream.fileno())
        native_verify(stage, contract, asset, expected_receipt, deadline)
        if replaced is None:
            # RENAME_EXCL makes the publication exclusive at the kernel
            # boundary; an intervening foreign target survives.
            if not rename_at(stage, target, RENAME_EXCL):
                raise POLICY.RuntimeRefusal("publish")
            return native_verify(target, contract, asset, expected_receipt, deadline)
        # RENAME_SWAP exchanges the earlier install with the new one in one
        # step: the folder is never absent, and the earlier install lands in the
        # stage, removed with the temporary folder only once the new one
        # verified in place. A folder that changed since its admission stays.
        if directory_identity(target) != replaced:
            raise POLICY.RuntimeRefusal("publish")
        if not rename_at(stage, target, RENAME_SWAP):
            raise POLICY.RuntimeRefusal("publish")
        try:
            binary = native_verify(target, contract, asset, expected_receipt, deadline)
        except BaseException:
            # Roll back: the earlier install returns to its place.
            if not rename_at(stage, target, RENAME_SWAP):
                raise POLICY.RuntimeRefusal("publish")
            raise
        print(
            "Managed Ollama runtime replaced an earlier owned install.",
            file=sys.stderr,
        )
        return binary


def create_session(deadline, port):
    if type(port) is not int or not 1024 <= port <= 65535:
        raise POLICY.RuntimeRefusal("session")
    contract_bytes, catalogue_bytes, host, contract, asset = inputs()
    target = owned_directory()
    binary = native_verify(
        target,
        contract,
        asset,
        POLICY.receipt(contract_bytes, catalogue_bytes, host, asset),
        deadline,
    )
    identity = os.stat(binary, follow_symlinks=False)
    data = {
        "version": 1,
        "token": secrets.token_hex(32),
        "source_commit": asset["source_commit"],
        "binary_sha256": asset["binary_sha256"],
        "asset_sha256": asset["sha256"],
        "device": str(identity.st_dev),
        "inode": str(identity.st_ino),
    }
    data["port"] = str(port)
    sessions = target.parent / "ollama-native-sessions"
    sessions.mkdir(mode=0o700, exist_ok=True)
    if (
        sessions.is_symlink()
        or sessions.stat().st_uid != os.geteuid()
        or sessions.stat().st_mode & 0o077
    ):
        raise POLICY.RuntimeRefusal("session")
    descriptor, path = tempfile.mkstemp(prefix="daemon-", suffix=".json", dir=sessions)
    with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
        stream.write(json.dumps(data, sort_keys=True) + "\n")
        stream.flush()
        os.fsync(stream.fileno())
    # Only a private lease pathname crosses the command boundary. Bearer bytes
    # never leave the caller-owned file or native private request pipe.
    return str(path)


def cancelled(signum, frame):
    raise POLICY.RuntimeRefusal("cancelled")


_REFUSAL_FACT_WORD = re.compile(r"[a-z][a-z0-9_]{0,63}")


def describe_refusal(error, owner_file):
    """Name an unexpected refusal with fixed words and numbers only.

    The serve and pull owners print this on stderr, which the driver logs:
    before it named its check, the field runs of 2026-10-30 logged only
    "admission refused" and each cause needed a new run.

    The innermost frame names the failing check, the last frame in the owner
    script the phase, and a native HTTP failure adds its fixed reason, stage
    and worker exit status.
    """
    owner = os.path.basename(owner_file)
    frames = traceback.extract_tb(error.__traceback__)
    if not frames:
        # A failure recorded but never raised has no frame: its type and named
        # facts still name it (the serve owner's cleanup debt of 2026-11-05
        # raised IndexError here and the refusal line was lost).
        facts = [type(error).__name__]
        inner = None
    else:
        inner = frames[-1]
        facts = [
            "%s at %s:%d %s"
            % (type(error).__name__, os.path.basename(inner.filename), inner.lineno, inner.name)
        ]
    phases = [
        frame
        for frame in frames
        if os.path.basename(frame.filename) == owner and frame.name != "main"
    ]
    if phases and phases[-1] is not inner:
        facts.append("from %s:%d %s" % (owner, phases[-1].lineno, phases[-1].name))
    named = {"reason": getattr(error, "reason", None)}
    native = getattr(error, "native_diagnostic", None)
    if type(native) is dict:
        for key in ("stage", "native_child_status", "native_receipt_reason", "cleanup"):
            named[key] = native.get(key)
    for key, value in named.items():
        if (type(value) is int and -65535 <= value <= 65535) or (
            type(value) is str and _REFUSAL_FACT_WORD.fullmatch(value)
        ):
            facts.append("%s=%s" % (key, value))
    return ", ".join(facts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("install", "verify", "create-session"))
    parser.add_argument("--timeout", type=float, required=True)
    parser.add_argument("--idle-timeout", type=float, required=True)
    parser.add_argument("--port", type=int)
    parser.add_argument("--connect-timeout", type=float, required=True)
    parser.add_argument("--minimum-bytes-per-second", type=int, required=True)
    arguments = parser.parse_args()
    import math

    if any(
        not math.isfinite(value) or value <= 0
        for value in (
            arguments.timeout,
            arguments.idle_timeout,
            arguments.connect_timeout,
        )
    ):
        raise SystemExit(64)
    if arguments.minimum_bytes_per_second <= 0:
        raise SystemExit(64)
    for name in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(name, cancelled)
    try:
        deadline = time.monotonic() + arguments.timeout
        if arguments.action == "install":
            answer = install(
                deadline,
                arguments.idle_timeout,
                connect_timeout=arguments.connect_timeout,
                minimum_bytes_per_second=arguments.minimum_bytes_per_second,
            )
        elif arguments.action == "create-session":
            answer = create_session(deadline, arguments.port)
        else:
            contract_bytes, catalogue_bytes, host, contract, asset = inputs()
            answer = native_verify(
                owned_directory(),
                contract,
                asset,
                POLICY.receipt(contract_bytes, catalogue_bytes, host, asset),
                deadline,
            )
        print(answer)
    except MissingReleaseCatalogue:
        print("OLLAMA_MANAGED_CATALOGUE_MISSING", file=sys.stderr)
        raise SystemExit(78)
    except (
        POLICY.RuntimeRefusal,
        BOOTSTRAP.BootstrapFailure,
        OSError,
        ValueError,
        TypeError,
        KeyError,
        subprocess.TimeoutExpired,
        # An offline Mac's direct download ends here (reason offline): it
        # escaped as a traceback, so the driver showed no cause at all.
        *native_request_errors(),
    ) as error:
        if arguments.action == "install":
            # The driver classifies the fact with the managed-network contract
            # and shows the class of the evidence (ai/engine/ollama/deps_checker.lua).
            fact = install_network_fact(error)
            if fact is not None:
                print("OLLAMA_INSTALL_NETWORK " + fact, flush=True)
            print("OLLAMA_INSTALL_FAILURE " + install_failure_evidence(error), flush=True)
        print("Managed Ollama runtime admission refused.", file=sys.stderr)
        raise SystemExit(78)
