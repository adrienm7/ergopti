--- tests/unit/onboarding/test_menu_start_at_login_mutation.lua

--- ==============================================================================
--- MODULE: Login Startup Menu Contract Tests
--- DESCRIPTION:
--- Pins the exact helper command of each installation kind, how every helper
--- answer reads, each log with its repetition rule, the background reads and
--- the toggle outcomes, without running a real helper.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")
local Shell = require("core.process.adapters.shell_runner")
local Timings = require("core.timing.engine.timings")

local SUBJECT = "onboarding.ui.menu_start_at_login"

--- Runs a body with a fresh menu, a recording logger and stand-in modules.
--- @param modules table name -> stand-in, installed for the whole body.
--- @param body function Receives the menu and the log lines.
local function with_menu(modules, body)
	local log = {}
	local recorder = setmetatable({}, { __index = function(_, variant)
		return function(owner, message, ...)
			assert(owner == "onboarding.ui.menu_start_at_login", "unexpected log owner " .. tostring(owner))
			log[#log + 1] = variant .. "|" .. string.format(message, ...)
		end
	end })
	local all = { ["updater.engine.installer"] = { resolve = function() return nil end },
		["core.logger.engine.shim"] = recorder }
	for name, value in pairs(modules) do all[name] = value end
	local previous = { [SUBJECT] = { package.loaded[SUBJECT] } }
	for name, value in pairs(all) do
		previous[name] = { package.loaded[name] }
		package.loaded[name] = value
	end
	package.loaded[SUBJECT] = nil
	local root, exec, async = Paths.driver_root, Shell.exec_checked, Shell.run_async
	Paths.driver_root = function() return "/opt/driver dir" end
	local ok, detail = xpcall(function() body(require(SUBJECT), log) end, debug.traceback)
	Paths.driver_root, Shell.exec_checked, Shell.run_async = root, exec, async
	for name, saved in pairs(previous) do package.loaded[name] = saved[1] end
	if not ok then error(detail, 0) end
end

local function answering(ok, output, err)
	return function() return ok, output, err end
end

local function command(action)
	return "/bin/bash " .. Shell.quote("/opt/driver dir/install/start_at_login.sh") .. " " .. action
end

--- A helper whose entry is on or off, recording each command.
local function entry(enabled)
	local commands = {}
	local function run(line)
		commands[#commands + 1] = line
		if line:match(" status$") then return true, enabled and "enabled\n" or "disabled\n" end
		enabled = line:match(" enable$") ~= nil
		return true, ""
	end
	return run, commands
end

--- Holds each asynchronous read until the test answers it.
local function held()
	local pending = {}
	Shell.run_async = function(executable, args, options, callback)
		pending[#pending + 1] = { executable = executable, args = args, options = options, answer = callback }
		return {}
	end
	return pending
end

local function command_cases()
	helpers.it("runs the installed helper through bash, by default on the checked shell", function()
		with_menu({}, function(menu)
			local run, commands = entry(true)
			menu.enabled(run)
			helpers.assert_eq(commands, { command("status") })
			local seen
			Shell.exec_checked = function(line) seen = line; return true, "enabled\n" end
			helpers.assert_eq(menu.enabled(), true)
			helpers.assert_eq(seen, command("status"))
		end)
	end)

	helpers.it("prefixes the AppImage's file and directory, and nothing for other origins", function()
		local context, source
		local installer = { resolve = function(path) source = path; return context end }
		with_menu({ ["updater.engine.installer"] = installer }, function(menu, log)
			local function sent()
				local run, commands = entry(true)
				menu.enabled(run)
				return commands[1]
			end
			context = { kind = "appimage", appimage = "/apps/E d.AppImage", appdir = "/tmp/.mount_x" }
			helpers.assert_eq(sent(), "ERGOPTI_APPIMAGE_FILE=" .. Shell.quote("/apps/E d.AppImage")
				.. " ERGOPTI_APPIMAGE_DIR=" .. Shell.quote("/tmp/.mount_x") .. " " .. command("status"))
			helpers.assert_eq(source, "/opt/driver dir/updater/engine/manager.lua")
			for _, other in ipairs({ { kind = "package", appimage = "/x", appdir = "/y" }, "appimage" }) do
				context = other
				helpers.assert_eq(sent(), command("status"))
			end
			context = nil
			helpers.assert_eq(sent(), command("status"))
			helpers.assert_eq(log, {})
			context = { kind = "appimage", launcher_refusal = "moved" }
			helpers.assert_eq(sent(), command("status"))
			helpers.assert_eq(log, { "warn|This AppImage names no file a login entry could start: moved." })
		end)
	end)
end

helpers.describe("login startup helper command", command_cases)

local function answer_cases()
	helpers.it("reads each helper answer as a state and a command ownership", function()
		with_menu({}, function(menu)
			local cases = {
				{ { true, "enabled\n" }, { enabled = true, command_available = true } },
				{ { true, "enabled  \n\n" }, { enabled = true, command_available = true } },
				{ { true, "disabled\n" }, { enabled = false, command_available = true } },
				{ { true, "stale\n" }, { enabled = false, command_available = true } },
				{ { true, "other\n" }, { command_available = false } },
				{ { true, "unknown\n" }, {} },
				{ { true, " enabled\n" }, {} },
				{ { true, "enabled now\n" }, {} },
				{ { true, 7 }, {} },
				{ { false, "enabled\n" }, {} },
				{ { "", "" }, {} },
			}
			for index, case in ipairs(cases) do
				local run = answering(case[1][1], case[1][2])
				helpers.assert_eq(menu.snapshot(run), case[2], "case " .. index)
				helpers.assert_eq(menu.enabled(run), case[2].enabled, "case " .. index)
				helpers.assert_eq(menu.command_available(run), case[2].command_available, "case " .. index)
			end
		end)
	end)

	helpers.it("logs each new failure once and re-arms after a readable answer", function()
		with_menu({}, function(menu, log)
			local stale = "warn|The login startup entry names a launcher that no longer exists: "
				.. "nothing starts at login until startup is enabled again."
			local function failed(detail) return "warn|Startup state could not be read: " .. detail .. "." end
			local function read(ok, output, err)
				for index = #log, 1, -1 do log[index] = nil end
				menu.enabled(answering(ok, output, err))
				return log
			end
			helpers.assert_eq(read(true, "stale\n"), { stale })
			helpers.assert_eq(read(true, "stale\n"), {})
			helpers.assert_eq(read(false, "", "status 3"), { failed("status 3") })
			helpers.assert_eq(read(false, "", "status 3"), {})
			helpers.assert_eq(read(false, "", "status 4"), { failed("status 4") })
			helpers.assert_eq(read(false, ""), { failed("query failed") })
			helpers.assert_eq(read(true, "maybe\n"), { failed("unexpected answer") })
			for _, readable in ipairs({ "enabled", "disabled", "other" }) do
				helpers.assert_eq(read(true, readable .. "\n"), {})
				helpers.assert_eq(read(true, "maybe\n"), { failed("unexpected answer") }, readable)
			end
			helpers.assert_eq(read(true, "stale\n"), { stale })
		end)
	end)
end

helpers.describe("login startup answers", answer_cases)

local function background_cases()
	helpers.it("asks the status through sh with the registry's deadline", function()
		with_menu({}, function(menu)
			local pending = held()
			menu.watch(function() end)
			helpers.assert_eq(#pending, 1)
			helpers.assert_eq({ pending[1].executable, pending[1].args, pending[1].options }, { "/bin/sh",
				{ "-c", command("status") },
				{ timeout_ms = Timings.ms("adapters", "start_at_login_status_timeout_ms") } })
		end)
	end)

	helpers.it("takes one listener, which must be callable", function()
		with_menu({}, function(menu)
			local pending = held()
			local refusal = "the login startup state has one menu listener"
			local ok, detail = pcall(menu.watch, "not a function")
			helpers.assert_eq(tostring(detail):sub(-#refusal), refusal)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), refusal)
			helpers.assert_eq(#pending, 0)
			menu.watch(function() end)
			ok, detail = pcall(menu.watch, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), refusal)
		end)
	end)

	helpers.it("answers from memory and redraws only for a changed successful answer", function()
		with_menu({}, function(menu, log)
			local pending = held()
			local redraws = 0
			menu.watch(function() redraws = redraws + 1 end)
			pending[1].answer({ ok = true, stdout = "disabled\n" })
			helpers.assert_eq(redraws, 1)
			helpers.assert_eq(menu.snapshot(), { enabled = false, command_available = true })
			pending[2].answer({ ok = true, stdout = "disabled\n" })
			helpers.assert_eq(redraws, 1)
			menu.snapshot()
			pending[3].answer({ ok = "yes", stdout = "enabled\n", error = "odd" })
			helpers.assert_eq(redraws, 2)
			helpers.assert_eq(log, { "warn|Startup state could not be read: odd." })
			helpers.assert_eq(menu.snapshot(), {})
		end)
	end)

	helpers.it("redraws nothing when the first read learns nothing", function()
		with_menu({}, function(menu)
			local pending = held()
			local redraws = 0
			menu.watch(function() redraws = redraws + 1 end)
			pending[1].answer({ ok = false, error = "timeout" })
			helpers.assert_eq(redraws, 0)
		end)
	end)

	helpers.it("keeps one read in flight and drops it once a click has read", function()
		with_menu({}, function(menu)
			local pending = held()
			local redraws = 0
			menu.watch(function() redraws = redraws + 1 end)
			menu.snapshot()
			helpers.assert_eq(#pending, 1)
			helpers.assert_eq(menu.enabled(answering(true, "enabled\n")), true)
			pending[1].answer({ ok = true, stdout = "disabled\n" })
			helpers.assert_eq(redraws, 0)
			helpers.assert_eq(menu.snapshot(), { enabled = true, command_available = true })
			helpers.assert_eq(#pending, 2)
		end)
	end)
end

helpers.describe("login startup background reads", background_cases)

local function flight_cases()
	helpers.it("reads synchronously for a caller's own runner even when watched", function()
		with_menu({}, function(menu)
			local pending = held()
			menu.watch(function() end)
			local run, commands = entry(true)
			helpers.assert_eq(menu.snapshot(run), { enabled = true, command_available = true })
			helpers.assert_eq(commands, { command("status") })
			helpers.assert_eq(#pending, 1)
		end)
	end)

	helpers.it("settles a refused spawn once and can read again", function()
		with_menu({}, function(menu, log)
			local spawns = 0
			Shell.run_async = function() spawns = spawns + 1; return nil, "no libuv " .. spawns end
			menu.watch(function() end)
			menu.snapshot()
			helpers.assert_eq(spawns, 2)
			helpers.assert_eq(log, { "warn|Startup state could not be read: no libuv 1.",
				"warn|Startup state could not be read: no libuv 2." })
		end)
		with_menu({}, function(menu, log)
			local redraws = 0
			Shell.run_async = function(_, _, _, callback)
				callback({ ok = true, stdout = "enabled\n" })
				return nil, "late refusal"
			end
			menu.watch(function() redraws = redraws + 1 end)
			helpers.assert_eq(redraws, 1)
			helpers.assert_eq(log, {}, "an answered read is not refused a second time")
		end)
	end)
end

helpers.describe("login startup reads in flight", flight_cases)

local function toggle_cases()
	helpers.it("disables or enables, confirms, logs and tells the new state", function()
		with_menu({}, function(menu, log)
			for _, before in ipairs({ true, false }) do
				for index = #log, 1, -1 do log[index] = nil end
				local run, commands = entry(before)
				local told = {}
				local action = before and "disable" or "enable"
				helpers.assert_eq(menu.toggle(run, function(state) told[#told + 1] = state end), true)
				helpers.assert_eq(commands, { command("status"), command(action), command("status") })
				helpers.assert_eq(told, { not before })
				helpers.assert_eq(log, { "info|Startup " .. action .. "d." })
			end
		end)
	end)

	helpers.it("names why nothing changed", function()
		with_menu({}, function(menu, log)
			local told = 0
			local function toggle(run)
				for index = #log, 1, -1 do log[index] = nil end
				helpers.assert_eq(menu.toggle(run, function() told = told + 1 end), false)
				return log[#log]
			end
			helpers.assert_eq(toggle(answering(false, "", "gone")),
				"error|Startup setting not changed: its state is unknown.")
			local function mutation(err)
				return function(line)
					if line:match(" status$") then return true, "enabled\n" end
					return false, "", err
				end
			end
			helpers.assert_eq(toggle(mutation("exit 5")), "error|Startup disable failed: exit 5.")
			helpers.assert_eq(toggle(mutation(nil)), "error|Startup disable failed: helper failed.")
			helpers.assert_eq(toggle(answering(true, "enabled\n")),
				"error|Startup disable was not confirmed by the next read.")
			local reads = 0
			helpers.assert_eq(toggle(function(line)
				if not line:match(" status$") then return true, "" end
				reads = reads + 1
				return true, reads == 1 and "enabled\n" or "other\n"
			end), "error|Startup disable was not confirmed by the next read.")
			helpers.assert_eq(told, 0)
		end)
	end)

	helpers.it("gives the default notice the translator, and survives its failure", function()
		local i18n = { get = function(key) return key end }
		local told = {}
		local fail = false
		local notice = { start_at_login = function(translate, enabled)
			if fail then error("no bus", 0) end
			told[#told + 1] = { translate, enabled }
		end }
		with_menu({ ["menu.ui.builder.feature_notice"] = notice, ["core.i18n.engine.i18n"] = i18n }, function(menu, log)
			helpers.assert_eq(menu.toggle((entry(false))), true)
			helpers.assert_eq(#told, 1)
			for _, line in ipairs(log) do helpers.assert_eq(line:match("^error|"), nil, "a told notice is no failure") end
			helpers.assert_true(rawequal(told[1][1], i18n.get))
			helpers.assert_eq(told[1][2], true)
			fail = true
			helpers.assert_eq(menu.toggle((entry(true))), true)
			helpers.assert_eq(log[#log], "error|Startup notice failed: no bus.")
		end)
	end)
end

helpers.describe("login startup toggle", toggle_cases)
