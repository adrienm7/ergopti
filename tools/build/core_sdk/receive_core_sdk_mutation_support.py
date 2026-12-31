"""Fakes and fixtures shared by the mutation tests of receive_core_sdk."""

import hashlib
import importlib.util
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))


from mutation_support import CORE_SDK, HERE

CORE = HERE / "core_sdk"


# The owner refuses a source whose links or times change while it works, and another
# test may link the whole checkout at that moment: these two files are ours alone.
OWNED = tempfile.TemporaryDirectory()
for NAME in ("receive_core_sdk.py", "operational_core_source.py"):
    shutil.copy(CORE / NAME, OWNED.name)


SPEC = importlib.util.spec_from_file_location(
    "receive_sdk", Path(OWNED.name).resolve() / "receive_core_sdk.py"
)


RECEIVE = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(RECEIVE)


# The upstream Karabiner source folder, not a folder of this repository.
UPSTREAM_TREE = "src"
SHA = "a" * 40


MIB = 1024 * 1024


CONTROLS = [
    "real_owned_child_exit",
    "live_child_socket_EOF",
    "actual_owned_child_exec",
    "real_monitor_EBADF",
    "real_socket_EBADF",
    "already_reaped_owned_child",
]


SDK_NAMES = [
    "operational_core_source.py",
    "sdk_source.py",
    "receive_core_sdk.py",
    "run_core_sdk.py",
    "installed_cli_frontend.py",
    "generate_installed_cli_source.py",
    "installed_cli_source.json",
    "inputs/hs274-installed-cli.source.hpp",
]


def temporary(case):
    owner = tempfile.TemporaryDirectory()
    case.addCleanup(owner.cleanup)
    return Path(owner.name).resolve()


class Interrupted(RuntimeError):
    pass


class NativeBuildError(RuntimeError):
    def __init__(self, code):
        super().__init__(code)
        self.code = code


def operation(**changes):
    values = dict(
        process=SimpleNamespace(pid=os.getpid(), returncode=0),
        finished=False,
        waited=False,
        debt=False,
        launch_debt=False,
        secondary_failures=[],
        record={"status": "ok"},
        finish_started=False,
    )
    values.update(changes)
    return SimpleNamespace(**values)


class Backend:
    """A phase owner whose child has already exited."""

    NativeBuildError = NativeBuildError

    def __init__(self, result=None, after=None, error=None, ready=(True,)):
        self.result = result or operation()
        self.after = {"finished": True, "waited": True, **(after or {})}
        self.error, self.ready, self.calls = error, list(ready), []

    def begin_phase(self, name, command, cwd, owner, deadline, register):
        self.calls.append((name, command, cwd, owner, deadline))
        register(self.result)
        for stream in ("stdout", "stderr"):
            path = owner / f"{name}.{stream}"
            if not path.exists():
                path.write_text(stream)
        return self.result

    def phase_ready(self, result):
        return self.ready.pop(0) if len(self.ready) > 1 else self.ready[0]

    def finish_phase(self, result):
        vars(result).update(self.after)
        if self.error:
            raise NativeBuildError(self.error)


