--- tests/unit/gestures/engine/engine/test_running_fallthrough.lua

--- ==============================================================================
--- MODULE: An Action Consumed by One Table Reaches No Other
--- DESCRIPTION:
--- A window, log or file action that failed, a system handler that succeeded
--- and a catalogue key the virtual keyboard cannot send answer once: nothing
--- falls through to the « Unknown action » line, no observer is told of a key
--- that never left, and the one reason is in the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local PATHS_PORT = "settings.engine.paths"
local DIRECTORY = "core.fs.engine.native_directory"
local WEBVIEW = "core.ui.ui.webview_manager"
local PATHS = { config = function(name) return "/cfg/" .. name end, home = function() return "/home/u" end }

--- A file-kind port answering one fixed verdict.
local function directory(kind, detail, code)
	return { target_kind = function() return kind, detail, code end }
end

--- Runs the action and fails when it went on to any other table.
--- @param world table
--- @param action string
local function consumed(world, action)
	helpers.assert_true(world.M.execute_action(action, "tap_3"), action)
	helpers.assert_eq(World.count(world, "warn", "Unknown action"), 0, action .. " was answered")
end

--- Runs a body while `name` cannot be loaded.
local function without_module(name, body)
	local loaded, preload = package.loaded[name], package.preload[name]
	package.loaded[name] = nil
	package.preload[name] = function() error("not installed", 0) end
	local ok, failure = pcall(body)
	package.preload[name], package.loaded[name] = preload, loaded
	if not ok then error(failure, 0) end
end

