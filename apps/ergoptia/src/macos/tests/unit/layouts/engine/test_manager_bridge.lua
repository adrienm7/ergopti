--- tests/unit/layouts/engine/test_manager_bridge.lua

--- ==============================================================================
--- MODULE: Shared Layout Manager Bridge
--- DESCRIPTION:
--- Replays the shared contracts of the layout manager controller on the Lua
--- runtime this driver ships. This driver's own wiring of that controller is
--- tested in tests/unit/core/ui/editors/test_layout_manager_bridge.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

for _, contract in ipairs({ "catalogue", "editor", "studio" }) do
	require("tests.lua.layouts.manager_bridge_" .. contract .. "_contract").register(helpers)
end
