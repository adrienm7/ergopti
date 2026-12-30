--- tests/unit/shortcuts/engine/script_control/test_pause_remapper.lua

--- ==============================================================================
--- MODULE: Script Control Remapper Transactions
--- DESCRIPTION:
--- A pause or a resume is published only once the remapper and every local
--- surface agreed. A refusal names its cause, reopens synthetic input and leaves
--- the last settled state; a second request made meanwhile is applied afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local FAILED = "transaction failed; settled state preserved: "

local function started(scenario, prepare)
	Desk.run(function(desk)
		desk.start()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end, prepare)
end

local function published(desk)
	local out = {}
	for _, value in ipairs(desk.published) do out[#out + 1] = tostring(value) end
	return table.concat(out, ",")
end

helpers.describe("script control: a pause the remapper commits", function()
	helpers.it("publishes, notifies and counts only once the remapper answered", function()
		started(function(desk)
			helpers.assert_eq(desk.sc.get_pause_epoch(), 0)
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			desk.turn()
			helpers.assert_eq(desk.count("remapper.pause"), 1)
			helpers.assert_eq(desk.count("keymap.pause"), 0, "local surfaces wait for the remapper")
			desk.answer(true, "paused")
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
			helpers.assert_eq(desk.sc.get_pause_epoch(), 1)
			helpers.assert_eq(published(desk), "true")
			helpers.assert_eq(desk.shown(), "script_control.paused/warning")
			helpers.assert_true(desk.logged("info", "Programmatic pause transaction requested."))
			helpers.assert_true(desk.logged("info", "Pausing all script operations after PAUSED"))
			helpers.assert_true(desk.logged("info", "Script pause transaction settled (driver is now paused)."))
			helpers.assert_eq(desk.fence_owners[1], "script_pause")
			helpers.assert_true(desk.fence ~= nil, "synthetic input stays closed while paused")

			helpers.assert_eq(desk.sc.resume_all(), true)
			desk.turn()
			desk.answer(true, "resumed")
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_nil(desk.fence)
			helpers.assert_eq(desk.sc.get_pause_epoch(), 2)
			helpers.assert_eq(published(desk), "true,false")
			helpers.assert_eq(desk.shown(), "script_control.paused/warning,script_control.resumed/success")
			helpers.assert_true(desk.logged("info", "Programmatic resume transaction requested."))
			helpers.assert_true(desk.logged("info", "Resuming all script operations after Karabiner regeneration committed."))
			helpers.assert_true(desk.logged("info", "Script resume transaction settled (driver is now active)."))
		end)
	end)

	helpers.it("keeps the settled state when the remapper refuses", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			desk.answer(false, "lease refused")
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_nil(desk.fence, "a refused pause reopens synthetic input")
			helpers.assert_eq(desk.count("keymap.pause"), 0)
			helpers.assert_eq(desk.sc.get_pause_epoch(), 0)
			helpers.assert_eq(desk.shown(), "script_control.pause_failed/error")
			helpers.assert_true(desk.logged("error", "Script pause " .. FAILED .. "lease refused."))

			desk.pause()
			desk.notifications = {}
			desk.sc.resume_all()
			desk.turn()
			desk.answer(false, "publication refused")
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_true(desk.fence ~= nil, "a refused resume keeps synthetic input closed")
			helpers.assert_eq(desk.shown(), "script_control.resume_failed/error")
			helpers.assert_true(desk.logged("error", "Script resume " .. FAILED .. "publication refused."))
		end)
	end)

	helpers.it("ignores a second answer of the same request", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			local first = desk.native[1].done
			first(true, "paused")
			desk.clear()
			first(false, "late refusal")
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(#desk.notifications, 1)
		end)
	end)
end)

