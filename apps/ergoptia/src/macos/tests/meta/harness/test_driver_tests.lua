--- tests/meta/harness/test_driver_tests.lua

--- ==============================================================================
--- MODULE: Tests the Modules Keep
--- DESCRIPTION:
--- The runner also runs the unit tests a module keeps in its own folder; the shared
--- contract pins how it finds and loads them.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_lifecycle.driver_tests_contract").run(helpers)
