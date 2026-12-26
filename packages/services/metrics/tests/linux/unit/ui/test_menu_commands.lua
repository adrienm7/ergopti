--- tests/unit/metrics/ui/test_menu_commands.lua

--- ==============================================================================
--- MODULE: Metrics Menu Commands
--- DESCRIPTION:
--- Replays the shared metrics command contract over this driver's real
--- metrics menu: the commands it hands the renderer are read off the build.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Builds the real metrics menu over a keystats double and returns the command
--- table it renders with.
--- @return table|nil
local function capture()
	local metrics = require("metrics.ui.menu.metrics")
	local ManifestMenu = require("menu.engine.manifest_menu")
	local original, captured = ManifestMenu.build, nil
	ManifestMenu.build = function(menu_key, label, handlers, extra, ctx, ...)
		if menu_key == "metrics_menu" then captured = ctx.commands end
		return original(menu_key, label, handlers, extra, ctx, ...)
	end
	local keystats = {
		is_enabled = function() return true end,
		get_disabled_apps = function() return {} end,
		get_privacy_state = function() return {} end,
	}
	local ok, err = pcall(metrics.build, { keystats = keystats })
	ManifestMenu.build = original
	if not ok then error(err, 0) end
	return captured
end

require("tests.lua.metrics.menu_commands_contract").register(helpers, capture)
