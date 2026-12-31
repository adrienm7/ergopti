--- common/tests/lua/diagnostics/engine_edges_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics engines, the edges
--- DESCRIPTION:
--- The line blamed for unusable day log arguments, a stray byte in a previewed
--- line, a log without any time, a list value set where the default is a
--- scalar, an empty table and the report's title; the refusal of an undeclared
--- verdict, an odd deadline and the blame of a second session start.
--- ==============================================================================

local DayLog = require("diagnostics.engine.day_log")
local Configuration = require("diagnostics.engine.healthcheck.configuration")
local IssueReport = require("diagnostics.engine.reports.issue_report")
local Core = require("diagnostics.engine.field_run.session_core")
local FieldReport = require("diagnostics.engine.field_check.field_report")

local ELLIPSIS = "\226\128\166"
local CONTEXT = { home = "/home/zed", user = "zed", config_dir = "/home/zed/.config/app", case_insensitive = false }
local LIMITS = { max_bytes = 1000, preview_head_lines = 2, preview_tail_lines = 2, preview_line_max_chars = 2 }

--- Registers the cases that need no shared file.
local function one_off_cases(helpers, Json)
	helpers.describe("diagnostics engines: one-off edges", function()
		helpers.it("logs no failure for a report the shortcut started", function()
			local errors = {}
			local logger = package.loaded["core.logger.engine.logger"]
			local shortcut = require("diagnostics.engine.report_shortcut")
			local recorded = logger and logger.error
			if logger then logger.error = function(...) errors[#errors + 1] = { ... } end end
			local press = shortcut.new({ now = function() return 0 end, repeat_ms = 1, report = function() end })
			local started = press()
			if logger then logger.error = recorded end
			helpers.assert_eq(started, true)
			helpers.assert_eq(errors, {})
		end)

		helpers.it("says which log it could not read", function()
			local Host = require("diagnostics.engine.healthcheck.day_log")
			local ok, err = pcall(Host.read_file, "/l", 10, function()
				return { seek = function() return nil end, close = function() return true end }
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "today's log cannot be read: ")
		end)

		helpers.it("accepts an odd deadline", function()
			local Core = require("diagnostics.engine.field_run.session_core")
			local spec = { schema = 1, max_request_bytes = 1000, step_by_id = { a = { id = "a" } }, steps = { { id = "a" } },
				deadline_seconds = { min = 1, default = 9, max = 99 } }
			local request, reason = Core.parse_request(spec,
				Json.encode({ schema = 1, request_id = "r", steps = { "a" }, deadline_seconds = 11 }),
				{ is_request_id = function() return true end, allowed_key = function() return true end })
			helpers.assert_nil(reason)
			helpers.assert_eq(request.deadline_seconds, 11)
		end)

		helpers.it("blames the host that starts a session twice", function()
			local Core = require("diagnostics.engine.field_run.session_core")
			local Session = {}
			Core.install(Session, { logger = helpers.make_logger_stub and helpers.make_logger_stub() or {}, log = "l" })
			local session = setmetatable({ started = true }, { __index = Session })
			local function inner() session:open_start("x") end
			local function outer() inner() end
			local ok, err = pcall(outer)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "engine_edges_behaviour_contract.lua:"
				.. debug.getinfo(outer, "S").linedefined .. ": the field run session")
		end)
	end)
end

--- Registers the "field run and field report edges" cases.
local function describe_field_edges(helpers, Json)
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
			helpers.assert_contains(err, "engine_edges_behaviour_contract.lua:" .. line .. ":")
		end)
	end)
end

return function(helpers, shared_root)
	local Json = require("core.text.engine.json")
	local handle = assert(io.open(shared_root .. "/diagnostics/data/redaction.json", "rb"))
	local rules = assert(Json.decode(handle:read("*a")))
	handle:close()

	--- Asserts that a refusal names the line of the one-line function that
	--- called the refused one.
	local function blamed(refused)
		local ok, err = pcall(refused)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "engine_edges_behaviour_contract.lua:"
			.. debug.getinfo(refused, "S").linedefined .. ": day_log:")
	end

	helpers.describe("diagnostics engines: edges", function()
		helpers.it("blames the caller for unusable day log arguments", function()
			local function limits() DayLog.check_limits(nil) end
			local function key() DayLog.check_limits({ max_bytes = 0 }) end
			local function size() DayLog.collect("a", -1, rules, CONTEXT, LIMITS) end
			local function text() DayLog.collect(nil, 1, rules, CONTEXT, LIMITS) end
			for _, refused in ipairs({ limits, key, size, text }) do blamed(refused) end
		end)

		helpers.it("counts a byte that continues nothing as a character, and finds no time", function()
			local log = DayLog.collect("a\192\192\n", 4, rules, CONTEXT, LIMITS)
			helpers.assert_eq(log.head, { "a\192" .. ELLIPSIS })
			helpers.assert_eq({ log.first_time, log.last_time }, { "", "" })
		end)

		helpers.it("reports a list set where the default is a scalar", function()
			local feature = { path = "a.b", default = "x", platforms = { "linux" } }
			local rows = Configuration.rows({ feature }, { a = { b = { "x" } } }, "linux", 10)
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].setting, "a.b")
		end)

		helpers.it("dumps an empty table as no entry and titles the report", function()
			helpers.assert_eq(IssueReport.dump({ k = {} }), "k: (none)")
			local first = IssueReport.markdown({ warn_count = 0, err_count = 0 }, ""):match("^[^\n]*")
			local name = require("core.text._generated.identifiers").app.display_name
			helpers.assert_eq(first, "# " .. name .. " diagnostics")
		end)
	end)

	one_off_cases(helpers, Json)
	describe_field_edges(helpers, Json)
end
