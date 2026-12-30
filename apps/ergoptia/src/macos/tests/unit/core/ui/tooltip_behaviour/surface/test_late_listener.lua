--- tests/unit/core/ui/tooltip_behaviour/surface/test_late_listener.lua

--- ==============================================================================
--- MODULE: Tooltip Listeners That Enable Late
--- DESCRIPTION:
--- A listener that says it is not enabled right after its start was refused by the
--- system. If it says otherwise a moment later, its state is unknown: the tooltip
--- is taken away rather than shown without a sure way to dismiss it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")

--- Makes a tap deny once that it is enabled.
local function deny_once(tap)
	local denied = false
	tap.isEnabled = function(self)
		if self.enabled and not denied then
			denied = true
			return false
		end
		return self.enabled
	end
	return tap
end

local OWNERS = {
	{ "hotstring tooltip", World.HOTSTRING, 2, function(owner) return owner.show("text", false, true) end },
	{ "prediction tooltip", World.LLM, 3, function(owner) return owner.show_predictions({ { nw = "one" } }, 1, true) end },
}

helpers.describe("tooltip listeners that enable late", function()
	for _, case in ipairs(OWNERS) do
		helpers.it("take the " .. case[1] .. " away when one could not tell until the next was made", function()
			World.run(case[2], function(owner, world)
				world.on_tap = function(tap, count)
					if count == 1 then tap.known, tap.isEnabled = tap.isEnabled, nil
					elseif count == 2 then world.taps[1].isEnabled = world.taps[1].known end
					return tap
				end
				helpers.assert_eq(case[4](owner), false)
				helpers.assert_eq({ owner.is_visible(), #world.listening() }, { false, 0 })
			end)
		end)

		helpers.it("take the " .. case[1] .. " away", function()
			for index = 1, case[3] do
				World.run(case[2], function(owner, world)
					world.on_tap = function(tap, count) return count == index and deny_once(tap) or tap end
					helpers.assert_eq(case[4](owner), false, "listener " .. index)
					helpers.assert_eq({ owner.is_visible(), #world.listening() }, { false, 0 }, "listener " .. index)
				end)
			end
		end)
	end
end)

return true
