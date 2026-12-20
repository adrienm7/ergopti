# ai/engine/ollama/managed_ollama_pull.py
"""Receive one source-qualified daemon pull without releasing unknown work."""

import argparse
import importlib.util
import math
import os
from pathlib import Path
import re
import select
import signal
import sys
import time

DRIVER = Path(__file__).resolve().parents[3]
SHARED = DRIVER.parent / "_shared"


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    sys.modules[name] = module
    specification.loader.exec_module(module)
    return module


RUNTIME = load("ergopti_pull_native_runtime", Path(__file__).with_name("managed_ollama_runtime.py"))
PULL = load("ergopti_pull_owner", SHARED / "ai/adapters/python/managed_ollama_pull.py")
SESSIONS = load("ergopti_pull_sessions", SHARED / "ai/adapters/python/managed_ollama_sessions.py")
RECEIPT = load(
    "ergopti_pull_private_receipt", SHARED / "ai/adapters/python/managed_operation_receipt.py"
)
PORTS = load("ergopti_pull_native_ports", DRIVER / "core/network/adapters/native_ollama_api.py")
AUTH = load(
    "ergopti_pull_authority", SHARED / "ai/adapters/python/managed_ollama_operation_authority.py"
)
CLEANUP = load("ergopti_pull_cleanup", Path(__file__).with_name("managed_ollama_cleanup.py"))
POLICY = PULL.POLICY


class Cancelled(BaseException):
    """Owner cancellation; native ports join before this reaches their caller."""


class Cancellation:
    def __init__(self):
        self.requested = False
        self.retiring = False

    def signal(self, signum, frame):
        self.requested = True
        # Repeated cancellation cannot abandon a retirement request which is
        # already physically closing native helpers under its original clock.
        if not self.retiring:
            raise Cancelled()


def request(deadline):
    data = bytearray()
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise POLICY.RuntimeRefusal("deadline")
        if not select.select([sys.stdin.fileno()], [], [], remaining)[0]:
            raise POLICY.RuntimeRefusal("deadline")
        chunk = os.read(sys.stdin.fileno(), 4096)
        if not chunk:
            break
        data.extend(chunk)
        if len(data) > 65536:
            raise POLICY.RuntimeRefusal("protocol")
    value = POLICY.metadata_bytes(bytes(data))
    if (
        set(value) != {"version", "model", "port", "nonce", "receipt_path", "anchor"}
        or type(value["version"]) is not int
        or value["version"] != 2
        or type(value["port"]) is not int
        or not 1024 <= value["port"] <= 65535
        or not isinstance(value["model"], str)
        or re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9./_:-]*", value["model"]) is None
        or not isinstance(value["nonce"], str)
        or re.fullmatch(NONCE_PATTERN, value["nonce"]) is None
        or not isinstance(value["receipt_path"], str)
        or not Path(value["receipt_path"]).is_absolute()
    ):
        raise POLICY.RuntimeRefusal("protocol")
    return value


def select_owner(value, deadline, idle_timeout, maximum_bytes):
    contract_bytes, catalogue_bytes, host, contract, asset = RUNTIME.inputs()
    try:
        binary = RUNTIME.native_verify(
            RUNTIME.owned_directory(),
            contract,
            asset,
            RUNTIME.POLICY.receipt(contract_bytes, catalogue_bytes, host, asset),
            deadline,
        )
    except RUNTIME.POLICY.RuntimeRefusal as error:
        if str(error) != "runtime":
            raise
        return select_alias_owner(
            value,
            deadline,
            idle_timeout,
            maximum_bytes,
            contract_bytes,
            catalogue_bytes,
            host,
            contract,
            asset,
        )
    actual = os.stat(binary, follow_symlinks=False)
    expected = {
        "source_commit": asset["source_commit"],
        "binary_sha256": asset["binary_sha256"],
        "asset_sha256": asset["sha256"],
        "device": str(actual.st_dev),
        "inode": str(actual.st_ino),
    }

    def authenticate(session, remaining):
        owner = PULL.PullOwner(session, str(binary), PORTS, idle_timeout, maximum_bytes)
        try:
            owner.admit(remaining)
        except (POLICY.RuntimeRefusal, PORTS.ENGINE.NativeHTTPError, OSError):
            raise SESSIONS.POLICY.RuntimeRefusal("session") from None
        return owner

    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise POLICY.RuntimeRefusal("deadline")
    owner = SESSIONS.select(
        binary.parent.parent / "ollama-native-sessions",
        value["port"],
        expected,
        authenticate,
        remaining,
    )
    owner.contract_sha256 = AUTH.digest(contract_bytes)
    owner.catalogue_sha256 = AUTH.digest(catalogue_bytes)
    return owner


