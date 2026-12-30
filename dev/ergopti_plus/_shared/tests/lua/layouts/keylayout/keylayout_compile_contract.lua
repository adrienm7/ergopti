--- _shared/tests/lua/layouts/keylayout/keylayout_compile_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Compile Contract
--- DESCRIPTION:
--- How `layouts.engine.composer.keylayout_emulation` turns a parsed .keylayout
--- into the tables the keystroke path walks: which keyMap the held modifiers
--- select, what a key types from rest or inside a dead key, and the defects
--- that must raise when the layout loads, never on a key press.
--- ==============================================================================

local M = {}

local Emulation = require("layouts.engine.composer.keylayout_emulation")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_emulation_fixture")

local NOTHING = { kind = "none", text = "", state = "", action = "" }

local function printable_cases(helpers)
	helpers.it("calls printable a text free of C0 and C1 controls", function()
		local cases = {
			{ " ", true }, { "~", true }, { "\194\160", true }, { "é", true }, { "\0", false }, { "\1", false }, { "\31", false },
			{ "\127", false }, { "\194\128", false }, { "\194\159", false }, { "a\16", false }, { "a\194\133", false }, { "", false }, { 5, false },
		}
		for index, case in ipairs(cases) do helpers.assert_eq(Emulation.printable(case[1]), case[2], "case " .. index) end
		helpers.assert_eq(Emulation.printable(nil), false)
	end)
end

--- Modifiers and base chains, on models small enough to read.
local function lookup_cases(helpers)
	helpers.it("selects the first keyMap whose modifiers fit exactly", function()
		local function modifier(required, optional) return { required = required, optional = optional or {} } end
		local model = { default_index = 9, selects = {
			{ index = 1, modifiers = { modifier({ shift = true, caps = true }), modifier({ command = true }, { shift = true }) } },
			{ index = 2, modifiers = { modifier({ shift = true }, { caps = true }) } }, { index = 3, modifiers = { modifier({ shift = true }) } },
		} }
		local cases = {
			{ {}, 9 }, { { shift = true }, 2 }, { { shift = true, caps = true }, 1 }, { { caps = true }, 9 }, { { command = true }, 1 },
			{ { command = true, shift = true }, 1 }, { { command = true, caps = true }, 9 }, { { shift = true, option = true }, 9 },
		}
		for index, case in ipairs(cases) do helpers.assert_eq(Emulation.key_map_index(model, case[1]), case[2], "case " .. index) end
	end)

	helpers.it("follows a base chain through eight keyMaps and no further", function()
		local maps, bases = {}, {}
		for index = 0, 8 do maps[index], bases[index] = {}, { set = "s", index = index + 1 } end
		maps[7][1], maps[8][2] = { output = "deep" }, { output = "too deep" }
		local model = { map_set = "s", sets = { s = maps, t = { [4] = { [3] = { output = "other" } } } }, bases = { s = bases }, actions = {} }
		helpers.assert_eq(Emulation.resolve(model, 0, 1).text, "deep")
		Fixture.assert_raises(helpers, "The .keylayout keyMap base chain is too deep.", Emulation.resolve, model, 0, 2)
		bases[0] = { set = "t", index = 4 }
		helpers.assert_eq(Emulation.resolve(model, 0, 3).text, "other", "a base in another set")
		helpers.assert_eq(Emulation.resolve(model, 0, 1), NOTHING, "a set without bases ends the chain")
		helpers.assert_eq(Emulation.resolve(model, 40, 1), NOTHING, "an absent keyMap types nothing")
		model.map_set = "ghost"
		Fixture.assert_raises(helpers, "The .keylayout keyMapSet 'ghost' is not defined.", Emulation.resolve, model, 0, 1)
	end)
end

--- One keyMap with a key per kind of transition; `next` or `output` stay
--- absent where the layout names none.
local function transition_model()
	return { map_set = "s", bases = {}, terminators = { dead = "^", blank = "", hidden = "\16" }, sets = { s = { [0] = {
		{ output = "text" }, { output = "\16" }, { action = "types" }, { action = "dead" }, { action = "blank" }, { action = "mute" },
		{ action = "stateless" }, { action = "ghost" }, { action = "hidden" }, { action = "chain" }, { action = "bare" },
	} } }, actions = {
		types = { none = { output = "t", next = "" }, dead = { output = "T" } },
		dead = { none = { output = "ignored", next = "dead" }, dead = { output = "\16", next = "" } }, blank = { none = { next = "blank" } },
		mute = { none = { output = "\16" } }, stateless = { dead = { output = "S", next = "hidden" } },
		hidden = { none = { next = "hidden" } }, chain = { none = { next = "open" }, dead = { next = "blank" } }, bare = { none = { output = "b" } },
	} }
end

