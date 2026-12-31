--- tests/unit/menu/ui/controller/test_menu_init_mut_actions.lua

--- ==============================================================================
--- MODULE: Menu Controller Row Action Tests
--- DESCRIPTION:
--- The openers and the settings switches of the rows of the menu controller,
--- over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

--- Asserts that one coalesced refresh was asked for on a stale tree.
local function assert_refreshing(w, count)
	helpers.assert_eq(w.count("hs.timer.doAfter"), count or 1)
end





-- ==========================
-- ==========================
-- ======= 1/ Openers =======
-- ==========================
-- ==========================

local PAGES = {
	{ "open_hotstrings_editor", "hotstrings.ui.hotstring_editor", "open", "editor.open" },
	{ "open_metrics_typing", "metrics.ui.metrics_typing", "show", "typing.show" },
	{ "open_metrics_apps", "metrics.ui.metrics_apps", "show", "apps_time.show" },
	{ "open_personal_shortcuts", "shortcuts.engine.personal_shortcuts", "open", "personal.open" },
	{ "show_setup_wizard", "onboarding.ui", "run_from_menu", "wizard.run_from_menu" },
}

helpers.describe("menu controller openers", function()
	helpers.it("opens each file by its own path", function()
		World.with_actions(function(w, actions)
			for name, path in pairs({
				open_script_source = "/base/init.lua",
				open_personal_hotstrings = "/cfg/PersonalTomlPath",
				open_personal_info = "/cfg/PersonalInfoTomlPath",
				open_config = "/cfg/ConfigTomlPath",
			}) do
				w.clear()
				helpers.assert_eq(actions[name](), true, name)
				helpers.assert_eq(w.arguments("open"), { path })
			end
			w.on["open"] = "odd"
			helpers.assert_eq(actions.open_config(), false)
			w.on["open"] = function() error("no opener", 0) end
			helpers.assert_eq(actions.open_config(), false)
			w.on["open"] = function() error(true) end
			helpers.assert_eq(actions.open_config(), false, "a raised true opened nothing")
			helpers.assert_eq(w.lines("error"), { "File opener raised: no opener.", "File opener raised: true." })
		end)
	end)

	helpers.it("opens nothing for a path that is empty or unknown", function()
		World.with_actions(function(w, actions)
			for _, path in ipairs({ "", false, 5 }) do
				w.mods["settings.ui.menu.paths"].get = function() return path end
				helpers.assert_eq(actions.open_config(), false)
			end
			helpers.assert_eq(w.count("open"), 0)
		end)
	end)

	helpers.it("opens each log through the shared openers", function()
		World.with_actions(function(w, actions)
			for name, port in pairs({ open_logs = "open_logs_folder", open_logs_folder = "open_logs_folder",
				open_today_log = "open_today_log", open_error_log = "open_today_errors" }) do
				w.clear()
				w.on[port] = "opened"
				helpers.assert_eq(actions[name](), "opened", name)
				helpers.assert_eq(w.count(port), 1)
				helpers.assert_eq(w.last(port)[1]("/log"), true)
				helpers.assert_eq(w.arguments("open"), { "/log" })
			end
		end)
	end)

	helpers.it("opens the paths editor after the menu has closed", function()
		World.with_actions(function(w, actions)
			w.on["defer"] = "scheduled"
			for name, label in pairs({ open_paths = "menu.open_paths", open_paths_editor = "menu.open_paths_editor" }) do
				helpers.assert_eq(actions[name](), "scheduled")
				local call = w.last("defer")
				helpers.assert_eq({ call[1], call[3] }, { "sec ui.ui_handoff_ms", label })
				helpers.assert_true(call[2] == w.mods["settings.ui.menu.paths"].open_editor)
			end
		end)
	end)

	helpers.it("answers what the console and the cleanup answer", function()
		World.with_actions(function(w, actions)
			helpers.assert_eq(actions.open_console(), "console")
			helpers.assert_eq(actions.clean_unused_keys(), "cleaned")
			w.on["owner.reset_defaults"] = "reset"
			helpers.assert_eq(actions.factory_reset(), "reset")
		end)
	end)
end)

