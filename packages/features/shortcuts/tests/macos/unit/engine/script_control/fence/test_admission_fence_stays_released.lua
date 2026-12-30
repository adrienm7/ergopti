--- tests/unit/shortcuts/engine/script_control/fence/test_admission_fence_stays_released.lua

--- ==============================================================================
--- MODULE: Script Control Admission Fence Release
--- DESCRIPTION:
--- A pause whose synthetic-input fence was released while the pause was still
--- being carried out (a listener that resumes at once, a stop that lands while
--- the remapper is read) never records that fence again: recording it left the
--- driver pending for good, and its resume refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

--- One full pause then resume, both of which must take effect.
local function assert_follows_next_toggle(desk)
	desk.enabled = false
	desk.sc.pause_all()
	helpers.assert_eq(desk.sc.is_paused(), true, "the next pause takes effect")
	desk.sc.resume_all()
	helpers.assert_eq(desk.sc.is_paused(), false, "and so does its resume")
	helpers.assert_true(desk.fence == nil, "synthetic input is admitted again")
end

helpers.describe("script control: a released admission fence", function()
	helpers.it("is not recorded again when the pause listener resumes at once", function()
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			local resumed = false
			desk.sc.set_on_pause_change(function(paused)
				if paused and not resumed then
					resumed = true
					desk.sc.resume_all()
				end
			end)
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false,
				"nothing is left to settle")
			assert_follows_next_toggle(desk)
		end)
	end)

	helpers.it("is not recorded again after a stop while the remapper was read", function()
		Desk.run(function(desk)
			desk.start()
			local read = desk.karabiner.get_enabled
			desk.karabiner.get_enabled = function()
				desk.karabiner.get_enabled = read
				desk.sc.stop()
				return true
			end
			desk.sc.pause_all()
			desk.turn()
			desk.answer(true, "paused")
			helpers.assert_eq(desk.sc.is_paused(), true)
			desk.resume()
			helpers.assert_eq(desk.sc.is_paused(), false, "the resume is not refused")
			assert_follows_next_toggle(desk)
		end)
	end)
end)
