--- tests/unit/shortcuts/engine/script_control/pause_ledger/test_pause_observer_facts.lua

--- ==============================================================================
--- MODULE: Script Control Pause Observer Facts
--- DESCRIPTION:
--- An observer of the pause state is told what is settled: a committed native
--- pause is complete, an owed surface is not settled, a request that changes
--- nothing is silent, and an observer that asks for a pause itself does not
--- start a second one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")





-- ===================================
-- ===================================
-- ======= 1/ Scenario Helpers =======
-- ===================================
-- ===================================

--- Binds a recording observer and returns its records.
local function observe(desk, owner, initial, on_record)
	local records = {}
	local token = desk.sc.bind_physical_pause_observer(owner, 100, function(record)
		records[#records + 1] = record
		if on_record then on_record(record) end
		return true
	end, nil, initial)
	return records, token
end

local function started(scenario)
	Desk.run(function(desk)
		desk.start()
		local ticks = 0
		package.loaded["shortcuts.adapters.physical_observation_clock"].now = function()
			ticks = ticks + 1
			return 1000 + ticks
		end
		desk.clear()
		scenario(desk)
	end)
end





-- ================================
-- ================================
-- ======= 2/ Settled Facts =======
-- ================================
-- ================================

helpers.describe("script control: what an observer is told", function()
	helpers.it("reports a committed native pause as complete and numbered", function()
		started(function(desk)
			local records = observe(desk, {})
			desk.pause()
			local last = records[#records]
			helpers.assert_eq(last.source, "pause")
			helpers.assert_eq(last.complete, true)
			helpers.assert_eq(last.transition_generation, 2, "the input drain, then the native request")
		end)
	end)

	helpers.it("shows an owed surface as unsettled to a new observer", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			desk.fail = { ["gestures.resume"] = "false", ["keymap.pause"] = "false" }
			desk.sc.resume_all()
			desk.fail = {}
			local records = observe(desk, {}, true)
			helpers.assert_eq(records[#records].settled, false)
		end)
	end)

	helpers.it("shows a settled pause as settled to a new observer", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			local records = observe(desk, {}, true)
			helpers.assert_eq(records[#records].settled, true)
		end)
	end)

	helpers.it("says nothing of a request that changes nothing", function()
		started(function(desk)
			desk.enabled = false
			local records = observe(desk, {})
			desk.sc.resume_all()
			helpers.assert_eq(#records, 1, "only the binding")
			desk.sc.pause_all()
			local seen = #records
			desk.sc.pause_all()
			helpers.assert_eq(#records, seen)
		end)
	end)

	helpers.it("says nothing more once an owed surface was paused again", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			desk.fail = { ["gestures.resume"] = "false", ["keymap.pause"] = "false" }
			desk.sc.resume_all()
			desk.fail = {}
			local records = observe(desk, {})
			desk.sc.pause_all()
			helpers.assert_eq(#records, 3, "the binding and the settling of the owed surface")
			desk.sc.pause_all()
			helpers.assert_eq(#records, 3)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Observer That Acts =======
-- =====================================
-- =====================================

helpers.describe("script control: an observer that asks for the pause itself", function()
	helpers.it("sends one native pause and stays bindable", function()
		started(function(desk)
			local owner, asked, answer = {}, false, nil
			local _, token = observe(desk, owner, false, function(record)
				if record.source == "pause" and not asked then
					asked = true
					desk.sc.pause_all()
				end
			end)
			local scheduled = #hs.timer.__timers
			answer = desk.sc.pause_all()
			helpers.assert_eq(answer, true)
			helpers.assert_eq(#hs.timer.__timers - scheduled, 1, "one native request is scheduled")
			desk.turn()
			helpers.assert_eq(desk.count("remapper.pause"), 1)
			desk.answer(true, "paused")
			helpers.assert_true(desk.sc.unbind_physical_pause_observer(owner, token))
			local records = observe(desk, {})
			desk.resume()
			helpers.assert_eq(records[#records].source, "resume")
			helpers.assert_eq(records[#records].complete, true)
		end)
	end)
end)