local function resolve_cases(helpers)
	helpers.it("resolves what each kind of key types from rest", function()
		local model = transition_model()
		local cases = {
			{ 1, "text", "text", "", "" }, { 2, "none", "", "", "" }, { 3, "text", "t", "", "types" }, { 4, "dead", "^", "dead", "dead" },
			{ 5, "dead", "blank", "blank", "blank" }, { 6, "none", "", "", "mute" }, { 7, "none", "", "", "stateless" },
			{ 9, "dead", "\16", "hidden", "hidden" }, { 10, "dead", "chain", "open", "chain" }, { 11, "text", "b", "", "bare" }, { 99, "none", "", "", "" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Emulation.resolve(model, 0, case[1]), { kind = case[2], text = case[3], state = case[4], action = case[5] },
				"key " .. case[1])
		end
		Fixture.assert_raises(helpers, "A .keylayout key uses the undefined action 'ghost'.", Emulation.resolve, model, 0, 8)
	end)

	helpers.it("steps the dead-key state machine as macOS does", function()
		local model = transition_model()
		local cases = {
			-- state, key, typed, state after
			{ "none", 1, "text", "none" }, { "none", 4, "", "dead" }, { "none", 2, "", "none" }, { "none", 7, "", "none" },
			{ "dead", 3, "T", "none" }, { "dead", 4, "", "none" }, { "dead", 7, "S", "hidden" }, { "dead", 10, "", "blank" },
			{ "dead", 1, "^text", "none" }, { "dead", 11, "^b", "none" }, { "dead", 5, "^", "blank" }, { "dead", 99, "^", "none" },
			{ "dead", 2, "^", "none" }, { "hidden", 1, "text", "none" }, { "blank", 1, "text", "none" }, { "open", 4, "", "dead" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq({ Emulation.step(model, case[1], 0, case[2]) }, { case[3], case[4] }, case[1] .. " then key " .. case[2])
		end
		Fixture.assert_raises(helpers, "undefined action 'ghost'", Emulation.step, model, "dead", 0, 8)
	end)
end

--- The whole compilation of a layout.
local function compile_cases(helpers)
	helpers.it("compiles every table of the canonical form", function()
		local canonical = { schema = 1, name = "Mini", map_set = "s", default_index = 1,
			selects = { { index = 0, modifiers = { { required = { "shift" }, optional = { "caps" } } } } },
			key_map_sets = { { id = "s", key_maps = { Fixture.key_map(0, { [7] = "A" }), Fixture.key_map(1, { [7] = { "d" } }, { set = "b", index = 2 }),
				Fixture.key_map(3, {}, { set = "s", index = 0 }) } }, { id = "b", key_maps = { Fixture.key_map(2, {}) } } },
			actions = { { id = "d", whens = { { state = "none", next = "x" }, { state = "x", output = "y" } } } },
			terminators = { { state = "x", output = "^" } } }
		local keycodes = { conventions = { "iso" }, keys = { { code = "KeyX", mac = 7 } } }
		helpers.assert_eq(Emulation.compile(canonical, keycodes, "iso"), {
			name = "Mini", map_set = "s", default_index = 1,
			selects = { { index = 0, modifiers = { { required = { shift = true }, optional = { caps = true } } } } },
			sets = { s = { [0] = { [7] = { output = "A" } }, [1] = { [7] = { action = "d" } }, [3] = {} }, b = { [2] = {} } },
			bases = { s = { [1] = { set = "b", index = 2 }, [3] = { set = "s", index = 0 } } },
			actions = { d = { none = { output = "", next = "x" }, x = { output = "y", next = "" } } }, terminators = { x = "^" },
			levels = { [""] = 1, s = 0, c = 1, sc = 0, o = 1, so = 1, co = 1, sco = 1, command = 1, win = 1, ctrl = 1, alt = 1 },
			mac_codes = { KeyX = 7 }, compositions = {},
		})
	end)

	helpers.it("gives Ctrl and Alt their own level on the composed layout alone", function()
		local function levels(opts, edit)
			local canonical = Fixture.canonical()
			if edit then edit(canonical) end
			local found = Emulation.compile(canonical, Fixture.KEYCODES, "iso", opts).levels
			return { found.win, found.ctrl, found.alt }
		end
		helpers.assert_eq(levels({ composer = true }), { 8, 9, 10 })
		for _, opts in ipairs({ {}, { composer = false }, "composer" }) do helpers.assert_eq(levels(opts), { 8, 8, 8 }) end
		helpers.assert_eq(levels(nil), { 8, 8, 8 })
		helpers.assert_eq(levels({ composer = true }, function(canonical) canonical.selects[10], canonical.selects[9] = nil, nil end), { 8, 8, 8 },
			"a layout without them keeps its Command level")
	end)

	helpers.it("refuses a layout it cannot type when it loads", function()
		local function compile(edit)
			local canonical = Fixture.canonical()
			edit(canonical)
			return Emulation.compile(canonical, Fixture.KEYCODES, "iso")
		end
		local schema = "The emulation needs a canonical .keylayout (schema 1)."
		Fixture.assert_raises(helpers, schema, Emulation.compile, nil, Fixture.KEYCODES, "iso")
		Fixture.assert_raises(helpers, schema, compile, function(canonical) canonical.schema = 2 end)
		-- KeyW types nothing on the other levels: only the CapsLock+AltGr one is broken.
		Fixture.assert_raises(helpers, "undefined action 'ghost'", compile, function(canonical)
			canonical.key_map_sets[1].key_maps[7] = Fixture.key_map(6, { [6] = { "ghost" } })
		end)
		Fixture.assert_raises(helpers, "The .keylayout cannot be read: no <layout first=\"0\"> element", Emulation.load, "<keyboard/>",
			Fixture.KEYCODES, "iso")
	end)

	helpers.it("loads a .keylayout text with the options of the composed layout", function()
		local text = '<keyboard name="Text"><layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m"><keyMapSelect mapIndex="1">'
			.. '<modifier keys="anyControl"/></keyMapSelect></modifierMap><keyMapSet id="s"><keyMap index="0"><key code="10" output="²"/></keyMap>'
			.. '<keyMap index="1"/></keyMapSet></keyboard>'
		local model = Emulation.load(text, Fixture.KEYCODES, "iso", { composer = true })
		helpers.assert_eq({ model.name, model.levels.ctrl, model.levels.win }, { "Text", 1, 0 })
		helpers.assert_eq(Emulation.resolve(model, 0, model.mac_codes.Backquote).text, "²")
	end)
end

--- The rules a pending dead key completes a key left to the OS with.
local function composition_cases(helpers)
	helpers.it("addresses the compositions by the character the main keys type", function()
		helpers.assert_eq(Emulation.compile(Fixture.canonical(), Fixture.KEYCODES, "iso").compositions, {
			s1 = { e = { output = "é", next = "" }, ["7"] = { output = "⁷", next = "" } }, s2 = { e = { output = "\16", next = "" } },
			s3 = { e = { output = "ê", next = "s1" } },
		})
	end)

	helpers.it("accepts two main keys with one rule and refuses two rules", function()
		--- Compiles the fixture with a second key typing "e" by its own action.
		local function compile(when)
			local canonical = Fixture.canonical()
			canonical.actions[#canonical.actions + 1] = { id = "e2", whens = { { state = "none", output = "e" }, when } }
			canonical.key_map_sets[1].key_maps[1].keys[#canonical.key_map_sets[1].key_maps[1].keys + 1] = { code = 6, action = "e2" }
			return Emulation.compile(canonical, Fixture.KEYCODES, "iso")
		end
		helpers.assert_eq(compile({ state = "s3", output = "ê", next = "s1" }).compositions.s3.e, { output = "ê", next = "s1" })
		for _, when in ipairs({ { state = "s3", output = "ë", next = "s1" }, { state = "s3", output = "ê" } }) do
			local raised = tostring(helpers.assert_throws(function() compile(when) end))
			helpers.assert_contains(raised, "The layout has an ambiguous native composition of 'e' in state s3 (action ")
			-- Either action may be met second.
			helpers.assert_not_nil(raised:match("%(action e2?%)%.$"), raised)
		end
	end)
end

local function keycode_cases(helpers)
	helpers.it("reads each key's code under the layout's convention", function()
		helpers.assert_eq(Emulation.mac_codes(Fixture.KEYCODES, "iso").Backquote, 10)
		local codes = Emulation.mac_codes(Fixture.KEYCODES, "ansi")
		helpers.assert_eq({ codes.Backquote, codes.KeyA, codes.Digit0 }, { 50, 0, 29 })
	end)

	helpers.it("refuses a malformed keycode table", function()
		local needs, malformed = "The emulation needs the shared macOS keycode table.", "The macOS keycode table holds a malformed key."
		local function with(key) return { conventions = { "iso", "ansi" }, keys = { key } } end
		local cases = {
			{ needs, "text" }, { needs, 5 }, { needs, { keys = {} } }, { needs, { conventions = { "iso" } } }, { malformed, with({ mac = 1 }) },
			{ malformed, with({ code = "KeyA" }) }, { malformed, with({ code = "KeyA", mac = "1" }) },
			{ malformed, with({ code = "KeyA", mac = { ansi = 1 } }) }, { "Unknown keycode convention 'iso'.", { conventions = { "ansi" }, keys = {} } },
		}
		for _, case in ipairs(cases) do Fixture.assert_raises(helpers, case[1], Emulation.mac_codes, case[2], "iso") end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout emulation compile (shared contract)", function()
		printable_cases(helpers)
		lookup_cases(helpers)
		resolve_cases(helpers)
		compile_cases(helpers)
		composition_cases(helpers)
		keycode_cases(helpers)
	end)
end

return M
