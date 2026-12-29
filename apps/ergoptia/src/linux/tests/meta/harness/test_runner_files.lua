--- tests/meta/harness/test_runner_files.lua

--- ==============================================================================
--- MODULE: Runner Test-File Selection
--- DESCRIPTION:
--- verify-change runs the tests of a change with tests/run.lua --files=<list>;
--- the shared contract pins the selection this runner applies.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core.runner_files_contract").run(helpers)
require("tests.lua.runner.key_order_contract").run(helpers)
