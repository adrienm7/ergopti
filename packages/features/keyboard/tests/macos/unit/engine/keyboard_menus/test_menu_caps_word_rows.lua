--- tests/unit/keyboard/engine/keyboard_menus/test_menu_caps_word_rows.lua

--- ==============================================================================
--- MODULE: Caps Word Submenu
--- DESCRIPTION:
--- Every row of « Caps Word » in its order with its tick, what a click stores,
--- what a refused change gives back, and the count its title shows. The rows go
--- through the real menu renderer and the real settings owner.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "keyboard.ui.menu_caps_word", "keyboard.engine.capsword_auto_off", "menu.engine.manifest_menu",
	"menu.engine.manifest_reader" }
local MENU = "keyboard.ui.menu_caps_word"
local IDLE, TERMINATORS = "caps_word_idle_timeout_seconds", "caps_word_terminators"
local KEYS, POINTER = "caps_word_keys", "caps_word_pointer"

--- Runs one case over a fresh menu and its settings.
--- @param body function body(h) with h.state, h.saves, h.updates and h.build().
local function with_menu(body)
	helpers.with_fresh_modules(OWNED, function()
		local owner = require("keyboard.engine.capsword_auto_off")
		local h = { owner = owner, saves = 0, updates = 0, save_answer = true, state = {} }
		for key, value in pairs(owner.DEFAULT_STATE) do h.state[key] = value end
		h.ctx = {
			state = h.state,
			save_prefs = function() h.saves = h.saves + 1 return h.save_answer end,
			updateMenu = function() h.updates = h.updates + 1 end,
		}
		function h.build() return require(MENU).build(h.ctx) end
		body(h)
	end)
end

--- The row captioned by a translation key.
local function row(rows, key)
	local title = require("core.i18n.engine.i18n").get(key)
	for _, found in ipairs(rows) do
		if found.title == title then return found end
	end
	error("no row « " .. title .. " »", 2)
end

--- Adds to both lists of kinds one that this Mac does not have.
local function declare_foreign_kind()
	local Manifest = require("menu.engine.manifest_reader")
	local declared = Manifest.declared_section_entries
	Manifest.declared_section_entries = function(section)
		local entries = { table.unpack(declared(section)) }
		entries[#entries + 1] = { id = "stylus", description_key = "menu.caps_word.title",
			reason_key = "menu.category_off_reason" }
		return entries
	end
end





-- ===========================
-- ===========================
-- ======= 1/ The Rows =======
-- ===========================
-- ===========================

-- The submenu after its delay row: « [x] » ticked, « [ ] » not, a separator, a
-- header, by translation key.
local SHIPPED = {
	"-", "# menu.caps_word.terminators_header",
	"[x] terminators.label_space", "[x] terminators.label_nbsp", "[x] terminators.label_nnbsp",
	"[ ] terminators.label_minus", "[ ] terminators.label_underscore", "-",
	"[x] terminators.label_tab", "[x] terminators.label_enter", "[ ] terminators.label_star", "-",
	"[x] terminators.label_comma", "[x] terminators.label_semicolon", "[x] terminators.label_period",
	"[ ] terminators.label_ellipsis", "[ ] terminators.label_exclam", "[ ] terminators.label_question",
	"[ ] terminators.label_colon", "-",
	"[ ] terminators.label_parenright", "[ ] terminators.label_braceright", "[ ] terminators.label_bracketright",
	"[ ] terminators.label_anglebracketright", "-",
	"[ ] terminators.label_apostrophe_typo", "[ ] terminators.label_apostrophe_straight",
	"[ ] terminators.label_quote", "[ ] terminators.label_equal", "[ ] terminators.label_slash",
	"[ ] terminators.label_backslash",
	"-", "# menu.caps_word.keys_header",
	"[x] menu.caps_word.keys.navigation", "[x] menu.caps_word.keys.shortcut", "[x] menu.caps_word.keys.tap_action",
	"[x] menu.caps_word.keys.other_key", "[ ] menu.caps_word.keys.deletion",
	"-", "# menu.caps_word.pointer_header",
	"[x] menu.caps_word.pointer.gesture", "[x] menu.caps_word.pointer.pointer_motion",
	"[x] menu.caps_word.pointer.left_click", "[x] menu.caps_word.pointer.right_click",
	"[x] menu.caps_word.pointer.middle_click", "[x] menu.caps_word.pointer.other_buttons",
}

