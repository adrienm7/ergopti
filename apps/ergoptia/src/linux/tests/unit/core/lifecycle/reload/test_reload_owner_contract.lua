--- tests/unit/core/lifecycle/reload/test_reload_owner_contract.lua

--- ==============================================================================
--- MODULE: Reload Owner And Outcome Contract
--- DESCRIPTION:
--- What the reload owner and the hotstring reload report on each path: the log
--- level, the cause handed on, the measured span, and the refusal of an
--- incomplete construction. The nominal flows are covered by
--- tests/unit/diagnostics/engine/control/test_reload_restart.lua and
--- test_reload_outcome.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local SHIM = "core.logger.engine.shim"
local PERF = "core.logger.engine.perf_counters"

--- Loads a private module whose log records keep the level and the arguments.
--- @param name string
--- @return table module
--- @return table records { { level, ...arguments after the text } }
local function load_recorded(name)
	local records, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		-- A line under another tag is not this module's report.
		logger[level] = function(tag, _, ...) records[#records + 1] = { tag == name and level or "untagged", ... } end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, module = pcall(helpers.fresh_module, name)
	restore()
	if not ok then error(module, 0) end
	return module, records
end

helpers.describe("reload owner: reports", function()
	--- Builds a reload owner with a silent stamp.
	--- @param opts table
	--- @return function perform
	--- @return function abandon
	--- @return table records
	local function owner(opts)
		local Restart, records = load_recorded("core.lifecycle.engine.reload.restart")
		opts.timing = { mark = function() end, clear = function() end }
		local perform, _, abandon = Restart.new(opts)
		return perform, abandon, records
	end
	local function yes() return true end

	helpers.it("names the request it runs and the one that joins it", function()
		local perform, abandon, records = owner({ restart = yes, cancel = yes })
		perform("tray")
		perform("SIGHUP")
		abandon()
		helpers.assert_eq(records, { { "info", "tray" }, { "info", "SIGHUP" }, { "info" } })
	end)

	helpers.it("warns when cleanup debt postpones the request", function()
		for label, refused in pairs({ windows = "stop_window_switches", programs = "stop_programs" }) do
			local gestures = { stop_window_switches = yes, stop_programs = yes }
			gestures[refused] = function() return false end
			local perform, _, records = owner({ restart = yes, gestures = gestures })
			perform("tray")
			helpers.assert_eq(records, { { "warn" } }, label)
		end
	end)

	helpers.it("reports an error that tells a refusal from a raised cause", function()
		local perform, _, records = owner({ restart = function() return false end })
		perform("tray")
		helpers.assert_eq(records, { { "info", "tray" }, { "error", "tray", "refused" } })
		perform, _, records = owner({ restart = function() error("no systemd", 0) end })
		perform("tray")
		helpers.assert_eq(records, { { "info", "tray" }, { "error", "tray", "no systemd" } })
	end)

	helpers.it("warns about a failed notice only", function()
		for label, case in pairs({ none = { nil, {} }, shown = { yes, {} },
			failed = { function() error("no notifier", 0) end, { { "warn", "no notifier" } } } }) do
			local perform, _, records = owner({ restart = yes, announce = case[1] })
			helpers.assert_eq(perform("tray"), true)
			table.remove(records, 1)
			helpers.assert_eq(records, case[2], label)
		end
	end)

	helpers.it("reports a cancellation that was refused, with its cause", function()
		local perform, abandon, records = owner({ restart = yes, cancel = function() return false, "job lost" end })
		perform("tray")
		abandon()
		helpers.assert_eq(records[2], { "error", "job lost" })
	end)

	helpers.it("hands on the exact error of a raising cleanup", function()
		local perform = owner({ restart = yes, gestures = { stop_window_switches = function() error("cleanup failed", 0) end } })
		local ok, detail = pcall(perform, "tray")
		helpers.assert_eq({ ok, detail }, { false, "cleanup failed" })
	end)

	helpers.it("refuses to exist without a restart, and to abandon without a cancel", function()
		local Restart = load_recorded("core.lifecycle.engine.reload.restart")
		for _, opts in ipairs({ false, "restart", {}, { restart = true } }) do
			local ok, detail = pcall(Restart.new, opts)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "needs its restart")
		end
		local perform, abandon = owner({ restart = yes })
		perform("tray")
		local ok, detail = pcall(abandon)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "needs its cancel")
	end)
end)

helpers.describe("hotstring reload: reports", function()
	--- Runs one reload with its span and its log recorded.
	--- @param reload any
	--- @return table outcome { answer, spans, records }
	local function run(reload)
		local Outcome, records = load_recorded("core.lifecycle.engine.reload.outcome")
		local spans, restore = {}, helpers.keep_loaded({ PERF })
		package.loaded[PERF] = {
			trace = function(name) spans[#spans + 1] = { name }; return 77 end,
			done = function(name, started, detail) spans[#spans + 1] = { name, started, detail }; return 12.5 end,
		}
		local ok, first, second, third = pcall(Outcome.run, reload)
		restore()
		if not ok then error(first, 0) end
		return { answer = { first, second or false, third or false }, spans = spans, records = records }
	end
	local SPAN = "config.reload"

	helpers.it("closes the span it opened and reports each outcome at its level", function()
		for label, case in pairs({
			published = { function() return 3, true end, { true, false, 3 }, "3 mapping(s)", { "success", 3, 12.5 } },
			uncounted = { function() return nil, true end, { true, false, false }, "0 mapping(s)", { "success", 0, 12.5 } },
			refused = { function() return 3, false, "pending" end, { false, "refused", false }, "refused", { "warn", "pending" } },
			unexplained = { function() return 3 end, { false, "refused", false }, "refused", { "warn", "no reason given" } },
			raised = { function() error("boom", 0) end, { false, "failed", false }, "failed", { "error", "boom" } },
		}) do
			local outcome = run(case[1])
			helpers.assert_eq(outcome.answer, case[2], label)
			helpers.assert_eq(outcome.spans, { { SPAN }, { SPAN, 77, case[3] } }, label)
			helpers.assert_eq(outcome.records, { case[4] }, label)
		end
	end)

	helpers.it("needs a reload to run", function()
		local ok, detail = pcall(run, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "a reload function is required")
	end)
end)
