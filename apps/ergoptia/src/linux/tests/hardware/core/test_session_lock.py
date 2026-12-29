"""Exercise the real launcher and daemon bootstrap with live flock ownership."""

import fcntl
import json
import os
import pathlib
import shlex
import shutil
import signal
import socket
import subprocess
import tempfile
import time
import unittest


# The session folder is the application's XDG folder of manifest/products.json.
APP_FOLDER = json.loads(
    (
        next(
            p
            for p in pathlib.Path(__file__).resolve().parents
            if (p / "manifest/products.json").is_file()
        )
        / "manifest/products.json"
    ).read_text(encoding="utf-8")
)["products"]["app"]["current"]["folder"]

# How long a launch may take before the test calls it hung. Each wait ends as
# soon as its event comes, so this only has to outlast a machine whose every
# core runs other suites: there a launch took over ten seconds (2026-12-23).
SETTLE_SECONDS = 60


class SessionLockTests(unittest.TestCase):
    """Children must never keep a terminated daemon's singleton lock alive."""

    def test_direct_cli_marker_admission(self):
        driver = pathlib.Path(__file__).resolve().parents[3]
        runtime = shutil.which("luajit")
        self.assertIsNotNone(runtime, "This native regression requires Linux LuaJIT")
        with tempfile.TemporaryDirectory() as temporary:
            bootstrap = pathlib.Path(temporary) / "bootstrap.lua"
            # The legacy folder migration is the first module Main loads past
            # the lock and --help; the trusted command resolver, and through it
            # the logger shim, load before the lock to serve a refusal's
            # bootstrap record.
            bootstrap.write_text(
                "package.preload['settings.engine.migration.legacy_folder_migration'] = "
                "function() os.exit(0) end\n",
                encoding="utf-8",
            )
            for marker in (None, "invalid", "2", "9"):
                with self.subTest(marker=marker):
                    environment = dict(os.environ)
                    environment.pop("ERGOPTI_SESSION_LOCK_FD", None)
                    if marker is not None:
                        environment["ERGOPTI_SESSION_LOCK_FD"] = marker
                    result = subprocess.run(
                        [
                            runtime,
                            "-e",
                            "dofile(" + repr(str(bootstrap)) + ")",
                            str(driver / "ergopti_hotstrings.lua"),
                            "--help",
                        ],
                        env=environment,
                        capture_output=True,
                        text=True,
                        timeout=5,
                    )
                    self.assertEqual(result.returncode, 0 if marker is None else 78, result.stderr)
                    if marker is not None:
                        self.assertIn("[session_lock]", result.stderr)

    def test_relative_runtime_refuses_both_entry_points(self):
        driver = pathlib.Path(__file__).resolve().parents[3]
        runtime = shutil.which("luajit")
        self.assertIsNotNone(runtime, "This native regression requires Linux LuaJIT")
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            stubs = root / "bin"
            stubs.mkdir()
            (stubs / "luajit").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            (stubs / "luajit").chmod(0o755)
            # The refusal is read in English, whatever language this machine speaks.
            environment = dict(os.environ, LANG="C", LC_ALL="C", LANGUAGE="")
            environment["XDG_RUNTIME_DIR"] = "relative-runtime"
            environment["PATH"] = str(stubs) + os.pathsep + environment["PATH"]
            code = (
                "package.path = "
                + repr(str(driver / "?.lua") + ";" + str(driver.parent / "_shared/?.lua"))
                + "; local lock = require('core.lifecycle.engine.shutdown.session_lock'); local ok, reason = lock.acquire(); "
                + "if ok then lock.release() else io.stderr:write(reason .. '\\n') end; os.exit(ok and 0 or 78)"
            )
            for entry, command in (
                ("launcher", ["bash", str(driver / "install/launch.sh"), "--service"]),
                ("direct", [runtime, "-e", code]),
            ):
                for source in ("runtime", "home"):
                    with self.subTest(entry=entry, source=source):
                        selected = dict(environment)
                        if source == "home":
                            selected.pop("XDG_RUNTIME_DIR")
                            selected["HOME"] = "relative-home"
                        result = subprocess.run(
                            command, cwd=root, env=selected, capture_output=True, timeout=5
                        )
                        self.assertEqual(result.returncode, 78, result.stderr)
                        self.assertIn(b"absolute", result.stderr)
            self.assertFalse((root / "relative-runtime").exists(), "refusal precedes lock creation")

            localized = dict(environment, LANG="fr_FR.UTF-8", LC_ALL="")
            result = subprocess.run(
                ["bash", str(driver / "install/launch.sh"), "--service"],
                cwd=root,
                env=localized,
                capture_output=True,
                text=True,
                timeout=5,
            )
            self.assertEqual(result.returncode, 78)
            self.assertIn("chemin absolu", result.stderr)

    def test_inherited_marker_rejects_unrelated_descriptor(self):
        driver = pathlib.Path(__file__).resolve().parents[3]
        runtime = shutil.which("luajit")
        self.assertIsNotNone(runtime, "This native regression requires Linux LuaJIT")
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            folder = root / "runtime" / APP_FOLDER
            folder.mkdir(parents=True)
            lock = folder / "ergopti.lock"
            other = root / "unrelated"
            other.write_text("unrelated", encoding="utf-8")
            environment = dict(
                os.environ, XDG_RUNTIME_DIR=str(root / "runtime"), ERGOPTI_SESSION_LOCK_FD="9"
            )
            code = (
                "package.path = "
                + repr(str(driver / "?.lua") + ";" + str(driver.parent / "_shared/?.lua"))
                + "; local lock = require('core.lifecycle.engine.shutdown.session_lock'); "
                + "local protected = lock.protect(); local acquired = protected and lock.acquire(); "
                + "os.exit(acquired and 0 or 78)"
            )
            with lock.open("w+") as held:
                fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
                for candidate in (other, lock):
                    with self.subTest(candidate=candidate.name):
                        result = subprocess.run(
                            [
                                "bash",
                                "-c",
                                'exec 9<>"$1"; exec "$2" -e "$3"',
                                "test",
                                str(candidate),
                                runtime,
                                code,
                            ],
                            env=environment,
                            capture_output=True,
                            timeout=5,
                        )
                        self.assertEqual(
                            result.returncode, 78, "fd 9 cannot bypass the held singleton lock"
                        )

    def test_nonregular_lock_never_blocks_or_admits_startup(self):
        driver = pathlib.Path(__file__).resolve().parents[3]
        runtime = shutil.which("luajit")
        self.assertIsNotNone(runtime, "This native regression requires Linux LuaJIT")
        for kind in ("fifo", "fifo-with-reader", "directory", "socket"):
            for entry in ("launcher", "direct"):
                with (
                    self.subTest(kind=kind, entry=entry),
                    tempfile.TemporaryDirectory() as temporary,
                ):
                    root = pathlib.Path(temporary)
                    folder = root / "runtime" / APP_FOLDER
                    folder.mkdir(parents=True)
                    lock = folder / "ergopti.lock"
                    reader = None
                    node_socket = None
                    if kind.startswith("fifo"):
                        os.mkfifo(lock)
                        if kind == "fifo-with-reader":
                            reader = os.open(lock, os.O_RDONLY | os.O_NONBLOCK)
                    elif kind == "directory":
                        lock.mkdir()
                    else:
                        node_socket = socket.socket(socket.AF_UNIX)
                        node_socket.bind(str(lock))
                    stubs = root / "bin"
                    stubs.mkdir()
                    # A mistaken launcher admission is observable without booting
                    # an actual daemon or touching any keyboard.
                    (stubs / "luajit").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
                    (stubs / "luajit").chmod(0o755)
                    environment = dict(os.environ)
                    environment["XDG_RUNTIME_DIR"] = str(root / "runtime")
                    environment["PATH"] = str(stubs) + os.pathsep + environment["PATH"]
                    code = (
                        "package.path = "
                        + repr(str(driver / "?.lua") + ";" + str(driver.parent / "_shared/?.lua"))
                        + "; local lock = require('core.lifecycle.engine.shutdown.session_lock'); local ok, reason = lock.acquire(); "
                        + "if ok then lock.release() else io.stderr:write('[session_lock] ' .. reason .. '\\n') end; os.exit(ok and 0 or 78)"
                    )
                    command = (
                        ["bash", str(driver / "install/launch.sh"), "--service"]
                        if entry == "launcher"
                        else [runtime, "-e", code]
                    )
                    try:
                        result = subprocess.run(
                            command, env=environment, capture_output=True, timeout=2
                        )
                        self.assertNotEqual(
                            result.returncode,
                            0,
                            "A nonregular session lock must refuse daemon startup",
                        )
                        if kind.startswith("fifo"):
                            self.assertEqual(result.returncode, 78)
                            self.assertEqual(
                                result.stderr,
                                (
                                    "[session_lock] code=not_regular path=" + str(lock) + "\n"
                                ).encode(),
                                "Both startup owners must retain the exact pre-boot refusal source, code and path",
                            )
                    finally:
                        if reader is not None:
                            os.close(reader)
                        if node_socket is not None:
                            node_socket.close()

    def test_second_launch_restarts_the_running_daemon(self):
        """A second direct launch asks the running daemon for its controlled exit
        (SIGTERM) and takes the lock, as Windows' #SingleInstance Force restarts;
        the login autostart leaves it alone (MLC-003, second-launch-restarts)."""
        driver = pathlib.Path(__file__).resolve().parents[3]
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            stubs = root / "bin"
            stubs.mkdir()
            marks = root / "marks"
            # The daemon stand-in holds the inherited lock descriptor and leaves
            # on SIGTERM, as the daemon's controlled exit does.
            (stubs / "luajit").write_text(
                "#!/bin/bash\n"
                'trap \'echo "exit $$" >> "$MARKS"; exit 0\' TERM\n'
                'echo "start $$" >> "$MARKS"\n'
                "while :; do sleep 0.05; done\n",
                encoding="utf-8",
            )
            (stubs / "luajit").chmod(0o755)
            environment = dict(os.environ)
            environment.pop("ERGOPTI_SESSION_LOCK_FD", None)
            environment["XDG_RUNTIME_DIR"] = str(root / "runtime")
            environment["HOME"] = str(root / "home")
            environment["MARKS"] = str(marks)
            environment["PATH"] = str(stubs) + os.pathsep + environment["PATH"]
            launch = ["bash", str(driver / "install/launch.sh")]
            first = subprocess.Popen(launch, env=environment, stderr=subprocess.DEVNULL)
            second = None
            try:
                deadline = time.monotonic() + SETTLE_SECONDS
                while not (marks.exists() and "start" in marks.read_text()):
                    self.assertLess(time.monotonic(), deadline, "the first daemon never started")
                    time.sleep(0.05)
                autostart = subprocess.run(
                    launch + ["--session-start"], env=environment, capture_output=True, timeout=10
                )
                self.assertEqual(autostart.returncode, 0, autostart.stderr)
                self.assertNotIn(
                    "exit", marks.read_text(), "the login autostart leaves the daemon alone"
                )
                second = subprocess.Popen(launch, env=environment, stderr=subprocess.DEVNULL)
                first.wait(timeout=20)
                deadline = time.monotonic() + SETTLE_SECONDS
                while marks.read_text().count("start") < 2:
                    self.assertLess(time.monotonic(), deadline, "the second launch never took over")
                    time.sleep(0.05)
                lines = marks.read_text().split()
                self.assertEqual(
                    lines[0::2],
                    ["start", "exit", "start"],
                    "the running daemon left before the second one started",
                )
                self.assertIsNone(second.poll(), "the second launch now runs the daemon")
            finally:
                for process in (first, second):
                    if process is not None and process.poll() is None:
                        process.kill()
                        process.wait(timeout=5)

    def _second_launch(self, first_clone, second_clone, second_driver=None, child=""):
        """Runs a daemon stand-in, then a second launch; returns the second one's
        status and stderr, or None when it took over, and the marks. The
        daemon runs the shell line `child` first."""
        driver = pathlib.Path(__file__).resolve().parents[3]
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            stubs = root / "bin"
            stubs.mkdir()
            marks = root / "marks"
            (stubs / "luajit").write_text(
                "#!/bin/bash\n"
                f"{child}\n"
                'trap \'echo "exit $$" >> "$MARKS"; exit 0\' TERM\n'
                'echo "start $$" >> "$MARKS"\n'
                "while :; do sleep 0.05; done\n",
                encoding="utf-8",
            )
            (stubs / "notify-send").write_text(
                '#!/bin/bash\nprintf \'%s\\n\' "$*" >> "$MARKS.notices"\n', encoding="utf-8"
            )
            (stubs / "readlink").write_text(
                '#!/bin/bash\necho >> "$MARKS.readlinks"\n'
                f'exec {shlex.quote(shutil.which("readlink"))} "$@"\n',
                encoding="utf-8",
            )
            for stub in stubs.iterdir():
                stub.chmod(0o755)
            environment = dict(os.environ)
            for name in ("ERGOPTI_SESSION_LOCK_FD", "ERGOPTI_APP_CLONE"):
                environment.pop(name, None)
            environment.update(
                XDG_RUNTIME_DIR=str(root / "runtime"),
                HOME=str(root / "home"),
                MARKS=str(marks),
                LC_ALL="C",
                PATH=str(stubs) + os.pathsep + environment["PATH"],
            )

            def launch(folder, clone):
                named = dict(environment, **({"ERGOPTI_APP_CLONE": clone} if clone else {}))
                return subprocess.Popen(
                    ["bash", str(folder / "install/launch.sh")],
                    env=named,
                    stderr=subprocess.PIPE,
                    text=True,
                )

            def installed(name):
                """A copy of the launcher whose notifier, named by its absolute
                path, is the stand-in."""
                folder = root / name
                for part in ("install", "_generated"):
                    shutil.copytree(driver / part, folder / part)
                script = folder / "install/launch.sh"
                text = script.read_text(encoding="utf-8")
                self.assertIn("/usr/bin/notify-send", text)
                script.write_text(
                    text.replace("/usr/bin/notify-send", str(stubs / "notify-send")),
                    encoding="utf-8",
                )
                return folder

            original = installed("original")
            first = launch(original, first_clone)
            second = None
            try:
                deadline = time.monotonic() + SETTLE_SECONDS
                while not (marks.exists() and "start" in marks.read_text()):
                    self.assertLess(time.monotonic(), deadline, "the first daemon never started")
                    time.sleep(0.05)
                second = launch(
                    installed(second_driver) if second_driver else original, second_clone
                )
                deadline = time.monotonic() + SETTLE_SECONDS
                while second.poll() is None and marks.read_text().count("start") < 2:
                    self.assertLess(time.monotonic(), deadline, "the second launch never settled")
                    time.sleep(0.05)
                notices = pathlib.Path(str(marks) + ".notices")
                calls = pathlib.Path(str(marks) + ".readlinks")
                self.readlinks = len(calls.read_text().splitlines()) if calls.exists() else 0
                return (
                    second.poll(),
                    second.stderr.read() if second.poll() is not None else "",
                    marks.read_text().split()[0::2],
                    notices.read_text() if notices.exists() else "",
                )
            finally:
                for process in (first, second):
                    if process is not None:
                        if process.poll() is None:
                            process.kill()
                        process.wait(timeout=5)
                        process.stderr.close()

    def test_a_relocated_copy_restarts_the_running_daemon(self):
        """The lock belongs to the session, not to the folder: a copy started from
        another one replaces the running daemon (second-launch-relocated)."""
        status, _, marks, notices = self._second_launch(None, None, "moved copy")
        self.assertIsNone(status, "the relocated copy now runs the daemon")
        self.assertEqual(marks, ["start", "exit", "start"])
        self.assertEqual(notices, "", "a launch that starts says nothing")

    def test_a_second_launch_starts_no_program_per_open_file(self):
        """The search of the lock's holder reads every open file of the user: one
        program each took ten seconds on a session that holds ten thousand."""
        opened = 500
        files = [open(os.devnull, encoding="utf-8") for _ in range(opened)]  # noqa: SIM115
        try:
            status, _, marks, _ = self._second_launch(None, None)
        finally:
            for file in files:
                file.close()
        self.assertIsNone(status, "the second launch took over")
        self.assertEqual(marks, ["start", "exit", "start"])
        self.assertLess(self.readlinks, opened)

    def test_an_app_cloner_clone_and_the_original_never_close_each_other(self):
        """They are separate applications sharing one keyboard: the second one is
        refused and says so on the desktop; a clone restarts only itself
        (second-launch-clone)."""
        for first, second in ((None, "work"), ("work", None), ("work", "home")):
            with self.subTest(first=first, second=second):
                status, stderr, marks, notices = self._second_launch(first, second)
                self.assertEqual(status, 75, stderr)
                self.assertEqual(marks, ["start"], "the running copy was left alone")
                self.assertIn("App Cloner", stderr)
                self.assertIn("App Cloner", notices, "a menu launch has no terminal to read")
        status, _, marks, _ = self._second_launch("work", "work")
        self.assertIsNone(status, "a clone opened again restarts itself")
        self.assertEqual(marks, ["start", "exit", "start"])

    def test_a_holder_without_an_environment_is_no_other_application(self):
        """A program the daemon ran holds the lock too, and may end between the
        search and the reading of its environment. That made a clone take its own
        daemon for the original, and refuse to restart (second-launch-gone). One
        started without any environment reads the same, every time."""
        status, stderr, marks, _ = self._second_launch(
            "work", "work", child="env -i /bin/sleep 30 &"
        )
        self.assertIsNone(status, stderr)
        self.assertEqual(marks, ["start", "exit", "start"])

    def test_an_environment_cut_short_is_read_again(self):
        """The kernel cuts an environment short when its process ends or runs
        another program during the reading: the clone's name was then missing,
        and a clone took its own daemon for the original (second-launch-cut)."""
        launcher = pathlib.Path(__file__).resolve().parents[3] / "install/launch.sh"
        source = launcher.read_text(encoding="utf-8")
        start = source.index("ergopti_holder_clone() {")
        function = source[start : source.index("\n}\n", start) + 3]
        with tempfile.TemporaryDirectory() as temporary:
            environ = pathlib.Path(temporary) / "environ"
            os.mkfifo(environ)
            reader = subprocess.Popen(
                ["bash", "-c", function + 'ergopti_holder_clone "$1"', "bash", str(environ)],
                stdout=subprocess.PIPE,
                text=True,
            )
            try:
                whole = b"HOME=/home/user\0ERGOPTI_APP_CLONE=work\0"
                for text in (b"HOME=/home/user\0", whole, whole):
                    # Opening waits for the reader, which has left after a verdict.
                    deadline = time.monotonic() + SETTLE_SECONDS
                    while True:
                        try:
                            writer = os.open(environ, os.O_WRONLY | os.O_NONBLOCK)
                            break
                        except OSError:
                            self.assertIsNone(reader.poll(), "a cut environment was believed")
                            self.assertLess(time.monotonic(), deadline)
                            time.sleep(0.01)
                    os.write(writer, text)
                    os.close(writer)
                    # Lets the reader meet the end of this text before the next one.
                    time.sleep(0.2)
                output, _ = reader.communicate(timeout=SETTLE_SECONDS)
            finally:
                if reader.poll() is None:
                    reader.kill()
                    reader.wait(timeout=5)
        self.assertEqual(output, "work\n")

    def test_a_program_that_leaves_is_not_another_copy(self):
        """Two readings of a program that is ending can be cut at the same place
        and agree, without the clone's name. Only a copy that is still there a
        moment later is another one (second-launch-clone)."""
        launcher = pathlib.Path(__file__).resolve().parents[3] / "install/launch.sh"
        source = launcher.read_text(encoding="utf-8")
        name = "ergopti_holder_is_another_copy"
        functions = ""
        for function in ("ergopti_holder_clone", name):
            start = source.index(function + "() {")
            functions += source[start : source.index("\n}\n", start) + 3]
        original = {"PATH": "/usr/bin:/bin"}
        for environment, seconds, another in (
            ({}, "30", False),
            (original, "0.05", False),
            (original, "30", True),
            ({"ERGOPTI_APP_CLONE": "home"}, "30", True),
            ({"ERGOPTI_APP_CLONE": "work"}, "30", False),
        ):
            with self.subTest(environment=environment, seconds=seconds):
                # Popen returns once the program runs with its own environment.
                holder = subprocess.Popen([shutil.which("sleep"), seconds], env=environment)
                try:
                    judged = subprocess.run(
                        [
                            "bash",
                            "-c",
                            functions + name + ' "/proc/$1/environ"',
                            "bash",
                            str(holder.pid),
                        ],
                        env=dict(os.environ, APP_CLONE="work"),
                        check=False,
                        timeout=SETTLE_SECONDS,
                    )
                finally:
                    holder.kill()
                    holder.wait(timeout=SETTLE_SECONDS)
                self.assertEqual(judged.returncode, 0 if another else 1)

    def test_child_outlives_daemon_without_retaining_lock(self):
        driver = pathlib.Path(__file__).resolve().parents[3]
        runtime = shutil.which("luajit")
        self.assertIsNotNone(runtime, "This native regression requires Linux LuaJIT")
        for termination in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(termination=termination), tempfile.TemporaryDirectory() as temporary:
                root = pathlib.Path(temporary)
                stubs = root / "bin"
                stubs.mkdir()
                ready = root / "ready"
                child_pid = root / "child.pid"
                child = None
                daemon = None
                log = root / "daemon.log"
                try:
                    # Only account lookup is controlled. The launcher, daemon's
                    # actual bootstrap, LuaJIT, fork/exec and flock are native.
                    (stubs / "id").write_text(
                        '#!/bin/bash\nif [ "$1" = -u ]; then echo 1000; '
                        "else echo 'users input uinput'; fi\n",
                        encoding="utf-8",
                    )
                    bootstrap = root / "bootstrap.lua"
                    # The legacy folder migration is the first module Main
                    # loads past the lock; the trusted command resolver and the
                    # logger shim load before it, to serve a refusal's record.
                    bootstrap.write_text(
                        "package.preload['settings.engine.migration.legacy_folder_migration'] = "
                        "function()\n"
                        "  assert(os.getenv('ERGOPTI_SESSION_LOCK_FD') == nil)\n"
                        "  local status = os.execute(os.getenv('TEST_CHILD_COMMAND'))\n"
                        "  assert(status == 0 or status == true)\n"
                        "  local ready = assert(io.open(os.getenv('TEST_READY'), 'w'))\n"
                        "  ready:write('ready'); ready:close()\n"
                        "  require('ffi').cdef('int pause(void);')\n"
                        "  while true do require('ffi').C.pause() end\n"
                        "end\n",
                        encoding="utf-8",
                    )
                    (stubs / "luajit").write_text(
                        "#!/bin/bash\nexec "
                        + shlex.quote(runtime)
                        + ' -e \'dofile(os.getenv("TEST_BOOTSTRAP"))\' "$@"\n',
                        encoding="utf-8",
                    )
                    for command in stubs.iterdir():
                        command.chmod(0o755)
                    environment = dict(os.environ)
                    environment.update(
                        PATH=str(stubs) + os.pathsep + environment.get("PATH", ""),
                        XDG_RUNTIME_DIR=str(root / "runtime"),
                        TEST_READY=str(ready),
                        TEST_CHILD_PID=str(child_pid),
                        TEST_BOOTSTRAP=str(bootstrap),
                        TEST_CHILD_COMMAND="sleep 30 & echo $! > " + shlex.quote(str(child_pid)),
                    )
                    # A stale marker inherited from a parent must be replaced
                    # by the launcher's actual freshly acquired descriptor.
                    environment["ERGOPTI_SESSION_LOCK_FD"] = "invalid-parent-marker"
                    with log.open("wb") as output:
                        daemon = subprocess.Popen(
                            ["bash", str(driver / "install/launch.sh"), "--service", "--tray"],
                            env=environment,
                            stdout=output,
                            stderr=output,
                        )
                    deadline = time.monotonic() + 5
                    while (
                        not ready.exists() and daemon.poll() is None and time.monotonic() < deadline
                    ):
                        time.sleep(0.01)
                    self.assertTrue(ready.exists(), log.read_text())
                    child = int(child_pid.read_text())
                    lock = root / "runtime" / APP_FOLDER / "ergopti.lock"
                    busy = subprocess.run(["flock", "-n", str(lock), "true"], check=False)
                    self.assertEqual(busy.returncode, 1, "The living daemon must retain its lock")
                    daemon.send_signal(termination)
                    daemon.wait(timeout=5)
                    os.kill(child, 0)
                    available = subprocess.run(["flock", "-n", str(lock), "true"], check=False)
                    self.assertEqual(
                        available.returncode,
                        0,
                        "A live external child still owns the terminated daemon's lock; restart is blocked",
                    )
                finally:
                    if daemon is not None and daemon.poll() is None:
                        daemon.kill()
                        daemon.wait(timeout=5)
                    if child is None and child_pid.exists():
                        child = int(child_pid.read_text())
                    if child is not None:
                        try:
                            os.kill(child, signal.SIGKILL)
                        except ProcessLookupError:
                            pass


if __name__ == "__main__":
    unittest.main()
