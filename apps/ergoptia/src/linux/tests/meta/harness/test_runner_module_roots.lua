--- tests/meta/harness/test_runner_module_roots.lua

--- ==============================================================================
--- MODULE: Modules Loaded From Their Packages
--- DESCRIPTION:
--- The runner loads each mounted module from its package; the shared contract pins
--- what it reads and what still comes before it.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core.runner_module_roots_contract").run(helpers)
