--- _shared/tests/lua/layouts/keylayout/keylayout_emulation_fixture.lua

--- ==============================================================================
--- MODULE: Keylayout Emulation Fixture
--- DESCRIPTION:
--- A small layout in the canonical .keylayout form for the contracts of the
--- typing emulation. Every level types something else on KeyA, so a level read
--- in place of another shows at once, and its dead keys cover a chain, an
--- unprintable terminator and a missing one.
--- ==============================================================================

local M = {}

M.KEYCODES = {
	conventions = { "iso", "ansi" },
	keys = {
		{ code = "KeyA", mac = 0 }, { code = "KeyS", mac = 1 }, { code = "KeyD", mac = 2 }, { code = "KeyF", mac = 3 },
		{ code = "KeyG", mac = 4 }, { code = "KeyQ", mac = 5 }, { code = "KeyW", mac = 6 }, { code = "Space", mac = 49 },
		{ code = "Digit1", mac = 18 }, { code = "Digit2", mac = 19 }, { code = "Digit3", mac = 20 },
		{ code = "Digit4", mac = 21 }, { code = "Digit5", mac = 23 }, { code = "Digit6", mac = 22 },
		{ code = "Digit7", mac = 26 }, { code = "Digit8", mac = 28 }, { code = "Digit9", mac = 25 },
		{ code = "Digit0", mac = 29 }, { code = "Minus", mac = 27 }, { code = "Equal", mac = 24 },
		{ code = "Backquote", mac = { iso = 10, ansi = 50 } },
	},
}

--- The row of each key; Space is in none of the four.
M.ROWS = {
	KeyA = "home_row", KeyS = "home_row", KeyD = "home_row", KeyF = "home_row", KeyG = "home_row",
	KeyQ = "top_row", KeyW = "top_row", Backquote = "number_row", Minus = "number_row", Equal = "number_row",
	Digit1 = "number_row", Digit2 = "number_row", Digit3 = "number_row", Digit4 = "number_row", Digit5 = "number_row",
	Digit6 = "number_row", Digit7 = "number_row", Digit8 = "number_row", Digit9 = "number_row", Digit0 = "number_row",
}

