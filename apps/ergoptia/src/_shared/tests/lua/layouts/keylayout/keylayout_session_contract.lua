--- _shared/tests/lua/layouts/keylayout/keylayout_session_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Session Contract
--- DESCRIPTION:
--- What a configured emulation session decides for each physical key press:
--- which layer and row switches leave the key to the OS, how the number-row
--- order exchanges keys, what a chord sends and what becomes of a pending dead
--- key. A wrong decision types a wrong character in the user's document.
--- ==============================================================================

local M = {}

local Emulation = require("layouts.engine.composer.keylayout_emulation")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_emulation_fixture")

--- Decides one press written "Code modifier modifier".
local function press(live, text, native)
	local held, code = {}, nil
	for word in text:gmatch("%S+") do
		if code == nil then code = word else held[word] = true end
	end
	return Emulation.decide(live, code, held.shift == true, held.caps == true, held.altgr == true, held.ctrl == true, held.alt == true,
		held.win == true, native)
end

--- Asserts each case { pending dead key's press or false, press, native, decision, text, state after }.
local function assert_presses(helpers, overrides, cases)
	for _, case in ipairs(cases) do
		local live = Fixture.session(Emulation, overrides)
		if case[1] then press(live, case[1]) end
		local label = (case[1] or "rest") .. " then " .. case[2]
		local decision, text = press(live, case[2], case[3])
		helpers.assert_eq({ decision, text, live.state }, { case[4], case[5], case[6] }, label)
	end
end

local function level_cases(helpers)
	helpers.it("types each level of a key and runs its dead keys", function()
		assert_presses(helpers, nil, {
			{ false, "KeyA", nil, "type", "a0", "none" }, { false, "KeyA shift", nil, "type", "a1", "none" },
			{ false, "KeyA caps", nil, "type", "a2", "none" }, { false, "KeyA shift caps", nil, "type", "a3", "none" },
			{ false, "KeyA altgr", nil, "type", "a4", "none" }, { false, "KeyA shift altgr", nil, "type", "a5", "none" },
			{ false, "KeyA caps altgr", nil, "type", "a6", "none" }, { false, "KeyA shift caps altgr", nil, "type", "a7", "none" },
			{ false, "KeyS", nil, "type", "", "s1" }, { "KeyS", "KeyD", nil, "type", "é", "none" }, { "KeyS", "KeyA", nil, "type", "´a0", "none" },
			{ "KeyS", "KeyS shift", nil, "type", "", "s3" }, { "KeyS altgr", "KeyD", nil, "type", "ê", "s1" },
			{ false, "Space", nil, "type", " ", "none" }, { false, "KeyG", nil, "type", "", "none" },
		})
		local live = Fixture.session(Emulation)
		helpers.assert_eq({ Emulation.decide(live, "KeyA") }, { "type", "a0" }, "no modifier given is none held")
	end)

	helpers.it("passes a key it does not know and drops a dead key on an editing key", function()
		assert_presses(helpers, nil, { { "KeyS", "F1", nil, "pass", nil, "s1" }, { "KeyS", "F1 ctrl", nil, "pass", nil, "s1" } })
		for _, code in ipairs({ "Backspace", "Escape", "Enter", "Tab", "Delete", "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home",
			"End", "PageUp", "PageDown" }) do
			assert_presses(helpers, nil, { { "KeyS", code, nil, "pass", nil, "none" } })
		end
	end)
end

--- Keys left to the OS by a layer or a row switch.
local function switched_off_cases(helpers)
	helpers.it("leaves the keys of a switched-off row or layer to the OS", function()
		assert_presses(helpers, { emulate_top_row = false }, {
			{ false, "KeyQ", nil, "pass", nil, "none" }, { false, "KeyQ altgr", nil, "pass", nil, "none" }, { false, "KeyA", nil, "type", "a0", "none" },
			{ false, "Space", nil, "type", " ", "none" },
		})
		assert_presses(helpers, { base = false }, { { false, "KeyA", nil, "pass", nil, "none" }, { false, "KeyA altgr", nil, "type", "a4", "none" } })
		assert_presses(helpers, { alt_gr = false }, { { false, "KeyA", nil, "type", "a0", "none" }, { "KeyS", "KeyA altgr", nil, "pass", nil, "s1" } })
	end)

	helpers.it("completes a pending dead key with what the OS types on a key left to it", function()
		local cases = {
			{ "KeyS", "KeyQ", "e", "type", "é", "none" }, { "KeyS", "KeyQ", "7", "type", "⁷", "none" }, { "KeyS", "KeyQ", "q", "type", "´q", "none" },
			{ "KeyS", "KeyQ", "", "type_pass", "´", "none" }, { "KeyS", "KeyQ", nil, "type_pass", "´", "none" },
			{ "KeyS altgr", "KeyQ", "e", "type", "ê", "s1" }, { "KeyS altgr", "KeyQ", "q", "type", "q", "none" },
			{ "KeyS shift", "KeyQ", "e", "type", "", "none" }, { "KeyS shift", "KeyQ", "q", "type", "q", "none" },
			{ false, "KeyQ", "e", "pass", nil, "none" },
		}
		assert_presses(helpers, { emulate_top_row = false }, cases)
		-- A state no main or keypad action continues has no rule at all.
		local live = Fixture.session(Emulation, { emulate_top_row = false })
		live.model.compositions.s1 = nil
		press(live, "KeyS")
		helpers.assert_eq({ press(live, "KeyQ", "e") }, { "type", "´e" })
	end)

	helpers.it("ends a dead key before text typed outside the layout", function()
		local live = Fixture.session(Emulation)
		helpers.assert_eq({ Emulation.pending(live), Emulation.flush(live) }, { false, "" }, "nothing pending")
		for _, case in ipairs({ { "KeyS", "´" }, { "KeyS shift", "" }, { "KeyS altgr", "" } }) do
			press(live, case[1])
			helpers.assert_eq(Emulation.pending(live), true, case[1])
			helpers.assert_eq(Emulation.flush(live), case[2], case[1])
			helpers.assert_eq(Emulation.pending(live), false, case[1])
		end
		live.model.terminators.none = "x"
		helpers.assert_eq(Emulation.flush(live), "", "a terminator named after the resting state is never typed")
		press(live, "KeyS")
		Emulation.reset(live)
		helpers.assert_eq(Emulation.pending(live), false, "a reset drops it")
	end)
end

--- The number-row order.
local function number_row_cases(helpers)
	helpers.it("exchanges the digit and edge keys where the order applies", function()
		assert_presses(helpers, { number_row = "digits", edges = true }, {
			{ false, "Digit1", nil, "type", "1", "none" }, { false, "Digit1 shift", nil, "type", "!", "none" }, { false, "Digit0", nil, "type", "0", "none" },
			{ false, "Digit6 shift", nil, "type", "", "s3" }, { false, "Minus", nil, "type", "_", "none" }, { false, "Equal shift", nil, "type", "=", "none" },
			{ false, "Backquote", nil, "type", "~", "none" }, { false, "Digit1 altgr", nil, "type", "¹", "none" },
			{ false, "Digit1 caps", nil, "type", "1", "none" }, { false, "KeyA", nil, "type", "a0", "none" },
		})
		assert_presses(helpers, { number_row = "symbols", edges = true }, {
			{ false, "Digit1", nil, "type", "!", "none" }, { false, "Digit1 caps", nil, "type", "!", "none" },
			{ false, "Minus caps", nil, "type", "-", "none" },
		})
		assert_presses(helpers, { number_row = "digits", edges = false }, { { false, "Minus", nil, "type", "-", "none" } })
	end)

	helpers.it("says which keys trade places for each CapsLock state", function()
		local model = Emulation.compile(Fixture.canonical(), Fixture.KEYCODES, "iso")
		local digits = { Digit1 = true, Digit2 = true, Digit3 = true, Digit4 = true, Digit5 = true, Digit6 = true, Digit7 = true, Digit8 = true,
			Digit9 = true, Digit0 = true }
		local swaps, effective = Emulation.number_row_swaps(model, "digits", false, false)
		helpers.assert_eq({ swaps, effective }, { digits, { mode = "digits", reason = "" } })
		swaps, effective = Emulation.number_row_swaps(model, "digits", true, true)
		helpers.assert_eq({ swaps, effective }, { {}, { mode = "native", reason = "already_digits_first" } })
		swaps, effective = Emulation.number_row_swaps(model, "symbols", true, true)
		helpers.assert_eq({ swaps, effective }, { digits, { mode = "symbols", reason = "" } }, "the edge keys type the same with CapsLock")
		digits.Backquote, digits.Minus, digits.Equal = true, true, true
		helpers.assert_eq((Emulation.number_row_swaps(model, "digits", true, false)), digits)
	end)

	helpers.it("lets an edge key join when Shift holds a dead key showing the same character", function()
		local canonical = Fixture.canonical()
		canonical.key_map_sets[1].key_maps[2] = Fixture.key_map(1, { [10] = { "tick" }, [27] = "_", [24] = "+", [18] = "1", [19] = "2", [20] = "3",
			[21] = "4", [23] = "5", [22] = "6", [26] = "7", [28] = "8", [25] = "9", [29] = "0" })
		canonical.actions[#canonical.actions + 1] = { id = "tick", whens = { { state = "none", next = "s4" } } }
		canonical.terminators[3] = { state = "s4", output = "`" }
		local swaps = Emulation.number_row_swaps(Emulation.compile(canonical, Fixture.KEYCODES, "iso"), "digits", true, false)
		helpers.assert_eq({ swaps.Digit1, swaps.Backquote }, { true, true })
	end)

	helpers.it("reports the order in effect and whether the session applies it", function()
		local native = { mode = "native", reason = "" }
		local cases = {
			{ {}, native, native, true }, { { number_row = "digits" }, { mode = "digits", reason = "" }, { mode = "native", reason = "already_digits_first" }, true },
			{ { number_row = "digits", base = false }, native, native, false }, { { number_row = "digits", emulate_number_row = false }, native, native, false },
		}
		local live = Fixture.session(Emulation)
		for index, case in ipairs(cases) do
			helpers.assert_eq(Emulation.configure(live, Fixture.settings(case[1])), { [false] = case[2], [true] = case[3] }, "case " .. index)
			helpers.assert_eq(Emulation.orders_number_row(live), case[4], "case " .. index)
		end
		helpers.assert_eq({ Emulation.orders_number_row(nil), Emulation.orders_number_row({}) }, { false, false }, "no configured session")
	end)
end

--- Ctrl, Alt and Win chords.
local function chord_cases(helpers)
	helpers.it("sends the chord's character and ends a pending dead key", function()
		assert_presses(helpers, nil, {
			{ "KeyS", "KeyA ctrl", nil, "shortcut", "x", "none" }, { "KeyS", "KeyA alt shift altgr", nil, "shortcut", "x", "none" },
			{ "KeyS", "KeyS win", nil, "pass", nil, "none" }, { "KeyS", "Space ctrl", nil, "pass", nil, "s1" },
		})
		assert_presses(helpers, { emulate_top_row = false }, { { "KeyS", "KeyQ ctrl", nil, "pass", nil, "s1" } })
		assert_presses(helpers, { base = false }, { { "KeyS altgr", "KeyA win", nil, "pass", nil, "s3" } })
	end)

	helpers.it("answers a chord's character without touching the session", function()
		local composed = Fixture.session(Emulation, nil, { composer = true })
		local cases = {
			-- key, ctrl, alt, win, character, owned by the emulation
			{ "KeyA", true, true, true, "y", true }, { "KeyA", false, true, true, "z", true }, { "KeyA", false, false, true, "x", true },
			{ "KeyA", false, false, false, nil, false }, { "F1", true, false, false, nil, false }, { "Space", true, false, false, nil, false },
			{ "KeyD", false, false, true, "é", true }, { "KeyG", false, false, true, nil, true }, { "KeyS", false, false, true, nil, true },
			{ "KeyW", false, false, true, nil, true },
		}
		press(composed, "KeyS")
		for index, case in ipairs(cases) do
			local char, owned = Emulation.chord_char(composed, case[1], case[2], case[3], case[4])
			helpers.assert_eq({ char, owned }, { case[5], case[6] }, "case " .. index)
		end
		helpers.assert_eq(composed.state, "s1")
		for _, overrides in ipairs({ { base = false }, { emulate_home_row = false } }) do
			local char, owned = Emulation.chord_char(Fixture.session(Emulation, overrides), "KeyA", true, false, false)
			helpers.assert_eq({ char, owned }, { nil, false })
		end
	end)

	helpers.it("sends the letter picked for an accented key, whatever the modifier", function()
		local live = Fixture.session(Emulation, { accented = { ["à"] = "p", ["´"] = "no", a1 = "no" } })
		helpers.assert_eq({ press(live, "KeyF ctrl") }, { "shortcut", "p" })
		helpers.assert_eq({ press(live, "KeyF alt") }, { "shortcut", "p" })
		helpers.assert_eq({ Emulation.chord_char(live, "KeyF", false, false, true) }, { "p", true })
		helpers.assert_eq({ press(live, "KeyA shift ctrl") }, { "shortcut", "x" }, "the unshifted letter decides")
		helpers.assert_eq({ press(live, "KeyS ctrl") }, { "pass" }, "a dead key is no accented letter")
	end)

	helpers.it("reads one character for a shortcut or none", function()
		local model = Emulation.compile(Fixture.canonical(), Fixture.KEYCODES, "iso", { composer = true })
		for _, case in ipairs({ { "KeyA", "ctrl", "y" }, { "KeyA", "alt", "z" }, { "KeyA", "win", "x" }, { "KeyD", "win", "é" }, { "KeyG", "win", "" },
			{ "KeyS", "win", "" }, { "KeyD", "ctrl", "" }, { "F1", "win", "" }, { "KeyA", "hyper", "" } }) do
			helpers.assert_eq(Emulation.shortcut_char(model, case[1], case[2]), case[3], case[1] .. " " .. case[2])
		end
	end)
end

local function accented_cases(helpers)
	helpers.it("resolves each accented letter to the pick, else to the layout's own letter", function()
		local letters = { grave = "è", acute = "é", star = "★" }
		local choices = { grave = { letter = "z" }, acute = {}, star = {} }
		helpers.assert_eq(Emulation.accented_choices(choices, letters, { grave = "k", acute = "s" }), { ["è"] = "z", ["é"] = "s" })
		helpers.assert_eq(Emulation.accented_choices(choices, letters), { ["è"] = "z" })
	end)

	helpers.it("refuses choices it cannot resolve", function()
		local needs, resolved = "The accented shortcuts need the choices and their letters.", "The accented shortcut grave has no resolved choice."
		local letters = { grave = "è" }
		Fixture.assert_raises(helpers, needs, Emulation.accented_choices, nil, letters)
		Fixture.assert_raises(helpers, needs, Emulation.accented_choices, {}, nil)
		Fixture.assert_raises(helpers, "The layout's accented shortcut letters are a table.", Emulation.accented_choices, { grave = {} }, letters, "s")
		Fixture.assert_raises(helpers, resolved, Emulation.accented_choices, {}, letters)
		Fixture.assert_raises(helpers, resolved, Emulation.accented_choices, { grave = { letter = 5 } }, letters)
	end)
end

--- Legends, the row map and the session's own life.
local function session_cases(helpers)
	helpers.it("shows what a key types unshifted, a dead key by its terminator", function()
		local live = Fixture.session(Emulation, { number_row = "digits", emulate_top_row = false })
		press(live, "KeyS")
		for _, case in ipairs({ { "KeyA", "a0" }, { "KeyS", "´" }, { "Digit1", "1" }, { "Minus", "-" }, { "KeyG", "" }, { "KeyQ", "" }, { "F1", "" } }) do
			helpers.assert_eq(Emulation.legend(live, case[1]), case[2], case[1])
		end
		helpers.assert_eq(live.state, "s1", "a legend leaves the dead key pending")
		helpers.assert_eq(Emulation.legend(Fixture.session(Emulation, { base = false }), "KeyA"), "")
	end)

	helpers.it("answers nothing for an unknown key whatever the layout's bases", function()
		local live = Emulation.new_session(Fixture.looping_model(Emulation), {})
		Emulation.configure(live, Fixture.settings({ emulate_number_row = false }))
		helpers.assert_eq({ Emulation.legend(live, "KeyX"), Emulation.legend(live, "F1") }, { "x", "" })
		helpers.assert_eq({ Emulation.shortcut_char(live.model, "KeyX", "win"), Emulation.shortcut_char(live.model, "F1", "win") }, { "x", "" })
	end)

	helpers.it("maps each physical key to its row", function()
		local function key(row, col) return { kind = "key", group = "alphanumeric", geometry = { iso = { row = row, col = col } } } end
		helpers.assert_eq(Emulation.row_map({ keys = { Digit1 = key(1, 1), Digit2 = key(1, 2), KeyQ = key(2, 1), KeyZ = key(4, 1), Space = key(5, 1) } },
			function() return false end), { Digit1 = "number_row", Digit2 = "number_row", KeyQ = "top_row", KeyZ = "bottom_row" })
	end)

	helpers.it("starts at rest, unconfigured, and refuses to type until it is configured", function()
		local model = Emulation.compile(Fixture.canonical(), Fixture.KEYCODES, "iso")
		local live = Emulation.new_session(model, Fixture.ROWS)
		helpers.assert_true(live.model == model and live.rows == Fixture.ROWS, "the session holds what it is given")
		helpers.assert_eq({ live.state, live.config }, { "none" })
		local unconfigured = "The emulation session is not configured."
		Fixture.assert_raises(helpers, unconfigured, Emulation.decide, live, "KeyA")
		Fixture.assert_raises(helpers, unconfigured, Emulation.legend, live, "KeyA")
		Fixture.assert_raises(helpers, unconfigured, Emulation.chord_char, live, "KeyA", true)
		Fixture.assert_raises(helpers, "A session needs a compiled layout.", Emulation.new_session, nil, {})
		Fixture.assert_raises(helpers, "A session needs a compiled layout.", Emulation.new_session, {}, {})
		Fixture.assert_raises(helpers, "A session needs the physical row map.", Emulation.new_session, model, nil)
	end)

	helpers.it("drops a pending dead key when the settings change and refuses incomplete ones", function()
		local live = Fixture.session(Emulation)
		press(live, "KeyS")
		Emulation.configure(live, Fixture.settings())
		helpers.assert_eq(live.state, "none")
		local switches = "The emulation settings need the base and AltGr switches."
		Fixture.assert_raises(helpers, switches, Emulation.configure, live, nil)
		Fixture.assert_raises(helpers, switches, Emulation.configure, live, Fixture.settings({ base = "on" }))
		Fixture.assert_raises(helpers, switches, Emulation.configure, live, Fixture.settings({ alt_gr = "on" }))
		Fixture.assert_raises(helpers, "The accented shortcut choices are a table of letters.", Emulation.configure, live,
			Fixture.settings({ accented = "s" }))
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout emulation session (shared contract)", function()
		level_cases(helpers)
		switched_off_cases(helpers)
		number_row_cases(helpers)
		chord_cases(helpers)
		accented_cases(helpers)
		session_cases(helpers)
	end)
end

return M
