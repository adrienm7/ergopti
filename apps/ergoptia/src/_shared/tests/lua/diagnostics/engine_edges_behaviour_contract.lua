--- _shared/tests/lua/diagnostics/engine_edges_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics engines, the edges
--- DESCRIPTION:
--- The line blamed for unusable day log arguments, a stray byte in a previewed
--- line, a log without any time, a list value set where the default is a
--- scalar, an empty table and the report's title.
--- ==============================================================================

local DayLog = require("diagnostics.engine.day_log")
local Configuration = require("diagnostics.engine.healthcheck.configuration")
local IssueReport = require("diagnostics.engine.reports.issue_report")

local ELLIPSIS = "\226\128\166"
local CONTEXT = { home = "/home/zed", user = "zed", config_dir = "/home/zed/.config/app", case_insensitive = false }
local LIMITS = { max_bytes = 1000, preview_head_lines = 2, preview_tail_lines = 2, preview_line_max_chars = 2 }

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
			local name = require("core.text.engine.identifiers").app.display_name
			helpers.assert_eq(first, "# " .. name .. " diagnostics")
		end)
	end)
end
