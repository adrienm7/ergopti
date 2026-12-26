--- _shared/tests/lua/keyboard/rules/script_chords_contract.lua

--- ==============================================================================
--- MODULE: Script Chord Rules Contract
--- DESCRIPTION:
--- Which script-management chords the driver takes from the system
--- (keyboard/engine/layers/script_chords): only assigned ones, only while their
--- switch is on, and while paused only those that manage the script.
--- ==============================================================================

local M = {}

local refused = require("tests.lua.keyboard.rules.refusal")

local function document()
	return { slots = { { id = "enter" }, { id = "escape" }, { id = "delete" } },
		paused_actions = { "script_quit", "script_pause_toggle" } }
end

local function register_catalogue(helpers, Chords)
	helpers.it("indexes the slots in their order and the paused actions", function()
		local catalogue = Chords.catalogue(document())
		helpers.assert_eq(catalogue.slots, { { id = "enter" }, { id = "escape" }, { id = "delete" } })
		helpers.assert_eq(catalogue.by_id.escape, { id = "escape" })
		helpers.assert_eq(catalogue.paused_actions, { script_quit = true, script_pause_toggle = true })
	end)

	helpers.it("takes a catalogue of one slot and one paused action", function()
		local catalogue = Chords.catalogue({ slots = { { id = "enter" } }, paused_actions = { "script_quit" } })
		helpers.assert_eq(catalogue.slots, { { id = "enter" } })
		helpers.assert_eq(catalogue.paused_actions, { script_quit = true })
	end)

	helpers.it("refuses a catalogue that would boot without its chords", function()
		for _, case in ipairs({
			{ "script chords: the catalogue declares no slot", function() return nil end },
			{ "script chords: the catalogue declares no slot", function(d) d.slots = nil; return d end },
			{ "script chords: the catalogue declares no slot", function(d) d.slots = {}; return d end },
			{ "script chords: the catalogue declares no paused action", function(d) d.paused_actions = nil; return d end },
			{ "script chords: the catalogue declares no paused action", function(d) d.paused_actions = {}; return d end },
			{ "script chords: a slot lacks its id", function(d) d.slots[2] = "escape"; return d end },
			{ "script chords: a slot lacks its id", function(d) d.slots[2] = {}; return d end },
			{ "script chords: a slot lacks its id", function(d) d.slots[2] = { id = "" }; return d end },
			{ "script chords: duplicate slot enter", function(d) d.slots[2] = { id = "enter" }; return d end },
			{ "script chords: a paused action is not an id", function(d) d.paused_actions[2] = ""; return d end },
			{ "script chords: a paused action is not an id", function(d) d.paused_actions[2] = 4; return d end },
		}) do
			local bad = case[2](document())
			refused(helpers, function() Chords.catalogue(bad) end, case[1])
		end
	end)
end

local function register_rule(helpers, Chords)
	helpers.it("runs an assigned slot, and while paused only a script action", function()
		local catalogue = Chords.catalogue(document())
		for _, case in ipairs({
			{ "open_menu", true, false, true }, { "open_menu", true, true, false },
			{ "script_quit", true, true, true }, { "open_menu", false, false, false },
			{ "script_quit", false, true, false }, { "none", true, false, false },
			{ "", true, false, false }, { false, true, false, false },
			{ "open_menu", "yes", false, false }, { "open_menu", true, nil, true },
		}) do
			helpers.assert_eq(Chords.runs(catalogue, case[1], case[2], case[3]), case[4],
				table.concat({ tostring(case[1]), tostring(case[2]), tostring(case[3]) }, " "))
		end
	end)

	helpers.it("plans what to take, running and paused", function()
		local catalogue = Chords.catalogue(document())
		local assignments = { enter = "open_menu", escape = "script_quit", delete = "none" }
		helpers.assert_eq(Chords.plan(catalogue, assignments, true),
			{ normal = { enter = true, escape = true }, paused = { escape = true } })
		helpers.assert_eq(Chords.plan(catalogue, assignments, false), { normal = {}, paused = {} })
		refused(helpers, function() Chords.plan(catalogue, nil, true) end, "script chords: the plan needs the slot assignments")
	end)

	helpers.it("shows beside a tray row the first chord that runs it", function()
		local catalogue = Chords.catalogue(document())
		local assignments = { enter = "none", escape = "open_menu", delete = "open_menu" }
		helpers.assert_eq(Chords.hint_slot(catalogue, assignments, true, "open_menu"), "escape",
			"an action the pause does not allow is hinted too")
		helpers.assert_nil(Chords.hint_slot(catalogue, assignments, true, "script_quit"))
		helpers.assert_nil(Chords.hint_slot(catalogue, assignments, false, "open_menu"))
		refused(helpers, function() Chords.hint_slot(catalogue, 1, true, "open_menu") end,
			"script chords: the hint needs the slot assignments")
		for _, action in ipairs({ "", "none", 7 }) do
			refused(helpers, function() Chords.hint_slot(catalogue, assignments, true, action) end,
				"script chords: the hint needs an action id")
		end
	end)
end

--- Registers the rule checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local Chords = require("keyboard.engine.layers.script_chords")
	helpers.describe("script chord rules (shared-script-chords)", function()
		register_catalogue(helpers, Chords)
		register_rule(helpers, Chords)
	end)
end

return M
