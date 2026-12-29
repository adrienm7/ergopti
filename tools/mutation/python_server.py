# tools/mutation/python_server.py

"""
==============================================================================
MODULE: Python Mutation Test Server
DESCRIPTION:
Runs the repository's Python tests for the mutation lane, inside one sandbox:
one JSON request per line on standard input, one JSON answer per line back.

FEATURES & RATIONALE:
1. The interpreter starts once. It imports the standard library modules the
   tests use and forks for each test file; the repository's own modules are
   always imported by the fork, so the mutant is really the code that runs.
2. Every test runs in its own fork of the loaded test file. It is measured and
   judged in that same state, so no order between tests decides a verdict.
3. A test file is run as the repository runs it: unittest cases one by one,
   any other Python script as a whole, a Node or Bash check by its command.
4. Each fork leads a session, ended as a whole, with what the test started.
==============================================================================
"""

from __future__ import annotations

import hashlib
import importlib
import importlib.util
import json
import os
import py_compile
import resource
import runpy
import select
import signal
import subprocess
import sys
import time
import traceback
import unittest
from collections.abc import Callable, Iterator
from pathlib import Path

COMMANDS = {".cjs": "node", ".sh": "bash"}
WHOLE_FILE = "whole file"
MEASURE_LIMIT = 600.0
MEMORY_BYTES = 4 * 1024**3
# A time no other write gives a source, so a compiled file never outlives it.
FIRST_STAMP = 1_000_000_000

Unit = tuple[str, Callable[[], "str | None"]]


class Expired(Exception):
    """A test ran past its limit."""


class Skipped(Exception):
    """The test cannot run on this host."""


def last_line(text: str) -> str:
    """The last line of a traceback, which names the error."""
    return text.strip().splitlines()[-1][:300]


def flatten(suite: unittest.TestSuite) -> Iterator[unittest.TestCase]:
    """The cases of nested suites, in their order."""
    for item in suite:
        if isinstance(item, unittest.TestSuite):
            yield from flatten(item)
        else:
            yield item


def run_case(case: unittest.TestCase) -> str | None:
    """Runs one case with its class and module fixtures; returns why it is red."""
    result = unittest.TestResult()
    unittest.TestSuite([case]).run(result)
    if result.wasSuccessful():
        # A skipped subtest leaves the rest of its test running.
        whole = [why for item, why in result.skipped if not hasattr(item, "test_case")]
        if whole:
            raise Skipped(whole[0])
        return None
    red = result.errors + result.failures
    return last_line(red[0][1]) if red else "unexpected success"


def run_script(file: str) -> str | None:
    """Runs a script as the command line does; returns why it is red."""
    try:
        runpy.run_path(file, run_name="__main__")
    except SystemExit as leaving:
        return None if leaving.code in (None, 0) else f"exit {leaving.code}"
    return None


def load_units(file: str) -> list[Unit]:
    """Loads a test file and lists what it can run."""
    path = Path(file).resolve()
    if path.suffix in COMMANDS:
        command = COMMANDS[path.suffix]
        return [(WHOLE_FILE, lambda: os.execvp(command, [command, str(path)]))]
    sys.argv = [str(path)]
    sys.path[0] = str(path.parent)
    text = path.read_text(encoding="utf-8")
    if "TestCase" not in text:
        if "__main__" not in text and "\ndef test_" in text:
            raise ValueError("nothing runs its test functions: no unittest case, no entry point")
        return [(WHOLE_FILE, lambda: run_script(str(path)))]
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[path.stem] = module
    spec.loader.exec_module(module)
    cases = flatten(unittest.defaultTestLoader.loadTestsFromModule(module))
    return [(case.id(), lambda case=case: run_case(case)) for case in cases]


def library_modules() -> list[str]:
    """The imported modules that come with the interpreter."""
    return [
        name
        for name, module in list(sys.modules.items())
        if getattr(getattr(module, "__spec__", None), "name", None) == name
        and (getattr(module, "__file__", None) or "").startswith(sys.base_prefix + os.sep)
    ]


def send_signal(send: Callable[[int, int], None], target: int, number: int) -> None:
    """Signals a process or a group that may have ended already."""
    try:
        send(target, number)
    except ProcessLookupError:
        return


