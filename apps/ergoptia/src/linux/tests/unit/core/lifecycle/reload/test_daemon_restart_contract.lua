--- tests/unit/core/lifecycle/reload/test_daemon_restart_contract.lua

--- ==============================================================================
--- MODULE: Daemon Restart Contract
--- DESCRIPTION:
--- What a daemon restart hands to the updater's restarter, which installation
--- answers when none is given, and the reason and log level of each refusal.
--- The commands themselves are covered by test_daemon_restart.lua. Every
--- restarter here is a double: nothing is started or signalled.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.reload.daemon_restart"
local SHIM, DEV_SOURCE = "core.logger.engine.shim", "core.lifecycle.engine.dev_source"
local MANAGER, RESTARTER = "updater.engine.manager", "updater.engine.restarter"

--- Loads a private daemon restart whose log records are kept.
--- @return table module
--- @return table records { { level, ...arguments after the text } }
local function load_restart()
	local records, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		-- A line under another tag is not this module's report.
		logger[level] = function(tag, _, ...) records[#records + 1] = { tag == MODULE and level or "untagged", ... } end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, module = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(module, 0) end
	return module, records
end

--- A restarter double that answers one membership and one restart result.
--- @param under_unit boolean|nil
--- @param how string|nil
--- @return table restarter
--- @return table seen Options of each restart, arguments of each cancel.
local function restarter(under_unit, how)
	local seen = { restarts = {}, cancels = {} }
	return {
		UNIT = "fixture.service",
		under_unit = function(cgroup) seen.cgroup = cgroup; return under_unit end,
		restart = function(opts) seen.restarts[#seen.restarts + 1] = opts; return how end,
		cancel = function(kind, opts)
			seen.cancels[#seen.cancels + 1] = { kind, opts }
			if seen.refusal then return false, seen.refusal end
			return true
		end,
	}, seen
end

helpers.describe("daemon restart: request", function()
	helpers.it("hands every option of a relay to the restarter", function()
		local DaemonRestart, records = load_restart()
		local double, seen = restarter(false, "relay")
		local run, gate = function() end, function() end
		helpers.assert_eq(DaemonRestart.restart({ reason = "tray", args = { "--tray" }, paused = true, run = run,
			hold_gate = gate, cgroup = "0::/x", restarter = double,
			installation = function() return { launcher = "/bin/launch", sandbox = "box" } end }), "relay")
		helpers.assert_eq(seen.restarts, { { wrapper = "/bin/launch", sandbox = "box", hold_gate = gate,
			args = { "--tray" }, paused = true, run = run, cgroup = "0::/x" } })
		helpers.assert_eq(seen.cgroup, "0::/x")
		helpers.assert_eq(records, { { "start", "tray" }, { "success", "tray", "relay" } })
	end)

	helpers.it("names the unit when systemd restarts it", function()
		local DaemonRestart = load_restart()
		local double, seen = restarter(true, "systemd")
		helpers.assert_eq(DaemonRestart.restart({ reason = "tray", args = {}, restarter = double }), "systemd")
		helpers.assert_eq(seen.restarts, { { wrapper = "fixture.service", args = {} } })
	end)

	helpers.it("resolves a developer run before the installed one", function()
		local restore = helpers.keep_loaded({ DEV_SOURCE, MANAGER, RESTARTER })
		local dev = nil
		local double, seen = restarter(false, "relay")
		package.loaded[DEV_SOURCE] = { restart_context = function() return dev end }
		package.loaded[MANAGER] = { _resolve_installation = function() return { launcher = "/installed" } end }
		package.loaded[RESTARTER] = double
		local ok, detail = pcall(function()
			local DaemonRestart = load_restart()
			DaemonRestart.restart({ reason = "tray", args = {} })
			dev = { launcher = "/clone" }
			DaemonRestart.restart({ reason = "tray", args = {} })
			helpers.assert_eq({ seen.restarts[1].wrapper, seen.restarts[2].wrapper }, { "/installed", "/clone" })
			helpers.assert_eq(DaemonRestart.cancel(), true, "the updater's own restarter cancels by default")
			helpers.assert_eq(seen.cancels, { { "relay", {} } })
		end)
		restore()
		if not ok then error(detail, 0) end
	end)

	helpers.it("refuses with the reason it knows when nothing can relaunch the daemon", function()
		for _, case in ipairs({
			{ nil, "no installation context" }, { "context", "no installation context" },
			{ {}, "no installation context" }, { { launcher = "" }, "no installation context" },
			{ { launcher = 7, reason = "unmanaged" }, "unmanaged" },
			{ { launcher_refusal = "moved", reason = "unmanaged" }, "moved" },
		}) do
			local DaemonRestart, records = load_restart()
			local double, seen = restarter(false, "relay")
			local how, detail = DaemonRestart.restart({ reason = "tray", args = {}, restarter = double,
				installation = function() return case[1] end })
			helpers.assert_nil(how)
			helpers.assert_eq(detail, "no launcher can restart this daemon (" .. case[2] .. ")")
			helpers.assert_eq(records, { { "error", "tray", detail } })
			helpers.assert_eq(#seen.restarts, 0, "nothing is started")
		end
	end)

	helpers.it("refuses when the daemon cannot tell whether systemd owns it", function()
		local DaemonRestart, records = load_restart()
		local double, seen = restarter(nil, "relay")
		local how, detail = DaemonRestart.restart({ reason = "tray", args = {}, restarter = double,
			installation = function() return { launcher = "/bin/launch" } end })
		helpers.assert_nil(how)
		helpers.assert_contains(detail, "cgroup")
		helpers.assert_eq({ records, #seen.restarts }, { { { "error", "tray" } }, 0 })
	end)

	helpers.it("reports a restart the restarter could not request, and leaves nothing pending", function()
		local DaemonRestart, records = load_restart()
		local double = restarter(true, nil)
		local how, detail = DaemonRestart.restart({ reason = "tray", args = {}, restarter = double })
		helpers.assert_nil(how)
		helpers.assert_contains(detail, "could not be requested")
		helpers.assert_eq(records, { { "start", "tray" }, { "error", "tray" } })
		helpers.assert_eq((DaemonRestart.cancel({ restarter = double })), false)
	end)
end)

helpers.describe("daemon restart: cancellation", function()
	helpers.it("never asks the restarter when nothing is pending", function()
		local DaemonRestart = load_restart()
		local double, seen = restarter(true, "systemd")
		local cancelled, detail = DaemonRestart.cancel({ restarter = double })
		helpers.assert_eq({ cancelled, detail, #seen.cancels }, { false, "no restart is pending", 0 })
		DaemonRestart.restart({ reason = "tray", args = {}, restarter = double })
		DaemonRestart._reset_for_test()
		helpers.assert_eq({ DaemonRestart.cancel({ restarter = double }), #seen.cancels }, { false, 0 }, "a forgotten restart is not cancelled")
	end)

	helpers.it("reports the refused cancellation, then the granted one", function()
		local DaemonRestart, records = load_restart()
		local double, seen = restarter(true, "systemd")
		local run = function() end
		DaemonRestart.restart({ reason = "tray", args = {}, restarter = double })
		seen.refusal = "job lost"
		helpers.assert_eq({ DaemonRestart.cancel({ restarter = double, run = run, pid = 40 }) }, { false, "job lost" })
		seen.refusal = nil
		helpers.assert_eq({ DaemonRestart.cancel({ restarter = double, run = run, pid = 40 }) }, { true })
		helpers.assert_eq(seen.cancels, { { "systemd", { run = run, pid = 40 } }, { "systemd", { run = run, pid = 40 } } })
		helpers.assert_eq({ records[3], records[4] }, { { "error", "systemd", "job lost" }, { "info", "systemd" } })
	end)
end)