helpers.describe("script control: a remapper that refuses or is off", function()
	helpers.it("names a remapper that raises, rejects or has no transition", function()
		local cases = {
			{ setup = function(desk) desk.fail["remapper.pause"] = "throw" end, reason = "remapper pause exploded." },
			{ setup = function(desk) desk.fail["remapper.pause"] = "false" end,
				reason = "Karabiner transition request rejected." },
			{ setup = function(desk) desk.karabiner.pause = nil end, reason = "Karabiner transition API unavailable." },
		}
		for _, case in ipairs(cases) do
			started(function(desk)
				case.setup(desk)
				desk.sc.pause_all()
				desk.turn()
				helpers.assert_eq(desk.sc.is_paused(), false)
				helpers.assert_eq(desk.sc.is_pause_transition_pending(), false, case.reason)
				helpers.assert_nil(desk.fence)
				helpers.assert_true(desk.logged("error", "Script pause " .. FAILED .. case.reason), case.reason)
			end)
		end
	end)

	helpers.it("takes the answer a remapper gives before rejecting", function()
		started(function(desk)
			desk.sync_callback = { ok = true }
			desk.fail["remapper.pause"] = "false"
			desk.sc.pause_all()
			desk.turn()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.shown(), "script_control.paused/warning")
		end)
	end)

	helpers.it("commits locally when the remapper integration is off", function()
		started(function(desk)
			desk.enabled = false
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("remapper.pause"), 0)
			helpers.assert_eq(desk.count("keymap.pause"), 1)
			helpers.assert_true(desk.fence ~= nil)
			helpers.assert_eq(desk.sc.resume_all(), true)
			helpers.assert_nil(desk.fence)
		end)
	end)

	helpers.it("refuses a local pause that fails and reopens synthetic input", function()
		started(function(desk)
			desk.enabled = false
			desk.fail["keymap.pause"] = "false"
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_nil(desk.fence)
			helpers.assert_true(desk.logged("error", "keymap.pause_processing returned false"))
		end)
	end)

	helpers.it("refuses a local resume that fails", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			desk.fail["keymap.resume"] = "false"
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_true(desk.fence ~= nil)
		end)
	end)
end)

