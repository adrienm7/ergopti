# ai/engine/ollama/managed_ollama_serve.py
"""Own the admitted runtime image and private daemon session through retirement."""

import argparse
import hashlib
import importlib.util
import math
import os
from pathlib import Path
import secrets
import select
import selectors
import signal
import stat
import sys
import time

DRIVER = Path(__file__).absolute().parents[3]
SHARED = DRIVER.parent / "_shared"
# Open since bc09e4584c made this owner the only Ollama macOS starts: the guard
# refused every launch, so no field run could qualify the native port. Setting
# it back to False refuses each launch with the logged reason "unavailable".
NATIVE_PRODUCTION_QUALIFIED = True


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


RUNTIME = load("ergopti_serve_runtime", Path(__file__).with_name("managed_ollama_runtime.py"))
OWNER = load("ergopti_serve_image_owner", DRIVER / "ai/adapters/suspended_image_owner.py")
ALIASES = load("ergopti_serve_alias_owner", DRIVER / "ai/adapters/source_alias_owner.py")
BOOT = load("ergopti_serve_bootstrap_owner", DRIVER / "ai/adapters/ollama_bootstrap_owner.py")
AUTHORITY = load(
    "ergopti_serve_daemon_authority", DRIVER / "ai/adapters/ollama_daemon_authority.py"
)
PROXY = load(
    "ergopti_serve_proxy_policy", SHARED / "core/network/adapters/python_network_proxy_policy.py"
)
NATIVE = load("ergopti_serve_native_helper", DRIVER / "core/network/adapters/native_http.py")
API = load("ergopti_serve_native_api", DRIVER / "core/network/adapters/native_ollama_api.py")
PULL = load("ergopti_serve_admission_owner", SHARED / "ai/adapters/python/managed_ollama_pull.py")
RELAY = load("ergopti_serve_proxy_relay", Path(__file__).with_name("managed_ollama_proxy_relay.py"))


class ServeRefusal(RuntimeError):
    """Fixed reason retains primary and cleanup failures without secret projection."""

    def __init__(self, reason, *, primary=None, cleanup=None, facts=None):
        super().__init__(reason)
        self.primary, self.cleanup = primary, cleanup
        # Bounded scalars only (an errno, an exit status), never a path or a value
        self.facts = dict(facts or {})


def serve_refusal_facts(refusal, prefix=""):
    """Name a refusal's fixed reason and its retained failures, path-free.

    Args:
        refusal: The ServeRefusal main() caught.
        prefix: The retained failure this refusal is, for a nested one.

    Returns:
        "reason", its scalar facts, then ", primary=..." and ", cleanup=..." for
        each failure it retains; a nested ServeRefusal names its own the same way.
    """
    facts = [str(refusal)] if not prefix else []
    for key, value in refusal.facts.items():
        if type(value) is int and -65535 <= value <= 65535:
            facts.append("%s%s=%d" % (prefix, key, value))
    for name in ("primary", "cleanup"):
        error = getattr(refusal, name)
        if error is None:
            continue
        if isinstance(error, ServeRefusal):
            facts.append("%s%s=%s" % (prefix, name, error))
            nested = serve_refusal_facts(error, prefix + name + "_")
            if nested:
                facts.append(nested)
        else:
            facts.append("%s%s=%s" % (prefix, name, RUNTIME.describe_refusal(error, __file__)))
    return ", ".join(facts)


