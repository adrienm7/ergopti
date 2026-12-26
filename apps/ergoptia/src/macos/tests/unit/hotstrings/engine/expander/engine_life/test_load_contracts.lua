--- tests/unit/hotstrings/engine/expander/engine_life/test_load_contracts.lua

--- ==============================================================================
--- MODULE: What The Keymap Sets Up When It Loads
--- DESCRIPTION:
--- The delay categories the menu reads, the bound on the typed text, the failure
--- of a dependency that did not commit, the ports of the reminder, and the
--- cancellation of a prediction on an application switch.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

helpers.describe("keymap defaults", function()
	it("names a delay default and a category for each legacy delay key", function()
		World.with(function(w)
			local categories = {}
			for key, category in pairs(w.keymap.DELAY_KEY_TO_CATEGORY) do
				helpers.assert_eq(type(w.keymap.DELAYS_DEFAULT[key]), "number", key)
				categories[#categories + 1] = category
			end
			table.sort(categories)
			helpers.assert_eq(categories,
				{ "autocorrection", "distancesreduction", "magickey", "rolls", "sfbsreduction" })
		end)
	end)

	it("keeps at most the last 500 characters typed", function()
		World.with(function(w)
			w.type(string.rep("a", 520))
			helpers.assert_eq(#w.state.buffer, 500)
		end)
	end)

	it("lets the state switch the repeat feature the registry reads", function()
		World.with(function(w)
			w.state.set_repeat_feature_enabled(false)
			helpers.assert_eq(w.keymap.is_repeat_feature_enabled(), false)
			w.state.set_repeat_feature_enabled(true)
			helpers.assert_eq(w.keymap.is_repeat_feature_enabled(), true)
		end)
	end)
end)

--- The error raised by loading the keymap over one dependency that refuses.
local function load_error(module, answers)
	local ok, err = pcall(World.with, { prepare = function(_, w)
		if answers then w.answers.init = false return end
		require(module).init = function() return false end
	end }, function() end)
	helpers.assert_eq(ok, false)
	return err:match("^[^\n]*")
end

helpers.describe("keymap dependencies", function()
	it("fails to load, saying which one did not commit", function()
		helpers.assert_eq(load_error("hotstrings.engine.expander.registry"),
			"Keymap registry initialization did not commit.")
		helpers.assert_eq(load_error("ai.engine.bridge", true),
			"Keymap LLM bridge initialization did not commit.")
		helpers.assert_eq(load_error("hotstrings.engine.expander.expander"),
			"Keymap expander initialization did not commit.")
	end)
end)

--- Loads the keymap capturing what it hands the reminder and the window tracker.
local function with_ports(body)
	local seen = {}
	World.with({ prepare = function()
		local Reminder = require("hotstrings.engine.expander.reminder")
		local new = Reminder.new
		Reminder.new = function(state, ports)
			seen.ports = ports
			return new(state, ports)
		end
		require("hotstrings.engine.expander.utils").set_context_change_listener = function(fn)
			seen.context_changed = fn
		end
	end }, function(w) body(w, seen) end)
end

helpers.describe("keymap collaborators at load", function()
	it("cancels a pending prediction when the application or window changes", function()
		with_ports(function(w, seen)
			w.clear()
			seen.context_changed()
			helpers.assert_eq(w.bridge, { { "note_user_activity", "application or window switch" } })
		end)
	end)

	it("times the reminder in milliseconds and follows the language switch", function()
		with_ports(function(w, seen)
			helpers.assert_eq(seen.ports.now_ms(), w.now * 1000)
			local Language = require("hotstrings.engine.expander.language_filter")
			-- An application where only the user's own texts run: a reminder is one.
			local own_runs = true
			Language.runs = function(personal) return personal == true and own_runs end
			helpers.assert_eq(seen.ports.is_off(), false)
			own_runs = false
			helpers.assert_eq(seen.ports.is_off(), true)
		end)
	end)

	it("runs a reminder step off the current key, and says when it cannot", function()
		with_ports(function(w, seen)
			local ran = 0
			seen.ports.defer(function() ran = ran + 1 end)
			helpers.assert_eq(ran, 0)
			w.run_timers()
			helpers.assert_eq(ran, 1)
			helpers.assert_eq(w.logged("error", "A reminder step could not be scheduled."), 0)
			w.timer_committed = false
			seen.ports.defer(function() end)
			helpers.assert_eq(w.logged("error", "A reminder step could not be scheduled."), 1)
		end)
	end)
end)
