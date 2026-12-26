--- tests/unit/layouts/engine/manager/test_manager_bridge.lua

--- ==============================================================================
--- MODULE: Shared Layout Manager Bridge
--- DESCRIPTION:
--- Replays the shared contracts of the layout manager controller on the Lua
--- runtime this driver ships.
--- ==============================================================================

local helpers = require("tests.helpers")

for _, contract in ipairs({ "catalogue", "editor", "studio" }) do
	require("tests.lua.layouts.manager.manager_bridge_" .. contract .. "_contract").register(helpers)
end
