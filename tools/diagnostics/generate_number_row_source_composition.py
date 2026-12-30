"""Generate one reviewed build-input composition; never grant native authority."""

import argparse
import hashlib
from types import ModuleType
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("recipe", "approval", "receiver", "output"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--head", required=True)
    parser.add_argument("--approval-sha256", required=True)
    args = parser.parse_args()
    repo = Path.cwd().resolve()
    if args.receiver.as_posix() != rel("tools", "diagnostics/number_row_native_causal.py"):
        raise ValueError("exact dedicated receiver path required")
    pins = {
        rel(
            "tools", "diagnostics/number_row_native_causal.py"
        ): "e8ed39409564330f9d45eaf433b3b9ce89c88bc7318f4c8b0fda57dda70ac4a9",
        rel(
            "tools", "diagnostics/keyboard_geometry_xctest_receipt.py"
        ): "9cef4f9256f3604ac07d710d77c95424718012f23c6a8b472f9e5936253ac094",
        rel(
            "tools", "diagnostics/test_number_row_native_causal.py"
        ): "2c0a17f0728e674f93c2e8d19806be752c82b461028adaca48b27b53665c2331",
        rel(
            "tools", "diagnostics/tis_evidence_transport.cjs"
        ): "9153a2527206663f54c7ad30e98573ca7d2f8aef26525e5d2ffab2db7dd59666",
    }
    if subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != args.head:
        raise ValueError("actual source commit refused")
    admitted_images = {}
    for path, expected in pins.items():
        item = repo / path
        data = item.read_bytes()
        if (
            item.is_symlink()
            or not item.is_file()
            or hashlib.sha256(data).hexdigest() != expected
            or data != subprocess.check_output(["git", "show", args.head + ":" + path])
        ):
            raise ValueError("reviewed composition control source drift refused")
        admitted_images[path] = data
    destination = args.output
    if (
        destination.is_symlink()
        or destination.exists()
        or destination.resolve().is_relative_to(repo)
    ):
        raise ValueError("new outside composition output required")
    if not destination.parent.is_dir():
        raise ValueError("existing owned output parent required")
    positive_path = rel("tools", "diagnostics/keyboard_geometry_xctest_receipt.py")
    positive_name = "keyboard_geometry_xctest_receipt"
    missing = object()
    previous = sys.modules.get(positive_name, missing)
    positive = ModuleType(positive_name)
    positive.__file__ = str((repo / positive_path).resolve())
    subject = ModuleType("reviewed_number_row_composition")
    subject.__file__ = str(args.receiver.resolve())
    try:
        sys.modules[positive_name] = positive
        exec(compile(admitted_images[positive_path], positive.__file__, "exec"), positive.__dict__)
        exec(
            compile(admitted_images[args.receiver.as_posix()], subject.__file__, "exec"),
            subject.__dict__,
        )
    finally:
        if previous is missing:
            sys.modules.pop(positive_name, None)
        else:
            sys.modules[positive_name] = previous
    composition = subject.create_composition(
        repo, args.head, args.recipe, args.approval, args.approval_sha256
    )
    data = (json.dumps(composition, indent=2, sort_keys=True) + "\n").encode()
    # The output is provenance. Its reviewed digest must be received separately
    # before the preparer/receiver may accept it for a native run.
    with destination.open("xb") as stream:
        stream.write(data)
    print(
        json.dumps(
            {
                "composition_sha256": hashlib.sha256(data).hexdigest(),
                "actual_commit": args.head,
                "native_execution": "UNRUN",
            }
        )
    )


if __name__ == "__main__":
    main()
