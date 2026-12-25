--- _shared/tests/lua/diagnostics/runtime_log_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Runtime Log Behaviour
--- DESCRIPTION:
--- The exact reload line, the program name taken from a composed command and
--- the throttle of process exit lines, at each of their boundaries.
--- ==============================================================================

--- A process log over a settable clock, and the lines it writes.
local function process_log(RuntimeLog, clock)
	local lines = {}
	local record = RuntimeLog.new_process_log({
		debug = function(tag, fmt, ...) lines[#lines + 1] = tag .. "|" .. string.format(fmt, ...) end,
	}, "tag", function() return clock.now end)
	return record, lines
end

--- The bounds, the listed paths and the program names.
local function naming_cases(helpers, RuntimeLog)
	helpers.describe("runtime log: behaviour", function()
		helpers.it("declares its bounds", function()
			helpers.assert_eq(RuntimeLog.MAX_LISTED_PATHS, 5)
			helpers.assert_eq(RuntimeLog.PROCESS_LOG_WINDOW_MS, 60000)
			helpers.assert_eq(RuntimeLog.SLOW_PROCESS_MS, 1000)
		end)

		helpers.it("lists names sorted, up to five, then counts the rest", function()
			helpers.assert_eq(RuntimeLog.describe_paths({ "/d/e", "/d/b", "/d/a", "/d/d", "/d/c" }),
				"5 file(s): a, b, c, d, e")
			helpers.assert_eq(RuntimeLog.describe_paths({ "g", "f", "e", "d", "c", "b", "a" }),
				"7 file(s): a, b, c, d, e, +2 more")
			helpers.assert_eq(RuntimeLog.describe_paths({ "f", "e", "d", "c", "b", "a" }),
				"6 file(s): a, b, c, d, e, +1 more")
		end)

		helpers.it("reads a set of paths, only the present ones, and ignores trailing separators", function()
			helpers.assert_eq(RuntimeLog.describe_paths({ ["/x/one/"] = true, ["/x/two"] = false }), "1 file(s): one")
			helpers.assert_eq(RuntimeLog.describe_paths({ "/" }), "1 file(s): /")
		end)

		helpers.it("says when no file was recorded", function()
			for _, empty in ipairs({ {}, "path", 3, { a = false } }) do
				helpers.assert_eq(RuntimeLog.describe_paths(empty), "no file recorded")
			end
			helpers.assert_eq(RuntimeLog.describe_paths(nil), "no file recorded")
		end)

		helpers.it("takes the first real word of a command as its program", function()
			local cases = {
				{ "exec env A=1 B_2=x nohup /usr/bin/g++ -c x", "g++" },
				{ "sh -c 'python3.12 script.py'", "python3.12" },
				{ "\"/opt/a_b-c\" arg", "a_b-c" },
				{ "$(whoami) secret", "unknown" },
				{ "A=1 exec", "unknown" },
				{ "", "unknown" },
			}
			for _, case in ipairs(cases) do helpers.assert_eq(RuntimeLog.program_name(case[1]), case[2], case[1]) end
			helpers.assert_eq(RuntimeLog.program_name(nil), "unknown")
			helpers.assert_eq(RuntimeLog.program_name(12), "unknown")
		end)
	end)
end

--- The folding of repeated process exit lines.
local function throttle_cases(helpers, RuntimeLog)
	helpers.describe("runtime log: process exit throttle", function()
		helpers.it("folds quick repeats up to the window and reports how many, then starts again", function()
			local clock = { now = 0 }
			local record, lines = process_log(RuntimeLog, clock)
			helpers.assert_eq(record("p", 0, 999), true)
			clock.now = 1
			helpers.assert_eq(record("p", 0, 999), false)
			clock.now = 59999
			helpers.assert_eq(record("p", 0, 999), false)
			clock.now = 60000
			helpers.assert_eq(record("p", 3, 999.4), true)
			clock.now = 120000
			helpers.assert_eq(record("p", "killed", nil), true)
			helpers.assert_eq(lines, {
				"tag|Process 'p' exited (status=0, 999 ms, 0 similar run(s) since the last line).",
				"tag|Process 'p' exited (status=3, 999 ms, 2 similar run(s) since the last line).",
				"tag|Process 'p' exited (status=killed, 0 ms, 0 similar run(s) since the last line).",
			})
		end)

		helpers.it("logs a run of one second or more inside the window", function()
			local clock = { now = 5 }
			local record = process_log(RuntimeLog, clock)
			record("p", 0, 1)
			helpers.assert_eq(record("p", 0, 1000), true)
			helpers.assert_eq(record("p", 0, "2000"), true)
			helpers.assert_eq(record("p", 0, 999), false)
		end)

		helpers.it("throttles each program on its own, an unnamed one as unknown", function()
			local clock = { now = 0 }
			local record, lines = process_log(RuntimeLog, clock)
			helpers.assert_eq(record("a", 0, 1), true)
			helpers.assert_eq(record("b", 0, 1), true)
			helpers.assert_eq(record(nil, 0, 1), true)
			helpers.assert_eq(record("", 0, 1), false, "both unnamed runs share one name")
			helpers.assert_eq(record(7, 0, 1), false)
			helpers.assert_contains(lines[3], "Process 'unknown' exited")
		end)
	end)
end

return function(helpers)
	local RuntimeLog = require("diagnostics.engine.runtime_log")

	naming_cases(helpers, RuntimeLog)
	throttle_cases(helpers, RuntimeLog)
end
