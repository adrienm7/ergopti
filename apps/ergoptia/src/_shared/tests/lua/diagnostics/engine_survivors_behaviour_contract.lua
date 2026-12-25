--- _shared/tests/lua/diagnostics/engine_survivors_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostic Engine Edge Behaviour
--- DESCRIPTION:
--- Edges of the shared diagnostic engines that no other contract drives: the
--- refusal of an undeclared verdict, the blame of a second session start, the
--- page rows only the sharing projection refuses, and the closing of every file
--- the snapshot reads.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local Core = require("diagnostics.engine.field_run.session_core")

local FieldReport = require("diagnostics.engine.field_check.field_report")

local Share = require("diagnostics.engine.healthcheck.share")

local Snapshot = require("diagnostics.engine.healthcheck.snapshot")

local DayLog = require("diagnostics.engine.healthcheck.day_log")

local RuntimeLog = require("diagnostics.engine.runtime_log")

local Json = require("core.text.engine.json")

--- Registers the "field run and field report edges" cases.
local function describe_field_edges()
	helpers.describe("field run and field report edges", function()
		helpers.it("names the verdict it does not declare", function()
			local made = FieldReport.summary({ results = { { step = "a", verdict = "odd" } }, not_run = {},
				done = { request_id = "r1" }, dir = "/d" })
			local err = tostring(helpers.assert_throws(function()
				FieldReport.format_text(made, function(key) return key end, function() return nil end)
			end))
			helpers.assert_contains(err, "field report: undeclared verdict odd")
		end)

		helpers.it("accepts an odd deadline and blames a second start two frames up", function()
			local spec = { schema = 1, max_request_bytes = 200, steps = { { id = "a" } },
				step_by_id = { a = { id = "a" } }, deadline_seconds = { min = 30, max = 60, default = 40 } }
			local rules = { is_request_id = function() return true end, allowed_key = function() return true end,
				all_steps = "all" }
			local request = Core.parse_request(spec,
				Json.encode({ schema = 1, request_id = "r1", steps = { "a" }, deadline_seconds = 31 }), rules)
			helpers.assert_eq(request.deadline_seconds, 31)

			local Session = {}
			Session.__index = Session
			Core.install(Session, {})
			local session = setmetatable({ started = true }, Session)
			local line
			local function start() session:open_start("no folder") end
			local function caller()
				line = debug.getinfo(1, "l").currentline + 1
				start()
			end
			local err = tostring(helpers.assert_throws(caller))
			helpers.assert_contains(err, "engine_survivors_behaviour_contract.lua:" .. line .. ":")
		end)
	end)
end

--- @param row table One page record.
--- @param values table Reasons the sharing rule declares.
--- @param scopes table|nil Scopes it declares, the check's own by default.
--- @return table|nil observations
local function observed(row, values, scopes)
	local rule = { kind = "object", fields = {
		state = { kind = "enum", values = { "ok", "not_run" } }, scope = { kind = "enum", values = scopes or { "here" } },
		reason = { kind = "enum", values = values }, ms = { kind = "number", minimum = 0 },
	} }
	return Share.page_checks({ one = row }, {
		diagnostic_checks = { items = { { id = "one", scope = "here" } } },
		share_policy = { projection = { fields = { page_check_observations = { fields = {
			results = { fields = { one = rule } } } } } } },
	})
end

--- Registers the "sharing and snapshot edges" cases.
local function describe_sharing_edges()
	helpers.describe("sharing and snapshot edges", function()
		helpers.it("refuses a reason or a state the sharing rule does not declare", function()
			local row = { state = "ok", scope = "here", ms = 1, reason = "invalid_diagnostic_model" }
			helpers.assert_true(observed(row, { "invalid_diagnostic_model" }) ~= nil)
			helpers.assert_nil(observed(row, { "opt_in_required" }))
			helpers.assert_nil(observed(row, { "invalid_diagnostic_model" }, { "there" }))
			helpers.assert_nil(observed({ state = "bogus", scope = "here", reason = "opt_in_required" },
				{ "opt_in_required" }))
			helpers.assert_nil(observed({ scope = "here", reason = "opt_in_required" }, { "opt_in_required" }))
		end)

		helpers.it("closes the declaration files it reads", function()
			local opened, closed = {}, 0
			local original = io.open
			local ok, err = pcall(function()
				io.open = function(path)
					opened[#opened + 1] = path
					return { read = function() return '{"errors_tail_max_bytes":10,"max_entries":2}' end,
						close = function() closed = closed + 1 end }
				end
				helpers.assert_eq(Snapshot.load_recent_issue_limits("/limits"), { tail_max_bytes = 10, max_entries = 2 })
			end)
			io.open = original
			if not ok then error(err, 0) end
			helpers.assert_eq({ opened, closed }, { { "/limits" }, 1 })

			opened, closed = {}, 0
			ok, err = pcall(function()
				io.open = function(path)
					opened[#opened + 1] = path
					return { read = function() return '{"schema_version":2,"sections":{},"probes":{}}' end,
						close = function() closed = closed + 1 end }
				end
				Snapshot.load_schema("/schema")
			end)
			io.open = original
			if not ok then error(err, 0) end
			helpers.assert_eq({ opened, closed }, { { "/schema" }, 1 })
		end)

		helpers.it("says which log it could not read", function()
			local handle = { seek = function() return -1 end, close = function() return true end }
			local err = tostring(helpers.assert_throws(function()
				DayLog.read_file("/log", 10, function() return handle end)
			end))
			helpers.assert_contains(err, "today's log cannot be read: ")
		end)

		helpers.it("ages out reports whose padded numbers name the same attempt", function()
			local names = {}
			for width = 1, 12 do names[width] = "2026-01-01T00-00-00Z-" .. string.rep("0", width - 1) .. "2.json" end
			local expired = require("diagnostics.engine.reports.crash_report").expired(names, 2)
			helpers.assert_eq(#expired, 10)
		end)

		helpers.it("logs no failure for a report that started", function()
			local Logger = require("core.logger.engine.shim")
			local previous, errors = Logger.error, 0
			Logger.error = function() errors = errors + 1 end
			local ok, err = pcall(function()
				local press = require("diagnostics.engine.report_shortcut").new({ now = function() return 1 end, repeat_ms = 1, report = function() end })
				helpers.assert_eq(press(), true)
			end)
			Logger.error = previous
			if not ok then error(err, 0) end
			helpers.assert_eq(errors, 0)
		end)

		helpers.it("suppresses a repeat inside the window, however late the clock reads", function()
			local lines, now = 0, RuntimeLog.PROCESS_LOG_WINDOW_MS * 2
			local record = RuntimeLog.new_process_log({ debug = function() lines = lines + 1 end }, "t",
				function() return now end)
			record("p", 0, 1)
			now = now + 1
			helpers.assert_eq({ record("p", 0, 1), lines }, { false, 1 })
		end)
	end)
end

return function(context)
	helpers = context
	describe_field_edges()
	describe_sharing_edges()
end
