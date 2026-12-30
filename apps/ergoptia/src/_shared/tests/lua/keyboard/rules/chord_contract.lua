--- _shared/tests/lua/keyboard/rules/chord_contract.lua

--- ==============================================================================
--- MODULE: Chord Notation Contract
--- DESCRIPTION:
--- One canonical spelling for a keyboard chord on every driver
--- (keyboard/engine/chord): any alias and any order in, the same label out, and
--- a half chord refused instead of bound to nothing.
--- ==============================================================================

local M = {}

-- Every spelling a config file may use, with the label it must read as.
local ALIASES = {
	cmd = "Cmd", command = "Cmd", meta = "Cmd", super = "Cmd", win = "Cmd", windows = "Cmd",
	ctrl = "Ctrl", control = "Ctrl", alt = "Alt", opt = "Alt", option = "Alt",
	shift = "Shift", fn = "Fn", func = "Fn",
}

local CANONICAL = {
	{ "s", "S" }, { "SHIFT+ctrl+s", "Ctrl+Shift+S" }, { " fn + shift + alt + ctrl + cmd + space ", "Cmd+Ctrl+Alt+Shift+Fn+Space" },
	{ "Ctrl+Ctrl+é", "Ctrl+é" }, { "alt+F12", "Alt+F12" }, { "cmd+PAGEUP", "Cmd+Pageup" }, { "ctrl+[", "Ctrl+[" },
	{ "ctrl+up", "Ctrl+Up" }, { "f5", "F5" }, { "ctrl+UP", "Ctrl+Up" },
}

local REFUSED = {
	{ "", "a chord must be a non-empty string" }, { 12, "a chord must be a non-empty string" },
	{ "ctrl+", "a chord cannot contain an empty token" }, { "ctrl++s", "a chord cannot contain an empty token" },
	{ "ctrl+  +s", "a chord cannot contain an empty token" }, { "ctl+s", "unknown modifier: ctl" },
	{ "ctrl+Shift", "a chord must end in a key, not the modifier Shift" },
}

local function register_labels(helpers, Chord)
	helpers.it("reads every alias as its one label", function()
		for alias, label in pairs(ALIASES) do
			helpers.assert_eq(Chord.format({ alias:upper() }, "s"), label .. "+S", alias)
			helpers.assert_eq(Chord.canonicalize(alias .. "+s"), label .. "+S", alias)
		end
	end)

	helpers.it("spells a chord the same way whatever order it was written in", function()
		for _, case in ipairs(CANONICAL) do
			helpers.assert_eq(Chord.canonicalize(case[1]), case[2], case[1])
		end
		helpers.assert_eq(Chord.format(nil, "enter"), "Enter", "no modifier")
		helpers.assert_eq(Chord.MOD_ORDER, { "cmd", "ctrl", "alt", "shift", "fn" })
		helpers.assert_eq(Chord.MOD_LABELS, { cmd = "Cmd", ctrl = "Ctrl", alt = "Alt", shift = "Shift", fn = "Fn" })
	end)

	helpers.it("parses into ordered modifiers and a canonical key", function()
		helpers.assert_eq(Chord.parse("Shift+Cmd+a"), { mods = { "cmd", "shift" }, key = "A" })
		helpers.assert_eq(Chord.parse("SPACE"), { mods = {}, key = "space" })
	end)
end

local function register_refusals(helpers, Chord)
	helpers.it("names what is wrong with a chord it refuses", function()
		for _, case in ipairs(REFUSED) do
			for _, read in ipairs({ Chord.parse, Chord.canonicalize }) do
				local found, reason = read(case[1])
				helpers.assert_nil(found, tostring(case[1]))
				helpers.assert_eq(reason, case[2], tostring(case[1]))
			end
		end
	end)

	helpers.it("formats no label from a key or a modifier it cannot name", function()
		for _, case in ipairs({
			{ { "ctrl" }, "", "a chord must name a key" }, { { "ctrl" }, 3, "a chord must name a key" },
			{ "ctrl", "s", "modifiers must be an array, got string" },
			{ { 3 }, "s", "modifier names must be strings, got number" },
			{ { "hyper" }, "s", "unknown modifier: hyper" },
		}) do
			local label, reason = Chord.format(case[1], case[2])
			helpers.assert_nil(label, case[3])
			helpers.assert_eq(reason, case[3])
		end
	end)

	helpers.it("holds two spellings of one chord equal and nothing unreadable", function()
		helpers.assert_eq(Chord.equals("command+shift+p", "Shift+Cmd+P"), true)
		helpers.assert_eq(Chord.equals("cmd+p", "ctrl+p"), false)
		helpers.assert_eq(Chord.equals("ctrl+", "ctrl+"), false)
		helpers.assert_eq(Chord.equals("cmd+p", ""), false)
		helpers.assert_eq(Chord.equals("", "cmd+p"), false)
	end)
end

--- Registers the chord checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local Chord = require("keyboard.engine.chord")
	helpers.describe("chord notation (shared-chord-notation)", function()
		register_labels(helpers, Chord)
		register_refusals(helpers, Chord)
	end)
end

return M