class _CallerInput:
    """Borrow the caller's actual pipe; only the original guardian owns retirement.

    No extra selector, descriptor, process, deadline or signalling authority is
    acquired. EOF requests cancellation. The original selector retains its own
    once-close acknowledgement; its uncertainty must still block RETIRED.
    """

    def __init__(self, owner):
        self.owner = owner
        self.descriptor = 0
        self.eof = False
        self.selector = None
        self._key = object()
        self._registration_attempted = False
        self._unregister_attempted = False
        self._close_attempted = False
        self._close_error = None
        before = os.fstat(self.descriptor)
        if not stat.S_ISFIFO(before.st_mode):
            raise ServeRefusal("caller")
        self.identity = (before.st_dev, before.st_ino, before.st_mode)

    def current(self):
        now = os.fstat(self.descriptor)
        if (now.st_dev, now.st_ino, now.st_mode) != self.identity:
            raise ServeRefusal("caller")

    def consume(self):
        self.current()
        data = os.read(self.descriptor, 1)
        self.owner.cancelled = True
        self.eof = True
        self.detach()
        if data:
            raise ServeRefusal("protocol")
        if self.owner._retirement_deadline is None:
            raise ServeRefusal("cancelled")

    def detach(self):
        if self.selector is None or self._unregister_attempted:
            return
        self._unregister_attempted = True
        try:
            self.selector.unregister(self.descriptor)
        except BaseException as error:
            # Unknown registration retirement is debt, never a reason to skip
            # draining/reaping the original guardian or to retry this capability.
            if self.owner._cleanup_debt is None:
                self.owner._cleanup_debt = error

    def probe(self):
        if self.eof:
            return
        self.current()
        # Before the original operation/selector exists this zero-time syscall
        # can refuse EOF before source acquisition. It creates no waiter or FD.
        if select.select([self.descriptor], [], [], 0)[0]:
            self.consume()

    def attach(self, selector):
        if self.selector is not None or self._registration_attempted:
            raise ServeRefusal("state")
        self.selector = selector
        self._registration_attempted = True
        self.current()
        selector.register(self.descriptor, selectors.EVENT_READ, self._key)
        return self

    def select(self, timeout=None):
        ready = self.selector.select(timeout)
        # Caller loss wins over a coalesced ACTIVE frame. During retirement,
        # EOF is already consumed and never prevents the original drain/reap.
        if self.owner._retirement_deadline is None and any(
            key.data is self._key for key, _ in ready
        ):
            self.consume()
        return [(key, mask) for key, mask in ready if key.data is not self._key]

    def close(self):
        if self._close_attempted:
            if self._close_error is not None:
                raise self._close_error
            return
        self._close_attempted = True
        try:
            self.selector.close()
        except BaseException as error:
            self._close_error = error
            raise

    def __getattr__(self, name):
        return getattr(self.selector, name)


