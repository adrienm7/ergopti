--- tests/unit/shortcuts/lifecycle/test_script_chords_ownership.lua

--- ==============================================================================
--- MODULE: Script chords under ownership, revocation and reset (Linux)
--- DESCRIPTION:
--- A chord press queued for the next tick runs nothing once the configuration
--- was owned, changed, reapplied or reset in between; only the exact owner
--- reads and replaces the state; a reset leaves nothing of the earlier daemon.
--- ==============================================================================

local helpers = require("tests.helpers")
local Chording = require("tests.lua.shortcuts.script_chords_world")

local with_chords, write, raised = Chording.with_chords, Chording.write, Chording.raised
local ENTER, BACKSPACE, DELETE = Chording.ENTER, Chording.BACKSPACE, Chording.DELETE
local CAPTURE = Chording.CAPTURE

helpers.describe("Linux script chords: exact configuration ownership", function()
	helpers.it("(mutation-chords) only a table token owns, one at a time, and only it releases", function()
		with_chords(nil, function(Chords)
			helpers.assert_eq(Chords.acquire_configuration("owner"), false)
			helpers.assert_eq(Chords.release_configuration(nil), false, "nobody owns: nothing to release")
			local owner = {}
			helpers.assert_eq(Chords.acquire_configuration(owner), true)
			helpers.assert_eq(Chords.acquire_configuration({}), false)
			helpers.assert_eq(Chords.release_configuration({}), false)
			helpers.assert_eq(Chords.release_configuration("owner"), false)
			helpers.assert_eq(Chords.acquire_configuration({}), false, "still owned")
			helpers.assert_eq(Chords.release_configuration(owner), true)
			helpers.assert_eq(Chords.acquire_configuration({}), true)
		end)
	end)

	helpers.it("(mutation-chords) owned, a chord stays the application's", function()
		with_chords(nil, function(Chords, log)
			log.init()
			Chords.acquire_configuration({})
			helpers.assert_eq(Chords.on_key(ENTER), false)
			helpers.assert_eq(#log.deferred, 0)
		end)
	end)

	helpers.it("(mutation-chords) the snapshot and the apply answer only the owner and a complete state", function()
		with_chords(nil, function(Chords, log)
			local owner = {}
			Chords.acquire_configuration(owner)
			helpers.assert_nil(Chords.configuration_snapshot({}))
			local state = Chords.configuration_snapshot(owner)
			local function refused(change)
				local candidate = { chords_on = state.chords_on, assignments = {} }
				for id, action in pairs(state.assignments) do candidate.assignments[id] = action end
				change(candidate)
				helpers.assert_eq(Chords.apply_configuration(owner, candidate), false)
			end
			refused(function(c) c.assignments = 5 end)
			refused(function(c) c.chords_on = "yes" end)
			refused(function(c) c.chords_on = nil end)
			refused(function(c) c.assignments.script_altgr_enter = nil end)
			refused(function(c) c.assignments.script_altgr_enter = "retired" end)
			refused(function(c) c.assignments.script_altgr_enter = 5 end)
			refused(function(c) c.assignments.nowhere = "none" end)
			log.manager.is_assignable = nil
			helpers.assert_eq(Chords.apply_configuration(owner, state), false, "no catalogue to judge the ids by")
		end)
	end)

	helpers.it("(mutation-chords) a candidate without the action catalogue says so", function()
		with_chords(nil, function(Chords, log)
			log.manager.is_assignable = nil
			local detail = raised(Chords.configuration_candidate, {})
			helpers.assert_true(detail:find("script chord action catalogue is unavailable", 1, true) ~= nil, detail)
		end)
	end)

	helpers.it("(mutation-chords) a state applied over a failed load replaces the failure for good", function()
		with_chords("[shortcuts\n", function(Chords, log)
			raised(Chords.get_action, "script_altgr_enter")
			local owner = {}
			Chords.acquire_configuration(owner)
			local state = { chords_on = true, assignments = { script_altgr_enter = "none",
				script_altgr_backspace = "none", script_altgr_delete = "none", script_altgr_escape = "none" } }
			helpers.assert_eq(Chords.apply_configuration(owner, state), true)
			write(log.path, CAPTURE)
			helpers.assert_eq(Chords.retry_failed_load(1e12), false, "nothing is left to retry")
			helpers.assert_eq(Chords.get_action("script_altgr_delete"), "none", "the applied state stays")
		end)
	end)
end)

--- Queues the pause chord, lets `between` move the configuration, runs the tick.
local function after(between)
	with_chords(nil, function(Chords, log)
		log.init()
		helpers.assert_true(Chords.on_key(ENTER))
		between(Chords, log)
		log.run()
		helpers.assert_eq(log.executed, {})
	end)
end

local function own_and_release(Chords)
	local owner = {}
	helpers.assert_true(Chords.acquire_configuration(owner))
	helpers.assert_true(Chords.release_configuration(owner))
end

helpers.describe("Linux script chords: a queued press the configuration moved under", function()
	helpers.it("(mutation-chords) stays canceled after an edit that follows a released owner", function()
		after(function(Chords)
			own_and_release(Chords)
			helpers.assert_true(Chords.set_action("script_altgr_delete", "none"))
		end)
	end)

	helpers.it("(mutation-chords) stays canceled after a switch that follows a released owner", function()
		after(function(Chords)
			own_and_release(Chords)
			helpers.assert_true(Chords.set_chords_enabled(true))
		end)
	end)

	helpers.it("(mutation-chords) stays canceled after the switch was set", function()
		after(function(Chords)
			helpers.assert_true(Chords.set_chords_enabled(true))
		end)
	end)

	helpers.it("(mutation-chords) an owner taken while the press is judged is outdated by its apply", function()
		with_chords(nil, function(Chords, log)
			local owner, take = {}, false
			Chords.init({
				is_paused = function()
					if take then
						take = false
						Chords.acquire_configuration(owner)
					end
					return false
				end,
				defer = log.ports.defer,
			})
			take = true
			helpers.assert_true(Chords.on_key(ENTER))
			helpers.assert_true(Chords.apply_configuration(owner, Chords.configuration_snapshot(owner)))
			helpers.assert_true(Chords.release_configuration(owner))
			log.run()
			helpers.assert_eq(log.executed, {})
		end)
	end)

	helpers.it("(mutation-chords) stays canceled after the owner reapplied the state", function()
		after(function(Chords)
			local owner = {}
			Chords.acquire_configuration(owner)
			helpers.assert_true(Chords.apply_configuration(owner, Chords.configuration_snapshot(owner)))
			Chords.release_configuration(owner)
		end)
	end)

end)

helpers.describe("Linux script chords: a queued press the daemon moved under", function()
	helpers.it("(mutation-chords) stays canceled across a reset and a new boot", function()
		after(function(Chords, log)
			Chords._reset()
			log.init()
		end)
		after(function(Chords, log)
			Chords.acquire_configuration({})
			Chords._reset()
			log.init()
		end)
	end)

	helpers.it("(mutation-chords) a script action is canceled by a boot with another epoch reader", function()
		with_chords(nil, function(Chords, log)
			log.init(function() return 1 end)
			helpers.assert_true(Chords.on_key(BACKSPACE))
			log.init(function() return 1 end)
			log.run()
			helpers.assert_eq(log.executed, {})
		end)
	end)

	helpers.it("(mutation-chords) runs nothing and raises nothing once the action catalogue is gone", function()
		with_chords(nil, function(Chords, log)
			log.init()
			helpers.assert_true(Chords.on_key(ENTER))
			log.manager.is_assignable = nil
			log.run()
			helpers.assert_eq(log.executed, {})
		end)
	end)
end)

helpers.describe("Linux script chords: the reset seam", function()
	helpers.it("(mutation-chords) leaves no owner, port or cached catalogue", function()
		with_chords(CAPTURE, function(Chords, log)
			log.init()
			log.paused = true
			local catalogue = Chords.catalogue()
			helpers.assert_true(rawequal(Chords.catalogue(), catalogue), "read once")
			helpers.assert_eq(Chords.slot_runs("script_altgr_delete"), false)
			Chords.acquire_configuration({})
			Chords._reset()
			helpers.assert_eq(Chords.acquire_configuration({}), true)
			Chords._reset()
			helpers.assert_true(Chords.catalogue() ~= catalogue, "read again")
			helpers.assert_eq(Chords.slot_runs("script_altgr_delete"), true, "the earlier pause port is gone")
			helpers.assert_eq(Chords.on_key(DELETE), false, "the earlier queue is gone")
			helpers.assert_eq(#log.deferred, 0)
			helpers.assert_true(log.has("error shortcuts.engine.script_chords: Script chord 'script_altgr_delete' "
				.. "pressed before init() — the key goes to the application."), table.concat(log.lines, "\n"))
		end)
	end)

	helpers.it("(mutation-chords) forgets the chords kept for a pause", function()
		with_chords(nil, function(Chords, log)
			log.init()
			log.paused = true
			helpers.assert_true(Chords.set_action("script_altgr_enter", "none"))
			helpers.assert_eq(Chords.slot_runs("script_altgr_enter"), true, "kept until the resume")
			Chords._reset()
			log.init()
			helpers.assert_eq(Chords.slot_runs("script_altgr_enter"), false)
		end)
	end)

	helpers.it("(mutation-chords) forgets a failed load", function()
		with_chords("[shortcuts\n", function(Chords, log)
			raised(Chords.get_action, "script_altgr_enter")
			write(log.path, CAPTURE)
			Chords._reset()
			helpers.assert_eq(Chords.get_action("script_altgr_delete"), "screen_capture")
		end)
	end)
end)
