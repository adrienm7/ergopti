--- tests/unit/core/lifecycle/engine/test_quit_single_wait.lua

--- ==============================================================================
--- MODULE: One Quit Waits At A Time (macOS)
--- DESCRIPTION:
--- Runs the shared contract: a second click on Quit during a wait neither
--- starts another wait nor brings a refusal once the driver is quitting.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_lifecycle.quit_single_wait_contract")(helpers)
