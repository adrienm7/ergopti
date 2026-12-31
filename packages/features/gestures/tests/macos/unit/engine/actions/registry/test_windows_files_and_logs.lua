--- tests/unit/gestures/engine/actions/registry/test_windows_files_and_logs.lua

--- ==============================================================================
--- MODULE: Actions that move a window, open a page, a file or a log, or capture
--- DESCRIPTION:
--- Each action must reach its own page, file, log or capture once, under the
--- parent that asked, give back the answer, and say so when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local eq = helpers.assert_eq

local PARENTS = { [Registry.GESTURE] = "gestures", [Registry.KEYBOARD] = "shortcut_bindings" }

helpers.describe("window placement", function()
	Registry.it("moves the focused window, and names the placement it refused", function(open)
		local placements = {
			snap_left = { { name = "move", unit = "left50" }, "Snap left" },
			snap_right = { { name = "move", unit = "right50" }, "Snap right" },
			maximize = { { name = "maximize" }, "Maximize" },
		}
		for action, expected in pairs(placements) do
			local world = open()
			eq(world.run(action), true)
			eq(world.calls.window_actions, { expected[1] })
			world.expect_quiet()
			world = open({ window_action_mode = "false" })
			eq(world.run(action), false)
			world.expect_line("error", expected[2])
		end
	end)

	Registry.it("runs the shared window actions too", function(open)
		local world = open()
		local minimized = 0
		world.calls.hs.window.focusedWindow().minimize = function() minimized = minimized + 1; return true end
		eq(world.run("minimize_window"), true)
		eq(minimized, 1)
	end)
end)