helpers.describe("running: a failed surface is still the answer", function()
	helpers.it("stops at the missing webview manager", function()
		World.run({ modules = { [WEBVIEW] = {} } }, function(world)
			consumed(world, "open_changelog")
			helpers.assert_eq(World.count(world, "error", "No webview manager"), 1)
		end)
	end)

	helpers.it("stops after a toggle, shortcut or not", function()
		local toggles = 0
		local modules = { [WEBVIEW] = { toggle = function() toggles = toggles + 1 end } }
		World.run({ modules = modules }, function(world)
			consumed(world, "open_changelog")
		end)
		World.run({ modules = modules, init = { window_shortcuts = { changelog = function(toggle) toggle() end } } },
			function(world) consumed(world, "open_changelog") end)
		helpers.assert_eq(toggles, 2)
	end)

	helpers.it("tells the log opener that its file was handed to the desktop", function()
		local answer
		World.run({ modules = { ["diagnostics.ui.log_openers"] = {
			open_logs_folder = function(open) answer = open("/logs") end } } }, function(world)
			consumed(world, "open_logs_folder")
			helpers.assert_eq(answer, true)
		end)
	end)

	helpers.it("stops when the paths cannot be loaded", function()
		World.run({}, function(world)
			without_module(PATHS_PORT, function() consumed(world, "open_config") end)
			helpers.assert_eq(World.count(world, "error", "Cannot resolve paths — 'open_config'"), 1)
			helpers.assert_eq(#world.executed, 0)
		end)
	end)

	for _, case in ipairs({
		{ "a path that resolves to nothing", { config = function() return "" end }, directory("file"),
			"'open_config' resolved to no path" },
		{ "a target that cannot be inspected", PATHS, directory(nil, "denied", "EACCES"), "Cannot inspect" },
		{ "a target that is no file", PATHS, directory("other"), "Cannot open 'open_config'" },
	}) do
		helpers.it("stops at " .. case[1], function()
			World.run({ late = { [PATHS_PORT] = case[2], [DIRECTORY] = case[3] } }, function(world)
				consumed(world, "open_config")
				helpers.assert_eq(World.count(world, "error", case[4]), 1)
				helpers.assert_eq(#world.executed, 0)
			end)
		end)
	end

	helpers.it("opens a missing folder path without calling it unreadable", function()
		World.run({ late = { [PATHS_PORT] = { config = function() return "/cfg/dir/" end },
			[DIRECTORY] = directory(nil, "no such file", "ENOENT") } }, function(world)
			consumed(world, "open_config")
			helpers.assert_eq(#world.executed, 1)
			helpers.assert_eq(World.count(world, "error", ""), 0)
			helpers.assert_eq(World.count(world, "warn", ""), 0)
		end)
	end)

	helpers.it("opens the driver's own entry script", function()
		World.run({ late = { [PATHS_PORT] = PATHS, [DIRECTORY] = directory("file") } }, function(world)
			consumed(world, "open_script_source")
			helpers.assert_eq(#world.executed, 1)
			local root = require("core.fs.engine.paths").driver_root()
			helpers.assert_contains(world.executed[1], "xdg-open '" .. root .. "/ergopti_hotstrings.lua'")
		end)
	end)
end)

helpers.describe("running: system handlers", function()
	helpers.it("says nothing of a handler that succeeded", function()
		World.run({}, function(world)
			local handlers = require("gestures.engine.system_actions").HANDLERS
			local name = next(handlers)
			local real, calls = handlers[name], 0
			handlers[name] = function() calls = calls + 1 end
			local ok, failure = pcall(consumed, world, name)
			handlers[name] = real
			if not ok then error(failure, 0) end
			helpers.assert_eq(calls, 1)
			World.assert_quiet(world)
		end)
	end)
end)

helpers.describe("running: keys that never left", function()
	helpers.it("tells no observer when the emitter was swapped out", function()
		World.run({}, function(world)
			local observed = 0
			world.M.set_effect_observer(function() observed = observed + 1 end)
			local action
			for _, name in ipairs(world.M.get_action_names()) do
				if world.M.emit_combo_for(name) then action = name break end
			end
			package.loaded["gestures.engine.combo_emitter"] = { press = function() return true end }
			world.M.execute_action(action, "tap_3")
			helpers.assert_eq(observed, 0)
			helpers.assert_eq(#world.pressed, 0)
			helpers.assert_eq(World.count(world, "error", "The gesture emitter is unavailable"), 1)
		end)
	end)

	helpers.it("records that it checks whether another producer may send the chord", function()
		World.run({}, function(world)
			world.press_result, world.fallback = false, true
			local combo = world.M.emit_combo_for("ctrl_a")
			world.M.execute_action("ctrl_a", "tap_3")
			helpers.assert_eq(World.count(world, "debug",
				"Checking pre-acquisition fallback admission for '" .. combo .. "' (X11 only)."), 1)
		end)
	end)

	for _, case in ipairs({
		{ "set_effect_observer", "the action effect observer must be a function or nil" },
		{ "set_click_observer", "the click observer must be a function or nil" },
	}) do
		helpers.it("blames the caller of " .. case[1] .. " for a wrong observer", function()
			World.run({}, function(world)
				local ok, failure = pcall(function() world.M[case[1]]("observer") end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(failure), case[2])
				helpers.assert_contains(tostring(failure), "test_running_fallthrough.lua")
			end)
		end)
	end
end)

helpers.describe("running: what the shell and the portal answer", function()
	helpers.it("reports the exit code, or the reason, of a command the shell refused", function()
		for _, case in ipairs({
			{ function() return nil, "exit", 7 end, "7" },
			{ function() error("fork refused", 0) end, "fork refused" },
		}) do
			World.run({}, function(world)
				helpers.assert_true(world.M.set_action_parameter("tap_3", "open_url", "https://example.com/"))
				os.execute = case[1]
				world.M.execute_action("open_url", "tap_3")
				helpers.assert_eq(World.count(world, "error",
					"The shell refused to start a background action command (" .. case[2] .. ")."), 1)
			end)
		end
	end)

	helpers.it("asks the desktop portal to let the user draw the region", function()
		World.run({}, function(world)
			local command = world.M.region_screenshot_command("'/tmp/step.png'")
			helpers.assert_contains(command, "ergopti-portal true ")
			helpers.assert_eq(command:find("ergopti-portal false", 1, true), nil)
		end)
	end)

	helpers.it("saves beside the daemon when no home folder can be resolved", function()
		local real = os.getenv
		os.getenv = function(name)
			if name == "XDG_PICTURES_DIR" then return nil end
			return real(name)
		end
		local ok, failure = pcall(World.run, {}, function(world)
			without_module(PATHS_PORT, function()
				world.M.execute_action("screenshot_fullscreen_save", "tap_3")
			end)
			helpers.assert_contains(world.background[1].command, "'./Pictures/ergopti_full_")
		end)
		os.getenv = real
		if not ok then error(failure, 0) end
	end)

	helpers.it("loads with a chord catalogue that declares no keys", function()
		local json = require("core.text.engine.json")
		local decode = json.decode
		json.decode = function(raw, ...)
			local data = decode(raw, ...)
			if type(data) == "table" and data.platforms and data.keys then data.keys = nil end
			return data
		end
		local ok, failure = pcall(World.run, {}, function(world)
			helpers.assert_eq(world.M.emit_combo_for("ctrl_a"), nil)
		end)
		json.decode = decode
		if not ok then error(failure, 0) end
	end)
end)
