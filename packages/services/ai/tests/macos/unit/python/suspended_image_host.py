# ai/tests/macos/unit/python/suspended_image_host.py
"""Scripted host for the suspended-image adapters: files are real, the rest is fake.

The guardian process, the clock and the readiness wait do not exist on a Linux
runner, so each is replaced at the module boundary. Descriptors and pipes stay
real, which keeps closing, blocking mode and namespace checks observable.
"""

import atexit
import functools
import importlib.machinery
import importlib.util
import os
import selectors
import subprocess
import tempfile
from pathlib import Path
from types import SimpleNamespace

ADAPTERS = Path(__file__).resolve().parents[4].joinpath("src", "macos", "adapters")
GUARDIAN_PID = 4242
SERVER_PID = 5151
NONCE = "0123456789abcdef" * 2

FAKE_GUARDIAN = """
class TrustedNativeGuardian:
    events = []
    acquire_error = None
    close_error = None

    @classmethod
    def acquire(cls, launcher, *, progress, register):
        value = cls()
        value.launcher, value.progress = launcher, progress
        value.events = []
        register(value)
        progress()
        return value

    def bind_operation(self, operation):
        self.events.append(("bind", operation))

    def validate(self, *, progress):
        progress()
        self.events.append(("validate",))

    def close(self):
        self.events.append(("close", self.events[0][1]._guardian_retirement_proven))
        if self.close_error is not None:
            raise self.close_error
"""


@functools.cache
def compiled(source):
    return compile(source.read_bytes(), str(source), "exec")


class CompiledOnceLoader(importlib.machinery.SourceFileLoader):
    def get_code(self, fullname):
        return compiled(Path(self.path).resolve())


def load_module(name, path):
    """A fresh module per test; the source is compiled once per run."""
    loader = CompiledOnceLoader(name, str(path))
    specification = importlib.util.spec_from_file_location(name, path, loader=loader)
    module = importlib.util.module_from_spec(specification)
    loader.exec_module(module)
    return module


def private_root(on_cleanup):
    temporary = tempfile.TemporaryDirectory()
    on_cleanup(temporary.cleanup)
    return Path(temporary.name).resolve()


def linked_adapter(root, name):
    """Link one source into a private tree, so its siblings can be fakes."""
    adapters = root / "ai/adapters"
    adapters.mkdir(parents=True)
    (adapters / name).symlink_to(ADAPTERS / name)
    return adapters / name


@functools.cache
def owner_path():
    """The owner beside the fake guardian; nothing writes there, so tests share it."""
    path = linked_adapter(private_root(atexit.register), "suspended_image_owner.py")
    path.with_name("trusted_native_guardian.py").write_text(FAKE_GUARDIAN)
    return path


class OsBoundary:
    """The real os module, except for the functions a test assigns on it."""

    def __getattr__(self, name):
        return getattr(os, name)


def altered(status, **changes):
    """Copy a stat result with chosen fields replaced."""
    fields = {name: getattr(status, name) for name in dir(status) if name.startswith("st_")}
    fields.update(changes)
    return SimpleNamespace(**fields)


class FakeProcess:
    """Stand-in for Popen: real pipes, no child."""

    host = None

    def __init__(self, argv, **keywords):
        host = self.host
        host.spawned.append((argv, keywords))
        host.events.append("spawn")
        if host.spawn_error is not None:
            raise host.spawn_error
        self.pid = GUARDIAN_PID
        self.returncode = None
        self._child_created = True
        stdin_read, stdin_write = os.pipe()
        stdout_read, host.stdout = os.pipe()
        stderr_read, host.stderr = os.pipe()
        host.descriptors += [stdin_read, host.stdout, host.stderr]
        self.stdin = os.fdopen(stdin_write, "wb", buffering=0)
        self.stdout = os.fdopen(stdout_read, "rb", buffering=0)
        self.stderr = os.fdopen(stderr_read, "rb", buffering=0)
        self.streams = (self.stdin, self.stdout, self.stderr)
        host.process = self

    def wait(self, timeout=None):
        self.host.wait_timeouts.append(timeout)
        if self.host.exit_status is None:
            raise subprocess.TimeoutExpired("guardian", timeout)
        self.returncode = self.host.exit_status
        return self.returncode


class FakeSelector:
    """Real registration, with waiting replaced by the fake clock."""

    def __init__(self, host):
        self.host = host
        self.actual = selectors.DefaultSelector()

    def register(self, *arguments):
        return self.actual.register(*arguments)

    def unregister(self, stream):
        return self.actual.unregister(stream)

    def select(self, timeout):
        self.host.select_timeouts.append(timeout)
        ready = self.actual.select(0)
        self.host.now += self.host.select_cost if ready else timeout
        return ready

    def close(self):
        self.host.selector_closes += 1
        self.actual.close()
        if self.host.selector_close_error is not None:
            raise self.host.selector_close_error


