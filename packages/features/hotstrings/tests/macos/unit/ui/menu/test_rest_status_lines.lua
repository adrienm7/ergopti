--- hotstrings/tests/macos/unit/ui/menu/test_rest_status_lines.lua

--- ==============================================================================
--- MODULE: Hotstring Menu Log Lines
--- DESCRIPTION:
--- A setting that was not saved or applied, an engine state that could not be
--- read and an entry outside the list are each told to the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local LEVELS = { "error", "warn", "info", "debug" }

--- Runs `body` and returns every line it logged as "level module text".
local function logged(body)
	local Logger = require("core.logger.engine.logger")
	local originals, lines = {}, {}
	for _, level in ipairs(LEVELS) do
		originals[level] = Logger[level]
		Logger[level] = function(module, format, ...)
			lines[#lines + 1] = level .. " " .. module .. " " .. string.format(format, ...)
		end
	end
	local ok, err = pcall(body)
	for level, original in pairs(originals) do Logger[level] = original end
	assert(ok, err)
	return table.concat(lines, "\n")
end

local function has(text, part) helpers.assert_true(text:find(part, 1, true) ~= nil, part .. " in: " .. text) end

local OWNED = { "hotstrings.ui.menu.language_rows", "hotstrings.engine.expander.language_filter", "apps.engine.picker" }

--- The language rows over a context whose save and publication answer `state`.
local function languages(body)
	helpers.with_fresh_modules(OWNED, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local state = { picker = nil, save = true, publish = true }
		package.loaded["apps.engine.picker"] = { build_menu = function(_, on_change)
			state.picker = on_change
			return {}
		end }
		local ctx = {
			state = { disabled_entries = {}, typed_languages = {}, typed_languages_apps = {} },
			hotfile_paths = {},
			save_prefs = function() return state.save end,
			updateMenu = function() end,
			keymap = { set_language_settings = function() return state.publish end },
		}
		local Language = require("hotstrings.ui.menu.language_rows")
		local Filter = require("hotstrings.engine.expander.language_filter")
		local ok, err = xpcall(body, debug.traceback, Language, ctx, state)
		Filter.publish({})
		if not ok then error(err, 0) end
	end)
end

local function choose(Language, ctx, state, chosen)
	Language.disabled_apps(ctx)
	return state.picker(chosen)
end

helpers.describe("language row log lines", function()
	helpers.it("says whether the setting was saved, applied or both", function()
		languages(function(Language, ctx, state)
			has(logged(function() choose(Language, ctx, state, { "com.a" }) end),
				"info hotstrings.language_rows hotstrings.hotstrings_disabled_apps updated.")
			state.publish = false
			has(logged(function() choose(Language, ctx, state, { "com.a" }) end), "saved but not applied")
			state.save = false
			has(logged(function() choose(Language, ctx, state, { "com.a" }) end), "was not saved")
		end)
	end)

	helpers.it("names an application it cannot list and an entry outside the list", function()
		languages(function(Language, ctx, state)
			has(logged(function() choose(Language, ctx, state, { { name = "Editor" } }) end),
				"cannot be listed: Editor.")
			has(logged(function() choose(Language, ctx, state, { 7 }) end), "cannot be listed: 7.")
			Language.disabled_entries(ctx)
			has(logged(function() Language.enable_entry("gone") end), "not in the list: gone.")
		end)
	end)

	helpers.it("says an unloaded group follows the list when it loads", function()
		languages(function(Language, ctx)
			require("hotstrings.engine.expander.language_filter").publish({ disabled_entries = { "g/s/x" } })
			Language.disabled_entries(ctx)
			has(logged(function() Language.enable_entry("g/s/x") end), "Group 'g' is not loaded")
		end)
	end)
end)

helpers.describe("title status log lines", function()
	helpers.it("reports an engine state that cannot be read", function()
		helpers.with_fresh_modules({ "keyboard.adapters.event_tap_gate", "hotstrings.ui.menu.status" }, function()
			helpers.load_with_stubs("core.logger.engine.logger")
			package.loaded["keyboard.adapters.event_tap_gate"] = { is_open = function() return true end }
			local Status = require("hotstrings.ui.menu.status")
			local function raises() error("unreadable", 0) end
			local text = logged(function()
				Status.conditions({ taps_down = raises, text_automation_state = raises }, false, 1)
			end)
			has(text, "event tap outage could not be read: unreadable")
			has(text, "text automation mode could not be read: unreadable")
		end)
	end)
end)

helpers.describe("programmable and typography log lines", function()
	helpers.it("reports preferences it still owes and a refused delay", function()
		helpers.with_fresh_modules({ "hotstrings.engine.dynamic", "hotstrings.ui.menu.programmatic_hotstrings" }, function()
			Desk.run(function(desk, ctx)
				package.loaded["hotstrings.engine.dynamic"] = {
					user_code_source_path = function() return "/x" end,
					user_code_problem = function() return nil end,
					user_code_scope_snapshot = function() return {} end,
					user_code_scope_adopt = function() return false end,
					user_code_scope_restore = function() return false end,
				}
				desk.keymap.add_group("dynamichotstrings", {})
				local menu = require("hotstrings.ui.menu.programmatic_hotstrings")
				local KEYS = "menu.hotstrings.user_code."
				local text = logged(function()
					local group = Rows.get(menu.build(ctx), KEYS .. "title").menu
					Rows.click(Rows.get(group, KEYS .. "title"))
				end)
				has(text, "retain failed compensation ownership")
				desk.answers[#desk.answers + 1] = { "nope" }
				text = logged(function()
					local group = Rows.get(menu.build(ctx), KEYS .. "title").menu
					Rows.click(Rows.get(group, "hs_config.label_delay"))
				end)
				has(text, "warn programmable_hotstrings Typed activation delay refused.")
			end)
		end)
	end)

	helpers.it("reports a typography setting not saved and rows it cannot draw", function()
		Desk.run(function(desk, ctx)
			local Manifest = require("menu.engine.manifest_menu")
			local Typography = require("hotstrings.ui.menu.typography_rows")
			desk.keymap.guard("set_typography_settings", function() return true end)
			desk.save_answer = false
			local text = logged(function()
				local rows = Typography.group(ctx, Manifest).items
				Rows.click(rows[1])
			end)
			has(text, "was not saved")
			text = logged(function()
				helpers.assert_nil(Typography.group(ctx, { build = Manifest.build,
					native_child_rows = function() return nil end }))
			end)
			has(text, "could not be converted")
		end)
	end)

	helpers.it("records what the counter counted", function()
		Desk.run(function(_, ctx)
			local Counter = require("hotstrings.ui.menu.counter")
			has(logged(function() Counter.count_all(ctx) end), "debug ")
			has(logged(function() Counter.count_all(ctx) end), "Counted: common=0")
		end)
	end)

	helpers.it("names the palette window in its own reports", function()
		helpers.with_fresh_modules({ "core.ui.ui.session_window", "hotstrings.ui.hotstring_palette" }, function()
			helpers.load_with_stubs("core.logger.engine.logger")
			local spec
			package.loaded["core.ui.ui.session_window"] = { new = function(given) spec = given return {} end }
			package.loaded["hotstrings.ui.hotstring_palette"] = nil
			require("hotstrings.ui.hotstring_palette")
			helpers.assert_eq(spec.name, "hotstring palette")
		end)
	end)
end)
