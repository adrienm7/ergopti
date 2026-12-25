--- tests/unit/layouts/engine/manager/test_layout_utils.lua

--- ==============================================================================
--- MODULE: Shared Keymap Utilities
--- DESCRIPTION:
--- Replays the shared contract of the output tokens and of the prediction
--- overlap solver on the Lua runtime this driver ships.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.manager.layout_utils_contract").register(helpers,
	require("core.fs.engine.paths").shared("shortcuts/data/actions/send_keys.json"))