def select_alias_owner(
    value,
    deadline,
    idle_timeout,
    maximum_bytes,
    contract_bytes,
    catalogue_bytes,
    host,
    contract,
    asset,
):
    """A sealed sidecar only supplies a claim; re-admit catalogue and actual socket."""
    import stat

    source = load(
        "ergopti_pull_daemon_authority", DRIVER / "ai/adapters/ollama_daemon_authority.py"
    )
    bootstrap = load(
        "ergopti_pull_bootstrap_policy", DRIVER / "ai/adapters/ollama_bootstrap_owner.py"
    )
    proxy = load(
        "ergopti_pull_bootstrap_proxy",
        SHARED / "core/network/adapters/python_network_proxy_policy.py",
    )
    catalogue = RUNTIME.POLICY.metadata_bytes(catalogue_bytes)
    expected_policy = catalogue["repository_source_sha256"].get(
        "static/ergopti_plus/_shared/ai/data/managed_ollama_bootstrap.json"
    )
    if expected_policy is None:
        raise POLICY.RuntimeRefusal("session")
    policy = bootstrap.BootstrapPolicy(
        SHARED / "ai/data/managed_ollama_bootstrap.json",
        proxy.ProxyPolicy(),
        expected_contract_sha256=expected_policy,
    )
    target = RUNTIME.owned_directory()
    binary = target / contract["binary_path"]
    actual = os.stat(binary, follow_symlinks=False)
    if not stat.S_ISREG(actual.st_mode) or actual.st_uid != os.geteuid() or actual.st_mode & 0o022:
        raise POLICY.RuntimeRefusal("session")
    expected = {
        "source_commit": asset["source_commit"],
        "binary_sha256": asset["binary_sha256"],
        "asset_sha256": asset["sha256"],
        "device": str(actual.st_dev),
        "inode": str(actual.st_ino),
    }
    candidate = None

    def progress():
        if deadline - time.monotonic() <= 0:
            raise POLICY.RuntimeRefusal("deadline")

    def read_candidate(directory, name):
        nonlocal candidate
        try:
            session, claim = source.read_pair(
                directory, name, policy.shared, os.geteuid(), progress=progress
            )
        except Exception as error:
            if getattr(error, "cleanup", None) is not None:
                # Unknown descriptor closure forbids any successor admission.
                raise
            # A cleanup wrapper preserves cancellation as a distinct primary;
            # do not turn it into permission to authenticate another candidate.
            for interruption in (getattr(error, "primary", None), getattr(error, "cleanup", None)):
                if isinstance(interruption, BaseException) and not isinstance(
                    interruption, Exception
                ):
                    raise interruption
            raise SESSIONS.POLICY.RuntimeRefusal("session") from None
        candidate = session, claim
        return session

    def authenticate(session, remaining):
        if candidate is None or candidate[0] is not session:
            raise SESSIONS.POLICY.RuntimeRefusal("session")
        claim = candidate[1]
        try:
            RUNTIME.native_verify(
                target,
                contract,
                asset,
                RUNTIME.POLICY.receipt(contract_bytes, catalogue_bytes, host, asset),
                deadline,
                source_alias=claim["source_alias"],
                source_identity={"device": session["device"], "inode": session["inode"]},
            )
            ports = source.POLICY.BoundAliasPorts(PORTS, claim, session, os.geteuid())
            owner = PULL.PullOwner(session, str(binary), ports, idle_timeout, maximum_bytes)
            owner.source_alias = claim["source_alias"]
            progress()
            owner.admit(deadline - time.monotonic())
        except (
            RUNTIME.POLICY.RuntimeRefusal,
            POLICY.RuntimeRefusal,
            source.POLICY.AuthorityRefusal,
            PORTS.ENGINE.NativeHTTPError,
            OSError,
        ):
            raise SESSIONS.POLICY.RuntimeRefusal("session") from None
        return owner

    progress()
    owner = SESSIONS.select(
        target.parent / "ollama-native-sessions",
        value["port"],
        expected,
        authenticate,
        deadline - time.monotonic(),
        read_candidate=read_candidate,
    )
    owner.contract_sha256 = AUTH.digest(contract_bytes)
    owner.catalogue_sha256 = AUTH.digest(catalogue_bytes)
    return owner


def pull_bytes_line(layers, progress):
    """The pull's byte line, summed over the layers seen so far.

    Each Ollama frame counts one layer: the weights, then the small template,
    licence and parameter layers, each from zero. Printing one layer's figures
    sent the window back to 0 % after the weights.
    """
    total = progress["total"]
    layers[progress.get("digest", "")] = (min(progress["completed"], total), total)
    done = sum(layer[0] for layer in layers.values())
    size = sum(layer[1] for layer in layers.values())
    return "OLLAMA_PULL_BYTES " + str(done) + " " + str(size)


