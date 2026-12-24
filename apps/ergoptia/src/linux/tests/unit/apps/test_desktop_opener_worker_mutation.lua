--- tests/unit/apps/test_desktop_opener_worker_mutation.lua

--- ==============================================================================
--- MODULE: Desktop Opener Worker Tests (Linux)
--- DESCRIPTION:
--- Pins the detached worker of apps/adapters/desktop_opener.lua with exact native
--- call logs, as a module and as a script.
--- ==============================================================================

local helpers = require("tests.helpers")
local LoaderProbe = require("tests.support.apps.literal_loader_probe")

local COMMANDS = "core.process.engine.system_commands"





-- ==================================
-- ==================================
-- ======= 1/ Detached worker =======
-- ==================================
-- ==================================

--- A luv double: run() fires the scripted events in order.
local function fake_luv(script)
	local log, state = {}, { closing = {} }
	local uv = {}
	function uv.new_timer()
		if script.no_timer then return nil end
		return "timer"
	end
	function uv.is_closing(handle) return state.closing[handle] == true end
	function uv.close(handle) state.closing[handle] = true; log[#log + 1] = "close " .. handle end
	function uv.timer_stop(timer) log[#log + 1] = "stop " .. timer end
	function uv.update_time() log[#log + 1] = "update_time" end
	function uv.timer_start(timer, timeout, repeating, callback)
		log[#log + 1] = "start " .. timer .. " " .. tostring(timeout) .. " " .. tostring(repeating)
		state.expire = callback
		if script.timer_result then return script.timer_result[1], script.timer_result[2] end
		return 0
	end
	function uv.spawn(path, options, callback)
		state.spawn = { path, options }
		log[#log + 1] = "spawn " .. path
		if script.no_child then return nil end
		state.exit = callback
		return "child"
	end
	function uv.run()
		log[#log + 1] = "run"
		if script.events then script.events(state) end
	end
	return uv, log, state
end

--- Runs the body with a fake luv, resolver and stderr.
local function with_worker(script, body, opener_path)
	local uv, log, state = fake_luv(script)
	local previous = { luv = package.loaded.luv, commands = package.loaded[COMMANDS] }
	local stderr, errors = io.stderr, {}
	package.loaded.luv = uv
	package.loaded[COMMANDS] = { resolve = function(name)
		log[#log + 1] = "resolve " .. name
		return opener_path
	end }
	io.stderr = { write = function(_, text) errors[#errors + 1] = text end }
	local ok, err = pcall(function()
		local worker = helpers.fresh_module("apps.adapters.desktop_opener_worker")
		body(worker, log, state, errors)
	end)
	io.stderr = stderr
	package.loaded.luv, package.loaded[COMMANDS] = previous.luv, previous.commands
	if not ok then error(err, 0) end
end

helpers.describe("desktop opener worker", function()
	helpers.it("launches the literal target detached and reports the launcher's status", function()
		for _, case in ipairs({ { 0, 0, 0 }, { 3, 0, 3 }, { 0, 9, 137 }, { 1, 15, 143 } }) do
			with_worker({ events = function(state) state.exit(case[1], case[2]) end }, function(worker, log, state, errors)
				helpers.assert_eq(worker.run({ "a b;é", "700", [0] = "w", [-1] = "lua" }), case[3])
				helpers.assert_eq(log, { "resolve xdg-open", "update_time", "start timer 700 0", "spawn /o", "run",
					"stop timer", "close timer", "close child" })
				helpers.assert_eq(state.spawn[2], { args = { "a b;é" }, detached = true, stdio = {} })
				helpers.assert_eq(errors, {})
			end, "/o")
		end
	end)

	helpers.it("reports 124 at the deadline and ignores a later exit", function()
		with_worker({ events = function(state) state.expire(); state.exit(0, 0) end }, function(worker, log)
			helpers.assert_eq(worker.run({ "t", "1" }), 124)
			helpers.assert_eq(log, { "resolve xdg-open", "update_time", "start timer 1 0", "spawn /o", "run",
				"stop timer", "close timer", "close child" })
		end, "/o")
	end)

	helpers.it("does not close a handle that is already closing", function()
		with_worker({ events = function(state)
			state.closing.timer, state.closing.child = true, true
			state.exit(0, 0)
		end }, function(worker, log)
			helpers.assert_eq(worker.run({ "t", "5" }), 0)
			helpers.assert_eq(log[#log], "stop timer")
		end, "/o")
	end)

	helpers.it("answers 70 when the loop ends without any status", function()
		with_worker({}, function(worker)
			helpers.assert_eq(worker.run({ "t", "5" }), 70)
		end, "/o")
	end)

	helpers.it("answers 69 without a launcher, a timer or a spawn", function()
		with_worker({}, function(worker, log, _, errors)
			helpers.assert_eq(worker.run({ "t", "5" }), 69)
			helpers.assert_eq(log, { "resolve xdg-open" })
			helpers.assert_eq(errors, { "Desktop launcher is not installed.\n" })
		end, nil)
		with_worker({ no_timer = true }, function(worker, log, _, errors)
			helpers.assert_eq(worker.run({ "t", "5" }), 69)
			helpers.assert_eq(log, { "resolve xdg-open" })
			helpers.assert_eq(errors, {})
		end, "/o")
		with_worker({ no_child = true }, function(worker, log, _, errors)
			helpers.assert_eq(worker.run({ "t", "5" }), 69)
			helpers.assert_eq(log, { "resolve xdg-open", "update_time", "start timer 5 0", "spawn /o",
				"stop timer", "close timer", "run" })
			helpers.assert_eq(errors, { "Desktop launcher spawn refused.\n" })
		end, "/o")
	end)

	helpers.it("never spawns when the deadline cannot be armed", function()
		for _, result in ipairs({ { nil, nil }, { false, nil }, { 0, "EINVAL" } }) do
			with_worker({ timer_result = result }, function(worker, log)
				helpers.assert_eq(worker.run({ "t", "5" }), 69)
				helpers.assert_eq(log, { "resolve xdg-open", "update_time", "start timer 5 0", "close timer", "run" })
			end, "/o")
		end
	end)

	helpers.it("refuses a deadline too large to be a number", function()
		with_worker({}, function(worker, log)
			helpers.assert_eq(worker.run({ "t", string.rep("9", 400) }), 64)
			helpers.assert_eq(worker.run({ "t", "05" }), 64)
			helpers.assert_eq(worker.run({ "t", "5x" }), 64)
			helpers.assert_eq(worker.run({ "t", 5 }), 64)
			helpers.assert_eq(worker.run({ 5, "5" }), 64)
			helpers.assert_eq(log, {})
		end, "/o")
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Worker as a script =======
-- =====================================
-- =====================================

--- Runs the worker file with a script arg table.
--- @return table seen { status, out, calls }
local function run_script(script_arg, getenv)
	local path = assert(package.searchpath("apps.adapters.desktop_opener_worker", package.path))
	local chunk = assert(loadfile(path))
	local real_arg, real_exit, real_write, real_getenv = arg, os.exit, io.write, os.getenv
	local previous = package.loaded[COMMANDS]
	local seen = { out = {}, calls = {} }
	package.loaded[COMMANDS] = {
		production_deps = function() return "production" end,
		init = function(deps) seen.calls[#seen.calls + 1] = "init " .. tostring(deps) end,
		resolve = function(name) seen.calls[#seen.calls + 1] = "resolve " .. name; return nil end,
	}
	local stderr = io.stderr
	io.stderr = { write = function() end }
	rawset(_G, "arg", script_arg)
	os.exit = function(code) seen.status = code; error("exit-sentinel", 0) end
	io.write = function(text) seen.out[#seen.out + 1] = text end
	if getenv then os.getenv = getenv end
	local ok, err = pcall(chunk)
	rawset(_G, "arg", real_arg)
	os.exit, io.write, os.getenv, io.stderr = real_exit, real_write, real_getenv, stderr
	package.loaded[COMMANDS] = previous
	if not ok and err ~= "exit-sentinel" then error(err, 0) end
	return seen
end

local SCRIPT = "/x/apps/adapters/desktop_opener_worker.lua"

helpers.describe("desktop opener worker: entry point", function()
	helpers.it("prints its usage for a lone --help", function()
		helpers.assert_eq(run_script({ [0] = SCRIPT, "--help" }),
			{ status = 0, out = { "Usage: desktop_opener_worker.lua TARGET TIMEOUT_MS\n" }, calls = {} })
	end)

	helpers.it("initialises the production resolver, then runs and exits with its status", function()
		helpers.assert_eq(run_script({ [0] = SCRIPT, "--help", "5" }),
			{ status = 69, out = {}, calls = { "init production", "resolve xdg-open" } })
		helpers.assert_eq(run_script({ [0] = "desktop_opener_worker.lua" }),
			{ status = 64, out = {}, calls = { "init production" } })
		helpers.assert_eq(run_script({ [0] = "C:\\x\\desktop_opener_worker.lua", "t" }).status, 64)
	end)

	helpers.it("does nothing when another program loads it", function()
		for _, script_arg in ipairs({ { [0] = "/x/other.lua", "--help" },
			{ [0] = "/x/desktop_opener_worker.lua.bak" }, {}, false }) do
			helpers.assert_eq(run_script(script_arg or nil), { out = {}, calls = {} })
		end
	end)

	helpers.it("installs the literal module loader only when a literal root is exported", function()
		LoaderProbe.assert_installs_only_when_exported(function(getenv) run_script({}, getenv) end)
	end)
end)
