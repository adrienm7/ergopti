--- tests/unit/gestures/engine/engine/test_running_surfaces.lua

--- ==============================================================================
--- MODULE: Actions That Open the Driver's Windows, Logs and Files
--- DESCRIPTION:
--- A bound `open_*` action toggles its window, opens its log or reveals its
--- file, and answers with an error line when the window, path or file is
--- missing instead of doing nothing in silence.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

--- A webview manager that records toggles.
--- @param toggled table
--- @return table
local function webview(toggled)
	return {
		toggle = function(window, opener) toggled[#toggled + 1] = { window = window, opener = opener } end,
		open_app = function(name) return "app:" .. name end,
	}
end

--- Runs a case with a recording webview manager.
local function with_webview(options, body)
	local toggled = {}
	options.modules = options.modules or {}
	options.modules["core.ui.ui.webview_manager"] = options.modules["core.ui.ui.webview_manager"] or webview(toggled)
	World.run(options, function(world) body(world, toggled) end)
end

--- Paths that resolve under a fixed folder.
local PATHS = { config = function(name) return "/cfg/" .. name end, home = function() return "/home/u" end }

--- A file-kind port answering one fixed verdict.
local function directory(kind, detail, code)
	return { target_kind = function() return kind, detail, code end }
end

helpers.describe("running: the driver's windows", function()
	helpers.it("toggles the window of each open action once", function()
		with_webview({}, function(world, toggled)
			local expected = {
				open_metrics_typing = "metrics_typing", open_metrics_apps = "metrics_apps",
				open_hotstrings_editor = "hotstring_editor", open_paths_editor = "paths_editor",
				open_model_browser = "model_browser", open_changelog = "changelog",
				open_typing_trainer = "ergotype",
				open_hotstrings_settings = require("settings._generated.keys").COMMAND.HOTSTRINGS_CONFIG_WINDOW,
				open_layout_manager = require("settings._generated.keys").COMMAND.LAYOUT_MANAGER,
			}
			for action, window in pairs(expected) do
				local before = #toggled
				helpers.assert_true(world.M.execute_action(action, "tap_3"))
				helpers.assert_eq(#toggled, before + 1, action)
				helpers.assert_eq(toggled[#toggled].window, window, action)
			end
			helpers.assert_eq(#world.executed, 0, "a window is not a shell command")
			World.assert_quiet(world)
		end)
	end)

	helpers.it("hands the healthcheck, keyboard map and layout editor their own openers", function()
		local opened = {}
		with_webview({ modules = {
			["diagnostics.ui.healthcheck.bridge"] = { open = function() return "probes" end },
			["layouts.ui.layout_manager.bridge"] = {
				open_editor_window = function(manager, options)
					opened.manager, opened.nav = manager, options.nav
					return "editor"
				end,
			},
		} }, function(world, toggled)
			world.M.execute_action("open_healthcheck")
			helpers.assert_eq(toggled[1].opener(), "probes")
			world.M.execute_action("open_keyboard_map")
			helpers.assert_eq(toggled[2].opener(), "app:" .. toggled[2].window)
			world.M.execute_action("open_layer_editor")
			helpers.assert_eq(toggled[3].opener(), "editor")
			helpers.assert_eq(opened.nav, true, "the layer editor opens on the navigation layer")
			helpers.assert_eq(opened.manager, package.loaded["core.ui.ui.webview_manager"])
			World.assert_quiet(world)
		end)
	end)
end)

helpers.describe("running: windows that fail to open", function()
	helpers.it("says so when there is no webview manager", function()
		with_webview({ modules = { ["core.ui.ui.webview_manager"] = {} } }, function(world)
			helpers.assert_true(world.M.execute_action("open_changelog"), "the action was consumed")
			helpers.assert_eq(World.count(world, "error", "No webview manager"), 1)
		end)
	end)

	helpers.it("logs a window whose toggle raises", function()
		with_webview({ modules = { ["core.ui.ui.webview_manager"] = {
			toggle = function() error("gtk gone", 0) end } } }, function(world)
			world.M.execute_action("open_changelog")
			helpers.assert_eq(World.count(world, "error", "Toggling the 'changelog' window raised: gtk gone."), 1)
		end)
	end)

	helpers.it("lets a registered shortcut decide when to toggle", function()
		local toggles = {}
		local options = { init = { window_shortcuts = {
			changelog = function(toggle) toggles.pending = toggle end } } }
		with_webview(options, function(world, toggled)
			world.M.execute_action("open_changelog")
			helpers.assert_eq(#toggled, 0, "the shortcut has not asked for the toggle yet")
			toggles.pending()
			helpers.assert_eq(toggled[1].window, "changelog")
		end)
	end)

	helpers.it("toggles anyway, and says why, when the shortcut raises", function()
		local options = { init = { window_shortcuts = { changelog = function() error("bad page", 0) end } } }
		with_webview(options, function(world, toggled)
			world.M.execute_action("open_changelog")
			helpers.assert_eq(#toggled, 1)
			helpers.assert_eq(World.count(world, "error",
				"The shortcut of the 'changelog' window raised: bad page; toggling it."), 1)
		end)
	end)
end)

helpers.describe("running: logs and files", function()
	helpers.it("opens each log target with the desktop opener", function()
		local targets = { open_logs_folder = "/logs", open_today_log = "/logs/today.log" }
		local openers = {
			open_logs_folder = function(open) return open(targets.open_logs_folder) end,
			open_today_log = function(open) return open(targets.open_today_log) end,
			open_today_errors = function(open) return open("/logs/errors.log") end,
		}
		World.run({ modules = { ["diagnostics.ui.log_openers"] = openers } }, function(world)
			for action, target in pairs({ open_logs_folder = "/logs", open_today_log = "/logs/today.log",
				open_error_log = "/logs/errors.log" }) do
				local before = #world.executed
				world.M.execute_action(action)
				helpers.assert_eq(#world.executed, before + 1, action)
				helpers.assert_contains(world.executed[#world.executed], "xdg-open '" .. target .. "' 2>/dev/null &")
			end
			World.assert_quiet(world)
		end)
	end)

	helpers.it("reveals each personal file under the configuration folder", function()
		World.run({ late = {
			["settings.engine.paths"] = PATHS,
			["core.fs.engine.native_directory"] = directory("file"),
			["shortcuts.engine.personal_shortcuts"] = { path_for_editing = function() return "/cfg/mine.lua" end },
		} }, function(world)
			for action, file in pairs({ open_config = "/cfg/config.toml",
				open_personal_info = "/cfg/personal_info.toml",
				open_personal_hotstrings = "/cfg/personal_hotstrings.toml",
				open_personal_shortcuts = "/cfg/mine.lua" }) do
				local before = #world.executed
				world.M.execute_action(action)
				helpers.assert_eq(#world.executed, before + 1, action)
				helpers.assert_contains(world.executed[#world.executed], "xdg-open '" .. file .. "'")
			end
			World.assert_quiet(world)
		end)
	end)

	helpers.it("opens a directory, and warns about a file that does not exist yet", function()
		local verdict = { "directory" }
		World.run({ late = { ["settings.engine.paths"] = PATHS,
			["core.fs.engine.native_directory"] = {
				target_kind = function() return verdict[1], verdict[2], verdict[3] end } } }, function(world)
			world.M.execute_action("open_config")
			helpers.assert_eq(#world.executed, 1)
			helpers.assert_eq(World.count(world, "warn", "does not exist yet"), 0)
			verdict = { nil, "no such file", "ENOENT" }
			world.M.execute_action("open_config")
			helpers.assert_eq(#world.executed, 2, "xdg-open is still asked")
			helpers.assert_eq(World.count(world, "warn",
				"'open_config' points at '/cfg/config.toml', which does not exist yet."), 1)
		end)
	end)
end)

helpers.describe("running: targets that cannot be opened", function()
	helpers.it("refuses a target it cannot inspect or that is not a file", function()
		for _, case in ipairs({
			{ { nil, "permission denied", "EACCES" }, "Cannot inspect 'open_config': permission denied." },
			{ { nil, nil, "EIO" }, "Cannot inspect 'open_config': EIO." },
			{ { "other" }, "Cannot open 'open_config': the target is not a regular file or directory." },
		}) do
			World.run({ late = { ["settings.engine.paths"] = PATHS,
				["core.fs.engine.native_directory"] = directory(case[1][1], case[1][2], case[1][3]) } }, function(world)
				helpers.assert_true(world.M.execute_action("open_config"))
				helpers.assert_eq(#world.executed, 0, case[2])
				helpers.assert_eq(World.count(world, "error", case[2]), 1)
			end)
		end
	end)

	helpers.it("warns on a missing target only when it is not a folder path", function()
		local paths = { config = function() return "/cfg/dir/" end }
		World.run({ late = { ["settings.engine.paths"] = paths,
			["core.fs.engine.native_directory"] = directory(nil, "x", "ENOENT") } }, function(world)
			world.M.execute_action("open_config")
			helpers.assert_eq(World.count(world, "warn", "does not exist yet"), 0)
		end)
	end)

	helpers.it("names a resolver that answers no path", function()
		for _, config in ipairs({ function() return "" end, function() return nil end,
			function() error("boom") end }) do
			World.run({ late = { ["settings.engine.paths"] = { config = config } } }, function(world)
				helpers.assert_true(world.M.execute_action("open_config"))
				helpers.assert_eq(#world.executed, 0)
				helpers.assert_eq(World.count(world, "error", "'open_config' resolved to no path"), 1)
			end)
		end
	end)

	helpers.it("names the action whose paths cannot be resolved", function()
		World.run({}, function(world)
			package.loaded["settings.engine.paths"] = nil
			local real = package.preload["settings.engine.paths"]
			package.preload["settings.engine.paths"] = function() error("no paths") end
			local ok = pcall(world.M.execute_action, "open_config")
			package.preload["settings.engine.paths"] = real
			helpers.assert_true(ok)
			helpers.assert_eq(World.count(world, "error", "Cannot resolve paths — 'open_config' has nothing"), 1)
			helpers.assert_eq(#world.executed, 0)
		end)
	end)
end)
