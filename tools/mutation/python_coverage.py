# tools/mutation/python_coverage.py

"""
==============================================================================
MODULE: Python Line Coverage for Mutation
DESCRIPTION:
Copied into the environment the Python mutation lane measures with, where a
.pth file imports it in every interpreter. Writes the lines a test executes.

FEATURES & RATIONALE:
1. An interpreter the test starts is measured too, isolated mode (-I) and a
   cleared environment included: only the environment's own files are read.
2. A source is known by its digest, not its path: a test that copies a script
   into a temporary folder still covers it.
3. Each line is written when it is first executed, so a process that ends in
   os._exit, os.exec or a signal loses nothing.
==============================================================================
"""

from __future__ import annotations

import hashlib
import os
import sys

HOME = os.path.dirname(os.path.abspath(__file__))
# One digest per line: the sources of the repository.
INDEX = os.path.join(HOME, "coverage-index")
# The file the running test writes to.
TARGET = os.path.join(HOME, "coverage-target")
TOOL = sys.monitoring.COVERAGE_ID
APPEND = os.O_WRONLY | os.O_APPEND | os.O_CREAT


class Recorder:
    """Writes each executed line of a known source once per test."""

    # Kept here because a test may replace the functions of os.
    _open, _write, _close = staticmethod(os.open), staticmethod(os.write), staticmethod(os.close)

    def __init__(self) -> None:
        with open(INDEX, encoding="ascii") as index:
            self.known = frozenset(index.read().split())
        self.digests: dict[str, str | None] = {}
        self.target = ""
        if os.path.exists(TARGET):
            with open(TARGET, encoding="utf-8") as target:
                self.target = target.read()

    def digest(self, name: str) -> str | None:
        """The digest of a source of the repository, or None for any other file."""
        if name.startswith(("<", sys.base_prefix + os.sep)):
            return None
        try:
            with open(name, "rb") as source:
                digest = hashlib.sha256(source.read()).hexdigest()
        except OSError:
            # Code built from a text has no file.
            return None
        return digest if digest in self.known else None

    def line(self, code, number: int):
        """Records a line, then ignores it until the next test."""
        name = code.co_filename
        if name not in self.digests:
            self.digests[name] = None
            self.digests[name] = self.digest(name)
        if self.digests[name] and self.target:
            output = self._open(self.target, APPEND, 0o600)
            self._write(output, f"{self.digests[name]}\t{number}\n".encode("ascii"))
            self._close(output)
        return sys.monitoring.DISABLE

    def start(self) -> None:
        """Watches every line this interpreter executes."""
        sys.monitoring.use_tool_id(TOOL, "mutation")
        sys.monitoring.register_callback(TOOL, sys.monitoring.events.LINE, self.line)
        sys.monitoring.set_events(TOOL, sys.monitoring.events.LINE)

    def begin(self, target: str) -> None:
        """Sends what follows, here and in the processes started, to a file."""
        with open(TARGET, "w", encoding="utf-8") as file:
            file.write(target)
        self.target = target
        sys.monitoring.restart_events()


RECORDER = Recorder()
RECORDER.start()
