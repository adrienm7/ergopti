"""Stand-ins the installer tests share: external commands and printed output.

``Commands`` is a machine whose installed tools, and what each answers, are
written by the test. It behaves as subprocess.run does for the options the
installers pass (streams, text mode, ``check``), so a caller that asks for the
wrong stream or forgets a mode gets what the real call would give it. A
command the test did not foresee fails the test instead of running.
"""

from __future__ import annotations

import io
import os
import subprocess
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

TIMEOUT = subprocess.TimeoutExpired("tool", 1)


def output_of(action, *arguments, **options):
    """Calls ``action``; returns its result and what it printed."""
    output = io.StringIO()
    with redirect_stdout(output):
        result = action(*arguments, **options)
    return result, output.getvalue()


def errors_of(action, *arguments, **options):
    """Calls ``action``; returns its result and what it wrote on stderr."""
    output = io.StringIO()
    with redirect_stderr(output):
        result = action(*arguments, **options)
    return result, output.getvalue()


class Commands:
    """Fake external commands; ``calls`` keeps every command line run."""

    def __init__(self, *tools):
        self.tools = set(tools)
        self.answers = []
        self.calls = []
        self.options = []

    def install(self, case):
        """Replaces subprocess.run and shutil.which for the length of a test."""
        for name, function in (("subprocess.run", self.run), ("shutil.which", self.which)):
            patcher = mock.patch(name, function)
            patcher.start()
            case.addCleanup(patcher.stop)
        return self

    def which(self, name):
        return "/bin/" + name if name in self.tools else None

    def answer(self, command, out="", code=0, err="", error=None):
        """Sets what a command starting with these words does; the latest wins.

        ``out`` may be a function of the command's words and options, returning
        the text or a (code, text) pair; ``error`` is raised instead."""
        self.answers.insert(0, (command.split(), out, code, err, error))

    def run(self, command, **options):
        words = list(command)
        words[0] = os.path.basename(words[0])
        self.calls.append(" ".join(words))
        self.options.append(options)
        if words[0] not in self.tools:
            raise FileNotFoundError(2, "No such file or directory", words[0])
        for prefix, out, code, err, error in self.answers:
            if words[: len(prefix)] == prefix:
                break
        else:
            raise AssertionError("unexpected command: " + " ".join(words))
        if error is not None:
            raise error
        if callable(out):
            out = out(words, options)
            if isinstance(out, tuple):
                code, out = out
        if options.get("check") and code:
            raise subprocess.CalledProcessError(code, command)
        if options.get("stderr") == subprocess.STDOUT:
            out, err = out + err, None
        text = options.get("text") or options.get("encoding") or options.get("errors")
        streams = []
        for name, content in (("stdout", out), ("stderr", err)):
            if content is not None and options.get(name) == subprocess.PIPE:
                streams.append(content if text else content.encode("utf-8"))
            else:
                streams.append(None)
        return subprocess.CompletedProcess(command, code, *streams)

    def take(self):
        """The command lines run since the last call."""
        calls, self.calls = self.calls, []
        return calls


class Settings(Commands):
    """Desktop settings behind their command-line tools, kept in ``values``.

    A key in ``ignored`` accepts a write and keeps its value (dconf does so
    when the session bus is out of reach); a key in ``refused`` fails."""

    TOOLS = ("gsettings", "kreadconfig6", "kwriteconfig6", "hyprctl")

    def __init__(self, *tools, **values):
        super().__init__(*(tools or self.TOOLS))
        self.values = dict(values)
        self.ignored = set()
        self.refused = set()
        self.answer("gsettings get org.gnome.desktop.input-sources", self.read_gnome)
        self.answer("gsettings set org.gnome.desktop.input-sources", self.write_gnome)
        for version in ("5", "6"):
            kde = "config%s --file kxkbrc --group Layout --key"
            self.answer("kread" + kde % version, self.read_kde)
            self.answer("kwrite" + kde % version, self.write_kde)
        self.answer("hyprctl -j getoption", self.read_hyprland)
        self.answer("hyprctl keyword", self.write_hyprland)

    def write(self, key, value):
        if key in self.refused:
            return 1, "refused\n"
        if key not in self.ignored:
            self.values[key] = value
        return 0, ""

    def read_gnome(self, words, _):
        value = self.values.get(words[3])
        return (1, "") if value is None else (0, value + "\n")

    def write_gnome(self, words, _):
        return self.write(words[3], words[4])

    def read_kde(self, words, _):
        value = self.values.get(words[6], "")
        return (1, "") if value is None else (0, value + "\n")

    def write_kde(self, words, _):
        return self.write(words[6], words[7])

    def read_hyprland(self, words, _):
        value = self.values.get(words[3])
        if value is None:
            return 1, ""
        return 0, '{"option": "%s", "str": "%s"}' % (words[3], value or "[[EMPTY]]")

    def write_hyprland(self, words, _):
        code, _ = self.write(words[2], words[3] if len(words) > 3 else "")
        return 0, "ok\n" if code == 0 else "invalid\n"