helpers.describe("script control: a transition that cannot be asked", function()
	helpers.it("refuses a request it cannot schedule", function()
		for _, mode in ipairs({ "nil", "throw" }) do
			started(function(desk)
				hs.timer.doAfter = function()
					if mode == "throw" then error("scheduler exploded", 0) end
					return nil
				end
				desk.enabled = true
				desk.sc.pause_all()
				helpers.assert_eq(desk.sc.is_paused(), false)
				helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
				helpers.assert_nil(desk.fence)
				helpers.assert_true(desk.logged("error", "Script pause " .. FAILED
					.. (mode == "nil" and "could not schedule native transition." or "scheduler exploded.")))
				helpers.assert_eq(desk.sc.resume_all(), true, "nothing was paused")
			end)
		end
		started(function(desk)
			desk.pause()
			hs.timer.doAfter = function() return nil end
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)

	helpers.it("refuses when the remapper cannot say whether it is enabled", function()
		local cases = {
			{ setup = function(desk) desk.karabiner.get_enabled = nil end,
				reason = "Karabiner enabled-state API unavailable" },
			{ setup = function(desk) desk.fail["remapper.get_enabled"] = "throw" end,
				reason = "enabled state exploded" },
			{ setup = function(desk) desk.enabled = "yes" end,
				reason = "Karabiner enabled-state API returned string, expected boolean" },
		}
		for _, case in ipairs(cases) do
			for _, release in ipairs({ "true", "false" }) do
				started(function(desk)
					case.setup(desk)
					if release == "false" then desk.fail["input.release"] = "false" end
					desk.sc.pause_all()
					helpers.assert_eq(desk.sc.is_paused(), false)
					local pending = release == "false" and "; admission rollback remains pending." or "."
					helpers.assert_true(desk.logged("error", "Script pause " .. FAILED .. case.reason .. pending),
						case.reason .. release)
					helpers.assert_eq(desk.fence == nil, release == "true")
					helpers.assert_eq(desk.count("keymap.pause"), 0)
				end)
			end
			started(function(desk)
				desk.pause()
				case.setup(desk)
				desk.fail["input.release"] = "false"
				helpers.assert_eq(desk.sc.resume_all(), false)
				helpers.assert_eq(desk.releases, 0, "a refused resume never reopens synthetic input")
				helpers.assert_true(desk.logged("error", "Script resume " .. FAILED .. case.reason .. "."))
			end)
		end
	end)
end)

helpers.describe("script control: requests made while one is settling", function()
	helpers.it("applies the reverse request once the first settled", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("debug", "Queued script pause target: false."))
			helpers.assert_eq(desk.count("remapper.resume"), 0)
			desk.answer(true, "paused")
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			desk.turn()
			desk.answer(true, "resumed")
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(published(desk), "true,false")
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("does not queue a repeat of the pending request", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.logged("debug", "Queued script pause target"), false)
			desk.answer(true, "paused")
			desk.turn()
			helpers.assert_eq(desk.count("remapper.pause"), 1)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("toggles on the latest requested state", function()
		started(function(desk)
			desk.sc.toggle()
			desk.turn()
			helpers.assert_true(desk.logged("info", "Requesting script pause transaction."))
			desk.sc.toggle()
			helpers.assert_true(desk.logged("info", "Requesting script resume transaction."))
			desk.sc.toggle()
			desk.answer(true, "paused")
			desk.turn()
			helpers.assert_eq(desk.count("remapper.resume"), 0, "the last toggle asks for the pause again")
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)

	helpers.it("abandons a pause reversed before synthetic input drained", function()
		started(function(desk)
			desk.defer_idle = true
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			desk.sc.resume_all()
			desk.idle[1]()
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
			helpers.assert_eq(#desk.fence_owners, 0)
			helpers.assert_eq(desk.count("remapper.pause"), 0)
		end)
	end)
end)

helpers.describe("script control: synthetic input before a pause", function()
	helpers.it("pauses once the drain completes", function()
		started(function(desk)
			desk.defer_idle = true
			desk.sc.pause_all()
			helpers.assert_eq(#desk.fence_owners, 0, "the fence waits for idle input")
			desk.idle[1]()
			desk.turn()
			desk.answer(true, "paused")
			helpers.assert_eq(desk.sc.is_paused(), true)
			desk.idle[1]()
			helpers.assert_eq(#desk.fence_owners, 1, "a second idle callback does nothing")
		end)
	end)

	helpers.it("refuses a pause whose drain or fence is not committed", function()
		local cases = {
			{ name = "input.when_idle", mode = "false", reason = "synthetic input drain was not committed: false." },
			{ name = "input.when_idle", mode = "throw", reason = "synthetic input drain was not committed: drain exploded." },
			{ name = "input.acquire", mode = "nil",
				reason = "synthetic input admission fence was not committed: nil.", accepted = true },
			{ name = "input.acquire", mode = "throw",
				reason = "synthetic input admission fence was not committed: acquire exploded.", accepted = true },
		}
		for _, case in ipairs(cases) do
			started(function(desk)
				if case.name == "input.when_idle" then desk.defer_idle = true end
				desk.fail[case.name] = case.mode
				helpers.assert_eq(desk.sc.pause_all(), case.accepted == true, case.reason)
				helpers.assert_eq(desk.sc.is_paused(), false)
				helpers.assert_eq(desk.sc.is_pause_transition_pending(), false, case.reason)
				helpers.assert_true(desk.logged("error", "Script pause " .. FAILED .. case.reason), case.reason)
				helpers.assert_eq(desk.shown(), "script_control.pause_failed/error")
			end)
		end
	end)

	helpers.it("reuses the fence a failed pause could not release", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			desk.fail["input.release"] = "false"
			desk.answer(false, "lease refused")
			helpers.assert_true(desk.logged("error", "Synthetic-input admission fence release failed: false."))
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			desk.fail = {}
			desk.pause()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(#desk.fence_owners, 1, "no second fence is asked for")
		end)
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			desk.fail["input.release"] = "throw"
			desk.answer(false, "lease refused")
			helpers.assert_true(desk.logged("error", "admission fence release failed: release exploded."))
		end)
	end)
end)
