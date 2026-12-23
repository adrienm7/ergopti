--- tests/unit/menu/ui/shortcuts/test_actions_submenu_counts.lua

--- ==============================================================================
--- MODULE: « Anti-veille » And « Caps Word » Count Their Entries (macOS)
--- DESCRIPTION:
--- The maintainer asked (2026-12-21) that more Shortcuts submenus name how
--- many entries they hold, as the shortcut groups do: « Anti-veille (n) »
--- counts the presets of its list, « Caps Word (n) » the delimiters and
--- pointer kinds that end CapsWord now, the rows its submenu ticks. Windows
--- and Linux show the same counts (shared caption_count_policy).
--- ==============================================================================

local helpers = require("tests.helpers")

--- Renders the real Shortcuts submenu.
--- @return table rows
local function render_shortcuts_submenu()
	local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
	local ManifestMenu = require("menu.engine.manifest_menu")
	local item = shortcuts.build({
		state            = { shortcuts = true },
		save_prefs       = function() return true end,
		updateMenu       = function() end,
		applyTriggerChar = function(text) return text end,
		keep_awake_rows  = function() return { { title = "keep_awake_row", fn = function() end } } end,
		shortcuts        = {
			list_shortcuts        = function() return {} end,
			is_enabled            = function() return true end,
			set_wrap_pairs_getter = function() end,
		},
	})
	local row = ManifestMenu.render_rows({ item }, "top_level")[1]
	helpers.assert_true(type(row) == "table" and type(row.menu) == "table", "Shortcuts must render a submenu")
	return row.menu
end

--- The count a rendered title carries, or nil.
--- @param rows table
--- @param caption string
--- @return number|nil
local function counted(rows, caption)
	for _, entry in ipairs(rows) do
		local count = type(entry.title) == "string" and entry.title:match("^" .. caption:gsub("%p", "%%%0") .. " %(([%d ]+)%)$")
		if count then return tonumber((count:gsub(" ", ""))) end
	end
	return nil
end

helpers.describe("Shortcuts: « Anti-veille » and « Caps Word » count their entries", function()
	helpers.it("« Anti-veille » counts the presets of its list", function()
		local presets = #require("shortcuts.engine.actions.auto_click").preset_rows()
		helpers.assert_true(presets > 0, "the starter presets are listed")
		helpers.assert_eq(counted(render_shortcuts_submenu(), "☕ Keep awake"), presets)
	end)

	helpers.it("« Caps Word » counts the rows its submenu ticks", function()
		local CapsWordMenu = helpers.load_with_stubs("keyboard.ui.menu_caps_word")
		local CapsWordAutoOff = require("keyboard.engine.capsword_auto_off")
		local values = CapsWordAutoOff.current_values()
		local rows = CapsWordMenu.build({
			state = values, save_prefs = function() return true end, updateMenu = function() end,
		})
		helpers.assert_true(type(rows) == "table", "the Caps Word submenu builds")
		-- The delay is a choice submenu: only the checkbox rows are counted.
		local ticked = 0
		for _, row in ipairs(rows) do
			if row.checked == true and type(row.menu) ~= "table" then ticked = ticked + 1 end
		end
		helpers.assert_true(ticked > 0, "the default delimiters end CapsWord")
		helpers.assert_eq(CapsWordMenu.enabled_count(), ticked, "the count is the ticked delimiters and pointer kinds")
		helpers.assert_eq(counted(render_shortcuts_submenu(), "Caps Word"), ticked)
	end)
end)
