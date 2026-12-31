# tools/diagnostics/macos/ollama/macos_managed_ollama_receiving.py
"""Receive the actual source-built daemon, native routes, model and retirement.

The private TLS registry serves exact manifest/blob bytes produced by unchanged
upstream model creation. A separate empty default model store must pull those
bytes through the rebuilt daemon and run real native inference. No release,
global proxy setting, DNS override or fake CLI is involved.
"""

import argparse
import hashlib
import http.server
import importlib.util
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import socketserver
import stat
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from urllib.parse import urlsplit
import urllib.request
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated path projection)

ROOT = repo_root()
GGUF_SHA256 = "a85aba87b0e9e724d0b499d12d4dcb9fd2ede378c96ffad75a70a919f2c00c0a"
# The pinned runner counts its first decode as prompt processing. A second
# decode is required to observe positive native autoregressive evaluation time.
INFERENCE_TOKENS = 2
# Ollama 0.40.4 links each named manifest under manifests-v2/<host>/<namespace>/
# <model>/<tag> and removes the legacy manifests/ entry after the write
# (manifest/paths.go and writeManifestData in manifest/manifest.go).
MANIFEST_STORE = "manifests-v2"
# Ollama validates each blob redirect target (transfer.ValidateRedirectTarget
# in server/download.go); the port replaces it (address_policy.go): an IP literal
# must pass isPublicIP, a name that resolves locally must resolve to public
# addresses, and a name this machine cannot resolve is left to the proxy or the
# native worker. The registry is an IP literal rather than the fixture's .test
# name so the real check runs and accepts it, with no DNS involved. Since 0.40.6
# isPublicIP refuses every documentation block (TEST-NET-3 included), so the
# literal is upstream's own public vector 8.8.8.8 (also in address_policy_test.go).
# A request that bypassed the fixture proxies would reach that host on the
# fixture's random port and fail TLS against the fixture CA; it never succeeds.
REGISTRY_ADDRESS = "8.8.8.8"


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    sys.modules[name] = module
    specification.loader.exec_module(module)
    return module


QUALIFIED = load(
    "ollama_receiver_outgoing_qualification",
    Path(__file__).parents[1] / "update/macos_qualified_outgoing_worker.py",
)

# Public diagnostics contain closed codes only, never exception text or command
# arguments. Exact exception classes exclude foreign subclasses with custom
# stringification/properties; wrapped qualification errors have one detail level.
RECEIVER_FAILURE_CODES = frozenset(
    {
        "actual_receiver_duplicate_prepare",
        "compatibility_source_copy",
        "actual_archive_name",
        "actual_native_command",
        "native_command_retirement",
        "actual_source_close_debt",
        "actual_daemon_retirement",
        "actual_daemon_retirement_acknowledgement",
        "actual_daemon_start",
        "actual_daemon_readiness",
        "actual_daemon_version",
        "actual_source_admission_deadline",
        "actual_operation_retirement",
        "actual_owned_daemon_listener",
        "actual_acquired_daemon_listener",
        "actual_retained_source_identity",
        "actual_retained_source_bytes",
        "native_receiving_input_changed",
        "native_receiving_source_changed",
        # Create-stage outcomes, named for the same reason as the stage outcomes.
        "independent_gguf_vector",
        "actual_created_manifest",
        "actual_created_blob",
        "actual_receiver_start_state",
        "actual_listener_worker_changed",
        "actual_model_layer",
        "actual_model_bytes",
        "peer_model_not_ready",
        "empty_default_receiving_store",
        "receiving_catalogue_assets",
        "receiving_catalogue_input",
        "receiving_catalogue_publication",
        "receiving_catalogue_source",
        # Stage outcomes: without them every failed pull, inference or cancel
        # was published as the same opaque "unknown" receiver code.
        "actual_pull_success",
        "http_exit_is_not_daemon_ack",
        "actual_pull_retired",
        "exact_manifest_publication",
        "exact_blob_publication",
        "actual_native_inference",
        "actual_cancelled_body",
        "actual_cancelled_operation_retired",
        "actual_cancelled_tls_peer_closed",
        "cancel_does_not_publish_partial_model",
        "actual_full_query_reached_origin",
        "actual_full_url_route_selection",
        "actual_origin_and_proxy_sockets_retired",
    }
)
# Closed, text-free classes for daemon pull error rows; the raw text can name
# private hosts and paths and is never published.
# Order matters: error texts name blob URLs that contain "sha256", so the
# transport classes are matched before the digest class.
PULL_ERROR_CLASSES = (
    ("dns", ("no such host", "lookup ")),
    ("certificate", ("certificate", "x509", "tls")),
    ("proxy", ("proxy",)),
    ("deadline", ("timeout", "deadline")),
    ("connect", ("connect", "refused")),
    ("not_found", ("not found", "404", "does not exist")),
    ("digest", ("digest", "sha256", "checksum")),
    ("redirect", ("redirect", "location")),
    ("status", ("status code", "unexpected status", "http status")),
    ("eof", ("eof", "unexpected end")),
    ("manifest", ("manifest",)),
    ("protocol", ("protocol", "malformed", "invalid")),
    ("unavailable", ("unavailable", "native")),
)
# Ollama's progress statuses are fixed vocabulary; only digests vary and they
# belong to the generated fixture model, so they are masked, never published.
PULL_STATUS_LIMIT = 16
# A failed native command keeps only its last output lines: Ollama prints the
# reason as a final "Error: ..." line after its progress spinner.
NATIVE_COMMAND_TAIL_BYTES = 4096
NATIVE_COMMAND_TAIL_LINES = 4
NATIVE_COMMAND_LINE_LIMIT = 240
NATIVE_SUBCOMMANDS = frozenset({"create", "serve", "pull", "list", "show"})
ANSI_SEQUENCE = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")


def native_command_failure(arguments, status, tail, private):
    """Bound a failed native command to its subcommand, exit status and redacted tail."""
    text = ANSI_SEQUENCE.sub("", tail.decode("utf-8", "replace"))
    for value in private:
        if value:
            text = text.replace(value, "<private>")
    lines = [
        "".join(character if character.isprintable() else " " for character in line).strip()
        for line in text.splitlines()
    ]
    subcommand = arguments[1] if len(arguments) > 1 else None
    return {
        "command": subcommand if subcommand in NATIVE_SUBCOMMANDS else "unknown",
        "exit": status if type(status) is int else None,
        "output_tail": [line[:NATIVE_COMMAND_LINE_LIMIT] for line in lines if line][
            -NATIVE_COMMAND_TAIL_LINES:
        ],
    }


def fixture_pull_errors(rows, private):
    """Return at most four daemon error texts with fixture-private values redacted."""
    errors = []
    for row in rows:
        error = row.get("error") if isinstance(row, dict) else None
        if not isinstance(error, str):
            continue
        for value in private:
            error = error.replace(value, "<private>")
        errors.append(error[:240])
        if len(errors) == 4:
            break
    return errors


def fixture_origin_requests(fixture):
    """Project the owned origin's request log onto path, method, route and range."""
    with fixture.lock:
        records = list(fixture.records)
    return [
        {key: row.get(key) for key in ("event", "method", "route", "path")}
        for row in records[-24:]
        if isinstance(row, dict)
    ]


def pull_statuses(rows):
    """Return the ordered distinct progress statuses with digests masked."""
    seen = []
    for row in rows:
        status = row.get("status") if isinstance(row, dict) else None
        if not isinstance(status, str):
            continue
        masked = re.sub(r"sha256[:-][0-9a-f]{12,64}", "<digest>", status)[:64]
        if masked not in seen and len(seen) < PULL_STATUS_LIMIT:
            seen.append(masked)
    return seen


