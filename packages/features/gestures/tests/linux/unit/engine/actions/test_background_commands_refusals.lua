--- tests/unit/gestures/engine/actions/test_background_commands_refusals.lua

--- ==============================================================================
--- MODULE: Observed background commands that cannot be started or watched
--- DESCRIPTION:
--- A missing result folder, a shell that refuses to start or a missing
--- collector timer is logged with the action's name, the deferred collector
--- keeps watching until every command has reported, and only the failures and
--- at most 300 bytes of their error line reach the log.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs a case with its own result folder, timer and error log.
--- @param case function fn(world)
--- @return function
local function in_world(case)
	return function()
		local uv = require("luv")
		local saved_env = os.getenv("XDG_RUNTIME_DIR")
		local saved_loop = package.loaded["core.events.loop"]
		local execute, getenv = os.execute, os.getenv
		local cached = package.loaded["gestures.engine.background_commands"]
		local root = assert(uv.fs_mkdtemp((getenv("TMPDIR") or "/tmp") .. "/ergopti-refusals-XXXXXX"))
		uv.os_setenv("XDG_RUNTIME_DIR", root)
		local world = { root = root, errors = {}, timers = {}, arms = true }
		package.loaded["core.events.loop"] = { defer = function(callback, ms)
			world.timers[#world.timers + 1] = { callback = callback, ms = ms }
			return world.arms
		end }
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, format, ...)
			world.tag = tag
			world.errors[#world.errors + 1] = string.format(format, ...)
		end
		local ok, err = pcall(function()
			world.runner = helpers.load_module_with_dependency("gestures.engine.background_commands",
				"core.logger.engine.shim", logger)
			case(world)
		end)
		os.execute, os.getenv = execute, getenv
		if saved_env then uv.os_setenv("XDG_RUNTIME_DIR", saved_env) else uv.os_unsetenv("XDG_RUNTIME_DIR") end
		package.loaded["core.events.loop"] = saved_loop
		package.loaded["gestures.engine.background_commands"] = cached
		os.execute("/bin/rm -rf '" .. root .. "'")
		if not ok then error(err, 0) end
	end
end

--- Waits for the real child processes, then collects through the timer.
--- @param world table
local function run_timer(world)
	local uv = require("luv")
	local timer = table.remove(world.timers, 1)
	timer.callback()
	uv.sleep(20)
end

--- @param world table
--- @return string The private folder of the results.
local function actions_folder(world)
	return world.root .. "/" .. require("core.fs._generated.app_dirs").linux.folder_name .. "/actions"
end

--- @param world table
local function drain(world)
	local uv = require("luv")
	local deadline = uv.hrtime() + 60e9
	while world.runner.pending_count() > 0 and uv.hrtime() < deadline do run_timer(world) end
	helpers.assert_eq(world.runner.pending_count(), 0)
end

helpers.describe("Background command refusals", function()
	helpers.it("requires a command and a label", in_world(function(world)
		for _, call in ipairs({ { "", "a" }, { 1, "a" }, { "true", "" }, { "true", 2 } }) do
			local ok, message = pcall(world.runner.run, call[1], call[2])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(message), "background command needs")
		end
		helpers.assert_eq(world.runner.pending_count(), 0)
	end))

	helpers.it("reports a result folder that cannot be made", in_world(function(world)
		local uv = require("luv")
		uv.os_setenv("XDG_RUNTIME_DIR", world.root .. "/missing/deeper")
		helpers.assert_eq(world.runner.run("true", "mute"), false)
		helpers.assert_contains(world.errors[1], "'mute' was not started: no private result folder")
		helpers.assert_contains(world.errors[1], "ENOENT")
		helpers.assert_eq(world.runner.pending_count(), 0)
	end))

	helpers.it("uses ~/.cache without a runtime folder and says when there is none", in_world(function(world)
		local uv = require("luv")
		uv.os_setenv("XDG_RUNTIME_DIR", "")
		local paths = require("settings.engine.paths")
		local home = paths.account_home
		paths.account_home = function() return nil end
		local refused = world.runner.run("true", "mute")
		paths.account_home = function() return world.root end
		local started = world.runner.run("true", "mute")
		paths.account_home = home
		helpers.assert_eq(refused, false)
		helpers.assert_contains(world.errors[1], "neither XDG_RUNTIME_DIR nor an absolute HOME is set")
		helpers.assert_eq(started, true)
		local folder = require("core.fs._generated.app_dirs").linux.folder_name
		local stat = assert(uv.fs_stat(world.root .. "/.cache/" .. folder .. "/actions"))
		helpers.assert_eq(stat.mode % 512, 448, "the folder is private")
		drain(world)
	end))

	helpers.it("logs a shell that refuses to start, or raises", in_world(function(world)
		os.execute = function() return nil, "exit", 126 end
		helpers.assert_eq(world.runner.run("true", "mute"), false)
		os.execute = function() error("no shell") end
		helpers.assert_eq(world.runner.run("true", "mute"), false)
		os.execute = function() return 32512 end
		helpers.assert_eq(world.runner.run("true", "mute"), false)
		helpers.assert_contains(world.errors[1], "refused to start the background command of 'mute' (126).")
		helpers.assert_contains(world.errors[2], "no shell")
		helpers.assert_contains(world.errors[3], "(32512).")
		helpers.assert_eq(world.runner.pending_count(), 0)
		os.execute = function() return true end
		helpers.assert_eq(world.runner.run("true", "mute"), true)
		os.execute = function() return 0 end
		helpers.assert_eq(world.runner.run("true", "mute"), true)
		helpers.assert_eq(world.runner.pending_count(), 2)
	end))

	helpers.it("logs a command whose result can never be collected", in_world(function(world)
		world.arms = false
		helpers.assert_eq(world.runner.run("true", "mute"), true)
		helpers.assert_contains(world.errors[1], "'mute' cannot be observed: no collector timer.")
	end))

end)

