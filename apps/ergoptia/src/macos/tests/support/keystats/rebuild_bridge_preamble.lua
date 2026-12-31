--- tests/support/keystats/rebuild_bridge_preamble.lua

--- ==============================================================================
--- MODULE: Rebuild Bridge Preamble
--- DESCRIPTION:
--- The first lines of the Python program that runs a metrics fixture on a real
--- SQLite: it loads the bridge from the checkout given as its first argument.
---
--- FEATURES & RATIONALE:
--- 1. One copy: every ingest failure test loads the bridge the same way.
--- ==============================================================================

local MACOS = require("core.text._generated.repo_paths").ids["ergoptia.macos"]

return [=[
import importlib.util,os,sys,tempfile,json
from pathlib import Path
root=Path(sys.argv[1]).resolve()
path=root/']=] .. MACOS .. [=[/tests/support/keystats/rebuild_sqlite_bridge.py'
spec=importlib.util.spec_from_file_location('rebuild_bridge',path)
bridge=importlib.util.module_from_spec(spec);spec.loader.exec_module(bridge)
]=]