def pull_error_classes(rows):
    """Project daemon progress errors onto fixed classes, never their text."""
    classes = set()
    for row in rows:
        error = row.get("error") if isinstance(row, dict) else None
        if not isinstance(error, str):
            continue
        lowered = error.lower()
        classes.add(
            next(
                (name for name, words in PULL_ERROR_CLASSES if any(w in lowered for w in words)),
                "other",
            )
        )
    return sorted(classes)


PREPARE_STEPS = frozenset(
    {
        "receiver_admission",
        "peer_load",
        "peer_acquisition",
        "peer_registry",
        "payload_copy",
        "outgoing_sources",
        "outgoing_qualification",
        "outgoing_compile",
        "outgoing_sign",
        "outgoing_verify",
        "outgoing_command",
        "listener_copy",
        "listener_sign",
        "listener_verify",
        "environment",
        "archive_admission",
        "asset_peer",
        "runtime_install",
        "api_load",
        "complete",
    }
)


def closed_failure_code(failure):
    kind = type(failure)
    if kind is RuntimeError or kind is QUALIFIED.QualificationRefusal:
        arguments = failure.args
        code = arguments[0] if len(arguments) == 1 else None
        accepted = (
            RECEIVER_FAILURE_CODES
            if kind is RuntimeError
            else {
                "source",
                "bytes",
                "worker",
                "state",
                "cleanup",
                "operation",
            }
        )
        return {
            "family": "receiver" if kind is RuntimeError else "qualification",
            "code": code
            if type(code) is str and len(code) <= 64 and code in accepted
            else "unknown",
        }
    if kind in (
        OSError,
        PermissionError,
        FileNotFoundError,
        FileExistsError,
        IsADirectoryError,
        NotADirectoryError,
    ):
        number = failure.errno
        code = {
            1: "permission",
            13: "permission",
            2: "missing",
            17: "exists",
            21: "directory",
            20: "not_directory",
        }
        return {
            "family": "os",
            "code": code.get(number, "unknown") if type(number) is int else "unknown",
        }
    if kind is subprocess.TimeoutExpired:
        return {"family": "command", "code": "deadline"}
    if kind is subprocess.CalledProcessError:
        return {"family": "command", "code": "refused"}
    if kind is KeyboardInterrupt:
        return {"family": "cancellation", "code": "interrupted"}
    if kind is SystemExit:
        return {"family": "cancellation", "code": "process_exit"}
    # Lines of this public file, and a standard class name: no private text.
    # Without them the Intel failure of 2026-12-23 left no cause to find.
    fact = {"family": "unknown", "code": "unknown", "lines": receiver_lines(failure)}
    if kind.__module__.split(".")[0] in sys.stdlib_module_names:
        fact["exception_class"] = kind.__name__
    return fact


def receiver_lines(failure):
    """Return the lines of this file a failure went through, outermost first."""
    frames = traceback.walk_tb(failure.__traceback__)
    return [line for frame, line in frames if frame.f_code.co_filename == __file__][-6:]


def observe_failure(receipt, field, failure, prepare_owner=None, class_observation=False):
    """Best-effort finite projection cannot replace the original fatal verdict."""
    try:
        if class_observation is True:
            receipt[field] = _failure_observation(failure)
            if field == "primary_failure" and prepare_owner is not None:
                _observe_prepare_phase(prepare_owner)
            return
        fact = closed_failure_code(failure)
        if type(failure) is QUALIFIED.QualificationRefusal and fact["code"] == "operation":
            fact["operation_primary"] = closed_failure_code(failure.primary)
            fact["operation_cleanup"] = closed_failure_code(failure.cleanup)
        receipt[field] = fact
        if (
            field == "primary_failure"
            and prepare_owner is not None
            and prepare_owner.stage == "prepare"
        ):
            prepare_phase = getattr(prepare_owner, "prepare_phase", None)
            receipt["prepare_phase"] = (
                prepare_phase
                if type(prepare_phase) is str and prepare_phase in PREPARE_STEPS
                else "unknown"
            )
    except BaseException:
        pass


