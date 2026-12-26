--- tests/unit/diagnostics/engine/reports/test_crash_reporter_behaviour.lua

--- ==============================================================================
--- MODULE: Crash Reporter Behaviour
--- DESCRIPTION:
--- How an error becomes a record (first line, stack, driver, version, commit,
--- configuration folder, log tail), how the write answers each result of the
--- atomic create, and what the person is told.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.logger.engine.logger", "updater.engine", "diagnostics.engine.reports.snapshot",
	"settings.engine.paths", "core.fs.engine.dir", "core.fs.adapters.file_system",
	"core.ui.engine.notifications", "core.i18n.engine.i18n", "diagnostics.engine.reports.crash_reporter",
}

--- Loads the reporter over scripted collaborators.
local function with_reporter(options, body)
	local previous_hs = rawget(_G, "hs")
	local ok, err = pcall(helpers.with_stub_scope, MODULES, function()
		local world = { created = {}, errors = {}, warnings = {}, notes = {}, made = {} }
		local logger = helpers.make_logger_stub()
		logger.ring_buffer_snapshot = function() return { "one", "two" } end
		logger.redact_message = function(text) return text end
		logger.crash_reports_dir = function() return "/logs/crash/" end
		logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
		logger.warn = function(_, message, ...) world.warnings[#world.warnings + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["updater.engine"] = { current_version = options.version or function() return "9.1" end }
		package.loaded["diagnostics.engine.reports.snapshot"] = {
			resolve_commit = options.commit or function() return "abc123def", "git" end }
		package.loaded["settings.engine.paths"] = {
			is_initialized = function() return options.config ~= false end,
			get_config_dir = function() return "/cfg" end }
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return {}, true end }
		package.loaded["core.fs.adapters.file_system"] = options.fs or {
			create_if_absent = function(path, content)
				world.created[#world.created + 1] = { path = path, content = content }
				local answer = (options.answers or {})[#world.created]
				if answer == "raise" then error("disk gone") end
				if answer == "exists" then return false, "exists" end
				if answer == "denied" then return false, "denied", "no rights" end
				return true, "created"
			end,
			remove_exact = function() return true end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, text, kind) world.notes[#world.notes + 1] = { title, text, kind } end }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		_G.hs = { configdir = "/conf/hs", fs = {
			attributes = function(path) return options.existing and options.existing[path] end,
			mkdir = function(path) world.made[#world.made + 1] = path end } }
		package.loaded["diagnostics.engine.reports.crash_reporter"] = nil
		body(require("diagnostics.engine.reports.crash_reporter"), world)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

local REPORT = { timestamp = "2026-01-02T03:04:05Z", error_msg = "boom" }
local STEM = "/logs/crash/2026-01-02T03-04-05Z"

helpers.describe("crash reporter: the record", function()
	helpers.it("splits the first line from the stack and fills the identification", function()
		with_reporter({}, function(M)
			local record = M.report("bad thing\nstack one\nstack two", { driver = "other", stack = "ignored" })
			helpers.assert_eq(record.error_msg, "bad thing")
			helpers.assert_eq(record.stack_trace, "stack one\nstack two")
			helpers.assert_eq(record.driver, "other")
			helpers.assert_eq(record.version, "9.1")
			helpers.assert_eq(record.git_hash, "abc123def")
			helpers.assert_eq(record.commit_source, "git")
			helpers.assert_eq(record.config_dir, "/cfg")
			helpers.assert_eq(record.script_dir, "/conf/hs")
			helpers.assert_eq(record.log_tail, "one\ntwo")
			helpers.assert_eq(record.os_version, "unknown")
			helpers.assert_eq(record.hs_version, "unknown")
			helpers.assert_eq(record.screen_res, "unknown")
			helpers.assert_eq(record.locale, "unknown")
			helpers.assert_eq(record.uptime_sec, "0")
			helpers.assert_eq(record.session_warnings, "unknown")
			helpers.assert_eq(record.session_errors, "unknown")
			helpers.assert_true(record.timestamp:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$") ~= nil)
		end)
	end)

	helpers.it("takes the context's stack only when the error has none, and defaults the driver", function()
		with_reporter({}, function(M)
			local record = M.report("flat", { stack = "from context", driver = "" })
			helpers.assert_eq(record.stack_trace, "from context")
			helpers.assert_eq(record.driver, "hammerspoon")
			record = M.report(nil)
			helpers.assert_eq(record.error_msg, "")
			helpers.assert_eq(record.stack_trace, "")
		end)
	end)

	helpers.it("names an unavailable version, commit or configuration folder", function()
		for _, version in ipairs({ function() return "" end, function() return 4 end, function() error("x") end }) do
			with_reporter({ version = version, config = false, commit = function() error("no git") end },
				function(M, world)
					local record = M.report("e")
					helpers.assert_eq(record.version, "unknown")
					helpers.assert_eq(record.git_hash, "unknown")
					helpers.assert_eq(record.commit_source, "unknown")
					helpers.assert_eq(record.config_dir, "")
					helpers.assert_eq(#world.errors, 1)
					helpers.assert_eq(#world.warnings, 2)
				end)
		end
	end)
end)

helpers.describe("crash reporter: the write", function()
	helpers.it("creates the missing folders one by one, then the stamped file", function()
		with_reporter({ existing = { ["/logs/"] = true } }, function(M, world)
			helpers.assert_eq(M.save(REPORT), STEM .. ".json")
			helpers.assert_eq(world.made, { "/logs/crash/" })
			helpers.assert_eq(#world.created, 1)
			helpers.assert_contains(world.created[1].content, "boom")
		end)
	end)

	helpers.it("numbers the next name while the one before exists", function()
		with_reporter({ answers = { "exists", "exists" } }, function(M, world)
			helpers.assert_eq(M.save(REPORT), STEM .. "-3.json")
			helpers.assert_eq({ world.created[1].path, world.created[2].path },
				{ STEM .. ".json", STEM .. "-2.json" })
		end)
	end)

	helpers.it("gives up on a refusal or a raise, naming it", function()
		for _, case in ipairs({ { "denied", "status=denied): no rights" }, { "raise", "disk gone" } }) do
			with_reporter({ answers = { case[1] } }, function(M, world)
				helpers.assert_nil(M.save(REPORT))
				helpers.assert_eq(#world.created, 1)
				helpers.assert_contains(world.errors[1], case[2])
			end)
		end
	end)

	helpers.it("stops after a thousand taken names", function()
		local attempts = 0
		with_reporter({ fs = { create_if_absent = function()
			attempts = attempts + 1
			return false, "exists"
		end } }, function(M, world)
			helpers.assert_nil(M.save(REPORT))
			helpers.assert_eq(attempts, 1000)
			helpers.assert_contains(world.errors[1], "after 1000 attempts")
		end)
	end)

	helpers.it("refuses without the atomic create", function()
		with_reporter({ fs = {} }, function(M, world)
			helpers.assert_nil(M.save(REPORT))
			helpers.assert_contains(world.errors[1], "create-if-absent persistence is unavailable")
		end)
	end)
end)

helpers.describe("crash reporter: what the person is told", function()
	helpers.it("names the saved path as information", function()
		with_reporter({}, function(M, world)
			M.prompt_user(REPORT)
			helpers.assert_eq(world.notes, { { "<crash.report.saved_title>", STEM .. ".json", "info" } })
		end)
	end)

	helpers.it("says the save failed as an error", function()
		with_reporter({ answers = { "denied" } }, function(M, world)
			M.prompt_user(REPORT)
			helpers.assert_eq(world.notes, { { "<crash.report.save_failed>", "", "error" } })
		end)
	end)

	helpers.it("answers the reports folder of the logger", function()
		with_reporter({}, function(M)
			helpers.assert_eq(M.reports_dir(), "/logs/crash/")
		end)
	end)
end)
