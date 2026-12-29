--- tests/unit/shortcuts/engine/script_control/edges/test_script_stop_and_dispatch_edges.lua

--- ==============================================================================
--- MODULE: Script Control Stop and Dispatch Edges
--- DESCRIPTION:
--- What a stop forgets, how a chord behaves when the pause arrives while it is
--- being dispatched, and how chord choices wait for every queued transition.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local SLOT = "script_altgr_enter"
local APPLIED = "Script chord changes made while paused applied on resume."

--- Records every lifecycle receipt of the pause observer.
local function observe(desk)
	local records, ticks = {}, 0
	package.loaded["shortcuts.adapters.physical_observation_clock"].now = function()
		ticks = ticks + 1
		return 1000 + ticks
	end
	helpers.assert_true(desk.sc.bind_physical_pause_observer({}, 100, function(record)
		records[#records + 1] = record
		return true
	end) ~= nil)
	return records
end

helpers.describe("script control: what a stop forgets", function()
	helpers.it("opens a new transition generation", function()
		Desk.run(function(desk)
			desk.start(true)
			local records = observe(desk)
			desk.sc.pause_all()
			local before = records[#records].transition_generation
			desk.sc.stop()
			helpers.assert_eq(records[#records].transition_generation, before + 1)
		end)
	end)

	helpers.it("drops a target queued behind a drain that was then refused", function()
		Desk.run(function(desk)
			local input = package.loaded["platform.input.synthetic_input"]
			input.when_idle = function()
				desk.sc.resume_all()
				return false
			end
			helpers.assert_eq(desk.sc.pause_all(), false)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			desk.sc.stop()
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)
end)

helpers.describe("script control: a chord overtaken while dispatching", function()
	helpers.it("takes the chord but runs nothing once the pause arrived", function()
		Desk.run(function(desk)
			desk.start(true)
			desk.sc.set_shortcut_action(SLOT, "script_reload")
			desk.sc.set_shortcut_action("script_altgr_delete", "open_logs_folder")
			package.loaded["metrics.engine"].log_shortcut = function() desk.sc.pause_all() end
			desk.send(Desk.key(Desk.SENTINEL.script_altgr_delete, { ctrl = true, shift = true }))
			local results = desk.run_deferred()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(results[1], true)
			helpers.assert_eq(#desk.executed, 0)
			helpers.assert_true(desk.logged("debug",
				"Ignoring non-lifecycle script-control action while paused: open_logs_folder."))
		end)
	end)

	helpers.it("runs nothing for a slot set to the separator", function()
		Desk.run(function(desk)
			desk.start(true)
			desk.sc.set_shortcut_action(SLOT, "--")
			desk.sentinel(SLOT)
			helpers.assert_eq(#desk.executed, 0)
		end)
	end)

	helpers.it("runs the action when the keystats cannot take the record", function()
		for _, double in ipairs({ {}, false }) do
			Desk.run(function(desk)
				package.loaded["metrics.engine"] = double
				desk.start(true)
				desk.sc.set_shortcut_action(SLOT, "script_reload")
				desk.sentinel(SLOT)
				helpers.assert_eq(#desk.executed, 1)
				helpers.assert_eq(desk.logged("callback", "Shortcut telemetry"), false)
			end)
		end
		Desk.run(function(desk)
			desk.start(true)
			desk.sc.set_shortcut_action(SLOT, "script_reload")
			desk.sentinel(SLOT)
			helpers.assert_eq(#desk.executed, 1)
			helpers.assert_eq(desk.logged("callback", "Shortcut telemetry"), false)
		end, function(desk)
			desk.unloadable = { ["metrics.engine"] = function() error("no keystats", 0) end }
		end)
	end)

	helpers.it("keeps the right Option sequence open across a key it cannot read", function()
		for _, reader in ipairs({
			function() return nil end,
			function() error("no keycode", 0) end,
		}) do
			Desk.run(function(desk)
				desk.start(true)
				desk.sc.set_shortcut_action(SLOT, "script_reload")
				desk.arm()
				local unreadable = Desk.key(0)
				unreadable.getKeyCode = reader
				helpers.assert_eq(desk.send(unreadable), false)
				helpers.assert_eq(desk.send(desk.real_key(Desk.PHYSICAL[SLOT])), true)
			end)
		end
	end)
end)

helpers.describe("script control: chord choices wait for the transitions", function()
	helpers.it("keeps them while a pause queued behind the resume is pending", function()
		Desk.run(function(desk)
			desk.start()
			desk.sc.karabiner_chords()
			desk.pause()
			desk.sc.set_shortcut_action(SLOT, "script_reload")
			desk.sc.resume_all()
			desk.turn()
			desk.sc.pause_all()
			desk.answer(true, "resumed")
			helpers.assert_eq(desk.logged("info", APPLIED), false)
			desk.turn()
			desk.answer(true, "paused")
			helpers.assert_eq(desk.logged("info", APPLIED), false)
			desk.resume()
			helpers.assert_eq(desk.logged("info", APPLIED), true)
		end)
	end)

	helpers.it("applies a choice on resume, leaving the switch and telling Karabiner", function()
		Desk.run(function(desk)
			desk.start()
			desk.sc.set_shortcut_action(SLOT, "none")
			desk.sc.karabiner_chords()
			desk.pause()
			desk.sc.set_shortcut_action(SLOT, "script_reload")
			desk.turn()
			helpers.assert_eq(#desk.regenerations, 0)
			desk.resume()
			for _, timer in ipairs(desk.later) do timer.callback() end
			helpers.assert_eq(desk.sc.get_shortcut_actions()[SLOT], "script_reload")
			helpers.assert_eq(desk.sc.chords_enabled(), true)
			helpers.assert_eq(#desk.regenerations, 1)
			helpers.assert_eq(desk.logged("error", "redeploy raised"), false)
		end)
	end)

	helpers.it("keeps a switch turned off before the chords were first read", function()
		Desk.run(function(desk)
			helpers.assert_eq(desk.sc.set_chords_enabled(false), true)
			helpers.assert_eq(desk.sc.chords_enabled(), false)
		end)
	end)
end)

helpers.describe("script control: owners that join a settled pause", function()
	--- How often each operation ran during the resume, after a late registration.
	--- @param kind string|nil "joined", "owed" (refuses both ways, then heals) or none.
	local function resume_calls(kind)
		local counts = {}
		Desk.run(function(desk)
			desk.enabled = false
			desk.start()
			desk.sc.pause_all()
			local healthy = kind ~= "owed"
			local function answer()
				if healthy then return true end
				return false, "refused"
			end
			if kind then
				helpers.assert_eq(desk.sc.register_pause_owner("llm_startup",
					{ pause = answer, resume = answer }), true)
			end
			healthy = true
			desk.clear()
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			for _, call in ipairs(desk.calls) do counts[call] = (counts[call] or 0) + 1 end
		end)
		return counts
	end

	helpers.it("still resumes every surface the pause had quiesced", function()
		local reference = resume_calls(nil)
		helpers.assert_eq(reference["keymap.resume"], 1)
		for _, kind in ipairs({ "joined", "owed" }) do
			local counts = resume_calls(kind)
			for name, count in pairs(reference) do
				helpers.assert_eq(counts[name], count, kind .. ": " .. name)
			end
		end
	end)
end)
