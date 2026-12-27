--- tests/unit/diagnostics/engine/test_linux_update_proof_driver.lua

--- The driver of the published Linux updater must exit 0 only when every step
--- answered yes, and give one reason on stderr otherwise.
local helpers = require("tests.helpers")
local SourceFile = require("tests.support.source_file")

local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/linux_update_proof.lua")
local TAG = "v9.9.9"
local EXIT = {}

--- The published updater, answering each step as the case asks. An answer is
--- delivered by the event loop, after `delay` seconds of the fake clock.
local function updater_double(case, run)
	local function later(callback) run.queue[#run.queue + 1] = callback end
	local updater = {}
	function updater.init(options) run.init = options end
	function updater.installed_launcher() return "/private/launcher" end
	function updater.check_for_updates(first, callback)
		run.calls[#run.calls + 1] = { "check", first }
		if case.check == "silent" then return end
		later(function()
			local release = { tag = case.tag or TAG }
			if case.no_release then release = nil end
			callback(case.available ~= false, release, case.check_error)
		end)
	end
	function updater.download_update(first, callback)
		run.calls[#run.calls + 1] = { "download", first }
		if case.download == "silent" then return end
		later(function()
			if case.download_error then callback(nil, case.download_error) else callback("/private/package") end
		end)
	end
	function updater.install_update_async(path, callback, admit)
		run.calls[#run.calls + 1] = { "install", path, admit() }
		local answer = case.install_answer
		if answer == nil then answer = true end
		if case.install == "now" then callback(answer, "immediate detail")
		elseif case.install ~= "silent" then later(function() callback(answer, "install detail") end) end
		if case.accepted == nil then return true end
		return case.accepted
	end
	return updater
end

local function luv_double(case, run)
	return {
		run = function(mode)
			assert(mode == "once")
			run.turns = run.turns + 1
			assert(run.turns < 2000, "the loop never ended")
			run.clock = run.clock + (case.step or 1)
			local answer = table.remove(run.queue, 1)
			if answer then answer() end
		end,
		new_timer = function()
			return { start = function(_, delay, repeating) run.heartbeat = { delay, repeating } end }
		end,
	}
end

--- Counts the files the driver opens and has not closed.
local function tracked_open(run)
	return function(path, mode)
		local file, detail = io.open(path, mode)
		if not file then return nil, detail end
		run.live = run.live + 1
		return { write = function(_, data) return file:write(data) end,
			close = function() run.live = run.live - 1; return file:close() end }
	end
end

local function environment(case, run, driver, result)
	local modules = {
		luv = luv_double(case, run),
		["core.process.engine.system_commands"] = {
			init = function(deps) run.commands = deps end,
			production_deps = function() return "production deps" end,
		},
	}
	for _, folder in ipairs(case.folders or { "updater.engine" }) do
		modules[folder .. ".manager"] = updater_double(case, run)
		modules[folder .. ".restarter"] = { restart = function(options)
			run.restart = options
			run.folder = folder
			return case.restart or "relay"
		end }
	end
	local env = {
		arg = { driver, TAG, result },
		require = function(name) return assert(modules[name], "unexpected require " .. name) end,
		package = { path = "", searchpath = function() return case.commands ~= false and "/private/found" or nil end },
		io = { open = tracked_open(run), stderr = { write = function(_, text) run.stderr = run.stderr .. text end } },
		os = { time = function() return run.clock end, exit = function(code) run.code = code; error(EXIT) end },
	}
	return setmetatable(env, { __index = _G })
end

--- Lays out an installation holding the given updater folders, runs the driver.
local function drive(case)
	local base = os.tmpname()
	os.remove(base)
	local result = base .. ".result"
	local made = {}
	for _, folder in ipairs(case.installed or case.folders or { "updater.engine" }) do
		local directory = base .. "/" .. folder:gsub("%.", "/")
		assert(os.execute("mkdir -p '" .. directory .. "'"))
		local file = assert(io.open(directory .. "/manager.lua", "wb"))
		assert(file:close())
		made[#made + 1] = directory
	end
	for _, folder in ipairs(case.emptied or {}) do
		local directory = base .. "/" .. folder:gsub("%.", "/")
		assert(os.execute("mkdir -p '" .. directory .. "'"))
		made[#made + 1] = directory
	end
	local run = { queue = {}, calls = {}, clock = 1000, turns = 0, stderr = "", live = 0 }
	local script = assert(loadfile(FIXTURE, "t", environment(case, run, base, result)))
	local ok, failure = pcall(script)
	run.result = io.open(result, "rb") and SourceFile.read(result) or nil
	os.remove(result)
	for _, directory in ipairs(made) do
		os.remove(directory .. "/manager.lua")
		while directory ~= base do
			os.remove(directory)
			directory = directory:match("^(.*)/[^/]+$")
		end
	end
	os.remove(base)
	assert(not ok and failure == EXIT, tostring(failure))
	return run
end

local function refused(case, reason)
	local run = drive(case)
	helpers.assert_eq(run.code, 1)
	helpers.assert_eq(run.stderr, "[update-proof] " .. reason .. "\n")
	helpers.assert_eq(run.result, nil)
	return run
end

helpers.describe("published Linux updater proof driver", function()
	if package.config:sub(1, 1) == "\\" then
		helpers.it("skipped on Windows: the driver runs inside a Linux installation", function() end)
		return
	end

	helpers.it("installs, arms the relay restart and records it", function()
		local run = drive({})
		helpers.assert_eq(run.code, 0)
		helpers.assert_eq(run.result, "installed\n")
		helpers.assert_eq(run.stderr, "")
		helpers.assert_eq(run.live, 0, "A file was left open")
		helpers.assert_eq(run.calls, { { "check" }, { "download" }, { "install", "/private/package", true } })
		helpers.assert_eq(run.init.interval_sec, 0)
		helpers.assert_eq(run.init.is_paused(), false)
		helpers.assert_eq(run.heartbeat, { 500, 500 })
		helpers.assert_eq(run.commands, "production deps")
		helpers.assert_eq(run.restart, { wrapper = "/private/launcher", args = { "--verbose" }, cgroup = "0::/proof.scope\n" })
	end)

	helpers.it("uses the current updater folder, else the earlier one, else refuses", function()
		helpers.assert_eq(drive({ folders = { "updater.engine", "modules.updater" } }).folder, "updater.engine")
		helpers.assert_eq(drive({ folders = { "modules.updater" } }).folder, "modules.updater")
		refused({ installed = {} }, "this installation has no known updater")
		local leftover = drive({ folders = { "updater.engine", "modules.updater" },
			installed = { "modules.updater" }, emptied = { "updater.engine" } })
		helpers.assert_eq(leftover.folder, "modules.updater", "A folder without a manager is not an updater")
	end)

	helpers.it("leaves a release without the command owner to look commands up", function()
		local run = drive({ commands = false })
		helpers.assert_eq(run.code, 0)
		helpers.assert_eq(run.commands, nil)
	end)

	helpers.it("refuses a check that offers nothing or another release", function()
		refused({ available = false, check_error = "offline" }, "check: offered " .. TAG .. " (offline)")
		refused({ tag = "v1.0.0" }, "check: offered v1.0.0 (nil)")
		refused({ no_release = true }, "check: offered nil (nil)")
	end)

	helpers.it("refuses a failed download or installation", function()
		refused({ download_error = "bad digest" }, "download: bad digest")
		refused({ install_answer = false }, "installation: install detail")
		refused({ install_answer = "yes" }, "installation: install detail")
		refused({ accepted = false }, "installation: not admitted")
	end)

	helpers.it("takes an installation that answered before returning", function()
		helpers.assert_eq(drive({ install = "now", accepted = false }).code, 0)
	end)

	helpers.it("refuses a restart that is not the relay", function()
		refused({ restart = "systemd" }, "restart: systemd")
	end)

	helpers.it("gives the check a minute and each transfer five", function()
		for _, limit in ipairs({
			{ { check = "silent" }, "check", 60 },
			{ { download = "silent" }, "download", 300 },
			{ { install = "silent" }, "installation", 300 },
		}) do
			local case = limit[1]
			local run = refused(case, limit[2] .. ": no answer")
			-- One turn per second, after the turns of the earlier answers.
			local earlier = ({ check = 0, download = 1, installation = 2 })[limit[2]]
			helpers.assert_eq(run.turns, earlier + limit[3], limit[2])
		end
	end)
end)
