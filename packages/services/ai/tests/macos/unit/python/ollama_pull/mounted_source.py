# packages/services/ai/tests/macos/unit/python/ollama_pull/mounted_source.py

"""Run a package source of the Ollama engine as if it sat in the app mount."""

import os
from pathlib import Path
import sys
import types

REPOSITORY = next(
    folder
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest/paths.json").is_file()
)
sys.path.insert(0, str(REPOSITORY))
from tools.lib._generated.repo_paths import PRODUCTS  # noqa: E402
from tools.lib.paths import repo  # noqa: E402

APP_NAME = PRODUCTS["app.file_stem"]
APP = repo("ergoptia.macos", "ai", "engine", "ollama")
SOURCE = Path(
    os.environ.get(
        "ERGOPTI_MUT_SOURCE_DIR",
        repo("ai.package", "src", "macos", "engine", "ollama"),
    )
)


def load_source(name, module_name):
    """Run the package source as if it sat in the app mount, where its imports resolve."""
    installed = str(APP / (name + ".py"))
    module = types.ModuleType(module_name)
    module.__file__ = installed
    before, bytecode = set(sys.modules), sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        code = compile((SOURCE / (name + ".py")).read_text("utf-8"), installed, "exec")
        exec(code, module.__dict__)
    finally:
        sys.dont_write_bytecode = bytecode
        for added in set(sys.modules) - before:
            if added.startswith("ergopti"):
                del sys.modules[added]
    return module
