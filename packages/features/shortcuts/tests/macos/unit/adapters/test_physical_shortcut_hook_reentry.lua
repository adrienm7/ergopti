--- tests/unit/shortcuts/adapters/test_physical_shortcut_hook_reentry.lua

--- ==============================================================================
--- MODULE: Physical shortcut hook reentry and retirement (macOS)
--- DESCRIPTION:
--- What happens when a port calls back into the hook while it installs, decides
--- or delivers, and which timers it still has to ask to retire.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.adapters.physical_shortcut_hook_world")

local SLOT = World.SLOT

helpers.describe("physical hook: calls made while it installs", function()
	helpers.it("(hook-install) refuses a second start and does not settle a stop", function()
		for _, port in ipairs({ "construct", "start", "subscribe" }) do
			World.run(function(w)
				local nested, stopped
				w.hooks[port] = function()
					w.hooks[port] = nil
					nested = { w.owner.start(w.options) }
					stopped = w.owner.stop()
				end
				w.start()
				helpers.assert_eq(nested, { false, "ownership_pending" }, port)
				helpers.assert_eq(stopped, false, port)
			end)
		end
	end)

	helpers.it("(hook-install) swallows nothing before the start is committed", function()
		for _, port in ipairs({ "start", "subscribe" }) do
			World.run(function(w)
				local swallowed
				w.hooks[port] = function() swallowed = w.press() end
				helpers.assert_eq(w.start(), true)
				helpers.assert_eq(swallowed, false, port)
				local counts = w.factory.counts()
				helpers.assert_eq(counts.suppressed, 0)
			end)
		end
	end)
end)

--- Presses once while `during` runs inside the named port, and expects the key back.
local function passes_during(port, during, count)
	World.run(function(w)
		w.start()
		local seen = 0
		w.hooks[port] = function()
			seen = seen + 1
			if seen ~= (count or 1) then return end
			w.hooks[port] = nil
			during(w)
		end
		helpers.assert_eq(w.press(), false, port)
		w.run()
		helpers.assert_eq(w.executed, {})
	end)
end

helpers.describe("physical hook: calls made while it decides", function()
	helpers.it("(hook-reentry) keeps the key when the input source changes under it", function()
		for _, port in ipairs({ "admitted", "action", "conflicts" }) do
			passes_during(port, function(w) w.source_changed() end)
		end
	end)

	helpers.it("(hook-reentry) keeps the key of a press that outlived a restart", function()
		passes_during("admitted", function(w)
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq(w.owner.start(w.options), true)
		end)
	end)

	helpers.it("(hook-reentry) takes one admission answer for the whole decision", function()
		World.run(function(w)
			w.start()
			w.hooks.admitted = function(count)
				w.settings.admitted = count == 1 or nil
			end
			helpers.assert_eq(w.press(), false)
			helpers.assert_eq(w.action_calls, 0, "a refused admission asks nothing more")
		end)
	end)

	helpers.it("(hook-reentry) runs the slot of the pressed key, whatever the others", function()
		local rows = { physical_none_KeyJ = "send_text", physical_none_KeyS = "open_url" }
		for code, expected in pairs({ [38] = "physical_none_KeyJ", [1] = "physical_none_KeyS" }) do
			World.run(function(w)
				helpers.assert_eq(w.start(rows), true)
				helpers.assert_eq(w.press({}, { getKeyCode = function() return code end }), true)
				w.run()
				helpers.assert_eq({ w.executed[1][1], w.executed[1][2] }, { expected, rows[expected] })
			end)
		end
	end)
end)

--- Swallows one press, lets `arrange` act before the turn, and runs the turn.
local function turn(arrange, check)
	World.run(function(w)
		w.start()
		helpers.assert_eq(w.press(), true)
		arrange(w)
		w.run()
		helpers.assert_eq(w.executed, {})
		helpers.assert_eq(w.factory.counts().dropped, 1)
		if check then check(w) end
	end)
end

helpers.describe("physical hook: a turn that is no longer wanted", function()
	helpers.it("(hook-turn) asks no port for a turn already fenced", function()
		local admissions, actions
		turn(function(w)
			w.settings.cancel = true
			w.source_changed()
			admissions, actions = w.admissions, w.action_calls
		end, function(w)
			helpers.assert_eq({ w.admissions, w.action_calls }, { admissions, actions })
		end)
	end)

	helpers.it("(hook-turn) asks nothing about conflicts once the model stopped the owner", function()
		turn(function(w)
			local parse = w.model.parse
			w.model.parse = function(slot)
				w.model.parse = parse
				w.conflict_query = nil
				w.owner.stop()
				return parse(slot)
			end
		end, function(w) helpers.assert_eq(w.conflict_query, nil) end)
	end)

	helpers.it("(hook-turn) drops when the last admission read refuses", function()
		turn(function(w)
			local last = w.admissions + 2
			w.hooks.admitted = function(count) w.settings.admitted = count == last or nil end
		end)
	end)
end)

--- Refuses the queuing of one press with the given settings.
local function refused_queue(settings, check)
	World.run(function(w)
		w.start()
		for key, value in pairs(settings) do w.settings[key] = value end
		helpers.assert_eq(w.press(), false)
		check(w)
	end)
end

helpers.describe("physical hook: retiring timers", function()
	helpers.it("(hook-retire) asks nothing of a timer it never got", function()
		for _, outcome in ipairs({ "raise", "nil", "false" }) do
			refused_queue({ after = outcome }, function(w)
				helpers.assert_eq({ w.observed, w.cancelled }, { 0, 0 }, outcome)
			end)
		end
	end)

	helpers.it("(hook-retire) cancels a refused turn once", function()
		refused_queue({ arm_refused = true, silent_cancel = true }, function(w)
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq(w.cancelled, 1)
		end)
	end)

	helpers.it("(hook-retire) retires the queued turns at once on an input source change", function()
		World.run(function(w)
			w.start()
			w.press()
			w.source_changed()
			helpers.assert_eq(w.cancelled, 1)
		end)
	end)

	helpers.it("(hook-retire) retires a queued turn on the cancel acknowledgment alone", function()
		World.run(function(w)
			w.start()
			w.settings.silent_cancel = true
			w.press()
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq(w.owner.has_debt(), false)
		end)
	end)

	helpers.it("(hook-retire) keeps a refused turn whose cancel is declined, and never runs it", function()
		refused_queue({ arm_refused = true, cancel = true }, function(w)
			-- Its turn comes before any later fence.
			local fn = w.timers[1].fn
			fn()
			helpers.assert_eq(w.executed, {})
			helpers.assert_eq(w.owner.stop(), false)
			helpers.assert_eq(w.owner.has_debt(), true)
			w.settings = {}
			helpers.assert_eq(w.owner.stop(), true)
		end)
	end)
end)
