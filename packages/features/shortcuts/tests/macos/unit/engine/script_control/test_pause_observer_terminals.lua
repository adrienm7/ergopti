--- tests/unit/shortcuts/engine/script_control/test_pause_observer_terminals.lua

--- ==============================================================================
--- MODULE: Script Control Pause Observer Terminals
--- DESCRIPTION:
--- Every pause or resume an observer saw begin is closed for it, however it
--- ends: a refusal is reported as incomplete and leaves the observer able to
--- follow the next transition to its completion.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

--- A started driver whose observer's records the scenario reads.
local function observed(scenario)
	Desk.run(function(desk)
		desk.start()
		local records, ticks = {}, 0
		package.loaded["shortcuts.adapters.physical_observation_clock"].now = function()
			ticks = ticks + 1
			return 1000 + ticks
		end
		helpers.assert_true(desk.sc.bind_physical_pause_observer({}, 100, function(record)
			records[#records + 1] = record
			return true
		end) ~= nil)
		desk.clear()
		desk.forget_logs()
		scenario(desk, records)
	end)
end

--- The last record closes a transition of this source, then a clean pause and
--- resume still reach the observer as complete.
local function assert_closed_then_followed(desk, records, source, message)
	helpers.assert_eq(records[#records].source, source, message)
	helpers.assert_eq(records[#records].complete, false, message)
	local seen = #records
	desk.fail, desk.enabled, desk.defer_idle = {}, false, false
	desk.karabiner.get_enabled = function() return false end
	if desk.sc.is_paused() then desk.sc.resume_all() end
	desk.sc.pause_all()
	helpers.assert_true(#records > seen, message .. ": the observer is still bound")
	helpers.assert_eq(records[#records].source, "pause", message)
	helpers.assert_eq(records[#records].complete, true, message)
end

local PAUSE_REFUSALS = {
	{ name = "the drain", setup = function(desk) desk.fail["input.when_idle"] = "false"; desk.defer_idle = true end },
	{ name = "the fence", setup = function(desk) desk.fail["input.acquire"] = "throw" end },
	{ name = "an unreadable remapper", setup = function(desk) desk.enabled = "yes" end },
	{ name = "a remapper without state", setup = function(desk) desk.karabiner.get_enabled = nil end },
	{ name = "a local surface", setup = function(desk)
		desk.enabled = false
		desk.fail["keymap.pause"] = "false"
	end },
}

helpers.describe("script control: the observer of a refused transition", function()
	helpers.it("is told every refused pause ended", function()
		for _, case in ipairs(PAUSE_REFUSALS) do
			observed(function(desk, records)
				case.setup(desk)
				desk.sc.pause_all()
				helpers.assert_eq(desk.sc.is_paused(), false, case.name)
				assert_closed_then_followed(desk, records, "pause", case.name)
			end)
		end
	end)

	helpers.it("is told a pause reversed during the drain ended", function()
		observed(function(desk, records)
			desk.defer_idle = true
			desk.sc.pause_all()
			desk.sc.resume_all()
			desk.idle[1]()
			assert_closed_then_followed(desk, records, "pause", "reversed")
		end)
	end)

	helpers.it("is told a refused native pause ended", function()
		observed(function(desk, records)
			desk.sc.pause_all()
			desk.turn()
			desk.answer(false, "refused")
			assert_closed_then_followed(desk, records, "pause", "native")
		end)
	end)

	helpers.it("is told a refused resume ended", function()
		for _, case in ipairs({
			{ name = "an unreadable remapper", setup = function(desk) desk.enabled = "yes" end },
			{ name = "a remapper without state", setup = function(desk) desk.karabiner.get_enabled = nil end },
			{ name = "a local surface", setup = function(desk)
				desk.enabled = false
				desk.fail["keymap.resume"] = "false"
			end },
		}) do
			observed(function(desk, records)
				desk.enabled = false
				desk.sc.pause_all()
				case.setup(desk)
				desk.sc.resume_all()
				helpers.assert_eq(desk.sc.is_paused(), true, case.name)
				local get_enabled = desk.karabiner.get_enabled
				desk.karabiner.get_enabled = get_enabled or function() return false end
				assert_closed_then_followed(desk, records, "resume", case.name)
			end)
		end
	end)
end)

helpers.describe("script control: the observer of a committed transition", function()
	helpers.it("is told a committed local pause is complete", function()
		observed(function(desk, records)
			desk.enabled = false
			desk.sc.pause_all()
			helpers.assert_eq(records[#records].complete, true)
			helpers.assert_eq(records[#records].transition_generation, 1, "one transition so far")
			desk.sc.resume_all()
			helpers.assert_eq(records[#records].complete, true)
		end)
	end)

	helpers.it("counts every transition it is shown", function()
		observed(function(desk, records)
			desk.pause()
			local first = records[#records].transition_generation
			desk.resume()
			helpers.assert_true(first >= 1, "a transition is numbered")
			helpers.assert_true(records[#records].transition_generation > first)
		end)
	end)

	helpers.it("closes the retry of an owed re-pause without calling it a commit", function()
		observed(function(desk, records)
			desk.enabled = false
			desk.sc.pause_all()
			desk.fail["gestures.resume"] = "false"
			desk.fail["keymap.pause"] = "false"
			desk.sc.resume_all()
			desk.fail = {}
			local seen = #records
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(#records, seen + 2)
			helpers.assert_eq(records[#records].source, "pause")
			helpers.assert_eq(records[#records].complete, false)
		end)
	end)

	helpers.it("is told a stop ended", function()
		observed(function(desk, records)
			helpers.assert_eq(desk.sc.stop(), true)
			helpers.assert_eq(records[#records].source, "stop")
			desk.enabled = false
			desk.sc.pause_all()
			helpers.assert_eq(records[#records].complete, true)
		end)
	end)
end)
