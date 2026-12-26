--- tests/unit/hotstrings/ui/menu/entries/test_entry_edges.lua

--- ==============================================================================
--- MODULE: Counts, Languages, Typography And Source Row Edges
--- DESCRIPTION:
--- Smaller behaviors of the hotstring menu entries: one-file packs, language
--- captions, a refused typography save and the programmable source rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local function count(ctx, layout_groups)
	helpers.load_with_stubs("core.logger.engine.logger")
	return require("hotstrings.ui.menu.counter").count_all(ctx, layout_groups or {})
end

local function registry(groups)
	return { get_sections = function(name) return groups[name] end }
end

helpers.describe("the counts of unusual catalogues", function()
	helpers.it("lists a pack of a single file", function()
		local Extensions = require("hotstrings.engine.extensions")
		local key = Extensions.category_key("p", "one")
		local result = count({ keymap = registry({ [key] = { { name = "a", count = 3 } } }),
			extension_packs = { { id = "p", name = "P", toml_files = { { stem = "one" } } } } })
		helpers.assert_eq({ result.ext, #result.ext_details }, { 3, 1 })
	end)

	helpers.it("counts a custom file once, among the personal ones", function()
		local result = count({ keymap = registry({ custom = { { name = "a", count = 5 } } }), hotfiles = { "custom" } })
		helpers.assert_eq({ result.common, result.personal, result.grand }, { 0, 5, 5 })
	end)

	helpers.it("has a total as soon as any one family has a count", function()
		local result = count({ keymap = registry({ rolls = { { name = "a", count = 2 } } }), hotfiles = { "rolls" } },
			{ rolls = true })
		helpers.assert_eq({ result.has_grand, result.has_common, result.has_personal }, { true, false, false })
	end)
end)

local OWNED = { "hotstrings.ui.menu.language_rows", "hotstrings.engine.expander.language_filter",
	"platform.focus.window_info", "apps.engine.picker" }

local function with_languages(body)
	helpers.with_fresh_modules(OWNED, function()
		Desk.run(function(desk, ctx)
			local asked = {}
			package.loaded["platform.focus.window_info"] = {
				frontmost_application = function() return { bundle_id = "com.editor" } end,
				frontmost_application_name = function() return "Editor" end,
			}
			package.loaded["apps.engine.picker"] = { build_menu = function(_, on_change) asked.pick = on_change return {} end }
			ctx.state.typed_languages, ctx.state.typed_languages_apps = {}, {}
			ctx.state.disabled_entries = { "french/accents/diner" }
			desk.keymap.set_language_settings = function(settings)
				require("hotstrings.engine.expander.language_filter").publish(settings)
				return true
			end
			desk.keymap.reload_toml = function() return true end
			desk.keymap.add_group("french", {})
			ctx.hotfile_paths = { french = "/virtual/french.toml" }
			local Filter = require("hotstrings.engine.expander.language_filter")
			local ok, err = xpcall(body, debug.traceback, ctx, require("hotstrings.ui.menu.language_rows"), Filter, asked, desk)
			Filter.publish({})
			if not ok then error(err, 0) end
		end)
	end)
end

helpers.describe("the language captions", function()
	helpers.it("name every language, the application and the chosen ones", function()
		with_languages(function(ctx, LanguageRows, Filter, _, desk)
			local Languages = require("hotstrings.engine.languages")
			local Locales = require("_generated.locale_table")
			desk.formats["menu.hotstrings.typed_languages_app"] = "In {1}"
			desk.formats["menu.hotstrings.typed_languages"] = "Also"
			Filter.publish({ typed_languages = { "de" } })
			local summary = LanguageRows.typed_languages(ctx)[1]
			helpers.assert_eq(summary.label, "Also: " .. Languages.name("de", Locales))
			local codes = require("hotstrings.engine.language_conflicts").LANGUAGES
			helpers.assert_eq(summary.items[1].label, Languages.label(codes[1], Locales))
			local app = summary.items[#summary.items]
			helpers.assert_true(app.label:find("In Editor", 1, true) == 1, app.label)
		end)
	end)

	helpers.it("turns a word off and back on from the rows", function()
		with_languages(function(ctx, LanguageRows, Filter)
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			local rows = LanguageRows.disabled_entries(ctx)
			helpers.assert_eq(#rows, 1, "the list of words that are off")
			helpers.assert_eq(rows[1].items[1].action(), true)
			helpers.assert_eq(ctx.state.disabled_entries, {})
			helpers.assert_eq(LanguageRows.disabled_entries(ctx), {})
		end)
	end)

	helpers.it("turns a listed word back on from the settings window", function()
		with_languages(function(ctx, LanguageRows, Filter)
			Filter.publish({ disabled_entries = ctx.state.disabled_entries })
			LanguageRows.disabled_entries(ctx)
			helpers.assert_eq(LanguageRows.enable_entry("french/accents/diner"), true)
			helpers.assert_eq(ctx.state.disabled_entries, {})
		end)
	end)

	helpers.it("keeps the list of applications limited to personal hotstrings apart", function()
		with_languages(function(ctx, LanguageRows, Filter, asked, desk)
			desk.formats["menu.hotstrings.personal_only_in_label"] = "Personal only in %d app%s"
			Filter.publish({})
			helpers.assert_eq(LanguageRows.personal_only_apps(ctx)[1].label, "menu.hotstrings.personal_only_apps")
			asked.pick({ { bundleID = "com.a" }, 7, { name = "Nameless" } })
			helpers.assert_eq(ctx.state.hotstrings_personal_only_apps, { "com.a" })
			Filter.publish({ personal_only_apps = { "com.a" } })
			helpers.assert_eq(LanguageRows.personal_only_apps(ctx)[1].label, "Personal only in 1 app")
		end)
	end)
end)

helpers.describe("a typography choice that cannot be saved", function()
	helpers.it("keeps the value the file holds", function()
		helpers.with_fresh_modules({ "hotstrings.ui.menu.typography_rows" }, function()
			Desk.run(function(desk, ctx)
				desk.save_answer = false
				local Typography = require("hotstrings.ui.menu.typography_rows")
				local Manifest = require("menu.engine.manifest_menu")
				local items = Typography.group(ctx, Manifest).items
				ctx.state.typography_active = "kept"
				helpers.assert_eq(Rows.click(items[1]), false)
				helpers.assert_eq(ctx.state.typography_active, "kept")
				local convert = Manifest.native_child_rows
				Manifest.native_child_rows = function() return nil end
				local group = Typography.group(ctx, Manifest)
				Manifest.native_child_rows = convert
				helpers.assert_eq(group, nil, "rows that cannot be converted leave the submenu out")
			end)
		end)
	end)
end)

local function with_source(body)
	helpers.with_fresh_modules({ "hotstrings.engine.dynamic", "hotstrings.ui.menu.programmatic_hotstrings",
		"core.process.adapters.shell_runner" }, function()
		Desk.run(function(desk, ctx)
			package.loaded["hotstrings.engine.dynamic"] = {
				user_code_source_path = function() return "/virtual/h.lua" end,
				user_code_problem = function() return nil end,
				user_code_scope_snapshot = function() return {} end,
				user_code_scope_adopt = function() return true end,
				user_code_scope_restore = function() return true end,
			}
			desk.keymap.add_group("dynamichotstrings", {})
			local Programmable = require("hotstrings.ui.menu.programmatic_hotstrings")
			body(desk, ctx, function() return Programmable.build(ctx) end)
		end)
	end)
end

local TITLE = "menu.hotstrings.user_code.title"

helpers.describe("the programmable source rows", function()
	helpers.it("report whether the editor opened", function()
		with_source(function(desk, _, menu)
			helpers.assert_eq(Rows.click(Rows.get(menu(), "menu.hotstrings.user_code.open_source")), true)
			desk.open_answer = false
			helpers.assert_eq(Rows.click(Rows.get(menu(), "menu.hotstrings.user_code.open_source")), false)
		end)
	end)

	helpers.it("tick the shipped choice until one is saved, then the saved one", function()
		with_source(function(_, ctx, menu)
			local Manifest = require("menu.engine.manifest_reader")
			local shipped = Manifest.default_for("hotstrings.dynamic.user_code.enabled")
			local function switch() return Rows.get(Rows.get(menu(), TITLE).menu, TITLE) end
			helpers.assert_eq(switch().checked, shipped)
			ctx.state.dynamichotstrings_user_code_enabled = not shipped
			helpers.assert_eq(switch().checked, not shipped)
		end)
	end)

	helpers.it("keep the old delay when the new one cannot be saved", function()
		with_source(function(desk, ctx, menu)
			ctx.state.dynamichotstrings_user_code_enabled = true
			ctx.state.dynamichotstrings_user_code_time_activation_seconds = 2
			desk.save_answer = false
			desk.answers = { { "3000" } }
			Rows.click(Rows.get(Rows.get(menu(), TITLE).menu, "hs_config.label_delay"))
			helpers.assert_eq(ctx.state.dynamichotstrings_user_code_time_activation_seconds, 2)
		end)
	end)
end)
