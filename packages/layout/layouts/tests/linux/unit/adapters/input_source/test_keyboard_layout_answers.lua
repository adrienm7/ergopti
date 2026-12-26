--- tests/unit/layouts/adapters/input_source/test_keyboard_layout_answers.lua

--- ==============================================================================
--- MODULE: Keyboard Layout — what callers are given
--- DESCRIPTION:
--- The keystrokes of a text, the key of a shortcut and the label of a key,
--- with their refusals; and that nothing a caller does to an answer reaches
--- the table the next keystroke is typed from.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the adapter alone, with no table.
local function fresh() return helpers.load_module("layouts.adapters.keyboard_layout") end

--- A keymap text of one key per list of keysyms, from evdev 16 on.
local function keymap(...)
	local codes, symbols = {}, {}
	for index, levels in ipairs({ ... }) do
		codes[index] = string.format("\t<K%02d> = %d;", index, 23 + index)
		symbols[index] = string.format("\tkey <K%02d> { %s };", index, levels)
	end
	return 'xkb_keymap {\nxkb_keycodes "x" {\n' .. table.concat(codes, "\n") .. '\n};\nxkb_symbols "x" {\n'
		.. table.concat(symbols, "\n") .. "\n};\n};\n"
end

local function rows()
	return {
		a = { keycode = 16, level = 1, mods = {} }, ["é"] = { keycode = 3, level = 1, mods = {} },
		A = { keycode = 16, level = 2, mods = { "shift" } }, ["#"] = { keycode = 4, level = 4, mods = { "shift", "altgr" } },
	}
end

local function characters()
	helpers.it("resolves one character, and nothing else", function()
		local layout = fresh()
		helpers.assert_eq(layout.resolve("a"), nil, "no table yet")
		layout._set_table_for_test(rows())
		helpers.assert_eq(layout.resolve("A"), { keycode = 16, level = 2, mods = { "shift" } })
		for _, char in ipairs({ "", "b", 5, false }) do helpers.assert_eq(layout.resolve(char), nil, tostring(char)) end
		helpers.assert_eq(layout.resolve(nil), nil)
	end)

	helpers.it("keeps its table away from its callers", function()
		local layout, given = fresh(), rows()
		layout._set_table_for_test(given)
		given.a.keycode = 99
		local step = layout.resolve("A")
		step.keycode, step.mods[1] = 99, "altgr"
		local plan, _, receipt = layout.plan("A")
		plan[1].keycode, plan[1].mods[1] = 99, "altgr"
		local view = layout.plan_view(receipt)
		helpers.assert_eq(view, { { keycode = 16, level = 2, mods = { "shift" } } })
		view[1].keycode, view[1].mods[1] = 99, "altgr"
		helpers.assert_eq(layout.plan_view(receipt), { { keycode = 16, level = 2, mods = { "shift" } } })
		helpers.assert_eq(layout.resolve("a").keycode, 16)
		helpers.assert_eq(layout.resolve("A"), { keycode = 16, level = 2, mods = { "shift" } })
	end)
end

local function plans()
	helpers.it("plans a whole text or nothing, naming the character it cannot type", function()
		local layout = fresh()
		helpers.assert_eq({ layout.plan("ab") }, { nil, "a" }, "no table yet")
		layout._set_table_for_test(rows())
		local plan, missing, receipt = layout.plan("éaA#")
		helpers.assert_eq(missing, nil)
		local codes = {}
		for index, step in ipairs(plan) do codes[index] = step.keycode end
		helpers.assert_eq(codes, { 3, 16, 16, 4 })
		helpers.assert_eq(plan[4].mods, { "shift", "altgr" })
		helpers.assert_eq(layout.plan_current(receipt), true)
		helpers.assert_eq({ layout.plan("aéœa") }, { nil, "œ" })
		helpers.assert_eq(layout.plan(""), {}, "nothing to type is a plan")
	end)

	helpers.it("refuses a malformed text without naming a character", function()
		local layout = fresh()
		layout._set_table_for_test(rows())
		for _, text in ipairs({ 5, false, "a\195", "\169a" }) do
			local plan, missing, receipt = layout.plan(text)
			helpers.assert_eq({ plan, missing, receipt }, {}, tostring(text))
		end
		helpers.assert_eq({ layout.plan(nil) }, {})
	end)

	helpers.it("types a character two keys share on the lowest key of the lowest level", function()
		local shared = {}
		for index = 1, 12 do shared[index] = "[ a, b ]" end
		local built = fresh().build(keymap((table.unpack or unpack)(shared)))
		helpers.assert_eq({ built.a.keycode, built.b.keycode, built.b.level }, { 16, 16, 2 })
	end)

	helpers.it("forgets a plan its caller forgot", function()
		local layout = fresh()
		layout._set_table_for_test(rows())
		local remembered = setmetatable({}, { __mode = "v" })
		remembered.receipt = select(3, layout.plan("a"))
		helpers.assert_eq(layout.plan_current(remembered.receipt), true)
		collectgarbage()
		collectgarbage()
		helpers.assert_eq(remembered.receipt, nil, "one plan per keystroke must not pile up for the session")
	end)

	helpers.it("retires a plan with the table it was made from", function()
		local layout = fresh()
		layout._set_table_for_test(rows())
		local _, _, receipt = layout.plan("a")
		layout._set_table_for_test(rows())
		helpers.assert_eq(layout.plan_current(receipt), false)
		helpers.assert_eq(layout.plan_view(receipt), nil)
		helpers.assert_eq(layout.plan_current({}), false)
		helpers.assert_eq(layout.plan_view({}), nil)
		layout._set_table_for_test(nil)
		helpers.assert_eq(layout.is_ready(), false)
		helpers.assert_eq(layout.plan_current({}), false, "no table does not make an unknown receipt current")
	end)