helpers.describe("window pages", function()
	Registry.it("toggles the page the menu opens", function(open)
		local world = open()
		local toggle = Registry.install_owner("core.ui.ui.window_toggle", { "press" })
		local pages = {
			open_metrics_typing = "metrics_typing", open_metrics_apps = "metrics_apps",
			open_hotstrings_editor = "hotstring_editor", open_paths_editor = "paths_editor",
			open_hotstrings_settings = "hotstrings_config_window", open_layout_manager = "layout_manager",
			open_typing_trainer = "typing_trainer", open_layer_editor = "studio_nav",
			open_keyboard_map = "keyboard_map", open_model_browser = "model_browser",
			open_changelog = "changelog", open_healthcheck = "healthcheck",
		}
		for action, page in pairs(pages) do
			eq(world.run(action), toggle.answers.press, action)
			eq(#toggle.calls, 1, action)
			eq(table.remove(toggle.calls)[1], page, action)
		end
		eq(world.actions.WINDOW_ACTIONS, pages, "the tray reads the same pages")
	end)
end)

helpers.describe("files and logs", function()
	local FILES = {
		open_script_source = { "/tmp/ergopti", "open script source" },
		open_personal_shortcuts = { "/fixture/config/personal_shortcuts.lua", "open personal shortcuts" },
		open_personal_hotstrings = { "/fixture/config/hotstrings/personal_hotstrings.toml", "open personal hotstrings" },
		open_personal_info = { "/fixture/config/personal_info.toml", "open personal info" },
		open_config = { "/fixture/config/config.toml", "open config" },
	}

	Registry.it("opens the user's own file under the asking parent", function(open)
		local world = open()
		for action, expected in pairs(FILES) do
			for binding, parent in pairs(PARENTS) do
				eq(world.run(action, binding), true, action)
				eq(#world.calls.open, 1, action)
				eq(table.remove(world.calls.open), { target = expected[1], label = expected[2], parent = parent })
			end
		end
		world.expect_quiet()
	end)

	Registry.it("opens nothing when the file has no path, and names it", function(open)
		for _, path in ipairs({ "", false }) do
			local world = open()
			package.loaded["settings.engine.paths"].get = function() return path or nil end
			for action, expected in pairs(FILES) do
				if action ~= "open_script_source" then
					eq(world.run(action), false, action)
					world.expect_line("error", expected[2])
				end
			end
			eq(world.calls.open, {})
		end
	end)

	Registry.it("opens each log through the menu's own opener", function(open)
		local world = open()
		local logs = Registry.install_owner("diagnostics.ui.log_openers",
			{ "open_logs_folder", "open_today_log", "open_today_errors" })
		for action, expected in pairs({
			open_logs_folder = { "open_logs_folder", "open logs folder" },
			open_today_log = { "open_today_log", "open today's log" },
			open_error_log = { "open_today_errors", "open error log" },
		}) do
			for binding, parent in pairs(PARENTS) do
				eq(world.run(action, binding), logs.answers[expected[1]], action)
				eq(#logs.calls, 1, action)
				local call = table.remove(logs.calls)
				eq(call.method, expected[1])
				eq(call[1]("/logs/today"), true, "the opener's own answer")
				eq(table.remove(world.calls.open), { target = "/logs/today", label = expected[2], parent = parent })
			end
		end
	end)
end)

helpers.describe("captures", function()
	local CAPTURES = {
		screenshot_window_clipboard = { "capture", { "-w" } },
		screenshot_region_clipboard = { "capture", { "-i" } },
		screenshot_fullscreen_clipboard = { "capture", {} },
		screenshot_window_save = { "save", { "-w" }, "win" },
		screenshot_region_save = { "save", { "-i" }, "reg" },
		screenshot_fullscreen_save = { "save", {}, "full" },
	}

	Registry.it("take the area named, to the clipboard or to its file", function(open)
		local world = open()
		local shots, answer, seen = package.loaded["shortcuts.engine.actions.screenshot_save"], {}, {}
		for _, method in ipairs({ "capture", "save" }) do
			shots[method] = function(...) seen[#seen + 1] = { method, ... }; return answer end
		end
		for action, expected in pairs(CAPTURES) do
			for binding, parent in pairs(PARENTS) do
				eq(world.run(action, binding), answer, action)
				local call = { table.unpack(expected) }
				call[#call + 1] = parent
				eq(seen, { call }, action)
				seen[1] = nil
			end
		end
	end)

	Registry.it("read a region as text", function(open)
		local world = open()
		local ocr = Registry.install_owner("shortcuts.engine.actions.ocr_capture", { "run" })
		eq(world.run("ocr_screenshot"), ocr.answers.run)
		eq(#ocr.calls, 1)
	end)
end)

helpers.describe("actions of the system and the browser", function()
	local URLS, APPS = "shortcuts.engine.bindings", "shortcuts.engine.actions.apps"

	Registry.it("open the configured ChatGPT page, and say which part is missing", function(open)
		local world = open()
		package.loaded[URLS] = { get_chatgpt_url = function() return "https://chat.example.test/" end }
		local apps = Registry.install_owner(APPS, { "open_chatgpt" })
		for binding, parent in pairs(PARENTS) do
			eq(world.run("open_chatgpt", binding), apps.answers.open_chatgpt)
			local call = table.remove(apps.calls)
			eq({ call[1], call[2] }, { "https://chat.example.test/", parent })
		end
		Registry.expect_refusals(world, "open_chatgpt", APPS, { answer = false, words = { "application owner" } })
		Registry.expect_refusals(world, "open_chatgpt", URLS, { answer = false, words = { "URL owner" } })
	end)

	Registry.it("switch the anti-sleep mode, or say it is unavailable", function(open)
		local world = open()
		local mode = Registry.install_owner("shortcuts.engine.actions.auto_click", { "toggle_mode" })
		eq(world.run("activity_simulation"), mode.answers.toggle_mode)
		eq(#mode.calls, 1)
		Registry.expect_refusals(world, "activity_simulation", "shortcuts.engine.actions.auto_click",
			{ answer = false, words = { "Keep-awake" }, skip = "is not a module" })
	end)

	Registry.it("open the Notification Center of the menu bar", function(open)
		local world = open()
		for binding, parent in pairs(PARENTS) do
			eq(world.run("notification_center", binding), true)
			local call = table.remove(world.calls.applescript)
			eq({ call.label, call.parent }, { "open notification center", parent })
			helpers.assert_contains(call.script, 'click menu bar item "Notification Center"')
		end
	end)

	Registry.it("open the hotstring palette", function(open)
		local world = open()
		local palette = Registry.install_owner("hotstrings.ui.hotstring_palette", { "open" })
		eq(world.run("hotstring_palette"), palette.answers.open)
		eq(#palette.calls, 1)
	end)

	Registry.it("open the emoji picker", function(open)
		local world = open()
		local picker = Registry.install_owner("keyboard.ui.emoji_picker", { "open" })
		eq(world.run("emoji_picker"), picker.answers.open)
		eq(#picker.calls, 1)
	end)
end)