def descendants(root: int) -> list[int]:
    """Every running process that descends from one."""
    listed = subprocess.run(
        ["ps", "-A", "-o", "pid=,ppid="], capture_output=True, text=True, check=True
    )
    children: dict[int, list[int]] = {}
    for row in listed.stdout.splitlines():
        pid, parent = (int(field) for field in row.split())
        children.setdefault(parent, []).append(pid)
    found = [root]
    for pid in found:
        found.extend(children.get(pid, []))
    return found[1:]


def end_group(pid: int) -> None:
    """Kills what an ended fork left in its group."""
    send_signal(os.killpg, pid, signal.SIGKILL)


def end_session(pid: int) -> None:
    """Kills a running fork and everything it started, sessions of their own included."""
    # An orphan has no link left to the fork, so the descendants are found and
    # frozen while it still runs.
    frozen: set[int] = set()
    send_signal(os.killpg, pid, signal.SIGSTOP)
    fresh = True
    while fresh:
        found = [child for child in descendants(pid) if child not in frozen]
        for child in found:
            send_signal(os.kill, child, signal.SIGSTOP)
            frozen.add(child)
        fresh = bool(found)
    for child in frozen:
        send_signal(os.kill, child, signal.SIGKILL)
    send_signal(os.killpg, pid, signal.SIGKILL)


def fork_session(body: Callable[[], None]) -> int:
    """Forks a new session running a function, and never returns from it."""
    pid = os.fork()
    if pid:
        return pid
    try:
        signal.signal(signal.SIGTERM, signal.SIG_DFL)
        os.setsid()
        body()
        sys.stdout.flush()
        os._exit(0)
    except BaseException:  # The fork must never run its parent's code.
        traceback.print_exc()
        os._exit(1)


class FileSession:
    """One test file loaded in a fork, and the messages it sends."""

    def __init__(self, file: str, wanted: list[str] | None, begin: Callable[[str], None]) -> None:
        self.file, self.wanted, self.begin = file, wanted, begin
        # Never a number: a mutant one step from 0 would have every process killed.
        self.running: int | None = None
        self.input, self.output = os.pipe()
        self.pid = fork_session(self.main)
        os.close(self.output)
        self.buffer = b""

    def send(self, **message) -> None:
        """Sends one message to the server."""
        os.write(self.output, json.dumps(message).encode("ascii") + b"\n")

    def main(self) -> None:
        """Loads the file, then runs its tests until one is red (in the fork)."""
        nothing = os.open(os.devnull, os.O_RDWR)
        for stream in (0, 1, 2):
            os.dup2(nothing, stream)
        started = time.monotonic()
        self.begin("import")
        try:
            units = dict(load_units(self.file))
        except BaseException:
            self.send(red=last_line(traceback.format_exc()))
            return
        self.send(loaded=list(units), library=library_modules(), ms=self.elapsed(started))
        for name in units if self.wanted is None else self.wanted:
            # A mutated table can take a generated case away.
            if name in units and not self.run_unit(name, units[name]) and self.wanted is not None:
                return

    @staticmethod
    def elapsed(started: float) -> int:
        """Milliseconds since a time."""
        return round((time.monotonic() - started) * 1000)

    def run_unit(self, name: str, unit: Callable[[], str | None]) -> bool:
        """Runs one test in its own fork and reports it."""
        started = time.monotonic()
        pid = fork_session(lambda: self.unit_main(name, unit))
        _, status = os.waitpid(pid, 0)
        end_group(pid)
        self.send(ended=name, green=status == 0, ms=self.elapsed(started))
        return status == 0

    def unit_main(self, name: str, unit: Callable[[], str | None]) -> None:
        """The fork of one test."""
        self.send(started=name, pid=os.getpid())
        self.begin(name)
        try:
            why = unit()
        except Skipped as skipped:
            self.send(skipped=str(skipped))
            return
        if why:
            self.send(why=why)
            os._exit(1)

    def messages(self, limit_of: Callable[[str | None], float]) -> Iterator[dict]:
        """Yields the messages; raises Expired when a test passes its limit."""
        deadline = time.monotonic() + limit_of(None)
        while True:
            while b"\n" in self.buffer:
                line, self.buffer = self.buffer.split(b"\n", 1)
                message = json.loads(line)
                if "started" in message:
                    self.running = message["pid"]
                    deadline = time.monotonic() + limit_of(message["started"])
                yield message
            ready, _, _ = select.select([self.input], [], [], max(0, deadline - time.monotonic()))
            if not ready:
                raise Expired
            chunk = os.read(self.input, 65536)
            if not chunk:
                return
            self.buffer += chunk

    def close(self) -> None:
        """Ends the file's fork and the test it was running."""
        # Listing the processes costs time: only a fork still running needs it.
        ended, _ = os.waitpid(self.pid, os.WNOHANG)
        if ended:
            end_group(self.pid)
        else:
            end_session(self.pid)
            os.waitpid(self.pid, 0)
        if self.running is not None:
            end_group(self.running)
        os.close(self.input)