class AttemptCase(unittest.TestCase):
    def setUp(self):
        self.owner = temporary(self)
        guardian = self.owner / "guardian.py"
        guardian.write_text("g")
        self.guardian = guardian
        self.module = SimpleNamespace(OwnedProcessInterrupted=Interrupted)
        self.attempt = RECEIVE.Attempt(self.module, self.owner, (guardian, guardian.lstat(), b"g"))
        refused = mock.patch.object(RECEIVE, "_REFUSED", [])
        refused.start()
        self.addCleanup(refused.stop)

    def phase(self, backend, name="a-b", deadline=None):
        self.attempt.backend = backend
        deadline = RECEIVE.time.monotonic() + 30 if deadline is None else deadline
        return self.attempt.phase(name, ["cmd"], self.owner, deadline)

    def refused(self, reason, call, *arguments, **options):
        with self.assertRaises(RuntimeError) as caught:
            call(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class World:
    """Every native answer of one successful hosted receiving."""

    def __init__(self, case):
        self.case = case
        self.repository = temporary(case)
        self.owner = temporary(case)
        self.root = temporary(case)
        self.commands, self.events, self.answers = [], [], {}
        self.hooks = {}
        self.rows = [("x/x.hpp",)]
        names = SDK_NAMES + ["source/x/x.hpp"]
        for name in names:
            path = self.repository / CORE_SDK / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("body " + name)
        self.tree = "".join(self.entry(name) for name in names)
        self.tools = {}
        bin_folder = temporary(case)
        for name in ("git", "xcodebuild", "xcrun", "xcodegen"):
            (bin_folder / name).write_text(name)
            self.tools[name] = bin_folder / name
        self.deadline = None

    def entry(self, name, mode="100644", kind="blob"):
        relative = f"{CORE_SDK}/" + name
        body = (self.repository / relative).read_bytes()
        oid = hashlib.sha1(b"blob %d\0" % len(body) + body).hexdigest()
        return f"{mode} {kind} {oid}\t{relative}\0"

    def build(self):
        world = self

        class Snapshot:
            def __init__(self, path):
                self.path, self.data = path, b"data " + path.name.encode()

        base = SimpleNamespace(
            UPSTREAM="upstream-sha",
            verify_pins=lambda seen: world.events.append(("pins", seen)),
            acquire_xcodegen=lambda owner, deadline: (world.tools["xcodegen"], "acquired"),
        )
        self.snapshots = []

        def snapshot(path, root):
            world.events.append(("snapshot", path.relative_to(root).as_posix()))
            world.snapshots.append(Snapshot(path))
            return world.snapshots[-1]

        return SimpleNamespace(
            BASE=base,
            _OWNER=lambda owner: world.events.append(("owner", owner)),
            build_command=lambda tool, cwd: [tool, "build", cwd.name],
            product_snapshot=snapshot,
            current_product=lambda product, root: world.events.append(("current", product.path)),
            validate_plist=lambda data, role, **options: world.events.append(
                ("plist", data, role, options)
            ),
            TARGETS=[
                ("other", "x", "y"),
                ("console", f"{UPSTREAM_TREE}/console", "build/Release/C.app/Contents/MacOS/C"),
            ],
            XCODEBUILD_JOBS=3,
        )

    def answer(self, name):
        if name in self.answers:
            return self.answers[name]
        if name == "source-head":
            return 0, SHA + "\n", ""
        if name == "source-tree":
            return 0, self.tree, ""
        if name.startswith("identity-"):
            return 0, " " + name + "-oid\n", ""
        if name.endswith("architectures"):
            return 0, "x86_64 arm64\n", ""
        if name == "production-negative":
            return 65, "a.cpp: error: 'issuer_exit' is a private member\n", ""
        if name == "native-controls":
            return 0, "".join(f"CONTROL {c} PASS\n" for c in CONTROLS), ""
        return 0, "", ""

    def phase(self, attempt, name, command, cwd, deadline):
        self.commands.append((name, command, cwd, deadline))
        self.events.append(("phase", name))
        self.hooks.get(name, lambda: None)()
        attempt.statuses.append((name, self.answer(name)[0]))
        return self.answer(name)

    def run(
        self, environment=None, system="Darwin", machine="arm64", which=None, refuse_settle=False
    ):
        build = self.build()
        world = self
        guardian = self.repository / "guardian.py"
        guardian.write_text("g")

        def exclusive_receipt(path, value):
            world.events.append(("receipt", path, value))

        module = SimpleNamespace(
            OwnedProcessInterrupted=Interrupted, exclusive_receipt=exclusive_receipt
        )
        image = SimpleNamespace(root=self.root)

        def prepare(*arguments):
            world.events.append(("prepare", arguments[:3]))
            return image

        env = {
            "GITHUB_EVENT_NAME": "workflow_dispatch",
            "ERGOPTI_RELEASE_MODE": "false",
            "GITHUB_SHA": SHA,
            "ERGOPTI_CORE_SDK_ARCH": machine,
            "GITHUB_RUN_ID": "123",
            "GITHUB_RUN_ATTEMPT": "2",
        }
        env.update(environment or {})
        lookup = {name: str(path) for name, path in self.tools.items()}
        lookup.update(which or {})
        source = RECEIVE.source
        patches = [
            mock.patch.object(RECEIVE.platform, "system", lambda: system),
            mock.patch.object(RECEIVE.platform, "machine", lambda: machine),
            mock.patch.dict(RECEIVE.os.environ, env),
            mock.patch.object(RECEIVE.shutil, "which", lookup.get),
            mock.patch.object(
                RECEIVE, "_load_owner", lambda repo: (module, (guardian, guardian.lstat(), b"g"))
            ),
            mock.patch.object(
                RECEIVE.Attempt, "phase", lambda attempt, *a: world.phase(attempt, *a)
            ),
            mock.patch.object(
                RECEIVE.Attempt,
                "install_handlers",
                lambda attempt: world.events.append(("handlers",)),
            ),
            mock.patch.object(source, "_load_build", lambda repo, deadline: (build, 0, 0, 0, 0)),
            mock.patch.object(source, "rows", lambda repo, deadline: world.rows),
            mock.patch.object(source, "prepare", prepare),
            mock.patch.object(
                source,
                "build_owner",
                lambda image, deadline: world.hooks.get("build-owner", lambda: None)() or build,
            ),
            mock.patch.object(
                source, "current", lambda image, deadline: world.events.append(("image",))
            ),
            mock.patch.object(source, "inventory", lambda image, deadline: ("inventory",)),
            mock.patch.object(RECEIVE.time, "monotonic", lambda: 1000.0),
        ]
        if refuse_settle:
            patches.append(mock.patch.object(RECEIVE.Attempt, "settle", lambda attempt: False))
        for patch in patches:
            patch.start()
        try:
            return RECEIVE.receive(str(self.repository), str(self.owner))
        finally:
            for patch in reversed(patches):
                patch.stop()


# The requirement that failed is only visible to whoever watches the guard: the
# attempt itself keeps the exception class alone.
REAL_REQUIRE = RECEIVE.source.require


class ReceivingCase(unittest.TestCase):
    """A faked hosted receiving whose failed requirement is remembered."""

    def setUp(self):
        self.world = World(self)
        self.reasons = []

    def receive(self, **options):
        def require(condition, message):
            if not condition:
                self.reasons.append(message)
            REAL_REQUIRE(condition, message)

        with mock.patch.object(RECEIVE.source, "require", require):
            return self.world.run(**options)

    def refused(self, reason, **options):
        self.reasons.clear()
        self.world.commands.clear()
        self.world.events.clear()
        attempt = self.receive(**options)
        self.assertEqual(self.reasons, [reason])
        self.assertIsNone(attempt.receipt)
        self.assertEqual(attempt.failure, "RuntimeError")
        return attempt

    def received(self, **options):
        attempt = self.receive(**options)
        self.assertEqual((self.reasons, attempt.failure), ([], None))
        self.assertIsNotNone(attempt.receipt)
        return attempt

    def names(self):
        return [command[0] for command in self.world.commands]

    def events(self, kind):
        return [event for event in self.world.events if event[0] == kind]
