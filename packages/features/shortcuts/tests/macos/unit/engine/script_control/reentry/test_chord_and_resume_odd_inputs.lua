--- tests/unit/shortcuts/engine/script_control/reentry/test_chord_and_resume_odd_inputs.lua

--- ==============================================================================
--- MODULE: Script Control Odd Inputs
--- DESCRIPTION:
--- The chords read the Option bits the system reports, whatever their value,
--- refuse an event whose flags accessor is no function, and a resume ignores
--- whatever a keystats module that failed to load raised.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

helpers.describe("script control: odd native inputs", function()
	helpers.it("runs the chord when the right Option bit is the lowest one", function()
		Desk.run(function(desk)
			hs.eventtap.event.rawFlagMasks = { deviceRightAlternate = 1, deviceLeftAlternate = 2 }
			desk.start()
			desk.send(Desk.flags(0))
			desk.send(Desk.flags(1))
			local consumed = desk.send(desk.real_key(Desk.PHYSICAL.script_altgr_enter, { alt = true }, 1))
			helpers.assert_eq(consumed, true, "right Option then Return is the driver's chord")
			helpers.assert_eq(#desk.deferred, 1, "its action is queued")
		end)
	end)

	helpers.it("leaves a sentinel whose flags accessor is no function to the system", function()
		Desk.run(function(desk)
			desk.start()
			local event = Desk.key(Desk.SENTINEL.script_altgr_escape)
			event.getFlags = setmetatable({}, {
				__call = function() return { ctrl = true, shift = true } end,
			})
			helpers.assert_eq(desk.send(event), false, "the key is not taken")
			desk.run_deferred()
			helpers.assert_eq(#desk.executed, 0, "no action runs")
		end)
	end)

	helpers.it("calls nothing on the error a keystats module raised while loading", function()
		local resynced = 0
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			desk.sc.pause_all()
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), false, "the resume commits")
			helpers.assert_eq(resynced, 0, "a failed load is no keystats module")
		end, function(desk)
			desk.unloadable = {
				["metrics.engine"] = function()
					error({ resync_context = function() resynced = resynced + 1 end })
				end,
			}
		end)
	end)
end)
