--- tests/unit/hotstrings/ui/menu/entries/test_languages.lua

--- ==============================================================================
--- MODULE: Hotstring Language Rows
--- DESCRIPTION:
--- The typed-languages, never-corrected-words and application rows: what a user
--- reads on them and what each click saves, publishes and reloads.
--- ==============================================================================

local helpers = require("tests.helpers")

local LANG = "menu.hotstrings."
local ENTRY = "french_autocorrection/accents/diner"
local OWNED = { "hotstrings.ui.menu.language_rows", "hotstrings.engine.expander.language_filter",
	"platform.focus.window_info", "apps.engine.picker" }

local function desk(front)
	local seen = { published = {}, reloaded = {}, updates = 0, saves = 0 }
	package.loaded["platform.focus.window_info"] = {
		frontmost_application = function() return front end,
		frontmost_application_name = function() return "Editor" end,
	}
	package.loaded["apps.engine.picker"] = {
		build_menu = function(_, on_change, empty) seen.picker, seen.empty = on_change, empty return {} end,
	}
	local ctx = {
		state = { typed_languages = {}, typed_languages_apps = {}, disabled_entries = { ENTRY },
			hotstrings_disabled_apps = { "com.one" } },
		save_prefs = function() seen.saves = seen.saves + 1 return seen.refuse_save ~= true end,
		keymap = {
			set_language_settings = function(settings)
				seen.published[#seen.published + 1] = settings
				require("hotstrings.engine.expander.language_filter").publish(settings)
				return seen.refuse_publish ~= true
			end,
			is_group_enabled = function() return seen.off ~= true end,
			reload_toml = function(group) seen.reloaded[#seen.reloaded + 1] = group return seen.refuse_reload ~= true end,
		},
		hotfile_paths = { french_autocorrection = "/virtual/a.toml" },
		updateMenu = function() seen.updates = seen.updates + 1 end,
	}
	return ctx, seen
end

local function run(front, body)
	helpers.with_fresh_modules(OWNED, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local ctx, seen = desk(front)
		local Rows = require("hotstrings.ui.menu.language_rows")
		local Filter = require("hotstrings.engine.expander.language_filter")
		local ok, err = xpcall(body, debug.traceback, Rows, ctx, seen, Filter)
		Filter.publish({})
		if not ok then error(err, 0) end
	end)
end

local EDITOR = { bundle_id = "com.editor" }

helpers.describe("the typed languages rows", function()
	helpers.it("add a language for every application and publish all settings", function()
		run(EDITOR, function(Rows, ctx, seen, Filter)
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			local summary = Rows.typed_languages(ctx)[1]
			local choice = summary.items[1]
			helpers.assert_eq(choice.checked, false)
			helpers.assert_eq(choice.action(), true)
			local languages = ctx.state.typed_languages
			helpers.assert_eq(#languages, 1)
			local published = seen.published[1]
			helpers.assert_eq(published.typed_languages, languages)
			helpers.assert_eq(published.typed_languages_apps, {})
			helpers.assert_eq(published.disabled_entries, { ENTRY })
			helpers.assert_eq(published.disabled_apps, { "com.one" })
			helpers.assert_eq({ seen.saves, seen.updates }, { 1, 1 })
		end)
	end)

	helpers.it("give the application in front its own list", function()
		run(EDITOR, function(Rows, ctx, seen)
			local items = Rows.typed_languages(ctx)[1].items
			local app = items[#items]
			helpers.assert_true(app.label ~= nil and app.items ~= nil, "the application has its submenu")
			helpers.assert_eq(app.items[2].action(), true)
			local apps = ctx.state.typed_languages_apps
			local stored = next(apps)
			helpers.assert_true(stored ~= nil and tostring(stored):find("com.editor", 1, true) ~= nil, "stored for that application")
			helpers.assert_eq(#apps[stored], 1)
			helpers.assert_eq(seen.published[1].typed_languages_apps, apps)
		end)
	end)

	helpers.it("name no application when none is in front", function()
		run(nil, function(Rows, ctx)
			local items = Rows.typed_languages(ctx)[1].items
			helpers.assert_eq(items[#items].items, nil, "only the languages are offered")
		end)
	end)

	helpers.it("keep the previous list when it cannot be saved or applied", function()
		run(EDITOR, function(Rows, ctx, seen)
			seen.refuse_save = true
			helpers.assert_eq(Rows.typed_languages(ctx)[1].items[1].action(), false)
			helpers.assert_eq(ctx.state.typed_languages, {})
			helpers.assert_eq(#seen.published, 0)
			seen.refuse_save, seen.refuse_publish = false, true
			helpers.assert_eq(Rows.typed_languages(ctx)[1].items[1].action(), false)
			helpers.assert_eq(seen.updates, 0)
		end)
	end)
end)

helpers.describe("turning a corrected word back on", function()
	local function enable(Rows, ctx, Filter)
		Filter.publish({ disabled_entries = ctx.state.disabled_entries })
		Rows.disabled_entries(ctx)
		return Rows.enable_entry(ENTRY)
	end

	helpers.it("needs no reload while its group is switched off", function()
		run(nil, function(Rows, ctx, seen, Filter)
			seen.off = true
			helpers.assert_eq(enable(Rows, ctx, Filter), true)
			helpers.assert_eq(#seen.reloaded, 0)
			helpers.assert_eq(seen.updates, 1)
		end)
	end)

	helpers.it("reports a group that could not be read again", function()
		run(nil, function(Rows, ctx, seen, Filter)
			seen.refuse_reload = true
			helpers.assert_eq(enable(Rows, ctx, Filter), false)
			helpers.assert_eq(seen.updates, 0)
		end)
	end)

	helpers.it("applies without any file list", function()
		run(nil, function(Rows, ctx, seen, Filter)
			ctx.hotfile_paths = nil
			helpers.assert_eq(enable(Rows, ctx, Filter), true)
			helpers.assert_eq(#seen.reloaded, 0)
		end)
	end)

	helpers.it("ignores a key the list does not hold, and refuses a window before the menu", function()
		run(nil, function(Rows, ctx, seen, Filter)
			local ok, err = pcall(Rows.enable_entry, ENTRY)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("never built", 1, true) ~= nil, tostring(err))
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			Rows.disabled_entries(ctx)
			for _, key in ipairs({ "a/b/c", 4, false }) do
				helpers.assert_eq(Rows.enable_entry(key), false, tostring(key))
			end
			helpers.assert_eq(seen.saves, 0)
		end)
	end)
end)

helpers.describe("the application list rows", function()
	helpers.it("caption the count, or that there is none", function()
		run(nil, function(Rows, ctx, seen, Filter)
			local I18n = require("core.i18n.engine.i18n")
			local get = I18n.get
			I18n.get = function(key)
				if key == "menu.metrics.disabled_in_label" then return "Off in %d app%s" end
				return get(key)
			end
			local ok, err = xpcall(function()
				Filter.publish({})
				helpers.assert_eq(Rows.disabled_apps(ctx)[1].label, LANG .. "disabled_apps")
				helpers.assert_eq(seen.empty, LANG .. "disabled_apps")
				Filter.publish({ disabled_apps = { "com.one" } })
				helpers.assert_eq(Rows.disabled_apps(ctx)[1].label, "Off in 1 app")
				Filter.publish({ disabled_apps = { "com.one", "com.two" } })
				helpers.assert_eq(Rows.disabled_apps(ctx)[1].label, "Off in 2 apps")
			end, debug.traceback)
			I18n.get = get
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("drop what has no identifier and repeat none", function()
		run(nil, function(Rows, ctx, seen)
			Rows.disabled_apps(ctx)
			seen.picker({ "", 7, { bundleID = "" }, { bundleID = 3 }, "com.a", { bundleID = "com.a" }, "com.b" })
			helpers.assert_eq(ctx.state.hotstrings_disabled_apps, { "com.a", "com.b" })
			seen.picker(nil)
			helpers.assert_eq(ctx.state.hotstrings_disabled_apps, {})
		end)
	end)
end)

helpers.describe("the words list of the settings window", function()
	helpers.it("lists every word that is off", function()
		run(nil, function(Rows, ctx, _, Filter)
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			local view = Rows.disabled_entries_view()
			helpers.assert_eq(view.title, LANG .. "disabled_entries")
			helpers.assert_eq(view.entries[1].key, ENTRY)
		end)
	end)
end)
