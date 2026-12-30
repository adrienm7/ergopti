--- tests/unit/core/ui/tooltip_behaviour/facade/test_facade_lost_guard.lua

--- ==============================================================================
--- MODULE: Tooltip Facade Lost Guard
--- DESCRIPTION:
--- A display request carries a guard that says whether it is still wanted. One
--- refusal, at whichever moment the facade asks, refuses the request; and a guard
--- that let other surfaces come and go has lost its turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_facade_world")

local REQUESTS = {
	{ "a prediction display", function(facade, guard)
		return facade.show_predictions({ "a" }, 1, true, nil, nil, 0, {}, nil, nil, 1, "session", guard)
	end },
	{ "a hide", function(facade, guard) return (facade.hide(nil, guard)) end },
	{ "a hide of one session", function(facade, guard) return (facade.hide("session", guard)) end },
}

--- Runs a request whose guard refuses its nth question alone.
--- @return boolean answer
--- @return number questions
local function refused_once(request, nth)
	local answer, questions = nil, 0
	World.run(function(facade)
		answer = request(facade, function()
			questions = questions + 1
			return questions ~= nth
		end)
	end)
	return answer, questions
end

helpers.describe("tooltip facade: a guard that refuses", function()
	for _, case in ipairs(REQUESTS) do
		helpers.it("refuses " .. case[1] .. " at any one of its questions", function()
			local answer, questions = refused_once(case[2], 0)
			helpers.assert_eq(answer, true, "a guard that never refuses")
			helpers.assert_true(questions > 1, "the guard is asked before and after")
			for nth = 1, questions do
				helpers.assert_eq(refused_once(case[2], nth), false, "refused at question " .. nth)
			end
		end)
	end

	helpers.it("draws nothing for a request during which a surface was hidden, then hidden by force", function()
		World.run(function(facade, world)
			local asked = false
			local answer = REQUESTS[1][2](facade, function()
				if not asked then
					asked = true
					facade.hide()
					facade.hide_forced()
					world.take()
				end
				return true
			end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(world.take(), {})
		end)
	end)
end)

return true