def execute(
    value,
    *,
    owner_factory,
    idle_timeout,
    maximum_bytes,
    deadline,
    retirement_timeout,
    cancellation,
    emit,
    private_receipt,
    before_submit=None,
    on_retirement_clock=None,
    on_completion=None,
):
    """Own local request closure separately from authenticated daemon retirement."""
    owner = None
    status = 78
    try:
        owner = owner_factory(value, deadline, idle_timeout, maximum_bytes)
        if cancellation.requested:
            raise Cancelled()
        if before_submit is not None:
            before_submit(owner)
        status = 0 if owner.pull(value["model"], emit, timeout=None) else 1
        if status == 1:
            emit({"outcome": getattr(owner, "outcome", "unknown")})
    except Cancelled:
        status = 130
    except Exception:
        status = 78
    finally:
        cancellation.retiring = True
        retired = owner is None or not owner.submitted
        if owner is not None and owner.pending:
            retirement_deadline = time.monotonic() + retirement_timeout
            try:
                if on_retirement_clock is not None:
                    on_retirement_clock(retirement_deadline)
                while True:
                    remaining = retirement_deadline - time.monotonic()
                    if remaining <= 0:
                        break
                    if owner.retirement(remaining):
                        retired = True
                        break
                    time.sleep(min(0.1, max(0, retirement_deadline - time.monotonic())))
            except Exception:
                retired = False
        # A canceled/malformed constructor is physically joined by the native
        # port before returning. It cannot prove an unknown daemon operation.
        local_closed = owner is None or not owner.submitted or owner.request_finished
        if not retired or not local_closed:
            status = 78
        session = owner.session if owner is not None else {}
        proof = {
            "version": 1,
            "nonce": value["nonce"],
            "state": "retired" if retired and local_closed else "pending",
            "worker_status": status,
            "source_admitted": owner is not None and owner.admitted,
            "listener_bound": owner is not None and owner.listener is not None,
            "request_reaped": local_closed,
            "daemon_operation_retired": retired,
            "operation": owner.operation if owner is not None and owner.submitted else "",
            "source_commit": session.get("source_commit", ""),
            "binary_sha256": session.get("binary_sha256", ""),
            "asset_sha256": session.get("asset_sha256", ""),
        }
        if on_completion is not None:
            on_completion(proof)
        private_receipt.publish(proof)
    return status


# The caller's operation identity, a hs.host.uuid() string.
NONCE_PATTERN = r"[A-Za-z0-9-]{36}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--admission-timeout", type=float, required=True)
    parser.add_argument("--idle-timeout", type=float, required=True)
    parser.add_argument("--retirement-timeout", type=float, required=True)
    parser.add_argument("--maximum-bytes", type=int, required=True)
    # The reserved receipt and the nonce also travel on the command line, so a
    # request refused while it is read still closes the caller's task slot
    # (Mac field report 2026-10-30 21:01: such a pull left the receipt empty).
    parser.add_argument("--receipt-path", required=True)
    parser.add_argument("--nonce", required=True)
    options = parser.parse_args()
    if (
        any(
            not math.isfinite(value) or value <= 0
            for value in (
                options.admission_timeout,
                options.idle_timeout,
                options.retirement_timeout,
            )
        )
        or not 1 <= options.maximum_bytes <= 65536
        or not Path(options.receipt_path).is_absolute()
        or re.fullmatch(NONCE_PATTERN, options.nonce) is None
    ):
        return 64
    cancellation = Cancellation()
    for name in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(name, cancellation.signal)
    deadline = time.monotonic() + options.admission_timeout
    try:
        with RECEIPT.ReservedReceipt(options.receipt_path) as private_receipt:
            # Set once execute() may submit work: from then on only its own
            # receipt can prove the daemon side retired.
            dispatched = False
            try:
                value = request(deadline)
                if value["receipt_path"] != options.receipt_path or value["nonce"] != options.nonce:
                    raise POLICY.RuntimeRefusal("protocol")

                layers = {}

                def emit(progress):
                    # Native error/status strings may include request URLs. UI
                    # receives only independent bounded byte progress or a scalar.
                    if "completed" in progress and "total" in progress:
                        print(pull_bytes_line(layers, progress), flush=True)
                    elif progress.get("status") == "success":
                        print("OLLAMA_PULL_COMPLETE", flush=True)
                    elif "outcome" in progress:
                        print("OLLAMA_PULL_OUTCOME " + progress["outcome"], flush=True)
                    elif "error" in progress:
                        print("OLLAMA_PULL_ERROR " + error_class(progress["error"]), flush=True)
                    elif "status" in progress:
                        print("OLLAMA_PULL_STATUS " + status_word(progress["status"]), flush=True)

                files = AUTH.OperationFiles(value["anchor"], value["nonce"])
                try:
                    policy = {
                        "retirement_ms": math.ceil(options.retirement_timeout * 1000),
                        "idle_ms": math.ceil(options.idle_timeout * 1000),
                        "maximum_bytes": options.maximum_bytes,
                    }
                    if max(policy["retirement_ms"], policy["idle_ms"]) > (1 << 31) - 1:
                        raise AUTH.AuthorityRefusal()
                    dispatched = True
                    result = execute(
                        value,
                        owner_factory=select_owner,
                        idle_timeout=options.idle_timeout,
                        maximum_bytes=options.maximum_bytes,
                        deadline=deadline,
                        retirement_timeout=options.retirement_timeout,
                        cancellation=cancellation,
                        emit=emit,
                        private_receipt=private_receipt,
                        before_submit=lambda owner: files.bind(
                            owner, policy, POLICY.private_session, PORTS.listener
                        ),
                        on_retirement_clock=lambda stop: files.seal_window(
                            stop, CLEANUP.boot_session
                        ),
                        on_completion=lambda proof: (
                            files.remove()
                            if proof["state"] == "retired" and not files.sealed
                            else None
                        ),
                    )
                    return result
                finally:
                    files.close()
            except Cancelled:
                if not dispatched:
                    publish_pre_dispatch_refusal(private_receipt, options.nonce, 130)
                raise
            except Exception:
                if not dispatched:
                    publish_pre_dispatch_refusal(private_receipt, options.nonce, 78)
                raise
    except Cancelled:
        return 130
    except Exception as error:
        # Field run of 2026-10-30 20:47: the pull exited 78 after 30 s with no
        # trace of which check refused it.
        print(
            "Managed Ollama pull admission refused: %s."
            % RUNTIME.describe_refusal(error, __file__),
            file=sys.stderr,
        )
        return 78


