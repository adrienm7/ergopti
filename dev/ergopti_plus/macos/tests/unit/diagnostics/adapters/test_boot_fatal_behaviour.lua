--- tests/unit/diagnostics/adapters/test_boot_fatal_behaviour.lua

--- ==============================================================================
--- MODULE: Fatal Exit Reporter — exact channels and edges
--- DESCRIPTION:
--- Pins what each fatal channel receives (path, mode, bytes), what a refused or
--- absent channel reports, the defaults used without test seams, the privacy
--- exception bounds and the presentation choice on unusual inputs.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"core.logger.engine.logger",
	"core.logger.adapters.boot_journal",
	"diagnostics.adapters.boot_fatal",
}

--- Runs `body` with a fresh reporter over a logger whose redactor marks its input.
--- @param body function Receives the reporter and the captured logger calls.
--- @param options table|nil `log_throws` makes every Logger.error raise.
local function with_reporter(body, options)
	helpers.with_fresh_modules(OWNED, function()
		local logs = {}
		local logger = helpers.make_logger_stub()
		logger.FALLBACK_BOOT_LOG_FILE = "/default/boot_journal.log"
		logger.redact_message = function(text) return "R(" .. text .. ")" end
		logger.error = function(...)
			logs[#logs + 1] = { ... }
			if options and options.log_throws then error("logger down") end
		end
		package.loaded["core.logger.engine.logger"] = logger
		body(require("diagnostics.adapters.boot_fatal"), logs)
	end)
end

--- Recording seams: both launcher channels exported, every write accepted unless refused.
--- @param env table|nil Environment values by variable name.
--- @param refused table|nil Paths whose open is refused.
--- @return table deps, table writes Ordered `{ path, mode, text }` records.
local function seams(env, refused)
	env = env or {
		ERGOPTI_LAUNCHER_LOG_FILE = "/l/launcher.log",
		ERGOPTI_FATAL_REPORT_FILE = "/l/report.txt",
	}
	local writes = {}
	local deps = {
		fallback_path = "/l/boot.log",
		clock = function() return "T" end,
		getenv = function(name) return env[name] end,
		open = function(path, mode)
			if refused and refused[path] then return nil, "denied " .. path end
			local record = { path, mode }
			writes[#writes + 1] = record
			return {
				write = function(_, text) record[3] = text; return true end,
				flush = function() return true end,
				close = function() return true end,
			}
		end,
	}
	return deps, writes
end

helpers.describe("fatal reporter: exact channel contract", function()
	helpers.it("names the launcher variables and report kinds it shares with the launcher", function()
		with_reporter(function(Fatal)
			helpers.assert_eq(Fatal.REPORT_FILE_ENV, "ERGOPTI_FATAL_REPORT_FILE")
			helpers.assert_eq(Fatal.LAUNCHER_LOG_ENV, "ERGOPTI_LAUNCHER_LOG_FILE")
			helpers.assert_eq(Fatal.KIND_BOOT, "boot")
			helpers.assert_eq(Fatal.KIND_RUNTIME, "runtime")
		end)
	end)

	helpers.it("appends to both logs, rewrites the report and returns every outcome", function()
		with_reporter(function(Fatal, logs)
			local deps, writes = seams()
			local notified, outcomes = Fatal.report("stage_a", "cause", "words", deps)
			helpers.assert_eq(notified, true)
			helpers.assert_eq(writes, {
				{ "/l/boot.log", "ab", "T [ERROR] [init] FATAL at boot stage 'stage_a': R(cause)\n" },
				{ "/l/launcher.log", "ab", "[T] embedded Hammerspoon FATAL at boot stage 'stage_a': R(cause)\n" },
				{ "/l/report.txt", "wb", "kind=boot\nstage=stage_a\nmessage=R(words)\ndetail=R(cause)\n" },
			})
			helpers.assert_eq(outcomes, {
				fallback_boot_log = { written = true },
				launcher_log = { written = true },
				launcher_report = { written = true },
			})
			helpers.assert_eq(logs, {
				{ "init", "Fatal abort %s: %s.", "at boot stage 'stage_a'", "R(cause)" },
			})
		end)
	end)

	helpers.it("substitutes fixed words for a missing stage, cause and message", function()
		with_reporter(function(Fatal)
			local deps, writes = seams()
			Fatal.report(nil, nil, nil, deps)
			helpers.assert_eq(writes[3][3],
				"kind=boot\nstage=unknown\nmessage=R()\ndetail=R(no detail)\n")
		end)
	end)

	helpers.it("flattens CRLF and LF in the stage, message and each log path", function()
		with_reporter(function(Fatal)
			local deps, writes = seams()
			Fatal.report_runtime("a\r\nb", "c\nd", "e\r\nf", { "/g\nh", "/i" }, deps)
			helpers.assert_eq(writes[3][3],
				"kind=runtime\nstage=a | b\nmessage=R(e | f)\ndetail=R(c | d)\nlog=/g | h\nlog=/i\n")
		end)
	end)

	helpers.it("lists no log line when the log paths are not a table", function()
		with_reporter(function(Fatal)
			local deps, writes = seams()
			Fatal.report_runtime("s", "d", "m", "/not/a/list", deps)
			helpers.assert_eq(writes[3][3], "kind=runtime\nstage=s\nmessage=R(m)\ndetail=R(d)\n")
		end)
	end)
end)

helpers.describe("fatal reporter: refused and absent channels", function()
	helpers.it("reports and logs each refused channel with its cause", function()
		with_reporter(function(Fatal, logs)
			local deps = seams(nil, { ["/l/boot.log"] = true, ["/l/report.txt"] = true })
			local notified, outcomes = Fatal.report("s", "d", "m", deps)
			helpers.assert_eq(notified, false)
			helpers.assert_eq(outcomes.fallback_boot_log, { written = false, detail = "denied /l/boot.log" })
			helpers.assert_eq(outcomes.launcher_log, { written = true })
			helpers.assert_eq(outcomes.launcher_report, { written = false, detail = "denied /l/report.txt" })
			helpers.assert_eq(logs[2], { "init", "Fatal report channel %s refused: %s.",
				"fallback_boot_log", "denied /l/boot.log" })
			helpers.assert_eq(logs[3], { "init", "Fatal report channel %s refused: %s.",
				"launcher_report", "denied /l/report.txt" })
			helpers.assert_eq(#logs, 3)
		end)
	end)

	helpers.it("still writes every channel when the logger itself raises", function()
		with_reporter(function(Fatal)
			local deps, writes = seams(nil, { ["/l/boot.log"] = true })
			helpers.assert_eq(Fatal.report("s", "d", "m", deps), true)
			helpers.assert_eq(#writes, 2)
		end, { log_throws = true })
	end)

	helpers.it("treats an empty or non-string launcher variable as absent", function()
		with_reporter(function(Fatal)
			for _, value in ipairs({ "", 7 }) do
				local deps, writes = seams({
					ERGOPTI_LAUNCHER_LOG_FILE = value,
					ERGOPTI_FATAL_REPORT_FILE = value,
				})
				local notified, outcomes = Fatal.report("s", "d", "m", deps)
				helpers.assert_eq(notified, false)
				helpers.assert_eq(#writes, 1)
				helpers.assert_eq(outcomes.launcher_log,
					{ written = false, detail = "no launcher log exported" })
				helpers.assert_eq(outcomes.launcher_report,
					{ written = false, detail = "no launcher report file exported" })
			end
		end)
	end)

	helpers.it("uses the process environment, real opener, dated stamp and logger path by default", function()
		with_reporter(function(Fatal)
			local native_open, native_getenv = io.open, os.getenv
			local opened = {}
			io.open = function(path, mode)
				local record = { path, mode }
				opened[#opened + 1] = record
				return {
					write = function(_, text) record[3] = text; return true end,
					flush = function() return true end,
					close = function() return true end,
				}
			end
			os.getenv = function(name)
				if name == "ERGOPTI_FATAL_REPORT_FILE" then return "/env/report" end
				return nil
			end
			local ok, err = pcall(Fatal.report, "s", "d", "m", "not a table")
			io.open, os.getenv = native_open, native_getenv
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(#opened, 2)
			helpers.assert_eq(opened[1][1], "/default/boot_journal.log")
			helpers.assert_true(opened[1][3]:match(
				"^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d %[ERROR%] %[init%] FATAL at boot stage 's': R%(d%)\n$")
				~= nil, opened[1][3])
			helpers.assert_eq(opened[2][1], "/env/report")
		end)
	end)
end)

helpers.describe("fatal reporter: redaction and presentation", function()
	helpers.it("skips redaction only for the exact boot admission failure", function()
		with_reporter(function(Fatal)
			local cause = "Canonical log privacy admission refused."
			local deps, writes = seams()
			Fatal.report("logger_privacy", cause, nil, deps)
			helpers.assert_eq(writes[3][3],
				"kind=boot\nstage=logger_privacy\nmessage=\ndetail=" .. cause .. "\n")

			local runtime_deps, runtime_writes = seams()
			Fatal.report_runtime("logger_privacy", cause, nil, nil, runtime_deps)
			helpers.assert_eq(runtime_writes[3][3],
				"kind=runtime\nstage=logger_privacy\nmessage=R()\ndetail=R(" .. cause .. ")\n")

			for _, case in ipairs({ { "other", cause }, { "logger_privacy", cause .. "x" },
				{ "logger_privacy", cause, "" } }) do
				local case_deps, case_writes = seams()
				Fatal.report(case[1], case[2], case[3], case_deps)
				helpers.assert_contains(case_writes[3][3], "detail=R(" .. case[2] .. ")\n")
			end
		end)
	end)

	helpers.it("presents unusual owners and stages deterministically", function()
		with_reporter(function(Fatal)
			local cannot = "dialog.fatal_error.cannot_start"
			helpers.assert_eq({ Fatal.presentation(nil, false, "x") },
				{ "boot", "runtime_dependency", cannot })
			helpers.assert_eq({ Fatal.presentation(nil, true, "x") },
				{ "runtime", "runtime_dependency", "dialog.fatal_error.runtime_stopped" })
			helpers.assert_eq({ Fatal.presentation(12, false, "x") }, { "boot", "12", cannot })
			helpers.assert_eq({ Fatal.presentation("boot", false, "") }, { "boot", "boot", cannot })
			helpers.assert_eq({ Fatal.presentation("boot", false, 5) }, { "boot", "boot", cannot })
			helpers.assert_eq({ Fatal.presentation("boot", "yes", "Menu") }, { "boot", "Menu", cannot })
		end)
	end)
end)
