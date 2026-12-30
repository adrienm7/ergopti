#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/repin_reviewed_sources.py
"""Pin the reviewed sources of the diagnostic receivers again, after a review.

The number-row receivers and the installed-SDK controls refuse to run when one
of their own sources is not the reviewed one. An edit of such a source makes its
pins stale in several files, and the files that hold them are pinned themselves,
so the new digests have to be written in the order of the chain.

Without an option, nothing is written: each stale pin is listed and the status is
1. Review the listed changes, then run it with --write.

A frozen fixture (the approvals and recipes of an earlier run) is evidence: its
pin is never replaced, and a changed one is refused. An approval inside the
receivers (CURRENT_NETWORK_ROLES, CURRENT_TEST_SHA) records an independent
review of an application source and is left alone too.

Usage:
    python3 repin_reviewed_sources.py [--write]
"""

import argparse
import hashlib
import pathlib
import runpy
import sys
from pathlib import Path

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parent / "tests"))
DIAGNOSTICS = rel("tools", "diagnostics") + "/"
HERE = DIAGNOSTICS + "macos/number-row/"
TESTS = HERE + "tests/"
FROZEN = DIAGNOSTICS + "fixtures/"
NETWORK = HERE + "number_row_current_network_causal.py"
CURRENT_TEST = HERE + "number_row_current_test_causal.py"
SOFTWARE_CONTROLS = DIAGNOSTICS + "macos/processes/run_installed_sdk_software_controls.py"

# The pinned sources of the number-row chain, each after the sources it pins.
NUMBER_ROW_ORDER = (
    DIAGNOSTICS + "macos/xctest/tis_evidence_transport.cjs",
    HERE + "keyboard_geometry_xctest_receipt.py",
    TESTS + "test_number_row_native_causal.py",
    HERE + "number_row_native_causal.py",
    TESTS + "test_number_row_source_composition.py",
    HERE + "generate_number_row_source_composition.py",
    HERE + "prepare_number_row_native_causal.py",
    NETWORK,
)
# The files that hold a pin of that chain and that nothing pins.
NUMBER_ROW_HOLDERS = (
    CURRENT_TEST,
    TESTS + "test_number_row_current_network_companion.py",
    TESTS + "number_row_source_gate_git_mutation_test.py",
    TESTS + "generate_number_row_source_composition_mutation_test.py",
    TESTS + "prepare_number_row_native_causal_mutation_test.py",
)


def digest(data):
    """Returns the SHA-256 of some bytes, in hexadecimal."""
    return hashlib.sha256(data).hexdigest()


def chains(root):
    """Returns each chain of pins: its recorded digests by source, and its holders.

    Args:
        root: The repository folder.

    Returns:
        A list of (pins, holders), the pins in the order they must be renewed.

    Raises:
        ValueError: A receiver pins a source the chain does not order.
    """
    recorded = dict(runpy.run_path(str(root / NETWORK))["FIXED_SOURCE_PINS"])
    recorded[NETWORK] = runpy.run_path(str(root / CURRENT_TEST))["NETWORK_SHA"]
    unordered = {path for path in recorded if not path.startswith(FROZEN)} ^ set(NUMBER_ROW_ORDER)
    if unordered:
        raise ValueError(
            "NUMBER_ROW_ORDER does not match the pins: " + ", ".join(sorted(unordered))
        )
    frozen = {path: pin for path, pin in recorded.items() if path.startswith(FROZEN)}
    ordered = {path: recorded[path] for path in NUMBER_ROW_ORDER}
    controls = dict(runpy.run_path(str(root / SOFTWARE_CONTROLS))["INPUTS"])
    return [
        ({**frozen, **ordered}, NUMBER_ROW_ORDER + NUMBER_ROW_HOLDERS),
        (controls, (SOFTWARE_CONTROLS,)),
    ]


def renew(root):
    """Computes every file as it is once its pins are renewed.

    Args:
        root: The repository folder.

    Returns:
        A pair: the stale pins as (source, recorded, current), and the new bytes
        of each file that holds one, by path.

    Raises:
        ValueError: A frozen fixture is not the recorded one.
    """
    stale, images = [], {}

    def read(path):
        return images.get(path) or (root / path).read_bytes()

    for pins, holders in chains(root):
        for source, recorded in pins.items():
            current = digest(read(source))
            if current == recorded:
                continue
            if source.startswith(FROZEN):
                raise ValueError(f"{source} is frozen evidence and has changed: restore it.")
            stale.append((source, recorded, current))
            for holder in holders:
                before = read(holder)
                after = before.replace(recorded.encode(), current.encode())
                if after != before:
                    images[holder] = after
    return stale, images


def main(arguments=None, root=repo_root()):
    """Lists the stale pins, or writes them, and returns the exit status."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--write", action="store_true", help="write the pins, once reviewed")
    write = parser.parse_args(arguments).write
    try:
        stale, images = renew(root)
    except ValueError as refusal:
        print(f"[repin] REFUSED: {refusal}", file=sys.stderr)
        return 1
    for source, recorded, current in stale:
        print(f"[repin] {source}: {recorded} -> {current}")
    if not write:
        print(f"[repin] {len(stale)} stale pin(s)" + (", nothing written." if stale else "."))
        return 1 if stale else 0
    for path, data in images.items():
        (root / path).write_bytes(data)
    print(f"[repin] {len(stale)} pin(s) renewed in {len(images)} file(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