class ServeOwner:
    """Production source, session and namespace ownership is never derived from UI.

    The installed catalogue supplies source bytes and policy fingerprints. The
    native guardian retains its existing trusted bundle boundary and proves the
    suspended original daemon image before private key or network bytes appear.
    No /dev/fd execution, source pathname fallback, model migration or inherited
    relay materialization is performed here.
    """

    def __init__(
        self,
        port,
        timeout,
        idle_timeout,
        retirement_timeout,
        *,
        register,
        listener_event=False,
        log_directory=None,
        relay_options=None,
    ):
        if relay_options is not None and not isinstance(relay_options, RELAY.RelayOptions):
            raise ServeRefusal("protocol")
        self._relay_options = relay_options
        self.relay_decision = None
        if (
            type(port) is not int
            or not 1024 <= port <= 65535
            or any(
                type(value) not in (float, int) or not math.isfinite(value) or value <= 0
                for value in (timeout, idle_timeout, retirement_timeout)
            )
        ):
            raise ServeRefusal("protocol")
        if type(listener_event) is not bool:
            raise ServeRefusal("protocol")
        if log_directory is not None and (
            type(log_directory) is not str
            or not log_directory.startswith("/")
            or "\0" in log_directory
            or any(value in ("", ".", "..") for value in log_directory[1:].split("/"))
        ):
            raise ServeRefusal("protocol")
        self._log_directory = log_directory
        self._listener_event = listener_event
        self.port, self.idle_timeout = port, idle_timeout
        self.retirement_timeout = retirement_timeout
        self.deadline = time.monotonic() + timeout
        self.source_fd = None
        self.binary = None
        self.alias = self.session = self.bootstrap = self.authority = self.operation = None
        self._prepared = False
        self._started = False
        self._retirement_deadline = None
        self._cleanup_debt = None
        self.cancelled = False
        self._caller_input = None
        self._api_responses = []
        self._api_admission = None
        self._api_ready = False
        self._api_current = None
        self._api_acquiring = False
        register(self)

    def progress(self):
        if self._caller_input is not None:
            self._caller_input.probe()
        if self.cancelled:
            raise ServeRefusal("cancelled")
        if time.monotonic() >= self.deadline:
            raise ServeRefusal("deadline")

    def source_check(self):
        self.progress()
        if self.alias is None or self.source_fd is None:
            raise ServeRefusal("source")
        with self.alias.context():
            RUNTIME.native_verify(
                self.target,
                self.contract,
                self.asset,
                self.expected_receipt,
                self.deadline,
                source_alias=self.alias.proof,
                source_identity=self.identity,
            )
        self.progress()

    def prepare(self):
        if (
            self._prepared
            or self._started
            or self._retirement_deadline is not None
            or any(
                value is not None
                for value in (
                    self.source_fd,
                    self.alias,
                    self.session,
                    self.bootstrap,
                    self.authority,
                    self.operation,
                )
            )
        ):
            raise ServeRefusal("state")
        self.progress()
        contract_bytes, catalogue_bytes, host, self.contract, self.asset = RUNTIME.inputs()
        catalogue = RUNTIME.POLICY.metadata_bytes(catalogue_bytes)
        expected_policy = catalogue["repository_source_sha256"].get(
            "apps/ergoptia/src/_shared/ai/data/managed_ollama_bootstrap.json"
        )
        if expected_policy is None:
            raise ServeRefusal("source")
        # Capture exact inherited settings before any static system-proxy helper
        # can rewrite them. Custom stores remain raw, including relative paths.
        self.policy = BOOT.BootstrapPolicy(
            SHARED / "ai/data/managed_ollama_bootstrap.json",
            PROXY.ProxyPolicy(),
            expected_contract_sha256=expected_policy,
        )
        # macOS downloads use the system and keychain trust only: an inherited
        # SSL_CERT_FILE or SSL_CERT_DIR never reaches the daemon's snapshot, the
        # only route by which Go and the native worker would read one. The field
        # run of 2026-10-27 19:47 inherited a bundle the worker refused.
        snapshot = self.policy.capture(math.ceil(self.idle_timeout * 1000), inherited_trust=False)
        snapshot = self._decide_relay(snapshot)
        self.target = RUNTIME.owned_directory()
        self.expected_receipt = RUNTIME.POLICY.receipt(
            contract_bytes, catalogue_bytes, host, self.asset
        )
        binary = RUNTIME.native_verify(
            self.target, self.contract, self.asset, self.expected_receipt, self.deadline
        )
        self.binary = binary
        try:
            self.source_fd = os.open(binary, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
            before = os.fstat(self.source_fd)
            if (
                not stat.S_ISREG(before.st_mode)
                or before.st_uid != os.geteuid()
                or before.st_mode & 0o022
                or not before.st_mode & 0o111
                or before.st_nlink != 1
            ):
                raise ServeRefusal("source")
            self.identity = {"device": str(before.st_dev), "inode": str(before.st_ino)}
            digest = hashlib.sha256()
            offset = 0
            while chunk := os.pread(self.source_fd, 65536, offset):
                self.progress()
                digest.update(chunk)
                offset += len(chunk)
            after = os.fstat(self.source_fd)
            if digest.hexdigest() != self.asset["binary_sha256"] or (
                before.st_dev,
                before.st_ino,
                before.st_size,
                before.st_mtime_ns,
                before.st_ctime_ns,
            ) != (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns, after.st_ctime_ns):
                raise ServeRefusal("source")
            self.alias = ALIASES.AliasOwner.acquire(
                self.target,
                self.source_fd,
                self.identity,
                self.asset["binary_sha256"],
                register=lambda value: setattr(self, "alias", value),
                progress=self.progress,
            )
            data = {
                "version": 1,
                "token": secrets.token_hex(32),
                "port": str(self.port),
                "source_commit": self.asset["source_commit"],
                "asset_sha256": self.asset["sha256"],
                "binary_sha256": self.asset["binary_sha256"],
                **self.identity,
            }
            self.session = OWNER.EmptySession.acquire(
                self.target.parent / "ollama-native-sessions",
                data,
                register=lambda value: setattr(self, "session", value),
            )
            self.bootstrap = BOOT.EmptyNetworkBootstrap.acquire(
                self.session,
                snapshot,
                register=lambda value: setattr(self, "bootstrap", value),
            )
            self.authority = AUTHORITY.DaemonAuthority.acquire(
                self.session,
                register=lambda value: setattr(self, "authority", value),
            )
            self.progress()
            launcher = NATIVE._resolve_worker()
            public = {
                "version": 1,
                "executable": str(self.alias.executable),
                "arguments": ["serve"],
                **self.identity,
                "session_path": str(self.session.path),
                "remaining_ms": max(1, math.floor((self.deadline - time.monotonic()) * 1000)),
                "home": str(Path(os.environ["HOME"]).resolve(strict=True)),
                "network_policy": str(SHARED / "core/network/data/proxy_policy.json"),
                "host": "127.0.0.1:" + str(self.port),
                **self.bootstrap.fields(),
                **(
                    self.relay_decision.request_fields(self._relay_options)
                    if self.relay_decision is not None
                    else {}
                ),
            }
            if self.relay_decision is not None and self.relay_decision.outcome == "required":
                self.bootstrap.relayed = self._relayed_snapshot
            if self._log_directory is not None:
                public["log_directory"] = self._log_directory
            if self._listener_event:
                public["listener_event"] = True

            def register_operation(value):
                self.operation = value
                if self._caller_input is not None:
                    # Retain the adapter before registration can fail. The
                    # original selector remains in the original operation ledger.
                    original_selector = value._selector
                    value._selector = self._caller_input
                    self._caller_input.attach(original_selector)

            self.operation = OWNER.SuspendedImageOwner(
                launcher,
                public,
                self.session,
                self.source_check,
                None,
                register=register_operation,
                bootstrap=self.bootstrap,
            )
            self.alias.bind_operation(self.operation)
            self.authority.bind_operation(self.operation)
            self._prepared = True
            return self
        except BaseException as primary:
            if not self.retire(timeout=self.retirement_timeout):
                raise ServeRefusal(
                    "operation", primary=primary, cleanup=self._cleanup_debt
                ) from primary
            raise

    def _decide_relay(self, snapshot):
        """Ask the sign-in relay's probe about the captured route, before any seal.

        apps/ergoptia/docs/design/proxy-auth-relay.md, "macOS managed daemon". A refusal
        removes every proxy from the snapshot, as start_without_proxy_after_refusal
        does for the stock daemon; "required" is answered at release_key time.
        """
        if self._relay_options is None:
            return snapshot
        proxies = PROXY.ProxyPolicy()
        self._relay_proxy_names = tuple(proxies.system_lookup_environment_exclusions)
        try:
            launcher = NATIVE._resolve_worker()
        except NATIVE.NativeHTTPError:
            # The same resolution refuses the start below, by its own name.
            return snapshot
        self.relay_decision = RELAY.decide(
            self._relay_options,
            snapshot.environment(),
            proxies.orders["https"],
            launcher,
            remaining=max(0.001, self.deadline - time.monotonic()),
        )
        if self.relay_decision.outcome == "refused":
            return snapshot.with_environment({name: None for name in self._relay_proxy_names})
        return snapshot

    def _relayed_snapshot(self, answer):
        """The snapshot the daemon reads once the guardian answered for listen."""
        snapshot = self.bootstrap.snapshot
        if answer is not None and answer[0] == "route":
            RELAY.log("started")
            return snapshot.with_environment(
                {self.relay_decision.name: RELAY.route(answer[1], answer[2])}
            )
        reason = answer[1] if answer is not None else RELAY.UNAVAILABLE
        self.relay_decision = RELAY.refuse(self._relay_options, reason)
        return snapshot.with_environment({name: None for name in self._relay_proxy_names})

    def start(self):
        if not self._prepared or self._started or self._retirement_deadline is not None:
            raise ServeRefusal("state")
        self._started = True
        self.operation.start()
        self.authority.publish(self.operation, self.alias, self.policy.shared)
        return self

    def _register_api_response(self, response):
        if not self._api_acquiring or any(not value["closed"] for value in self._api_responses):
            raise ServeRefusal("state")
        original_close = response.close
        record = {"response": response, "attempted": False, "closed": False, "error": None}
        self._api_responses.append(record)

        def close():
            if record["attempted"]:
                if record["error"] is not None:
                    raise record["error"]
                return
            record["attempted"] = True
            try:
                original_close()
                if response._closed is not True:
                    raise ServeRefusal("cleanup")
                record["closed"] = True
            except BaseException as error:
                record["error"] = error
                raise

        record["close"] = close
        response.close = close
        return True

    def acquire_readiness(self):
        """Authenticate this original daemon's accepted socket under the serve clock.

        The shared pull owner contributes its listener/session admission only;
        no model pull, operation retirement claim or extra deadline is created.
        Every local helper is retained before selector or child acquisition.
        """
        if (
            not self._started
            or self._api_admission is not None
            or self._api_ready
            or self._api_acquiring
            or self._retirement_deadline is not None
        ):
            raise ServeRefusal("state")
        self.progress()
        if self._listener_event:
            self.operation.wait_listener_bound()
            self.progress()
        session_wire, authority_wire = self.session._written, self.authority._written
        proof = AUTHORITY.POLICY.authenticate(
            authority_wire, session_wire, self.policy.shared, os.geteuid()
        )
        if (
            proof["listener"] != self.operation.listener
            or proof["source_alias"] != self.alias.proof
        ):
            raise ServeRefusal("session")
        owner = self

        def live():
            owner.progress()
            if (
                owner._retirement_deadline is not None
                or owner.operation.active is not True
                or owner.operation.physically_retired is True
                or owner.operation._retirement_started
                or owner.operation.listener != proof["listener"]
                or owner.session._written != session_wire
                or owner.authority._written != authority_wire
            ):
                raise ServeRefusal("state")

        def current():
            live()
            owner.session.validate()
            owner.authority.validate()
            owner.operation.recheck_source()
            live()

        class RegisteredPorts:
            def discover(self, *arguments, source_alias):
                current()
                result = API.discover(
                    *arguments,
                    source_alias=source_alias,
                    register=owner._register_api_response,
                    absolute_deadline=owner.deadline,
                    progress=live,
                    pre_acquire=current,
                )
                current()
                return result

            def open_request(self, *arguments, source_alias):
                current()
                result = API.open_request(
                    *arguments,
                    source_alias=source_alias,
                    register=owner._register_api_response,
                    absolute_deadline=owner.deadline,
                    progress=live,
                    pre_acquire=current,
                )
                current()
                return result

        current()
        ports = AUTHORITY.POLICY.BoundAliasPorts(
            RegisteredPorts(), proof, self.session.data, os.geteuid()
        )
        # The API worker admits only the canonical runtime path and reads the
        # alias from the source_alias proof; the alias spelling made every
        # request exit 64 (field run of 2026-10-30 18:38, native_first_frame).
        self._api_admission = PULL.PullOwner(
            self.session.data,
            str(self.binary),
            ports,
            self.idle_timeout,
            self.policy.shared.maximum_bytes,
        )
        self._api_acquiring = True
        try:
            current()
            remaining = self.deadline - time.monotonic()
            if remaining <= 0:
                raise ServeRefusal("deadline")
            self._api_admission.admit(remaining)
            current()
            if not self._api_responses or any(not value["closed"] for value in self._api_responses):
                raise ServeRefusal("cleanup")
            self._api_current = current
            self._api_ready = True
            return self
        finally:
            self._api_acquiring = False

    def retire(self, timeout):
        """Unknown native retirement keeps the exact names and original source FD."""
        if self._retirement_deadline is None:
            if type(timeout) not in (float, int) or not math.isfinite(timeout) or timeout <= 0:
                raise ServeRefusal("protocol")
            self._retirement_deadline = time.monotonic() + timeout
            if self._caller_input is not None:
                self._caller_input.detach()
        self._api_ready = False
        # Constructor/context closure uses the same captured one-shot method.
        # An uncertain close is retained, never retried against reused descriptors.
        for record in self._api_responses:
            if not record["closed"]:
                try:
                    record["close"]()
                except BaseException as error:
                    if self._cleanup_debt is None:
                        self._cleanup_debt = error
                if not record["closed"]:
                    return False
        if self._api_acquiring:
            return False
        if self.operation is not None:
            try:
                settled = self.operation.settle(
                    timeout=max(0, self._retirement_deadline - time.monotonic())
                )
            except BaseException as error:
                if self._cleanup_debt is None:
                    self._cleanup_debt = error
                return False
            if self.operation.physically_retired is not True:
                return False
            if settled is not True and self._cleanup_debt is None:
                # The guardian's own refusal (errno) and exit status name which
                # native check refused (field run 2026-11-05 named none).
                receipt = self.operation.public_receipt()
                self._cleanup_debt = ServeRefusal(
                    "cleanup",
                    primary=self.operation._failure,
                    facts={
                        "guardian_refused": receipt.get("refused"),
                        "guardian_status": receipt.get("guardian_status"),
                    },
                )
        for owner in (self.authority, self.bootstrap, self.session, self.alias):
            if owner is not None:
                try:
                    owner.retire()
                except BaseException as error:
                    if self._cleanup_debt is None:
                        self._cleanup_debt = error
        # A live/unknown alias retains the source FD. Retire numeric references
        # before an uncertain close; a reused descriptor is never closed again.
        if self.alias is None or (not self.alias._created and not self.alias._fds):
            descriptor = self.source_fd
            self.source_fd = None
            if descriptor is not None:
                try:
                    os.close(descriptor)
                except BaseException as error:
                    if self._cleanup_debt is None:
                        self._cleanup_debt = error
        return self._cleanup_debt is None and self.source_fd is None

    def wait(self, retirement_timeout):
        while (
            self.operation._retired is None
            and self.operation._refused is None
            and not self.cancelled
        ):
            try:
                if self._caller_input is not None:
                    # Runtime cancellation does not renew or extend the startup
                    # clock, or turn that acquisition clock into a daemon TTL.
                    self._caller_input.probe()
                self.operation._pump(time.monotonic() + 1)
            except OWNER.ImageRefusal as error:
                if str(error) != "deadline":
                    raise
            if "stdout" in self.operation._eof and self.operation._retired is None:
                raise ServeRefusal("protocol")
        status = self.operation._retired[0] if self.operation._retired is not None else 78
        if not self.retire(retirement_timeout):
            return 78
        if self._log_directory is not None and self.operation.log_write_errno != 0:
            # Known write failure is a business refusal, not unknown native debt.
            # The original serve() exception path publishes failed RETIRED only
            # after this original physical owner and namespace retirement joins.
            raise ServeRefusal("logging")
        return status


def serve(
    port,
    timeout,
    idle_timeout,
    retirement_timeout,
    *,
    caller_nonce=None,
    acquire_readiness=False,
    owned_stdin=False,
    log_directory=None,
    relay_options=None,
):
    # The caller binding is public randomness, never the daemon session token.
    # Only this native owner may project its authenticated lifecycle to stdout.
    if caller_nonce is not None and (
        type(caller_nonce) is not str
        or len(caller_nonce) != 32
        or any(value not in "0123456789abcdef" for value in caller_nonce)
    ):
        raise ServeRefusal("protocol")

    if type(acquire_readiness) is not bool or (acquire_readiness and caller_nonce is None):
        raise ServeRefusal("protocol")

    if type(owned_stdin) is not bool or (owned_stdin and caller_nonce is None):
        raise ServeRefusal("protocol")

    def publish(role, status=None):
        if caller_nonce is None:
            return
        if role == "READY":
            if not owner._api_ready or owner._api_current is None:
                raise ServeRefusal("state")
            owner._api_current()
        if role in ("ACTIVE", "READY") and status is None:
            line = "ERGOPTI_MANAGED_DAEMON_V1 " + caller_nonce + " " + role
        elif role == "RETIRED" and type(status) is int and 0 <= status <= 255:
            line = "ERGOPTI_MANAGED_DAEMON_V1 " + caller_nonce + " RETIRED " + str(status)
        else:
            raise ServeRefusal("protocol")
        print(line, flush=True)

    if not NATIVE_PRODUCTION_QUALIFIED:
        # This fixed refusal occurs before any source/session/daemon acquisition.
        publish("RETIRED", 78)
        raise ServeRefusal("unavailable")
    owner = ServeOwner(
        port,
        timeout,
        idle_timeout,
        retirement_timeout,
        register=lambda value: None,
        listener_event=acquire_readiness,
        log_directory=log_directory,
        relay_options=relay_options,
    )

    def cancelled(signum, frame):
        owner.cancelled = True

    previous = {
        name: signal.signal(name, cancelled)
        for name in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)
    }
    try:
        try:
            if owned_stdin:
                owner._caller_input = _CallerInput(owner)
            owner.prepare().start()
            # start() returns only after the mapped-image ACTIVE handshake and
            # same-session authority publication. This is not socket/API readiness.
            if caller_nonce is not None:
                owner.progress()
                publish("ACTIVE")
                owner.progress()
            if acquire_readiness:
                owner.acquire_readiness()
                owner.progress()
                publish("READY")
                owner.progress()
            result = owner.wait(retirement_timeout)
        except BaseException as primary:
            if not owner.retire(retirement_timeout):
                raise ServeRefusal(
                    "operation", primary=primary, cleanup=owner._cleanup_debt
                ) from primary
            try:
                publish("RETIRED", 78)
            except BaseException as publication_error:
                raise ServeRefusal(
                    "publication", primary=primary, cleanup=publication_error
                ) from primary
            raise
        if not owner.retire(retirement_timeout):
            raise ServeRefusal("cleanup", cleanup=owner._cleanup_debt)
        # wait() and the original retire() join must both precede this marker.
        # Exit status without this marker grants no native namespace closure.
        publish("RETIRED", result)
        return result
    finally:
        for name, handler in previous.items():
            signal.signal(name, handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--timeout", type=float, required=True)
    parser.add_argument("--idle-timeout", type=float, required=True)
    parser.add_argument("--retirement-timeout", type=float, required=True)
    parser.add_argument("--caller-nonce")
    parser.add_argument("--acquire-readiness", action="store_true")
    parser.add_argument("--owned-stdin", action="store_true")
    parser.add_argument("--log-directory")
    # The sign-in relay (apps/ergoptia/docs/design/proxy-auth-relay.md): all six or none.
    parser.add_argument("--proxy-relay-receipt")
    parser.add_argument("--proxy-relay-authority")
    for name in ("dial", "handshake", "idle", "probe"):
        parser.add_argument("--proxy-relay-%s-ms" % name, type=int)
    arguments = parser.parse_args()
    relay_values = (
        arguments.proxy_relay_receipt,
        arguments.proxy_relay_authority,
        arguments.proxy_relay_dial_ms,
        arguments.proxy_relay_handshake_ms,
        arguments.proxy_relay_idle_ms,
        arguments.proxy_relay_probe_ms,
    )
    relay_options = None
    if any(value is not None for value in relay_values):
        try:
            relay_options = RELAY.RelayOptions(*relay_values)
        except ValueError:
            return 64
    if not 1024 <= arguments.port <= 65535 or any(
        not math.isfinite(value) or value <= 0
        for value in (arguments.timeout, arguments.idle_timeout, arguments.retirement_timeout)
    ):
        return 64
    try:
        return serve(
            arguments.port,
            arguments.timeout,
            arguments.idle_timeout,
            arguments.retirement_timeout,
            caller_nonce=arguments.caller_nonce,
            acquire_readiness=arguments.acquire_readiness,
            owned_stdin=arguments.owned_stdin,
            log_directory=arguments.log_directory,
            relay_options=relay_options,
        )
    except ServeRefusal as refusal:
        # The driver logs this line. The reason is a fixed word, never a path
        # or a value (field run 2026-10-30 17:37: the daemon exited before
        # READY with no trace of which check refused it). A startup failure
        # whose cleanup failed too carried both errors yet printed only
        # "operation" (field run 2026-11-05): both are named, path-free.
        try:
            facts = serve_refusal_facts(refusal)
        except Exception:
            # Naming the failures must never cost the line the driver logs
            facts = str(refusal)
        print("Managed Ollama daemon admission refused: %s." % facts, file=sys.stderr)
        return 78
    except Exception as error:
        print(
            "Managed Ollama daemon admission refused: %s."
            % RUNTIME.describe_refusal(error, __file__),
            file=sys.stderr,
        )
        return 78


if __name__ == "__main__":
    raise SystemExit(main())