def digest(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def retained_source(binary, session):
    """Retain actual executable bytes; never fall back to re-opening its pathname."""
    descriptor = os.open(binary, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        check_retained_source(binary, descriptor, session)
        return descriptor
    except BaseException:
        os.close(descriptor)
        raise


def check_retained_source(binary, descriptor, session):
    """A changed pathname refuses before the private lease reaches child exec."""
    before = os.fstat(descriptor)
    observed = Path(binary).stat(follow_symlinks=False)
    require(
        stat.S_ISREG(before.st_mode)
        and before.st_uid == os.geteuid()
        and before.st_nlink == 1
        and before.st_mode & 0o111
        and (str(before.st_dev), str(before.st_ino)) == (session["device"], session["inode"])
        and (observed.st_dev, observed.st_ino) == (before.st_dev, before.st_ino),
        "actual_retained_source_identity",
    )
    # pread preserves the retained open-file offset across the actual exec.
    fingerprint = hashlib.sha256()
    offset = 0
    while data := os.pread(descriptor, 65536, offset):
        fingerprint.update(data)
        offset += len(data)
    after = os.fstat(descriptor)
    current = Path(binary).stat(follow_symlinks=False)
    require(
        fingerprint.hexdigest() == session["binary_sha256"]
        and (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns, before.st_ctime_ns)
        == (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns, after.st_ctime_ns)
        and (current.st_dev, current.st_ino) == (after.st_dev, after.st_ino),
        "actual_retained_source_bytes",
    )


class Registry:
    """Actual independently controlled TLS peer; all production clients are real."""

    def __init__(self, fixture):
        self.fixture = fixture
        self.manifest = None
        self.cancel_manifest = None
        self.blobs = {}
        self.held_digest = None
        # WireFixture creates a distinct handler class per instance. Replace
        # only this owned peer's HTTP payload, retaining its TLS/proxy/FD owners.
        handler = fixture.servers[0].RequestHandlerClass
        owner = self
        handler.do_GET = lambda request: owner.receive(request, False)
        handler.do_HEAD = lambda request: owner.receive(request, True)

    def set_model(self, manifest, blobs):
        self.manifest, self.blobs = manifest, dict(blobs)
        value = json.loads(manifest)
        models = [
            layer
            for layer in value["layers"]
            if layer["mediaType"] == "application/vnd.ollama.image.model"
        ]
        require(len(models) == 1, "actual_model_layer")
        original = blobs[models[0]["digest"]]
        require(
            len(original) == 51072 and hashlib.sha256(original).hexdigest() == GGUF_SHA256,
            "actual_model_bytes",
        )
        changed = original[:-1] + bytes([original[-1] ^ 1])
        self.held_digest = "sha256:" + hashlib.sha256(changed).hexdigest()
        self.blobs[self.held_digest] = changed
        models[0]["digest"] = self.held_digest
        self.cancel_manifest = json.dumps(value, separators=(",", ":")).encode()

    def pac(self):
        base = f"https://{self.fixture.host}:{self.fixture.origin_port}"
        selections = []
        for model in ("native-pulled", "native-cancel"):
            path = "/v2/library/" + model + "/manifests/latest"
            selections.extend(
                [
                    (base + path, f"PROXY 127.0.0.1:{self.fixture.ports['first']}"),
                    (
                        base + path + "?native=manifest",
                        f"PROXY 127.0.0.1:{self.fixture.ports['second']}",
                    ),
                ]
            )
            for blob in self.blobs:
                path = "/v2/library/" + model + "/blobs/" + blob
                selections.extend(
                    [
                        (
                            base + path,
                            f"PROXY 127.0.0.1:{self.fixture.ports['refused']}; PROXY 127.0.0.1:{self.fixture.ports['second']}",
                        ),
                        (
                            base + path + "?native=blob",
                            f"PROXY 127.0.0.1:{self.fixture.ports['second']}",
                        ),
                    ]
                )
        return (
            "function FindProxyForURL(url, host) { "
            + " ".join(
                "if (url == " + json.dumps(url) + ") return " + json.dumps(route) + ";"
                for url, route in selections
            )
            + f' return "PROXY 127.0.0.1:{self.fixture.ports["refused"]}"; }}'
        )

    def receive(self, request, head):
        fixture = self.fixture
        with fixture.lock:
            route = fixture.routes.get(request.client_address[1], "direct")
            fixture.records.append(
                {
                    "event": "origin",
                    "route": route,
                    "path": request.path,
                    "method": "HEAD" if head else "GET",
                }
            )
        parsed = urlsplit(request.path)
        manifest = re.fullmatch(
            r"/v2/library/(native-pulled|native-cancel)/manifests/latest", parsed.path
        )
        blob = re.fullmatch(
            r"/v2/library/(native-pulled|native-cancel)/blobs/(sha256:[a-f0-9]{64})", parsed.path
        )
        if manifest and not parsed.query:
            request.send_response(302)
            request.send_header(
                "Location",
                f"https://{fixture.host}:{fixture.origin_port}{parsed.path}?native=manifest",
            )
            request.send_header("Content-Length", "0")
            request.send_header("Connection", "close")
            request.end_headers()
            request.close_connection = True
            return
        if manifest and parsed.query == "native=manifest":
            payload = self.manifest if manifest[1] == "native-pulled" else self.cancel_manifest
            require(payload is not None, "peer_model_not_ready")
            self.respond(
                request, payload, head, "application/vnd.docker.distribution.manifest.v2+json"
            )
            return
        if blob and blob[2] in self.blobs:
            payload = self.blobs[blob[2]]
            bounds = request.headers.get("Range")
            start, end = 0, len(payload) - 1
            if bounds is not None:
                selected = re.fullmatch(r"bytes=([0-9]+)-([0-9]+)", bounds)
                if selected is None:
                    request.send_error(416)
                    return
                start, end = map(int, selected.groups())
                if not 0 <= start <= end < len(payload):
                    request.send_error(416)
                    return
            held = blob[2] == self.held_digest and bounds is not None and not head
            request.send_response(206 if bounds else 200)
            request.send_header("Content-Length", str(end - start + 1))
            request.send_header("Content-Type", "application/octet-stream")
            request.send_header(
                "Location", f"https://{fixture.host}:{fixture.origin_port}{parsed.path}?native=blob"
            )
            request.send_header("Connection", "close")
            if bounds:
                request.send_header("Content-Range", f"bytes {start}-{end}/{len(payload)}")
            request.end_headers()
            if not head:
                request.wfile.write(
                    payload[start : start + 1024] if held else payload[start : end + 1]
                )
                request.wfile.flush()
            if held:
                request.connection.settimeout(15)
                try:
                    closed = request.connection.recv(1) == b""
                except (ConnectionResetError, ssl.SSLEOFError):
                    closed = True
                except OSError:
                    closed = False
                with fixture.lock:
                    fixture.records.append({"event": "held_closed", "closed": closed})
            request.close_connection = True
            return
        request.send_error(404)

    @staticmethod
    def respond(request, payload, head, content_type):
        request.send_response(200)
        request.send_header("Content-Type", content_type)
        request.send_header("Content-Length", str(len(payload)))
        request.send_header("Connection", "close")
        request.end_headers()
        if not head:
            request.wfile.write(payload)
            request.wfile.flush()
        request.close_connection = True


class BoundAliasPorts:
    """Zero-byte discovery must match the acquired child before any HMAC request."""

    def __init__(self, api, proof, expected):
        self.api, self.proof, self.expected = api, dict(proof), dict(expected)

    def discover(self, *arguments):
        result = self.api.discover(*arguments, source_alias=self.proof)
        require(result == self.expected, "actual_acquired_daemon_listener")
        return result

    def open_request(self, *arguments):
        require(arguments[4] == self.expected, "actual_acquired_daemon_listener")
        return self.api.open_request(*arguments, source_alias=self.proof)


class Receiver:
    def __init__(self, options):
        self.options = options
        self.root = options.repository.resolve(strict=True)
        self.mac = self.root / rel("ergoptia.macos")
        self.output = options.output.resolve()
        self.output.mkdir(parents=True, exist_ok=False)
        # Private keys, daemon leases/model state and unfiltered logs never live
        # below the artifact directory, including when cleanup refuses.
        self.work = Path(tempfile.mkdtemp(prefix=".native-ollama-private-", dir=self.output.parent))
        os.chmod(self.work, 0o700)
        self.fixture = None
        self.daemon = None
        self.alias_owner = None
        self.session_owner = None
        self.outgoing_context = None
        self._source_close_debt = None
        self.source_hashes = {}
        self.input_hashes = {
            name: digest(getattr(options, name)) for name in ("archive", "catalogue", "launcher")
        }
        self.stage = "prepare"
        self.receipt = {
            "version": 1,
            "profile": options.profile,
            "success": False,
            "private_children_retired": False,
            "native_peers_retired": False,
        }

    def own_command(self, arguments, environment, timeout=60):
        owner = None
        with tempfile.TemporaryFile() as output:

            def register(value):
                nonlocal owner
                owner = value

            try:
                self.fixture.groups.acquire_owned(
                    arguments,
                    self.fixture.native_groups,
                    register,
                    stdin=subprocess.DEVNULL,
                    stdout=output,
                    stderr=output,
                    env=environment,
                )
                owner.wait_for_exit(timeout)
                # WNOWAIT retains the PID; only exact retirement publishes status.
                require(owner.settle(), "native_command_retirement")
                status = owner.process.returncode
                if status != 0:
                    # The closed code alone never said why `ollama create`
                    # failed; keep its exit status and a redacted output tail.
                    size = output.seek(0, os.SEEK_END)
                    output.seek(max(0, size - NATIVE_COMMAND_TAIL_BYTES))
                    fixture_host = getattr(self.fixture, "host", None)
                    self.receipt["native_command_failure"] = native_command_failure(
                        arguments,
                        status,
                        output.read(),
                        (
                            str(getattr(self, "home", "")),
                            str(getattr(self, "work", "")),
                            fixture_host if isinstance(fixture_host, str) else "",
                        ),
                    )
                require(status == 0, "actual_native_command")
                output.seek(0)
                return output.read(65536)
            finally:
                if owner is not None:
                    require(owner.settle(), "native_command_retirement")

    def copy_source(self, relative, destination):
        source = self.root / relative
        self.source_hashes[relative] = digest(source)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)

    def receiving_catalogue(self, destination, payload):
        """Project only publication routing for this private owned loopback fixture.

        The original release catalogue remains retained and source-bound; actual
        asset hashes, byte sizes and native provenance never change here.
        """
        owner_path = rel(
            "tools.build", "macos/managed-ollama/stage-macos-managed-ollama-catalogue.py"
        )
        owner_hash = digest(self.root / owner_path)
        owner = load("ollama_receiving_catalogue_owner", self.root / owner_path)
        inputs = owner.Inputs()
        inputs.admit(self.root / owner_path)
        original = inputs.read_json(self.options.catalogue)
        require(
            isinstance(original.get("assets"), dict) and bool(original["assets"]),
            "receiving_catalogue_assets",
        )
        policy_path = rel("ai", "adapters/python/managed_ollama_runtime.py")
        policy = load("ollama_receiving_catalogue_policy", self.root / policy_path)
        inputs.admit(self.root / policy_path)
        contract = (payload / "common/ai/data/managed_ollama_runtime.json").read_bytes()
        original_bytes = self.options.catalogue.read_bytes()
        require(
            hashlib.sha256(original_bytes).hexdigest() == self.input_hashes["catalogue"],
            "receiving_catalogue_input",
        )
        for host in original["assets"]:
            policy.select_asset(contract, original_bytes, host)
        channel = inputs.read_json(owner.source_file(self.root, owner.CHANNELS))[
            "unreleased_build_channel"
        ]
        plan = original["publication"]
        require(
            plan.get("mode") in ("planned-release", "unpublished-ci"),
            "receiving_catalogue_publication",
        )
        expected_plan = owner.publication(
            self.root,
            inputs,
            release=plan["mode"] == "planned-release",
            tag=plan.get("tag"),
            version=plan.get("version"),
            channel=plan.get("channel"),
        )
        require(plan == expected_plan, "receiving_catalogue_publication")
        for asset in original["assets"].values():
            expected_url = (
                "https://github.com/"
                + expected_plan["repository"]
                + "/releases/download/"
                + expected_plan["tag"]
                + "/"
                + asset["filename"]
                if expected_plan["mode"] == "planned-release"
                else ""
            )
            require(asset["url"] == expected_url, "receiving_catalogue_publication")
        projected = json.loads(original_bytes)
        projected["publication"] = owner.publication(
            self.root, inputs, release=False, tag="", version="", channel=channel
        )
        for asset in projected["assets"].values():
            asset["url"] = ""
        encoded = (json.dumps(projected, indent="\t", sort_keys=True) + "\n").encode("utf-8")
        for host in projected["assets"]:
            policy.select_asset(contract, encoded, host)
        inputs.current()
        require(digest(self.root / owner_path) == owner_hash, "receiving_catalogue_source")
        for path, (_, fingerprint) in inputs.files.items():
            if path.is_relative_to(self.root):
                self.source_hashes[path.relative_to(self.root).as_posix()] = fingerprint
        destination.write_bytes(encoded)
        self.receipt["receiving_catalogue"] = {
            "purpose": "owned-loopback-fixture",
            "original_sha256": hashlib.sha256(original_bytes).hexdigest(),
            "original_publication": original["publication"],
            "projected_sha256": hashlib.sha256(encoded).hexdigest(),
        }

    def payload(self, app):
        resources = app / "Contents/Resources"
        payload = app / f"Contents/Resources/{rel('ergoptia')}/src"
        relatives = [
            "common/core/network/data/http/redirect_policy.json",
            "common/core/network/data/download_retry.json",
            "common/core/network/data/proxy_policy.json",
            "common/core/network/adapters/python_network_proxy_policy.py",
            "common/ai/data/managed_ollama_runtime.json",
            "common/ai/adapters/python/managed_ollama_runtime.py",
            "common/ai/adapters/python/managed_source_alias.py",
            "macos/ai/adapters/source_alias_owner.py",
            "macos/ai/adapters/suspended_image_owner.py",
            "macos/ai/adapters/ollama_bootstrap_owner.py",
            "common/ai/adapters/python/managed_ollama_bootstrap.py",
            "common/ai/data/managed_ollama_bootstrap.json",
            "common/ai/adapters/python/managed_ollama_pull.py",
            "common/ai/data/managed_python_release.json",
            "macos/core/network/adapters/native_http.py",
            "macos/core/network/adapters/native_ollama_api.py",
            "macos/ai/engine/managed_bootstrap_http.py",
            "macos/ai/engine/ollama/managed_ollama_runtime.py",
            "macos/ai/engine/managed-python-release.sh",
            "macos/ai/engine/managed-python-downloads.json",
            "common/core/text/_generated/identifiers.sh",
            # The installer reads its free-space margin here (OLL-04).
            "common/core/timing/data/constants.toml",
        ]
        for relative in relatives:
            target = payload / relative
            self.copy_source(target.relative_to(resources).as_posix(), target)
        catalogue = payload / "common/ai/data/managed_ollama_release.json"
        self.receiving_catalogue(catalogue, payload)
        return payload

    @staticmethod
    def worker_environment(app):
        binary = app / "Contents/MacOS/Ergoptia"
        identity = binary.stat(follow_symlinks=False)
        return {
            "ERGOPTI_LAUNCHER_EXECUTABLE": str(binary),
            "ERGOPTI_LAUNCHER_DEVICE": str(identity.st_dev),
            "ERGOPTI_LAUNCHER_INODE": str(identity.st_ino),
        }

    def prepare(self):
        self.prepare_phase = "receiver_admission"
        require(
            getattr(self, "fixture", None) is None
            and getattr(self, "outgoing_context", None) is None,
            "actual_receiver_duplicate_prepare",
        )
        self.prepare_phase = "peer_load"
        wire = load(
            "ollama_real_native_peers", self.mac / "tests/support/core/native_http_wire_fixture.py"
        )
        self.prepare_phase = "peer_acquisition"
        self.fixture = wire.WireFixture(native=True, origin_address=REGISTRY_ADDRESS)
        self.prepare_phase = "peer_registry"
        self.registry = Registry(self.fixture)
        self.http_app = self.work / "OwnedOutgoingHTTP.app"
        self.api_app = self.work / "OwnedListenerAPI.app"
        self.prepare_phase = "payload_copy"
        self.http_payload = self.payload(self.http_app)
        self.api_payload = self.payload(self.api_app)
        self.prepare_phase = "outgoing_sources"
        http_binary = self.http_app / "Contents/MacOS/Ergoptia"
        http_binary.parent.mkdir(parents=True)
        worker = self.work / "ManagedHTTPWorker.swift"
        pac_source = self.work / "ManagedPACSource.swift"
        certificates = self.work / "ManagedCertificateAuthorities.swift"
        bootstrap_policy = self.work / "ManagedBootstrapPolicy.generated.swift"
        main = self.work / "native_http_fixture_main.swift"
        self.copy_source(
            rel("ergoptia.macos", "launcher/Sources/ErgoptiPlus/ManagedHTTPWorker.swift"), worker
        )
        for name, destination in (
            ("ManagedPACSource.swift", pac_source),
            ("ManagedCertificateAuthorities.swift", certificates),
            ("_generated/ManagedBootstrapPolicy.generated.swift", bootstrap_policy),
        ):
            self.copy_source(
                rel("ergoptia.macos", "launcher/Sources/ErgoptiPlus/") + name, destination
            )
        self.copy_source(
            rel("ergoptia.macos", "tests/support/core/native_http_fixture_main.swift"), main
        )
        # SwiftPM provides this production Clang module to the release
        # launcher. The standalone TLS worker must import the same headers.
        compatibility_module = self.work / "CPOSIXCompatibility"
        compatibility_module.mkdir(mode=0o700)
        for name in (
            "CPOSIXCompatibility.h",
            "OwnedProgramCompatibility.h",
            "LoopbackListenerCompatibility.h",
            "OwnedImageAliasCompatibility.h",
            "OwnedSuspendedImageCompatibility.h",
            "OwnedListenerEventCompatibility.h",
            "OwnedRuntimeSignatureCompatibility.h",
            "OwnedInstalledConfiguration.h",
            "OwnedChildReapingCompatibility.h",
            "OwnedVHDReportSocketIdentity.h",
        ):
            relative = rel("ergoptia.macos", "launcher/Sources/CPOSIXCompatibility/include/") + name
            destination = compatibility_module / name
            self.copy_source(relative, destination)
            require(
                digest(destination) == self.source_hashes[relative],
                "compatibility_source_copy",
            )
        (compatibility_module / "module.modulemap").write_text(
            "module CPOSIXCompatibility {\n"
            '  umbrella header "CPOSIXCompatibility.h"\n'
            "  export *\n"
            "}\n",
            encoding="utf-8",
        )
        inputs = [
            (self.root / relative, compatibility_module / Path(relative).name, frozen)
            for relative, frozen in self.source_hashes.items()
            if relative.startswith(
                rel("ergoptia.macos", "launcher/Sources/CPOSIXCompatibility/include/")
            )
        ]
        for relative, destination in [
            (
                rel("ergoptia.macos", "launcher/Sources/ErgoptiPlus/ManagedHTTPWorker.swift"),
                worker,
            ),
            (
                rel("ergoptia.macos", "launcher/Sources/ErgoptiPlus/ManagedPACSource.swift"),
                pac_source,
            ),
            (
                rel(
                    "ergoptia.macos",
                    "launcher/Sources/ErgoptiPlus/ManagedCertificateAuthorities.swift",
                ),
                certificates,
            ),
            (
                rel(
                    "ergoptia.macos",
                    "launcher/Sources/ErgoptiPlus/_generated/ManagedBootstrapPolicy.generated.swift",
                ),
                bootstrap_policy,
            ),
            (rel("ergoptia.macos", "tests/support/core/native_http_fixture_main.swift"), main),
        ]:
            inputs.append((self.root / relative, destination, self.source_hashes[relative]))
        module_map = compatibility_module / "module.modulemap"
        inputs.append((module_map, module_map, digest(module_map)))

        def execute_outgoing(arguments, **options):
            if arguments[:3] == ["/usr/bin/xcrun", "swiftc", "-parse-as-library"]:
                self.prepare_phase = "outgoing_compile"
            elif arguments[:4] == ["/usr/bin/codesign", "--force", "--sign", "-"]:
                self.prepare_phase = "outgoing_sign"
            elif arguments[:3] == ["/usr/bin/codesign", "--verify", "--strict"]:
                self.prepare_phase = "outgoing_verify"
            else:
                self.prepare_phase = "outgoing_command"
            return self.fixture._command(arguments, **options)

        self.prepare_phase = "outgoing_qualification"
        self.outgoing_context = QUALIFIED.OwnedOutgoingWorkerQualification.build(
            http_binary,
            inputs,
            [
                "/usr/bin/xcrun",
                "swiftc",
                "-parse-as-library",
                "-I",
                str(compatibility_module),
                "-framework",
                "SystemConfiguration",
                str(worker),
                str(pac_source),
                str(certificates),
                str(bootstrap_policy),
                str(main),
                "-o",
                str(http_binary),
            ],
            execute_outgoing,
            register=lambda owner: setattr(self, "outgoing_context", owner),
        )
        self.prepare_phase = "listener_copy"
        api_binary = self.api_app / "Contents/MacOS/Ergoptia"
        api_binary.parent.mkdir(parents=True)
        shutil.copy2(self.options.launcher, api_binary)
        frameworks = self.api_app / "Contents/Frameworks"
        frameworks.mkdir()
        shutil.copytree(self.options.framework, frameworks / "Sparkle.framework", symlinks=True)
        for binary in (api_binary,):
            self.prepare_phase = "listener_sign"
            self.fixture._command(["/usr/bin/codesign", "--force", "--sign", "-", str(binary)])
            self.prepare_phase = "listener_verify"
            self.fixture._command(["/usr/bin/codesign", "--verify", "--strict", str(binary)])
        self.home = self.work / "home"
        self.home.mkdir(mode=0o700)
        self.prepare_phase = "environment"
        policy = load(
            "ollama_fixture_proxy_policy",
            self.http_payload / "common/core/network/adapters/python_network_proxy_policy.py",
        )
        environment = dict(os.environ)
        for name in policy.ProxyPolicy().system_lookup_environment_exclusions + (
            "no_proxy",
            "NO_PROXY",
            "OLLAMA_MODELS",
            "OLLAMA_HOST",
            "SSL_CERT_FILE",
            "SSL_CERT_DIR",
        ):
            environment.pop(name, None)
        environment["HOME"] = str(self.home)
        # The bootstrap snapshot carries this enterprise anchor to the Go
        # transport and the native worker; system trust is never changed.
        environment.update(self.fixture.anchor_environment())
        self.clean = environment
        self.http_environment = environment | self.worker_environment(self.http_app)
        self.api_environment = environment | self.worker_environment(self.api_app)
        self.settings = self.http_app / "Contents/Resources/fixture-proxy-settings.json"
        self.settings.write_text(
            json.dumps(
                {
                    "HTTPSEnable": 1,
                    "HTTPSProxy": "127.0.0.1",
                    "HTTPSPort": self.fixture.ports["first"],
                }
            )
        )
        self.runtime = load(
            "ollama_fixture_real_runtime",
            self.http_payload / "macos/ai/engine/ollama/managed_ollama_runtime.py",
        )
        self.prepare_phase = "archive_admission"
        archive = self.options.archive.resolve(strict=True)
        require(
            archive.name
            == json.loads(self.options.catalogue.read_bytes())["assets"][
                "macos-" + ("arm64" if os.uname().machine == "arm64" else "amd64")
            ]["filename"],
            "actual_archive_name",
        )

        class Asset(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_GET(self):
                if self.path != "/" + archive.name:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(archive.stat().st_size))
                self.send_header("Connection", "close")
                self.end_headers()
                with archive.open("rb") as stream:
                    shutil.copyfileobj(stream, self.wfile, 65536)
                self.close_connection = True

        self.prepare_phase = "asset_peer"
        server = socketserver.ThreadingTCPServer(("127.0.0.1", 0), Asset)
        server.daemon_threads = True
        self.fixture.servers.append(server)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.fixture.started_servers.append(server)
        self.prepare_phase = "runtime_install"
        with patch.dict(os.environ, self.http_environment, clear=True):
            self.binary = self.runtime.install(
                time.monotonic() + 600,
                60,
                fixture_url=f"http://127.0.0.1:{server.server_address[1]}/{archive.name}",
                connect_timeout=30,
                minimum_bytes_per_second=1024,
            )
        self.prepare_phase = "api_load"
        self.api = load(
            "ollama_fixture_bound_api",
            self.api_payload / "macos/core/network/adapters/native_ollama_api.py",
        )
        self.pull = load(
            "ollama_fixture_pull_owner",
            self.api_payload / "common/ai/adapters/python/managed_ollama_pull.py",
        )
        self.alias_native = load(
            "ollama_alias_acquisition",
            self.http_payload / "macos/ai/adapters/source_alias_owner.py",
        )
        self.image_native = load(
            "ollama_suspended_native_owner",
            self.http_payload / "macos/ai/adapters/suspended_image_owner.py",
        )
        self.bootstrap_native = load(
            "ollama_bootstrap_native_owner",
            self.http_payload / "macos/ai/adapters/ollama_bootstrap_owner.py",
        )
        self.bootstrap_policy = self.bootstrap_native.BootstrapPolicy(
            self.http_payload / "common/ai/data/managed_ollama_bootstrap.json",
            policy.ProxyPolicy(),
        )
        qualification_source = rel(
            "tools", "diagnostics/macos/update/macos_qualified_outgoing_worker.py"
        )
        self.source_hashes[qualification_source] = digest(self.root / qualification_source)
        self.receipt["asset_sha256"] = digest(archive)
        self.receipt["catalogue_sha256"] = digest(self.options.catalogue)
        self.receipt["source_hashes"] = self.source_hashes
        self.receipt["outgoing_worker_sha256"] = digest(http_binary)
        self.receipt["listener_worker_sha256"] = digest(api_binary)
        self.prepare_phase = "complete"

        self.prepare_phase = "complete"

    def make_empty_session(self, deadline, port):
        with patch.dict(os.environ, self.http_environment, clear=True):
            contract_bytes, catalogue_bytes, host, contract, asset = self.runtime.inputs()
            target = self.runtime.owned_directory()
            self.runtime.native_verify(
                target,
                contract,
                asset,
                self.runtime.POLICY.receipt(contract_bytes, catalogue_bytes, host, asset),
                deadline,
            )
        observed = self.binary.stat(follow_symlinks=False)
        data = self.runtime.POLICY.private_session(
            {
                "version": 1,
                "token": secrets.token_hex(32),
                "port": str(port),
                "source_commit": asset["source_commit"],
                "asset_sha256": asset["sha256"],
                "binary_sha256": asset["binary_sha256"],
                "device": str(observed.st_dev),
                "inode": str(observed.st_ino),
            }
        )
        return self.image_native.EmptySession.acquire(
            target.parent / "ollama-native-sessions",
            data,
            register=lambda owner: setattr(self, "session_owner", owner),
        )

    def verify_alias_source(self, deadline):
        binary = self.api_app / "Contents/MacOS/Ergoptia"
        identity = binary.stat(follow_symlinks=False)
        require(
            stat.S_ISREG(identity.st_mode)
            and identity.st_uid == os.geteuid()
            and (str(identity.st_dev), str(identity.st_ino))
            == (
                self.api_environment["ERGOPTI_LAUNCHER_DEVICE"],
                self.api_environment["ERGOPTI_LAUNCHER_INODE"],
            )
            and digest(binary) == self.receipt["listener_worker_sha256"],
            "actual_listener_worker_changed",
        )
        with patch.dict(os.environ, self.http_environment, clear=True):
            contract_bytes, catalogue_bytes, host, contract, asset = self.runtime.inputs()
            return self.runtime.native_verify(
                self.binary.parent,
                contract,
                asset,
                self.runtime.POLICY.receipt(contract_bytes, catalogue_bytes, host, asset),
                deadline,
                source_alias=self.alias_owner.proof,
                source_identity={key: self.session_owner.data[key] for key in ("device", "inode")},
            )

    def start(self, producer=False):
        require(
            self.daemon is None
            and getattr(self, "alias_owner", None) is None
            and getattr(self, "session_owner", None) is None
            and getattr(self, "bootstrap_owner", None) is None
            and getattr(self, "binary_descriptor", None) is None
            and getattr(self, "_source_close_debt", None) is None,
            "actual_receiver_start_state",
        )
        deadline = time.monotonic() + 60
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            self.port = reservation.getsockname()[1]
        self.session_owner = self.make_empty_session(deadline, self.port)
        self.session_path = self.session_owner.path
        session = self.session_owner.data
        self.binary_descriptor = retained_source(self.binary, session)

        def progress():
            require(time.monotonic() < deadline, "actual_source_admission_deadline")

        self.alias_owner = self.alias_native.AliasOwner.acquire(
            self.binary.parent,
            self.binary_descriptor,
            {key: session[key] for key in ("device", "inode")},
            session["binary_sha256"],
            register=lambda owner: setattr(self, "alias_owner", owner),
            progress=progress,
        )
        # The daemon receives its network settings exactly as the product sends
        # them: one private bootstrap snapshot of the caller environment. It is
        # the only route by which SSL_CERT_FILE, the model store and an
        # explicit proxy reach the Go transport and the native worker.
        snapshot_environment = dict(self.api_environment)
        if producer:
            snapshot_environment["OLLAMA_MODELS"] = str(self.home / "producer-models")
        elif self.options.profile == "explicit-proxy":
            snapshot_environment["https_proxy"] = f"http://127.0.0.1:{self.fixture.ports['first']}"
        with patch.dict(os.environ, snapshot_environment, clear=True):
            # The fixture registry's anchor is this receiver's own: it rides the
            # same snapshot channel a caller-owned anchor would, which the macOS
            # daemon owner closes for inherited values (inherited_trust=False).
            snapshot = self.bootstrap_policy.capture(60000, inherited_trust=True)
        self.bootstrap_owner = self.bootstrap_native.EmptyNetworkBootstrap.acquire(
            self.session_owner,
            snapshot,
            register=lambda owner: setattr(self, "bootstrap_owner", owner),
        )
        request = {
            "version": 1,
            "executable": str(self.alias_owner.executable),
            "arguments": ["serve"],
            "device": session["device"],
            "inode": session["inode"],
            "session_path": str(self.session_path),
            "remaining_ms": min(30000, int((deadline - time.monotonic()) * 1000)),
            "home": str(self.home.resolve(strict=True)),
            "network_policy": str(self.http_payload / "common/core/network/data/proxy_policy.json"),
            "host": "127.0.0.1:" + str(self.port),
            **self.bootstrap_owner.fields(),
            **self.outgoing_context.fields(progress=progress),
        }
        progress()
        self.daemon = self.image_native.SuspendedImageOwner(
            self.api_app / "Contents/MacOS/Ergoptia",
            request,
            self.session_owner,
            lambda: self.verify_alias_source(deadline),
            self.outgoing_context,
            register=lambda owner: setattr(self, "daemon", owner),
            bootstrap=self.bootstrap_owner,
        )
        self.alias_owner.bind_operation(self.daemon)
        self.daemon.start()
        self.receipt["source_exec"] = (
            "same-vnode owned alias; native suspended mapped image before session bytes"
        )
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        while time.monotonic() < deadline:
            require(self.daemon.process.poll() is None, "actual_daemon_start")
            try:
                with opener.open(
                    f"http://127.0.0.1:{self.port}/api/version", timeout=1
                ) as response:
                    require(json.load(response)["version"] == "0.40.6", "actual_daemon_version")
                    with patch.dict(os.environ, self.api_environment, clear=True):
                        self.owner()
                    self.verify_alias_source(deadline)
                    return
            except (OSError, ValueError):
                time.sleep(0.1)
        raise RuntimeError("actual_daemon_readiness")

    def stop(self):
        acknowledged = True
        if self.daemon is not None:
            acknowledged = self.daemon.settle(timeout=15)
            self.receipt["suspended_image_retirement"] = self.daemon.public_receipt()
            require(self.daemon.physically_retired, "actual_daemon_retirement")
            # A pre-payload REFUSED can physically close every owner while its
            # admission correctly remains failed. Failed RETIRED close acks
            # must still fail the actual native receiving result after cleanup.
            acknowledged = acknowledged or self.daemon._refused is not None
        alias = getattr(self, "alias_owner", None)
        if alias is not None:
            alias.retire()
            self.alias_owner = None
        bootstrap = getattr(self, "bootstrap_owner", None)
        if bootstrap is not None:
            # The bootstrap file borrows the session directory: retire it first.
            bootstrap.retire()
            self.bootstrap_owner = None
        session = getattr(self, "session_owner", None)
        if session is not None:
            session.retire()
            self.session_owner = None
        descriptor = getattr(self, "binary_descriptor", None)
        if descriptor is not None:
            self.binary_descriptor = None
            try:
                os.close(descriptor)
            except BaseException as error:
                if getattr(self, "_source_close_debt", None) is None:
                    self._source_close_debt = error
        require(getattr(self, "_source_close_debt", None) is None, "actual_source_close_debt")
        self.daemon = None
        require(acknowledged, "actual_daemon_retirement_acknowledgement")

    def owner(self):
        session = self.runtime.POLICY.private_session(
            self.runtime.POLICY.metadata_bytes(self.session_path.read_bytes())
        )
        ports = BoundAliasPorts(self.api, self.alias_owner.proof, self.daemon.listener)
        owner = self.pull.PullOwner(session, str(self.binary), ports, 60, 65536)
        owner.admit(10)
        require(owner.listener == self.daemon.listener, "actual_owned_daemon_listener")
        return owner

    def retirement(self, owner):
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if owner.retirement(min(5, deadline - time.monotonic())):
                return
            time.sleep(0.05)
        raise RuntimeError("actual_operation_retirement")

    def receive_inference(self, model_name):
        """Require a completed native decode after prompt processing, not just prefill."""
        self.stage = "inference"
        with patch.dict(os.environ, self.api_environment, clear=True):
            self.owner()
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        request = urllib.request.Request(
            f"http://127.0.0.1:{self.port}/api/generate",
            method="POST",
            data=json.dumps(
                {
                    "model": model_name,
                    "prompt": "x",
                    "stream": False,
                    "options": {
                        "num_predict": INFERENCE_TOKENS,
                        "num_ctx": 64,
                        "num_gpu": 0,
                        "temperature": 0,
                    },
                }
            ).encode(),
            headers={"Content-Type": "application/json"},
        )
        with opener.open(request, timeout=60) as response:
            inference = json.load(response)
        # Retain only closed scalar metrics, never the model, prompt or response.
        self.receipt["inference"] = {
            "done": inference.get("done") is True,
            "eval_count": inference.get("eval_count")
            if type(inference.get("eval_count")) is int
            else None,
            "eval_duration_ns": inference.get("eval_duration")
            if type(inference.get("eval_duration")) is int
            else None,
        }
        require(
            inference.get("done") is True
            and type(inference.get("eval_count")) is int
            and inference["eval_count"] == INFERENCE_TOKENS
            and type(inference.get("eval_duration")) is int
            and inference["eval_duration"] > 0,
            "actual_native_inference",
        )
        return inference["eval_count"]

    def run(self):
        self.prepare()
        self.stage = "create"
        model_source = rel("tools", "diagnostics/macos/ollama/ollama_native_tiny_gguf.py")
        self.source_hashes[model_source] = digest(self.root / model_source)
        model = load("ollama_fixture_tiny_gguf", self.root / model_source)
        gguf = self.work / "native.gguf"
        model.write(gguf)
        require(
            gguf.stat().st_size == 51072 and digest(gguf) == GGUF_SHA256, "independent_gguf_vector"
        )
        modelfile = self.work / "Modelfile"
        modelfile.write_text(
            f"FROM {gguf}\nPARAMETER num_predict {INFERENCE_TOKENS}\nPARAMETER num_ctx 64\nPARAMETER num_gpu 0\nPARAMETER temperature 0\n"
        )
        self.start(producer=True)
        # Ollama 0.40.4's create client probes a loopback server for a shared
        # blob store (cmd/cmd.go, sharedBlobStore) by writing into its own
        # $HOME/.ollama/models/blobs, which then outlives the probe and breaks
        # the empty receiving store. Upload through the server API instead.
        environment = self.clean | {
            "OLLAMA_HOST": "127.0.0.1:" + str(self.port),
            "OLLAMA_CREATE_REMOTE": "1",
        }
        self.own_command(
            [str(self.binary), "create", "native-source", "-f", str(modelfile)], environment
        )
        manifests = list((self.home / "producer-models" / MANIFEST_STORE).rglob("latest"))
        require(len(manifests) == 1, "actual_created_manifest")
        manifest = manifests[0].read_bytes()
        value = json.loads(manifest)
        blobs = {}
        for layer in [value["config"], *value["layers"]]:
            path = self.home / "producer-models/blobs" / layer["digest"].replace(":", "-")
            data = path.read_bytes()
            require(
                len(data) == layer["size"]
                and "sha256:" + hashlib.sha256(data).hexdigest() == layer["digest"],
                "actual_created_blob",
            )
            blobs[layer["digest"]] = data
        self.stop()
        self.registry.set_model(manifest, blobs)
        self.fixture.pac = self.registry.pac()
        fields = {
            "ProxyAutoConfigEnable": 1,
            "ProxyAutoConfigURLString"
            if self.options.profile == "pac-url"
            else "ProxyAutoConfigJavaScript": self.fixture.pac_url
            if self.options.profile == "pac-url"
            else self.fixture.pac,
        }
        self.settings.write_text(json.dumps(fields))
        require(not (self.home / ".ollama/models").exists(), "empty_default_receiving_store")
        self.stage = "pull"
        self.start()
        model_name = f"{self.fixture.host}:{self.fixture.origin_port}/library/native-pulled:latest"
        rows = []
        with patch.dict(os.environ, self.api_environment, clear=True):
            owner = self.owner()
            pulled = False
            try:
                pulled = owner.pull(model_name, rows.append)
            except BaseException as refusal:
                # The pull owner's refusals carry one fixed lexical reason.
                # Native HTTP errors keep their closed reason on .reason.
                reason = getattr(refusal, "reason", None)
                if reason is None and len(refusal.args) == 1:
                    reason = refusal.args[0]
                self.receipt["pull_refusal"] = {
                    "exception_class": type(refusal).__name__,
                    "reason": reason if type(reason) is str and len(reason) <= 32 else None,
                }
                raise
            finally:
                self.receipt["pull_error_classes"] = pull_error_classes(rows)
                self.receipt["pull_statuses"] = pull_statuses(rows)
                if not pulled:
                    # Fixture-only facts: the random fixture host and private
                    # home are redacted; digests name the generated test model.
                    self.receipt["pull_errors"] = fixture_pull_errors(
                        rows, (self.fixture.host, str(self.home), str(self.work))
                    )
                    self.receipt["origin_requests"] = fixture_origin_requests(self.fixture)
            require(pulled, "actual_pull_success")
            require(owner.pending, "http_exit_is_not_daemon_ack")
            self.retirement(owner)
        require(not owner.pending, "actual_pull_retired")
        receiving = self.home / ".ollama/models"
        actual = list((receiving / MANIFEST_STORE).rglob("latest"))
        require(
            len(actual) == 1 and actual[0].read_bytes() == manifest, "exact_manifest_publication"
        )
        for name, data in blobs.items():
            require(
                (receiving / "blobs" / name.replace(":", "-")).read_bytes() == data,
                "exact_blob_publication",
            )
        inference_eval_count = self.receive_inference(model_name)
        self.stage = "cancel"
        with patch.dict(os.environ, self.api_environment, clear=True):
            self.owner()
        cancel_name = f"{self.fixture.host}:{self.fixture.origin_port}/library/native-cancel:latest"
        cancellation_seen = False

        def cancel_after_actual_bytes(row):
            nonlocal cancellation_seen
            if row.get("digest") == self.registry.held_digest and row.get("completed", 0) > 0:
                cancellation_seen = True
                raise KeyboardInterrupt()

        with patch.dict(os.environ, self.api_environment, clear=True):
            cancellation = self.owner()
            try:
                cancellation.pull(cancel_name, cancel_after_actual_bytes, timeout=30)
            except KeyboardInterrupt:
                pass
            require(cancellation_seen and cancellation.pending, "actual_cancelled_body")
            self.retirement(cancellation)
        require(not cancellation.pending, "actual_cancelled_operation_retired")
        require(
            len(list((receiving / MANIFEST_STORE).rglob("latest"))) == 1,
            "cancel_does_not_publish_partial_model",
        )
        snapshot = self.fixture.stats()
        require(snapshot["active"] == 0, "actual_origin_and_proxy_sockets_retired")
        origins = [row for row in snapshot["records"] if row["event"] == "origin"]
        require(
            any(row["path"].endswith("?native=manifest") for row in origins),
            "actual_full_query_reached_origin",
        )
        routes = {row["route"] for row in origins}
        require(
            routes
            == ({"first"} if self.options.profile == "explicit-proxy" else {"first", "second"}),
            "actual_full_url_route_selection",
        )
        require(
            any(
                row.get("event") == "held_closed" and row.get("closed") is True
                for row in snapshot["records"]
            ),
            "actual_cancelled_tls_peer_closed",
        )
        self.receipt.update(
            manifest_sha256=hashlib.sha256(manifest).hexdigest(),
            model_sha256=GGUF_SHA256,
            blob_sha256={name: hashlib.sha256(data).hexdigest() for name, data in blobs.items()},
            progress_rows=len(rows),
            inference_eval_count=inference_eval_count,
            native_pull_retired=True,
            native_cancel_retired=True,
            native_sockets=snapshot["active"],
            origin_requests=origins,
        )

    def close(self):
        self.stop()
        if self.outgoing_context is not None:
            self.outgoing_context.close()
            self.outgoing_context = None
        self.receipt["private_children_retired"] = True
        if self.fixture is not None:
            self.fixture.close()
            self.receipt["native_peers_retired"] = True
        for name, frozen in self.input_hashes.items():
            require(digest(getattr(self.options, name)) == frozen, "native_receiving_input_changed")
        self.receipt["input_hashes"] = self.input_hashes
        for relative, frozen in self.source_hashes.items():
            require(digest(self.root / relative) == frozen, "native_receiving_source_changed")
        # All private leases, generated account keys, CA keys and model files are
        # removed only after exact native process/group retirement.
        shutil.rmtree(self.work)


PREPARE_PHASES = frozenset(
    (
        "receiver_admission",
        "peer_load",
        "peer_acquisition",
        "peer_registry",
        "payload_copy",
        "outgoing_sources",
        "outgoing_qualification",
        "listener_copy",
        "listener_sign",
        "listener_verify",
        "environment",
        "archive_admission",
        "asset_peer",
        "runtime_install",
        "api_load",
        "complete",
    )
)


def _observe_prepare_phase(owner):
    """Best-effort closed checkpoint adds no native action or success authority."""
    try:
        if owner.stage == "prepare":
            phase = getattr(owner, "prepare_phase", None)
            owner.receipt["prepare_phase"] = (
                phase if type(phase) is str and phase in PREPARE_PHASES else "unknown"
            )
    except BaseException:
        pass


def _failure_observation(error):
    """Preserve closed failure facts without private paths, output or traceback."""
    public_classes = {
        "RuntimeError",
        "RuntimeRefusal",
        "MissingReleaseCatalogue",
        "BootstrapFailure",
        "FixtureFailure",
        "TimeoutExpired",
        "CalledProcessError",
        "FileNotFoundError",
        "PermissionError",
        "OSError",
        "ValueError",
        "TypeError",
        "KeyError",
        "ImportError",
        "AttributeError",
        "AssertionError",
        "JSONDecodeError",
    }
    public_codes = {
        "independent_gguf_vector",
        "actual_full_query_reached_origin",
        "http_exit_is_not_daemon_ack",
        "actual_daemon_version",
        "identity",
        "source",
        "actual_native_command",
        "actual_owned_daemon_listener",
        "actual_pull_success",
        "native_receiving_input_changed",
        "publish",
        "unavailable",
        "actual_origin_and_proxy_sockets_retired",
        "actual_retained_source_identity",
        "actual_archive_name",
        "session",
        "actual_daemon_retirement",
        "actual_native_inference",
        "actual_receiver_duplicate_prepare",
        "actual_pull_retired",
        "architecture",
        "archive",
        "peer_model_not_ready",
        "signature",
        "digest",
        "actual_model_bytes",
        "capability",
        "compatibility_source_copy",
        "actual_daemon_readiness",
        "deadline",
        "connect",
        "actual_listener_worker_changed",
        "exact_manifest_publication",
        "actual_daemon_retirement_acknowledgement",
        "actual_receiver_start_state",
        "actual_model_layer",
        "actual_cancelled_body",
        "actual_acquired_daemon_listener",
        "actual_created_blob",
        "actual_daemon_start",
        "actual_full_url_route_selection",
        "actual_cancelled_tls_peer_closed",
        "exact_blob_publication",
        "actual_operation_retirement",
        "actual_retained_source_bytes",
        "cancel_does_not_publish_partial_model",
        "actual_source_close_debt",
        "genuine_macos_required",
        "native_receiving_source_changed",
        "protocol",
        "runtime",
        "actual_source_admission_deadline",
        "cancelled",
        "actual_cancelled_operation_retired",
        "metadata",
        "missing-catalogue",
        "native_command_retirement",
        "actual_created_manifest",
        "empty_default_receiving_store",
    }
    observed = type(error).__name__
    code = error.args[0] if len(error.args) == 1 and type(error.args[0]) is str else None
    return {
        "exception_class": observed if observed in public_classes else "unknown",
        "code": code if code in public_codes else None,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--catalogue", type=Path, required=True)
    parser.add_argument("--launcher", type=Path, required=True)
    parser.add_argument("--framework", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--repository", type=Path, default=ROOT)
    parser.add_argument(
        "--profile", choices=("pac-inline", "pac-url", "explicit-proxy"), required=True
    )
    options = parser.parse_args()
    require(sys.platform == "darwin", "genuine_macos_required")
    owner = Receiver(options)
    failure = None
    try:
        owner.run()
    except BaseException as primary:
        failure = "native_receiving_failed"
        owner.receipt["failed_stage"] = owner.stage
        observe_failure(
            owner.receipt,
            "primary_failure",
            primary,
            prepare_owner=owner,
            class_observation=getattr(owner, "class_failure_observation", False),
        )
    try:
        owner.close()
    except BaseException as cleanup:
        failure = "native_receiving_cleanup_failed"
        observe_failure(
            owner.receipt,
            "cleanup_failure",
            cleanup,
            class_observation=getattr(owner, "class_failure_observation", False),
        )
    owner.receipt["success"] = failure is None
    owner.receipt["reason"] = failure or "complete"
    with (owner.output / "native-receiving.json").open("x", encoding="utf-8") as output:
        json.dump(owner.receipt, output, indent=2, sort_keys=True)
        output.write("\n")
    if failure is not None:
        # The receipt stays in the runner's output folder; the job log showed
        # only an exit status. Only the closed failure fields leave it.
        closed = {
            key: owner.receipt[key]
            for key in (
                "reason",
                "failed_stage",
                "prepare_phase",
                "primary_failure",
                "cleanup_failure",
                "native_command_failure",
            )
            if key in owner.receipt
        }
        closed["profile"] = options.profile
        print(
            "native model receiving refused: " + json.dumps(closed, sort_keys=True), file=sys.stderr
        )
    return 0 if failure is None else 1


if __name__ == "__main__":
    raise SystemExit(main())