# Closed vocabularies for the pull's non-byte rows: Ollama's status and error
# strings carry digests, paths and URLs, which never reach the log. Field run
# of 2026-10-30 23:10: a pull exited 1 after its last byte row and nothing
# said which row ended it.
STATUS_WORDS = {
    "pulling manifest": "pulling_manifest",
    "verifying sha256 digest": "verifying_digest",
    "writing manifest": "writing_manifest",
    "removing unused layers": "removing_unused_layers",
}
ERROR_CLASSES = (
    ("digest mismatch", "digest_mismatch"),
    ("no space left", "no_space"),
    ("not enough space on the disk", "no_space"),
    ("permission denied", "permission_denied"),
    ("context canceled", "cancelled"),
    ("max retries", "max_retries"),
    # Before "manifest": Ollama prefixes a failed fetch with "pull model manifest".
    ("deadline exceeded", "timeout"),
    ("timeout", "timeout"),
    ("certificate", "certificate"),
    ("tls", "certificate"),
    ("no such host", "dns"),
    ("connection refused", "connection"),
    ("connection reset", "connection"),
    ("unexpected eof", "connection"),
    ("too many requests", "rate_limited"),
    ("manifest", "manifest"),
    ("file does not exist", "not_found"),
)


def status_word(status):
    """Name one Ollama pull status without its digest."""
    if status in STATUS_WORDS:
        return STATUS_WORDS[status]
    if status.startswith("pulling "):
        return "pulling_layer"
    if status.startswith("couldn't remove unused layers"):
        return "unused_layers_not_removed"
    return "other"


def error_class(error):
    """Name one Ollama pull error without its paths or URLs."""
    lowered = error.lower()
    for marker, name in ERROR_CLASSES:
        if marker in lowered:
            return name
    return "other"


def publish_pre_dispatch_refusal(private_receipt, nonce, status):
    """Close a refusal that happened before any daemon work could be submitted.

    Field run of 2026-10-30 20:47, 20:56 and 21:05: each refused pull left its
    reserved receipt empty, so the menu kept the exact task slot and logged
    that the pull "could not be settled".
    """
    if private_receipt.published:
        return
    try:
        private_receipt.publish(
            {
                "version": 1,
                "nonce": nonce,
                "state": "retired",
                "worker_status": status,
                "source_admitted": False,
                "listener_bound": False,
                "request_reaped": True,
                "daemon_operation_retired": True,
                "operation": "",
                "source_commit": "",
                "binary_sha256": "",
                "asset_sha256": "",
            }
        )
    except Exception as error:
        print(
            "Managed Ollama pull refusal receipt was not published: %s."
            % RUNTIME.describe_refusal(error, __file__),
            file=sys.stderr,
        )


if __name__ == "__main__":
    raise SystemExit(main())