helpers.describe("Caps Word submenu: its rows", function()
	helpers.it("a fresh install shows every row in order with the shipped ticks", function()
		with_menu(function(h)
			local i18n = require("core.i18n.engine.i18n")
			local rows = h.build()
			helpers.assert_eq(#rows, #SHIPPED + 1)
			for index, expected in ipairs(SHIPPED) do
				local found = rows[index + 1]
				local mark, key = expected:match("^(%[.%]) (.+)$")
				if mark then
					helpers.assert_eq({ found.title, found.checked, type(found.fn) },
						{ i18n.get(key), mark == "[x]" or nil, "function" }, key)
				elseif expected == "-" then
					helpers.assert_eq(found.title, "-", "row " .. index)
				else
					helpers.assert_contains(found.title, i18n.get(expected:sub(3)))
				end
			end
		end)
	end)

	helpers.it("a kind this Mac does not have is grayed with its reason", function()
		with_menu(function(h)
			declare_foreign_kind()
			local grayed = {}
			for _, found in ipairs(h.build()) do
				if found.tooltip then grayed[#grayed + 1] = found end
			end
			helpers.assert_eq(#grayed, 2, "one among the keys, one among the pointers")
			local i18n = require("core.i18n.engine.i18n")
			for _, found in ipairs(grayed) do
				helpers.assert_contains(found.title, i18n.get("menu.caps_word.title"))
				helpers.assert_eq({ found.disabled, found.fn, found.checked, found.tooltip },
					{ true, nil, nil, i18n.get("menu.category_off_reason") })
			end
		end)
	end)

	helpers.it("without a stored delimiter none is ticked", function()
		with_menu(function(h)
			h.state[TERMINATORS] = nil
			helpers.assert_nil(row(h.build(), "terminators.label_space").checked)
		end)
	end)

	helpers.it("a separator nobody can draw leaves the delimiters out, never half of them", function()
		with_menu(function(h)
			require("menu.engine.manifest_menu").template_rows = function() return nil end
			local rows = h.build()
			local ok = pcall(row, rows, "terminators.label_space")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(row(rows, "menu.caps_word.pointer.gesture").checked, true, "the other rows are there")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ What It Stores =======
-- =================================
-- =================================

helpers.describe("Caps Word submenu: a click", function()
	helpers.it("turns one key or pointer kind over, and only that one", function()
		for _, case in ipairs({ { KEYS, "keys", "deletion", true }, { KEYS, "keys", "navigation", false },
			{ POINTER, "pointer", "gesture", false } }) do
			with_menu(function(h)
				local before, expected = h.state[case[1]], {}
				for kind, enabled in pairs(before) do expected[kind] = enabled end
				expected[case[3]] = case[4]
				row(h.build(), "menu.caps_word." .. case[2] .. "." .. case[3]).fn()
				helpers.assert_eq(h.state[case[1]], expected)
				helpers.assert_eq(before[case[3]], not case[4], "the values it replaces are not touched")
				helpers.assert_eq(h.owner.current_values()[case[1]], expected, "the watcher follows at once")
				helpers.assert_eq({ h.saves, h.updates }, { 1, 1 })
				helpers.assert_eq(row(h.build(), "menu.caps_word." .. case[2] .. "." .. case[3]).checked, case[4] or nil)
			end)
		end
	end)

	helpers.it("adds or removes one delimiter, in the order of the list", function()
		with_menu(function(h)
			row(h.build(), "terminators.label_star").fn()
			helpers.assert_eq(h.state[TERMINATORS],
				{ "space", "nbsp", "nnbsp", "tab", "enter", "star", "comma", "semicolon", "period" })
			row(h.build(), "terminators.label_space").fn()
			helpers.assert_eq(h.state[TERMINATORS],
				{ "nbsp", "nnbsp", "tab", "enter", "star", "comma", "semicolon", "period" })
		end)
	end)

	helpers.it("a delay is stored and ticked", function()
		with_menu(function(h)
			local i18n = require("core.i18n.engine.i18n")
			local never = i18n.get("menu.caps_word.idle_timeout_never")
			local delay = h.build()[1]
			helpers.assert_eq(row(delay.menu, "menu.caps_word.idle_timeout_never").checked, false)
			row(delay.menu, "menu.caps_word.idle_timeout_never").fn()
			helpers.assert_eq({ h.state[IDLE], h.owner.current_values()[IDLE] }, { 0, 0 })
			delay = h.build()[1]
			helpers.assert_contains(delay.title, never)
			helpers.assert_eq(row(delay.menu, "menu.caps_word.idle_timeout_never").checked, true)
		end)
	end)

	helpers.it("a refused save, or a refused setting, gives the state back", function()
		with_menu(function(h)
			for _, refusal in ipairs({ false, "yes" }) do
				h.save_answer = refusal
				local before = h.state[POINTER]
				row(h.build(), "menu.caps_word.pointer.gesture").fn()
				helpers.assert_eq(h.state[POINTER], before)
				helpers.assert_eq(h.owner.current_values()[POINTER].gesture, true, "and the watcher's settings")
			end
			helpers.assert_eq({ h.saves, h.updates }, { 2, 0 })
		end)
		with_menu(function(h)
			h.state[IDLE] = -1
			local before = h.state[POINTER]
			row(h.build(), "menu.caps_word.pointer.gesture").fn()
			helpers.assert_eq(h.state[POINTER], before)
			helpers.assert_eq({ h.saves, h.updates }, { 0, 0 }, "a setting that does not compile is not saved")
		end)
		with_menu(function(h)
			h.state[TERMINATORS] = { "space", "no such delimiter" }
			row(h.build(), "terminators.label_star").fn()
			helpers.assert_eq(h.state[TERMINATORS], { "space", "no such delimiter" })
			helpers.assert_eq(h.saves, 0)
		end)
	end)
end)

helpers.describe("Caps Word submenu: what it hands to the renderer", function()
	--- The render context and the row providers of one build.
	local function handed(h)
		local ctx, providers, group, category
		require("menu.engine.manifest_menu").build = function(id, owner, _, _, render_ctx, lists)
			group, category, ctx, providers = id, owner, render_ctx, lists
			return { "drawn" }
		end
		helpers.assert_eq(h.build(), { "drawn" })
		helpers.assert_eq({ group, category }, { "caps_word_auto_off_group", "Shortcuts" })
		return ctx, providers
	end

	helpers.it("keeps the menu's own context and getters, and adds the delay to a copy", function()
		with_menu(function(h)
			h.ctx.paused, h.ctx.state_getters = "kept", { other = "getter" }
			local ctx = handed(h)
			helpers.assert_eq({ ctx.paused, ctx.state_getters.other }, { "kept", "getter" })
			helpers.assert_eq(ctx.state_getters["shortcuts.caps_word.idle_timeout_seconds"](), 10)
			helpers.assert_eq({ h.ctx.commands, h.ctx.state_getters }, { nil, { other = "getter" } })
		end)
	end)

	helpers.it("without a separator to draw hands an empty list of delimiters", function()
		with_menu(function(h)
			local _, providers = handed(h)
			require("menu.engine.manifest_menu").template_rows = function() return nil end
			helpers.assert_eq(providers.caps_word_terminators(), {})
		end)
	end)

	helpers.it("a list it cannot read is never applied to the watcher", function()
		with_menu(function(h)
			local _, providers = handed(h)
			h.state[TERMINATORS] = { "no such delimiter" }
			local applied = 0
			h.owner.apply_state = function() applied = applied + 1 return false end
			helpers.assert_eq(providers.caps_word_terminators()[1].action(), false)
			helpers.assert_eq(applied, 0)
		end)
	end)

	helpers.it("every change answers whether it was kept", function()
		with_menu(function(h)
			local ctx, providers = handed(h)
			local function answers()
				return { ctx.commands.caps_word_idle_timeout(3), providers.caps_word_terminators()[4].action(),
					providers.caps_word_key_kinds()[1].action(), providers.caps_word_pointer_kinds()[1].action() }
			end
			helpers.assert_eq(answers(), { true, true, true, true })
			h.save_answer = false
			helpers.assert_eq(answers(), { false, false, false, false })
			h.save_answer = true
			h.state[IDLE] = -1
			helpers.assert_eq(providers.caps_word_key_kinds()[1].action(), false)
			h.state[TERMINATORS] = { "no such delimiter" }
			helpers.assert_eq(providers.caps_word_terminators()[1].action(), false)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 3/ The Count =======
-- ============================
-- ============================

helpers.describe("Caps Word submenu: the count of its title", function()
	helpers.it("counts the ticked delimiters, keys and pointer kinds in force", function()
		with_menu(function(h)
			local menu = require(MENU)
			helpers.assert_eq(menu.enabled_count(), 18, "8 delimiters, 4 kinds of keys, 6 of pointer")
			declare_foreign_kind()
			helpers.assert_eq(menu.enabled_count(), 18, "a grayed kind counts for nothing")
			row(h.build(), "menu.caps_word.keys.deletion").fn()
			helpers.assert_eq(menu.enabled_count(), 19)
			h.state[TERMINATORS] = {}
			helpers.assert_eq(menu.enabled_count(), 19, "a state not applied yet is not in force")
			h.owner.apply_state(h.state)
			helpers.assert_eq(menu.enabled_count(), 11)
		end)
	end)
end)