--- A keyMap from macOS key code to an output, or to { action id }.
function M.key_map(index, keys, base)
	local list = {}
	for code, value in pairs(keys) do
		list[#list + 1] = type(value) == "table" and { code = code, action = value[1] } or { code = code, output = value }
	end
	return { index = index, keys = list, base = base }
end

local DIGITS = { [18] = "1", [19] = "2", [20] = "3", [21] = "4", [23] = "5", [22] = "6", [26] = "7", [28] = "8", [25] = "9", [29] = "0" }
local SYMBOLS = { [18] = "!", [19] = "@", [20] = "#", [21] = "$", [23] = "%", [22] = { "circ" }, [26] = "&", [28] = "*", [25] = "(", [29] = ")" }

--- A keyMap holding one of the two number rows, the edge keys and more keys.
local function level(index, row, edges, keys)
	for code, value in pairs(row) do keys[code] = value end
	keys[10], keys[27], keys[24] = edges[1], edges[2], edges[3]
	return M.key_map(index, keys)
end

--- One select of exactly the tokens listed.
local function select_of(index, ...)
	return { index = index, modifiers = { { required = { ... }, optional = {} } } }
end

--- The canonical layout, new at each call. Without CapsLock the number row
--- types its symbols first; with it, its digits.
function M.canonical()
	return {
		schema = 1, name = "Fixture", map_set = "main", default_index = 0,
		selects = {
			select_of(1, "shift"), select_of(2, "caps"), select_of(3, "shift", "caps"), select_of(4, "option"),
			select_of(5, "shift", "option"), select_of(6, "caps", "option"), select_of(7, "shift", "caps", "option"),
			select_of(8, "command"), select_of(9, "control"), select_of(10, "option", "command"),
		},
		key_map_sets = { { id = "main", key_maps = {
			level(0, SYMBOLS, { "`", "-", "=" }, { [0] = "a0", [1] = { "acute" }, [2] = { "e" }, [3] = "à", [4] = "\16", [5] = "q0",
				[49] = " " }),
			level(1, DIGITS, { "~", "_", "+" }, { [0] = "a1", [1] = { "grave" }, [2] = { "silent" }, [3] = { "bare" } }),
			level(2, DIGITS, { "`", "-", "=" }, { [0] = "a2" }), level(3, SYMBOLS, { "`", "_", "+" }, { [0] = "a3" }),
			M.key_map(4, { [0] = "a4", [1] = { "circ" }, [18] = "¹" }), M.key_map(5, { [0] = "a5" }), M.key_map(6, { [0] = "a6" }),
			M.key_map(7, { [0] = "a7" }),
			M.key_map(8, { [0] = "x", [1] = { "acute" }, [2] = "é", [3] = "a", [4] = "xy", [5] = "q", [49] = " ", [18] = "1" }),
			M.key_map(9, { [0] = "y" }), M.key_map(10, { [0] = "z" }),
		} } },
		actions = {
			{ id = "acute", whens = { { state = "none", next = "s1" }, { state = "s1", output = "´´" } } },
			{ id = "grave", whens = { { state = "none", next = "s2" }, { state = "s1", next = "s3" } } },
			{ id = "circ", whens = { { state = "none", next = "s3" } } },
			{ id = "e", whens = { { state = "none", output = "e" }, { state = "s1", output = "é" }, { state = "s2", output = "\16" },
				{ state = "s3", output = "ê", next = "s1" } } },
			{ id = "silent", whens = { { state = "none", output = "\16" }, { state = "s1", output = "ś" } } },
			{ id = "bare", whens = { { state = "s1", output = "b" } } },
			{ id = "mixed", whens = { { state = "none", output = "m", next = "s3" }, { state = "s1", output = "M" } } },
			{ id = "pad_e", whens = { { state = "none", output = "e" }, { state = "s1", output = "keypad" } } },
			{ id = "pad_7", whens = { { state = "none", output = "7" }, { state = "s1", output = "⁷" } } },
		},
		terminators = { { state = "s1", output = "´" }, { state = "s2", output = "\16" } },
	}
end

--- The settings of a session, everything on and the number row native.
--- @param overrides table|nil Settings and emulate_<row> switches to replace.
--- @return table settings See keylayout_emulation.configure.
function M.settings(overrides)
	local settings = { base = true, alt_gr = true, number_row = "native", edges = false,
		layout = { emulate_number_row = true, emulate_top_row = true, emulate_home_row = true, emulate_bottom_row = true } }
	for key, value in pairs(overrides or {}) do
		if key:find("^emulate_") then settings.layout[key] = value else settings[key] = value end
	end
	return settings
end

--- A configured session typing the fixture layout.
--- @param Emulation table The module under test.
--- @param overrides table|nil See M.settings.
--- @param opts table|nil See keylayout_emulation.compile.
--- @return table session
function M.session(Emulation, overrides, opts)
	local live = Emulation.new_session(Emulation.compile(M.canonical(), M.KEYCODES, "iso", opts), M.ROWS)
	Emulation.configure(live, M.settings(overrides))
	return live
end

--- A layout of one key, KeyX, whose keyMaps are their own base: looking up any
--- key it does not define never ends.
--- @param Emulation table The module under test.
--- @return table model
function M.looping_model(Emulation)
	return Emulation.compile({ schema = 1, name = "Loop", map_set = "s", default_index = 0, selects = {}, actions = {}, terminators = {},
		key_map_sets = { { id = "s", key_maps = { M.key_map(0, { [7] = "x" }, { set = "s", index = 0 }) } } } },
		{ conventions = { "iso" }, keys = { { code = "KeyX", mac = 7 } } }, "iso")
end

--- Asserts that a call raises an error naming `reason`.
function M.assert_raises(helpers, reason, fn, ...)
	local arguments, count = { ... }, select("#", ...)
	local raised = helpers.assert_throws(function() fn((table.unpack or unpack)(arguments, 1, count)) end, reason)
	helpers.assert_contains(tostring(raised), reason)
end

return M
