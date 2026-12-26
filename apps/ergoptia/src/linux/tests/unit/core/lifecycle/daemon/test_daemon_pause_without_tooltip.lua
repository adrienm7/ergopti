--- tests/unit/core/lifecycle/daemon/test_daemon_pause_without_tooltip.lua

--- ==============================================================================
--- MODULE: Pause Without A Tooltip
--- DESCRIPTION:
--- A pause reaches every owner when the tooltip could not start.
---
--- ROOT CAUSE ENCODED: the pause closures tested the tooltip once, when the
--- script controller was built; startup later dropped it, and the next pause
--- raised before the tap-holds, the metrics and the tray were told.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

helpers.describe("a pause without a tooltip (bug)", function()
	for name, facts in pairs({ ["an overlay that refuses to start"] = { overlay_refuses = true },
		["an unreadable tooltip style"] = { style_broken = true } }) do
		helpers.it("pauses the tap-holds and the metrics with " .. name, function()
			facts.prepare = Optional.with({ "preview", "overlay" }, function(world)
				package.loaded["core.ui.ui.tooltip.config"] = {
					load = function() if world.style_broken then error("missing key") end; return "style" end,
					llm_delay_category = function() return "ai" end }
			end)
			World.ready(facts, function(world)
				world.forget()
				world.script.toggle_pause()
				helpers.assert_eq(world.called("taphold.paused")[1], { true })
				helpers.assert_eq(world.called("keys.set_script_paused")[1], { true })
			end)
		end)
	end
end)

return helpers
