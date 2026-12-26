# tools/build/macos/compile-macos-applescripts.py
"""Compiles the AppleScripts of the bundled macOS apps, or proves their origin.

A droplet runs the compiled main.scpt beside its main.applescript. That file
used to be committed, and only a Mac can compile it, so a security fix of the
source shipped without its effect: the Encryptor kept passing the password as
an argument of openssl, readable by every process, for two weeks. No compiled
script is committed any more: the macOS build compiles each one, before
the bundle is sealed, and the developer app runner does so in the clone.

`compile` replaces every compiled script under the folder. `verify` compiles
each source again into a temporary file and decompiles both (osadecompile):
two texts that differ, a missing compiled script or one without a source
refuse. It writes nothing under the folder, so it can judge a signed app. Both sides pass through the same decompiler, so its own spelling (line
continuations, keywords, escapes, indentation) never reads as a difference.

Prints one line per script, then exits 0; a refusal prints
`scpt_failed:<path>:<reason>` for each script and exits 1.

Usage: compile-macos-applescripts.py compile|verify <folder>
"""

import os
import subprocess
import sys
import tempfile

# The one script a droplet runs, and its source.
SOURCE_NAME = "main.applescript"
COMPILED_NAME = "main.scpt"
# Seconds one osacompile or osadecompile may take.
TOOL_TIMEOUT_SECONDS = 60


def normalized(text):
    """The script text without what osadecompile reformats."""
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    return [line.strip() for line in lines if line.strip() != ""]


def script_folders(root):
    """The folders under `root` that hold a droplet's script, source or compiled."""
    return sorted(
        folder
        for folder, _, files in os.walk(root)
        if SOURCE_NAME in files or COMPILED_NAME in files
    )


def run_tool(arguments):
    """One tool run; returns (stdout, None) or (None, reason)."""
    try:
        result = subprocess.run(arguments, capture_output=True, timeout=TOOL_TIMEOUT_SECONDS)
    except (OSError, subprocess.TimeoutExpired):
        return None, arguments[0] + "_unavailable"
    if result.returncode != 0:
        sys.stderr.write(result.stderr.decode("utf-8", errors="replace"))
        return None, arguments[0] + "_exit_" + str(result.returncode)
    return result.stdout.decode("utf-8", errors="replace"), None


def compile_source(folder, destination=None):
    """Compiles into a new file of `destination`; returns (path, None) or (None, reason)."""
    descriptor, candidate = tempfile.mkstemp(suffix=".scpt", dir=destination)
    os.close(descriptor)
    # osacompile must create the file: an empty one is not a script it can update.
    os.remove(candidate)
    _, reason = run_tool(["osacompile", "-o", candidate, os.path.join(folder, SOURCE_NAME)])
    if reason is None and not os.path.isfile(candidate):
        reason = "osacompile_wrote_nothing"
    if reason is not None:
        if os.path.exists(candidate):
            os.remove(candidate)
        return None, reason
    return candidate, None


def compile_folder(folder):
    """Replaces the compiled script of one folder; returns the refusal or None."""
    if not os.path.isfile(os.path.join(folder, SOURCE_NAME)):
        return "compiled_without_source"
    candidate, reason = compile_source(folder, folder)
    if reason is not None:
        return reason
    os.chmod(candidate, 0o644)
    os.replace(candidate, os.path.join(folder, COMPILED_NAME))
    return None


def verify_folder(folder):
    """Proves the compiled script comes from its source; returns the refusal or None."""
    compiled = os.path.join(folder, COMPILED_NAME)
    if not os.path.isfile(os.path.join(folder, SOURCE_NAME)):
        return "compiled_without_source"
    if not os.path.isfile(compiled):
        return "not_compiled"
    candidate, reason = compile_source(folder)
    if reason is not None:
        return reason
    try:
        expected, reason = run_tool(["osadecompile", candidate])
        if reason is not None:
            return reason
        actual, reason = run_tool(["osadecompile", compiled])
        if reason is not None:
            return reason
        return None if normalized(actual) == normalized(expected) else "differs_from_source"
    finally:
        os.remove(candidate)


ACTIONS = {"compile": compile_folder, "verify": verify_folder}


def main(argv):
    if len(argv) != 3 or argv[1] not in ACTIONS or not os.path.isdir(argv[2]):
        print("usage: compile-macos-applescripts.py compile|verify <folder>", file=sys.stderr)
        return 2
    action, root = argv[1], argv[2]
    folders = script_folders(root)
    if not folders:
        print("scpt_failed:" + root + ":no_script_found")
        return 1
    failed = False
    for folder in folders:
        compiled = os.path.relpath(os.path.join(folder, COMPILED_NAME), root)
        reason = ACTIONS[action](folder)
        if reason is None:
            print(("compiled " if action == "compile" else "verified ") + compiled)
        else:
            failed = True
            print("scpt_failed:" + compiled + ":" + reason)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
