--- tests/unit/menu/ui/hotstrings/test_language_rows.lua

--- ==============================================================================
--- MODULE: Hotstring Language Menu Rows — writes (macOS)
--- DESCRIPTION:
--- hotstrings/ui/menu/language_rows.lua with a recording menu context: a row
--- saves the menu state, publishes it to the expander and reloads the group
--- holding the entry; a refused save is rolled back. The hotstring settings
--- window turns an entry back on through the same path, and only a listed one.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"hotstrings.ui.menu.language_rows",
	"hotstrings.engine.expander.language_filter",
}

--- A menu context recording what the rows do.
local function context(saved)
	local seen = { published = {}, reloaded = {}, updates = 0 }
	local ctx = {
		state = { typed_languages = {}, typed_languages_apps = {},
			disabled_entries = { "french_autocorrection/accents/diner", "french_autocorrection/accents/cote" } },
		save_prefs = function() return saved end,
		keymap = {
			set_language_settings = function(settings)
				seen.published[#seen.published + 1] = settings
				require("hotstrings.engine.expander.language_filter").publish(settings)
				return true
			end,
			is_group_enabled = function() return true end,
			reload_toml = function(group, path) seen.reloaded[#seen.reloaded + 1] = group .. "@" .. path return true end,
		},
		hotfile_paths = { french_autocorrection = "/virtual/autocorrection.toml" },
		updateMenu = function() seen.updates = seen.updates + 1 end,
		do_reload = function() error("a loaded group is reloaded alone") end,
	}
	return ctx, seen
end

local function with_rows(callback)
	return helpers.with_fresh_modules(OWNED_MODULES, function()
		local Rows = require("hotstrings.ui.menu.language_rows")
		local Filter = require("hotstrings.engine.expander.language_filter")
		local ok, err = pcall(callback, Rows, Filter)
		Filter.publish({})
		if not ok then error(err, 0) end
	end)
end

helpers.describe("macOS hotstrings: the language rows write through the menu state", function()
	helpers.it("(language-rows-window) the settings window turns a listed entry back on", function()
		with_rows(function(Rows, Filter)
			local ctx, seen = context(true)
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			helpers.assert_eq(#Rows.disabled_entries(ctx), 1, "the menu rows are built first: the list alone")
			local view = Rows.disabled_entries_view()
			helpers.assert_eq(#view.entries, 2)
			helpers.assert_eq(Rows.enable_entry("french_autocorrection/accents/bete"), false,
				"a key outside the list changes nothing")
			helpers.assert_eq(#seen.published, 0)
			helpers.assert_eq(Rows.enable_entry("french_autocorrection/accents/diner"), true)
			helpers.assert_eq(table.concat(ctx.state.disabled_entries, ","), "french_autocorrection/accents/cote")
			helpers.assert_eq(Filter.settings().disabled_set["french_autocorrection/accents/diner"], nil,
				"published to the expander")
			helpers.assert_eq(seen.reloaded[1], "french_autocorrection@/virtual/autocorrection.toml",
				"the group holding it is loaded again")
			helpers.assert_eq(seen.updates, 1, "the menu is redrawn")
		end)
	end)

	helpers.it("(menu-live-apply-2026-12-09) an entry of a group this session did not load applies without a reload",
		function()
			with_rows(function(Rows, Filter)
				local ctx, seen = context(true)
				ctx.hotfile_paths = {}
				local reloads = 0
				ctx.do_reload = function() reloads = reloads + 1; return true end
				Filter.publish({ disabled_entries = ctx.state.disabled_entries })
				Rows.disabled_entries(ctx)
				helpers.assert_eq(Rows.enable_entry("french_autocorrection/accents/diner"), true)
				helpers.assert_eq(Filter.settings().disabled_set["french_autocorrection/accents/diner"], nil,
					"published to the expander, which the group reads when it loads")
				helpers.assert_eq(reloads, 0, "Hammerspoon is not reloaded")
				helpers.assert_eq(#seen.reloaded, 0, "no group is loaded again")
				helpers.assert_eq(seen.updates, 1, "the menu is redrawn")
			end)
		end)

	helpers.it("(language-rows-rollback) a refused save keeps the previous list and publishes nothing", function()
		with_rows(function(Rows, Filter)
			local ctx, seen = context(false)
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			Rows.disabled_entries(ctx)
			helpers.assert_eq(Rows.enable_entry("french_autocorrection/accents/diner"), false)
			helpers.assert_eq(#ctx.state.disabled_entries, 2, "rolled back")
			helpers.assert_eq(#seen.published, 0)
		end)
	end)

	helpers.it("(hotstrings-disabled-apps-rows) the picker saves bundle identifiers and publishes them", function()
		local picked = nil
		package.loaded["apps.engine.picker"] = {
			build_menu = function(current, on_change) picked = { current = current, on_change = on_change } return {} end,
		}
		local ok, err = pcall(with_rows, function(Rows, Filter)
			local ctx, seen = context(true)
			local rows = Rows.disabled_apps(ctx)
			helpers.assert_eq(#rows, 1, "one row holding the picker")
			helpers.assert_eq(#picked.current, 0)
			helpers.assert_eq(picked.on_change({ "com.apple.Terminal", { name = "Game", bundleID = "com.valve.cs2" },
				{ name = "No identity" }, "com.apple.Terminal" }), true)
			helpers.assert_eq(table.concat(ctx.state.hotstrings_disabled_apps, ","), "com.apple.Terminal,com.valve.cs2")
			helpers.assert_eq(table.concat(seen.published[1].disabled_apps, ","), "com.apple.Terminal,com.valve.cs2",
				"published to the expander with the other hotstring settings")
			helpers.assert_eq(#Filter.disabled_apps(), 2)
			Rows.disabled_apps(ctx)
			helpers.assert_eq(#picked.current, 2, "the picker lists the saved applications")
		end)
		package.loaded["apps.engine.picker"] = nil
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("macOS hotstrings: the personal-only applications row", function()
	helpers.it("(hotstrings-personal-only-apps-rows) the same picker writes its own list", function()
		local picked = nil
		package.loaded["apps.engine.picker"] = {
			build_menu = function(current, on_change) picked = { current = current, on_change = on_change } return {} end,
		}
		local ok, err = pcall(with_rows, function(Rows, Filter)
			local ctx = context(true)
			local I18n = require("core.i18n.engine.i18n")
			helpers.assert_eq(Rows.personal_only_apps(ctx)[1].label, I18n.get("menu.hotstrings.personal_only_apps"))
			helpers.assert_eq(picked.on_change({ "com.microsoft.VSCode" }), true)
			helpers.assert_eq(table.concat(ctx.state.hotstrings_personal_only_apps, ","), "com.microsoft.VSCode")
			Filter.publish({ personal_only_apps = ctx.state.hotstrings_personal_only_apps })
			helpers.assert_eq(Rows.personal_only_apps(ctx)[1].label,
				string.format(I18n.get("menu.hotstrings.personal_only_in_label"), 1, ""), "the caption counts them")
		end)
		package.loaded["apps.engine.picker"] = nil
		if not ok then error(err, 0) end
	end)
end)
