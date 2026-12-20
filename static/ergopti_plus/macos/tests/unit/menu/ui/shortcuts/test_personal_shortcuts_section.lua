--- tests/unit/menu/ui/shortcuts/test_personal_shortcuts_section.lua

--- ==============================================================================
--- MODULE: Shortcuts « Raccourcis personnels » Section (macOS)
--- DESCRIPTION:
--- Renders the real Shortcuts submenu and checks the section the maintainer
--- asked for on 2026-12-20: « — Raccourcis personnels — », one switch per part
--- personal_shortcuts.lua registered (or the declared greyed hint when it
--- registered none), then « Éditer le fichier… ». A click turns the part's
--- switch over.
---
--- ROOT CAUSE ENCODED:
--- Only Windows listed the personal parts; macOS offered the file editor alone.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The rendered rows from the personal title to the file editor.
--- @return table section
local function personal_section()
	local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
	local ManifestMenu = require("menu.engine.manifest_menu")
	local item = shortcuts.build({
		state            = { shortcuts = true },
		save_prefs       = function() return true end,
		updateMenu       = function() end,
		applyTriggerChar = function(text) return text end,
		keep_awake_rows  = function() return nil end,
		shortcuts        = {
			list_shortcuts        = function() return {} end,
			is_enabled            = function() return true end,
			set_wrap_pairs_getter = function() end,
		},
	})
	local rows = ManifestMenu.render_rows({ item }, "top_level")[1].menu
	local section
	for index, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:find("menu.shortcuts.personal", 1, true)
			and row.title:find("—", 1, true) then
			section = {}
			for offset = index, #rows do
				section[#section + 1] = rows[offset]
				if rows[offset].title == "menu.shortcuts.edit_personal_file" then break end
			end
		end
	end
	helpers.assert_true(section ~= nil, "the Shortcuts menu carries the personal section")
	return section
end

--- Runs a body over a registry with in-memory switches.
--- @param body function body(Personal, saved)
local function with_registry(body)
	local Personal = require("shortcuts.engine.personal_features")
	Personal.shutdown()
	local saved = {}
	Personal.init({
		owner = "test.macos.section",
		saved = function() return saved end,
		persist = function(name, enabled) saved[name] = enabled; return true end,
		category_on = function() return true end,
		default_for = function() return false end,
	})
	local ok, err = pcall(body, Personal, saved)
	Personal.shutdown()
	if not ok then error(err, 0) end
end

helpers.describe("Shortcuts: the personal section on macOS (personal-shortcuts-section)", function()
	helpers.it("shows the greyed hint, then the file editor, when no part is registered", function()
		with_registry(function()
			local section = personal_section()
			helpers.assert_eq(#section, 3, "title, hint, file editor")
			helpers.assert_eq(section[2].title, "menu.shortcuts.personal_empty")
			helpers.assert_true(section[2].disabled == true, "the hint is greyed")
			helpers.assert_eq(section[3].title, "menu.shortcuts.edit_personal_file")
			helpers.assert_type(section[3].fn, "function", "the file editor is a live row")
		end)
	end)

	helpers.it("lists one switch per registered part, and a click saves it", function()
		with_registry(function(Personal, saved)
			Personal.register("open_console", "Open the console")
			Personal.register("music")
			local section = personal_section()
			helpers.assert_eq(#section, 4, "title, two parts, file editor")
			helpers.assert_eq(section[2].title, "Open the console")
			helpers.assert_eq(section[3].title, "music")
			helpers.assert_true(section[2].checked ~= true, "a new part starts off")
			section[2].fn()
			helpers.assert_eq(saved.open_console, true, "the click saved the part's switch")
			helpers.assert_true(personal_section()[2].checked == true, "the rebuilt row is ticked")
		end)
	end)
end)