helpers.describe("menu controller page openers", function()
	for _, page in ipairs(PAGES) do
		helpers.it(page[1] .. " opens its page, whatever that page lacks", function()
			World.with_actions(function(w, actions)
				actions[page[1]]()
				helpers.assert_eq(w.count(page[4]), 1)
				if page[1] == "show_setup_wizard" then
					helpers.assert_eq(w.arguments(page[4]), { "/cfg/ConfigTomlPath" })
				end
				w.on[page[4]] = function() error("no page", 0) end
				actions[page[1]]()
				helpers.assert_eq(w.count(page[4]), 2)
				w.mods[page[2]][page[3]] = nil
				actions[page[1]]()
				-- A load error that looks like the module is still an error.
				w.break_module(page[2], { [page[3]] = w.port(page[4]) })
				actions[page[1]]()
				helpers.assert_eq(w.count(page[4]), 2)
			end)
		end)
	end
end)





-- ===========================
-- ===========================
-- ======= 2/ Switches =======
-- ===========================
-- ===========================

helpers.describe("menu controller switches", function()
	helpers.it("toggles start at login and redraws once it answers", function()
		World.with_actions(function(w, actions)
			helpers.assert_eq(actions.start_at_login(), "asked")
			local call = w.last("start_at_login")
			helpers.assert_eq(call[1], "toggle")
			w.clear()
			call[2]()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("uninstalls under the global fence", function()
		World.with_actions(function(w, actions)
			w.on["uninstall"] = "gone"
			helpers.assert_eq(actions.uninstall(), "gone")
			helpers.assert_eq(w.last("exclusive")[1], "Uninstall")
		end)
	end)

	helpers.it("stores a log level, then applies it and redraws", function()
		World.with_actions(function(w, actions)
			helpers.assert_eq(actions.set_log_level("DEBUG"), true)
			helpers.assert_eq(w.arguments("rewrite_configured"), { "script.log_level", "DEBUG" })
			helpers.assert_eq(w.arguments("Storage.set"), { "log_level", "DEBUG" })
			helpers.assert_eq(w.arguments("Logger.set_level"), { "DEBUG" })
			helpers.assert_eq(w.order("rewrite_configured", "Storage.set", "Logger.set_level"),
				{ "rewrite_configured", "Storage.set", "Logger.set_level" })
			helpers.assert_eq(w.lines("info"), { "Log level set to DEBUG." })
			helpers.assert_eq(w.lines("warn"), {})
			assert_refreshing(w)
		end)
	end)

	helpers.it("keeps the live log level when either store refuses it", function()
		World.with_actions(function(w, actions)
			w.on["rewrite_configured"] = false
			helpers.assert_eq(actions.set_log_level("DEBUG"), false)
			helpers.assert_eq(w.count("Storage.set"), 0)
			w.on["rewrite_configured"] = nil
			for _, answer in ipairs({ "odd", function() error("disk", 0) end, function() error(true) end }) do
				w.logs = {}
				w.on["Storage.set"] = answer
				helpers.assert_eq(actions.set_log_level("DEBUG"), false)
				helpers.assert_eq(w.lines("warn"),
					{ "Log level DEBUG was refused by settings; the live level was left unchanged." })
			end
			helpers.assert_eq(w.count("Logger.set_level"), 0)
			assert_refreshing(w, 0)
		end)
	end)

	helpers.it("stores a reading choice, pushes it to the open windows and redraws", function()
		World.with_actions(function(w)
			helpers.assert_eq(w.menu.set_reading_preference("reading.choice", "large"), true)
			helpers.assert_eq(w.arguments("reading.set"), { "large" })
			helpers.assert_eq(w.count("push_reading_preferences"), 1)
			helpers.assert_eq(w.lines("info"), { "Reading choice set to large." })
			assert_refreshing(w)
			w.clear()
			w.on["reading.set"] = false
			helpers.assert_eq(w.menu.set_reading_preference("reading.choice", "huge"), false)
			helpers.assert_eq(w.lines("error"), { "Reading choice huge could not be saved; it is unchanged." })
			helpers.assert_eq(w.count("push_reading_preferences"), 0)
		end)
	end)
end)

helpers.describe("menu controller switch refreshes", function()
	helpers.it("flips the quit confirmation and the Dock icon through their owners", function()
		World.with_actions(function(w, actions)
			helpers.assert_eq(actions.toggle_confirm_quit(), true)
			helpers.assert_eq(w.arguments("flip"),
				{ "core.lifecycle.engine.shutdown.quit_confirmation", "Quit confirmation" })
			assert_refreshing(w)
			helpers.assert_eq(w.count("refresh_dock_icon"), 0)
			w.refresh()
			w.clear()
			helpers.assert_eq(actions.toggle_dock_icon(), true)
			helpers.assert_eq(w.arguments("flip"), { "core.ui.engine.dock_icon", "Dock icon while a window is open" })
			helpers.assert_eq(w.count("refresh_dock_icon"), 1)
			assert_refreshing(w)
			w.refresh()
			w.clear()
			w.on["flip"] = false
			helpers.assert_eq(actions.toggle_confirm_quit(), false)
			helpers.assert_eq(actions.toggle_dock_icon(), false)
			helpers.assert_eq(w.count("refresh_dock_icon"), 0)
			assert_refreshing(w, 0)
		end)
	end)

	helpers.it("flips the error dialog to the other state", function()
		World.with_actions(function(w, actions)
			actions.toggle_error_dialog()
			helpers.assert_eq(w.arguments("error_dialog.set_enabled"), { false })
			assert_refreshing(w)
			w.refresh()
			w.clear()
			w.on["error_dialog.is_enabled"] = false
			w.on["error_dialog.set_enabled"] = false
			actions.toggle_error_dialog()
			helpers.assert_eq(w.arguments("error_dialog.set_enabled"), { true })
			assert_refreshing(w, 0)
		end)
	end)

	helpers.it("marks the tree stale with each switch and each automatic click change", function()
		World.with_actions(function(w, actions)
			local changes = {
				function() actions.set_log_level("INFO") end,
				function() w.menu.set_reading_preference("reading.choice", "large") end,
				function() actions.toggle_confirm_quit() end,
				function() actions.toggle_error_dialog() end,
			}
			for index, change in ipairs(changes) do
				w.menu.published_tree()
				w.clear()
				change()
				w.menu.published_tree()
				helpers.assert_eq(w.count("Builder.generate"), 1, "change " .. index .. " rebuilds the published tree")
			end
		end)
		World.run(function(w)
			w.prime()
			local changed = w.last("auto_click.on_change")[1]
			w.clear()
			changed()
			assert_refreshing(w)
			w.menu.published_tree()
			helpers.assert_eq(w.count("Builder.generate"), 1)
		end)
		World.run(function(w)
			w.prime()
			local changed = w.last("clipboard_history.on_usage")[1]
			w.clear()
			changed()
			assert_refreshing(w)
			w.menu.published_tree()
			helpers.assert_eq(w.count("Builder.generate"), 1, "the history's line of usage is redrawn")
		end)
	end)
end)

helpers.describe("menu controller early actions", function()
	helpers.it("answers an action or a change that comes before the menu is built", function()
		World.run(function(w)
			local early, changed = nil, false
			w.on["set_extras"] = function(actions)
				if early or not actions.factory_reset then return end
				early = {
					actions.set_log_level("INFO"), actions.set_reading_preference("reading.choice", "large"),
					actions.toggle_confirm_quit(), actions.reset_defaults(), actions.clear_to_system(),
				}
				actions.toggle_error_dialog()
				actions.start_at_login()
				w.last("start_at_login")[2]()
				early.finished = true
			end
			w.on["auto_click.on_change"] = function(change)
				change()
				changed = true
			end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(early, { true, true, true, false, false, finished = true })
			helpers.assert_eq(changed, true)
			helpers.assert_eq(w.count("hs.timer.doAfter"), 0)
		end)
	end)

	helpers.it("hands the same actions to the gestures again at each redraw", function()
		World.run(function(w)
			w.start()
			local actions = w.actions()
			w.clear()
			w.menu.refresh_icon()
			helpers.assert_eq(w.count("set_extras"), 0)
			helpers.assert_true(actions == w.built_actions(), "the rows and the gestures share one table")
		end)
	end)
end)
