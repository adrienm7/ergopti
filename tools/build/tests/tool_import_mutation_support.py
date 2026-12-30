"""Loads a build tool in a fresh interpreter, beside modules that only look like its own."""

import os
import subprocess
import sys

_LOAD = (
    "import importlib.util, sys\n"
    "spec = importlib.util.spec_from_file_location('tool', sys.argv[1])\n"
    "module = importlib.util.module_from_spec(spec)\n"
    "sys.modules['tool'] = module\n"
    "spec.loader.exec_module(module)\n"
)


def load_beside_decoys(tool, folder, decoys, stubs=()):
    """Returns the finished interpreter that imported ``tool`` from ``folder``.

    Every decoy sits in the working folder, first on the search path, and stops
    the interpreter if the tool imports it instead of the repository's module.
    A stub (path, source) stands for a third-party package the host may lack.
    """
    decoy = "raise SystemExit('decoy imported')\n"
    for name, source in [*((name, decoy) for name in decoys), *stubs]:
        path = folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source, encoding="utf-8")
    environment = {k: v for k, v in os.environ.items() if not k.startswith("PYTHON")}
    environment["PYTHONDONTWRITEBYTECODE"] = "1"
    return subprocess.run(
        [sys.executable, "-c", _LOAD, str(tool)],
        cwd=folder,
        env=environment,
        capture_output=True,
        text=True,
        check=False,
    )
