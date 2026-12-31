--- tests/unit/menu/structure/test_active_layout_rows.lua

--- ==============================================================================
--- MODULE: Active Layout Rows Tests
--- DESCRIPTION:
--- Layout > « Input sources » on Linux: the desktop's layouts with the active
--- one ticked, a choice switching the desktop, the declared status line on a
--- desktop with no backend and the settings row on an empty list. The manifest
--- now declares the list for every driver, and the layout menu owner provides it;
--- the per-platform install rows are gone, the layout manager window installs
--- every layout on every system (maintainer decision, 2026-12-20).
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("layouts.ui.menu.active_layout_rows")

local CHOICES = {
	{ id = "xkb:fr", label = "fr", active = false },
	{ id = "xkb:fr+ergopti", label = "fr+ergopti", active = true },
}

--- A recording world over a fake switcher.
--- @param backend string|nil
--- @param choices table
local function world(backend, choices)
	local state = { selected = {}, redraws = 0, errors = {}, answer = true, refreshes = 0 }
	state.switcher = {
		backend = function() return backend end,
		choices = function() return choices end,
		refresh = function(on_done)
			state.refreshes = state.refreshes + 1
			on_done(false)
		end,
		select = function(id, on_done)
			state.selected[#state.selected + 1] = id
			on_done(state.answer, state.answer and nil or "gdbus failed", state.code)
		end,
	}
	state.ctx = {
		t = function(key) return key end,
		on_changed = function() state.redraws = state.redraws + 1 end,
		show_error = function(message) state.errors[#state.errors + 1] = message end,
		switch = { switcher = function() return state.switcher end },
	}
	return state
end

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	assert(file:close())
	return text
end

helpers.describe("active layout rows", function()
	helpers.it("lists the desktop's layouts with the active one ticked and disabled", function()
		local state = world("gnome", CHOICES)
		local rows = Rows.rows(state.ctx)
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq(rows[1].label, "fr")
		helpers.assert_eq(rows[1].checked, false)
		helpers.assert_eq(rows[2].checked, true)
		helpers.assert_eq(rows[2].disabled, true, "the active layout is not chosen again")
		helpers.assert_eq(state.refreshes, 1, "each build asks for a fresh reading")
	end)

	helpers.it("switches the desktop to a chosen layout and tells a refusal", function()
		local state = world("kde", CHOICES)
		local rows = Rows.rows(state.ctx)
		rows[1].action()
		helpers.assert_eq(state.selected[1], "xkb:fr")
		helpers.assert_eq(#state.errors, 0)
		helpers.assert_eq(state.redraws, 1, "the menu redraws on the new active layout")
		state.answer = false
		rows[1].action()
		helpers.assert_eq(state.errors[1], "menu.layout.select_failed", "a refused switch is told")
	end)

	helpers.it("names the GNOME Shell extension when GNOME refuses for its absence", function()
		local state = world("gnome", CHOICES)
		local rows = Rows.rows(state.ctx)
		state.answer = false
		state.code = require("layouts.adapters.input_source_switch").GNOME_EXTENSION_MISSING
		rows[1].action()
		helpers.assert_eq(state.errors[1], "menu.layout.select_failed_gnome_extension")
		local en = require("core.i18n.engine.product_names").fill_catalogue(require("core.text.engine.json").decode(read(helpers.driver_root()
			.. "/../common/core/i18n/data/locales/en.json")))
		helpers.assert_true(type(en["menu.layout.select_failed_gnome_extension"]) == "string", "the key is localized")
	end)

	helpers.it("shows why on a desktop that cannot change its layout", function()
		local state = world(nil, {})
		local rows = Rows.rows(state.ctx)
		helpers.assert_eq(#rows, 1)
		helpers.assert_true(tostring(rows[1].label):find("GNOME, KDE", 1, true) ~= nil
			or rows[1].label == "menu.layout.active_layouts_unsupported_desktop", tostring(rows[1].label))
		helpers.assert_eq(state.refreshes, 0, "no desktop is read without a backend")
	end)

	helpers.it("opens the backend's own keyboard settings and refuses to guess one", function()
		helpers.assert_eq(Rows.settings_command("gnome"), "gnome-control-center keyboard")
		helpers.assert_eq(Rows.settings_command("kde"), "systemsettings kcm_keyboard")
		helpers.assert_eq(Rows.settings_command("x11"), nil)
		local ran = {}
		local shell = { has_command = function() return true end, run = function(line) ran[#ran + 1] = line; return true end }
		helpers.assert_eq(Rows.open_settings("kde", shell), true)
		helpers.assert_eq(ran[1], "systemsettings kcm_keyboard >/dev/null 2>&1 &")
		helpers.assert_eq(Rows.open_settings("x11", shell), false)
		helpers.assert_eq(Rows.open_settings("gnome", { has_command = function() return false end, run = shell.run }), false)
		helpers.assert_eq(#ran, 1)
	end)

	helpers.it("is declared for every driver and provided by the layout menu owner", function()
		local Json = require("core.text.engine.json")
		local manifest = Json.decode(read(helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json"))
		local found
		for _, row in ipairs(manifest.layout_menu) do
			if row.id == "active_layouts" then found = row end
		end
		helpers.assert_eq(type(found), "table", "the list is declared")
		helpers.assert_eq(found.platforms, nil, "the list is no longer macOS-only")
		-- The window replaced the macOS .bundle, Linux user layout and Windows
		-- system layout rows: none may come back beside its command.
		local manager
		for _, row in ipairs(manifest.layout_menu) do
			helpers.assert_true(row.id ~= "layout_bundle" and row.id ~= "layout_user_install"
				and row.id ~= "layout_system_install", "a removed install row is declared again: " .. tostring(row.id))
			if row.id == "layout_manager" then manager = row end
		end
		helpers.assert_eq(type(manager), "table", "the layout manager command installs the layouts")
		helpers.assert_eq(manager.platforms, nil, "every driver opens the layout manager")
		local owner = assert(helpers.read_module_source("layouts.ui.menu.layouts"))
		helpers.assert_true(owner:find('providers["active_layouts"]', 1, true) ~= nil, "the provider exists")
		helpers.assert_true(owner:find('require("layouts.ui.menu.active_layout_rows").rows(', 1, true) ~= nil)
	end)
end)

return true