class Measure:
    """Runs every test of a file under the line recorder."""

    def __init__(self, folder: str) -> None:
        self.folder = Path(folder)

    def begin(self, name: str) -> None:
        """Sends the lines executed from now on to the test's own file."""
        # Present only in the environment made to measure.
        import python_coverage

        python_coverage.RECORDER.begin(str(self.file_of(name)))

    def file_of(self, name: str) -> Path:
        """The file holding the lines of one test."""
        return self.folder / hashlib.sha256(name.encode("utf-8")).hexdigest()

    def lines(self, name: str) -> dict[str, list[int]]:
        """The lines a test executed, by source digest."""
        file = self.file_of(name)
        found: dict[str, set[int]] = {}
        if file.exists():
            for row in file.read_text(encoding="ascii").splitlines():
                digest, line = row.split("\t")
                found.setdefault(digest, set()).add(int(line))
        return {digest: sorted(lines) for digest, lines in found.items()}

    def run(self, file: str) -> dict:
        """Measures a file."""
        answer: dict = {"units": []}
        session = FileSession(file, None, self.begin)
        unit: dict = {}
        try:
            for message in session.messages(lambda _: MEASURE_LIMIT):
                if "red" in message:
                    return {"red": message["red"]}
                if "loaded" in message:
                    answer.update(library=message["library"], ms=message["ms"])
                    answer["lines"] = self.lines("import")
                elif "started" in message:
                    unit = {"name": message["started"]}
                elif "ended" in message:
                    unit.update(green=message["green"], ms=message["ms"])
                    unit["lines"] = self.lines(unit["name"])
                    answer["units"].append(unit)
                else:
                    unit.update(message)
        except Expired:
            return {"red": f"{unit.get('name', 'its import')} never ends"}
        finally:
            session.close()
        return answer


class Judge:
    """Runs the chosen tests against the mutant the sandbox holds."""

    def __init__(self) -> None:
        self.stamp = FIRST_STAMP

    def compiles(self, paths: list[str]) -> bool:
        """Compiles the changed source, which the tests then import as it is."""
        self.stamp += 1
        for path in paths:
            os.utime(path, (self.stamp, self.stamp))
        try:
            py_compile.compile(paths[0], doraise=True)
        except py_compile.PyCompileError:
            return False
        return True

    def run(self, request: dict) -> dict:
        """Gives the verdict of the first red test, or none."""
        if not self.compiles(request["paths"]):
            return {"state": "invalid"}
        for chosen in request["files"]:
            for name in chosen["library"]:
                if name not in sys.modules:
                    importlib.import_module(name)
            verdict = self.run_file(chosen)
            if verdict:
                return verdict
        return {"state": "survived"}

    def run_file(self, chosen: dict) -> dict | None:
        """Runs the chosen tests of one file."""
        limits = dict(chosen["units"])
        session = FileSession(chosen["file"], list(limits), lambda _: None)
        red = {"file": chosen["file"], "unit": None}
        loaded = False
        try:
            for message in session.messages(lambda name: limits.get(name, chosen["limit"])):
                loaded = loaded or "loaded" in message
                red["unit"] = message.get("started", red["unit"])
                if "red" in message or message.get("green") is False:
                    return {"state": "killed", **red}
        except Expired:
            return {"state": "timeout", **red}
        finally:
            session.close()
        # The mutant ended the process before a test could start.
        return None if loaded else {"state": "killed", **red}


def serve() -> None:
    """Answers the requests until the lane closes the input."""
    if sys.platform == "linux":
        resource.setrlimit(resource.RLIMIT_DATA, (MEMORY_BYTES, MEMORY_BYTES))
    # Leaves through the running session's cleanup, which ends its test.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    judge = Judge()
    for line in sys.stdin:
        request = json.loads(line)
        if "measure" in request:
            answer = Measure(request["folder"]).run(request["measure"])
        else:
            answer = judge.run(request)
        print(json.dumps(answer), flush=True)


if __name__ == "__main__":
    serve()