end

local function shortcuts()
	helpers.it("presses a shortcut on the key and level of the live layout", function()
		local layout = fresh()
		helpers.assert_eq({ layout.shortcut_keycode("a", 30) }, { 30, {} }, "no table yet")
		layout._set_table_for_test(rows())
		for _, case in ipairs({
			{ "a", 30, { 16, {} }, "a plain key" }, { "b", 48, { 48, {} }, "a letter the layout lacks" },
			{ "A", 30, { 30, {} }, "a letter on another level" }, { "#", 4, { 4, { 42, 100 } }, "a mark on another level" },
		}) do
			helpers.assert_eq({ layout.shortcut_keycode(case[1], case[2]) }, case[3], case[4])
		end
	end)

	helpers.it("refuses a level modifier no key holds", function()
		local layout = fresh()
		layout._set_table_for_test({ ["#"] = { keycode = 4, level = 5, mods = { "level5" } } })
		local ok, err = pcall(layout.shortcut_keycode, "#", 4)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "level modifier level5")
	end)
end

local function text_model()
	helpers.it("types a character by its lowest level, whichever key comes first", function()
		local layout = fresh()
		-- The keys of a text are walked in no fixed order: each pair is tried both ways round.
		for _, text in ipairs({ keymap("[ a, b ]", "[ b, a ]"), keymap("[ b, a ]", "[ a, b ]") }) do
			local built, count = layout.build(text)
			helpers.assert_eq(count, 2)
			helpers.assert_eq({ built.a.level, built.b.level }, { 1, 1 })
			helpers.assert_eq({ built.a.mods, built.b.mods }, { {}, {} })
			helpers.assert_eq(built.a.keycode + built.b.keycode, 33, "one key each")
		end
	end)

	helpers.it("reads the levels and the group of a keymap text", function()
		local layout = fresh()
		local text = keymap("[ a, A, ae, AE ], [ q, Q ]", "[ Shift_L ]")
		local built, count = layout.build(text)
		helpers.assert_eq(count, 4)
		helpers.assert_eq(built["Æ"], { keycode = 16, level = 4, mods = { "shift", "altgr" } })
		helpers.assert_eq(built["æ"], { keycode = 16, level = 3, mods = { "altgr" } })
		built, count = layout.build(text, 2)
		helpers.assert_eq({ count, built.q.level, built.Q.level }, { 2, 1, 2 })
		helpers.assert_eq(layout.build_base(text), { [16] = "a", [17] = "Shift_L" })
		helpers.assert_eq(layout.build_base(text, 2)[16], "q")
		helpers.assert_eq({ layout.build(nil) }, { {}, 0 })
		helpers.assert_eq(layout.build_base(nil), {})
	end)
end

local function labels()
	helpers.it("labels a dead key by its accent and a plain key by its character", function()
		local layout = fresh()
		for keysym, accent in pairs({
			dead_grave = "`", dead_acute = "´", dead_circumflex = "^", dead_tilde = "~", dead_macron = "¯", dead_breve = "˘",
			dead_abovedot = "˙", dead_diaeresis = "¨", dead_abovering = "˚", dead_doubleacute = "˝", dead_caron = "ˇ",
			dead_cedilla = "¸", dead_ogonek = "˛",
		}) do
			layout._load_keymap_for_test(keymap("[ " .. keysym .. ", a ]"))
			helpers.assert_eq(layout.base_symbol(16), { text = accent, dead = true }, keysym)
		end
		layout._load_keymap_for_test(keymap("[ eacute ]", "[ space ]", "[ nobreakspace ]", "[ Shift_L ]", "[ dead_hook ]"))
		helpers.assert_eq(layout.base_symbol(16), { text = "é", dead = false })
		helpers.assert_eq(layout.resolve("é").keycode, 16)
		for keycode, reason in pairs({ [17] = "a blank", [19] = "a modifier", [20] = "an unnamed dead key", [99] = "no key" }) do
			helpers.assert_eq(layout.base_symbol(keycode), nil, reason)
		end
	end)

	helpers.it("forgets the labels and the plans of a keymap it is told to drop", function()
		local layout = fresh()
		helpers.assert_eq(layout.base_symbol(16), nil)
		layout._load_keymap_for_test(keymap("[ a ]"))
		local _, _, receipt = layout.plan("a")
		helpers.assert_eq(layout.plan_current(receipt), true)
		layout._load_keymap_for_test(nil)
		helpers.assert_eq(layout.base_symbol(16), nil)
		helpers.assert_eq(layout.is_ready(), false)
		helpers.assert_eq(layout.plan_current(receipt), false)
	end)
end

helpers.describe("keyboard_layout: one character", characters)
helpers.describe("keyboard_layout: a whole text", plans)
helpers.describe("keyboard_layout: a shortcut's key", shortcuts)
helpers.describe("keyboard_layout: the text model", text_model)
helpers.describe("keyboard_layout: a key's label", labels)

return true