class Collaborator:
    """Session, outgoing worker or bootstrap that records what the owner asks."""

    def __init__(self, host, name, fields=None):
        self.host, self.name, self.values = host, name, fields
        self.operation = self.progress = None
        self.on_validate = lambda: None

    def bind_operation(self, operation):
        self.host.events.append(self.name + ".bind")
        self.operation = operation

    def validate(self):
        self.host.events.append(self.name + ".validate")
        self.on_validate()

    def fields(self, progress=None):
        self.progress = progress
        self.host.events.append(self.name + ".fields")
        return dict(self.values)

    def release_key(self, operation):
        self.host.events.append((self.name + ".release", operation.image_ready, operation.active))


OUTGOING = {
    "outgoing_worker": "/worker",
    "outgoing_device": "3",
    "outgoing_inode": "9",
    "outgoing_sha256": "ab" * 32,
}


class Host:
    """One loaded owner module whose guardian replies from a script."""

    def __init__(self, test):
        self.module = load_module("suspended_image_owner_under_test", owner_path())
        self.now = 1000.0
        self.events, self.spawned, self.descriptors, self.writes = [], [], [], []
        self.wait_timeouts, self.select_timeouts = [], []
        self.select_cost = 0
        self.selector_closes = 0
        self.selector_close_error = self.spawn_error = self.process = None
        self.exit_status = 0
        # Each entry replaces one stdin write: an exception or a byte count.
        self.write_script = []
        # Complete stdin line -> what the guardian then does.
        self.replies = {}
        self.pending = b""
        self.os = OsBoundary()
        self.os.write = self.write
        process = type("ScriptedProcess", (FakeProcess,), {"host": self})
        self.module.os = self.os
        self.module.time = SimpleNamespace(monotonic=lambda: self.now)
        self.module.selectors = SimpleNamespace(
            DefaultSelector=lambda: FakeSelector(self), EVENT_READ=selectors.EVENT_READ
        )
        self.module.subprocess = SimpleNamespace(
            Popen=process,
            PIPE=subprocess.PIPE,
            TimeoutExpired=subprocess.TimeoutExpired,
        )
        self.session = Collaborator(self, "session")
        self.outgoing = Collaborator(self, "outgoing", OUTGOING)
        self.owner = None
        test.addCleanup(self.release)

    def release(self):
        for descriptor in self.descriptors:
            self.close(descriptor)
        if self.process is not None:
            for stream in self.process.streams:
                try:
                    stream.close()
                except OSError:
                    pass

    @staticmethod
    def close(descriptor):
        try:
            os.close(descriptor)
        except OSError:
            pass

    def write(self, descriptor, data):
        """Owner writes: count, script and answer them instead of a real child."""
        self.writes.append(bytes(data))
        outcome = self.write_script.pop(0) if self.write_script else len(data)
        if isinstance(outcome, BaseException):
            raise outcome
        self.pending += data[: max(0, outcome)]
        while b"\n" in self.pending:
            line, _, self.pending = self.pending.partition(b"\n")
            self.events.append("line:" + line.decode()[:8])
            self.replies.get(line if line in self.replies else "request", lambda: None)()
        return outcome

    def say(self, *lines):
        """Answer on the guardian's stdout."""
        os.write(self.stdout, b"".join(b"V1 " + line.encode() + b"\n" for line in lines))

    def end(self):
        """Close the guardian's two output pipes."""
        for descriptor in (self.stdout, self.stderr):
            self.descriptors.remove(descriptor)
            os.close(descriptor)

    def build(self, *, outgoing=True, bootstrap=None, source_check=None, register=None, **request):
        """Construct an owner; remaining_ms gives a startup deadline at 1003."""
        fields = {
            "remaining_ms": 3000,
            "device": "1",
            "inode": "77",
            "session_path": "/sessions/daemon-" + NONCE + ".json",
            **(OUTGOING if outgoing else {}),
            **request,
        }

        def remember(owner):
            self.events.append("register")
            self.owner = owner

        return self.module.SuspendedImageOwner(
            "/launcher",
            fields,
            self.session,
            source_check or (lambda: self.events.append("source")),
            self.outgoing if outgoing else None,
            register=register or remember,
            **({} if bootstrap is None else {"bootstrap": bootstrap}),
        )

    def ready(self, **changes):
        """The IMAGE_READY line for this request, with chosen fields replaced."""
        fields = {
            "pid": SERVER_PID,
            "uid": self.os.geteuid(),
            "seconds": 123,
            "microseconds": 456,
            "device": 1,
            "inode": 77,
            **changes,
        }
        return "IMAGE_READY " + " ".join(str(value) for value in fields.values())

    def script(self, *, before=(), closing=("OUTGOING_CLOSED 0", "RETIRED 143 1 1 0 0 0 0")):
        """The nominal guardian: prove, activate, then retire on CANCEL."""

        def cancel():
            self.say(*closing)
            self.end()

        self.replies = {
            "request": lambda: self.say(*before, self.ready()),
            b"ACTIVATE": lambda: self.say("ACTIVE"),
            b"CANCEL": cancel,
        }

    def started(self, *, before=(), closing=None, **options):
        owner = self.build(**options)
        if closing is None:
            self.script(before=before)
        else:
            self.script(before=before, closing=closing)
        owner.start()
        return owner