helpers.describe("Background command results", function()
	helpers.it("arms one timer at a time and again while commands still run", in_world(function(world)
		world.runner.run("true", "one")
		world.runner.run("/bin/sleep 0.3", "two")
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(world.timers[1].ms, 1000)
		run_timer(world)
		helpers.assert_eq(#world.timers, 1, "still running: watched again")
		drain(world)
		helpers.assert_eq(#world.timers, 0, "nothing left to watch")
		world.runner.run("true", "three")
		helpers.assert_eq(#world.timers, 1)
		drain(world)
		helpers.assert_eq(#world.errors, 0)
	end))

	helpers.it("logs only the first error line, 300 bytes at most, and removes the receipts", in_world(function(world)
		world.runner.run("printf '\\n\\n  " .. string.rep("e", 400) .. "\\nsecond' >&2; exit 2", "long")
		drain(world)
		helpers.assert_eq(world.errors, {
			"The background command of 'long' failed (exit 2): " .. string.rep("e", 296) .. ".",
		})
		local scan = require("luv").fs_scandir(actions_folder(world))
		helpers.assert_eq(require("luv").fs_scandir_next(scan), nil, "no receipt is left behind")
	end))

	helpers.it("logs a silent failure without detail, and a withheld one with its size", in_world(function(world)
		world.runner.run("exit 5", "quiet")
		drain(world)
		world.runner.run("printf abc >&2; exit 6", "private", true)
		drain(world)
		helpers.assert_eq(world.errors, {
			"The background command of 'quiet' failed (exit 5).",
			"The background command of 'private' failed (exit 6) (stderr withheld, 3 byte(s)).",
		})
	end))
end)

helpers.describe("Background command receipts", function()
	helpers.it("names the module in the log", in_world(function(world)
		world.arms = false
		world.runner.run("true", "mute")
		helpers.assert_eq(world.tag, "gestures.engine.background_commands")
		drain(world)
	end))

	helpers.it("keeps the receipts of a running command in the private folder", in_world(function(world)
		world.runner.run("/bin/sleep 0.3; exit 1", "slow")
		local uv = require("luv")
		local deadline, name = uv.hrtime() + 60e9, nil
		while not name and uv.hrtime() < deadline do
			name = uv.fs_scandir_next(uv.fs_scandir(actions_folder(world)))
			if not name then uv.sleep(10) end
		end
		helpers.assert_contains(tostring(name), ".err")
		drain(world)
	end))

	helpers.it("keeps the folder of its first command for the whole session", in_world(function(world)
		helpers.assert_eq(world.runner.run("true", "one"), true)
		require("luv").os_setenv("XDG_RUNTIME_DIR", world.root .. "/missing/deeper")
		helpers.assert_eq(world.runner.run("true", "two"), true)
		drain(world)
		helpers.assert_eq(#world.errors, 0)
	end))

	helpers.it("reports a failure whose error file is gone without inventing a detail", in_world(function(world)
		world.runner.run("/bin/rm -f '" .. actions_folder(world) .. "'/*.err; exit 1", "gone")
		drain(world)
		helpers.assert_eq(world.errors, { "The background command of 'gone' failed (exit 1)." })
	end))

	helpers.it("closes every receipt it reads", in_world(function(world)
		local function open_files()
			local scan, count = require("luv").fs_scandir("/proc/self/fd"), 0
			while require("luv").fs_scandir_next(scan) do count = count + 1 end
			return count
		end
		for _ = 1, 5 do world.runner.run("exit 1", "many") end
		require("luv").sleep(200)
		collectgarbage("collect")
		collectgarbage("stop")
		local before = open_files()
		local ok, err = pcall(drain, world)
		local after = open_files()
		collectgarbage("restart")
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(after, before)
	end))
end)
