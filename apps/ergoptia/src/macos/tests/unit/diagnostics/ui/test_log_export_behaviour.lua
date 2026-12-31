--- tests/unit/diagnostics/ui/test_log_export_behaviour.lua

--- ==============================================================================
--- MODULE: Log Export Behaviour (macOS)
--- DESCRIPTION:
--- The refusals, log lines and production ports of
--- diagnostics/ui/log_export.lua: every failing step ends in the failure notice
--- with its cause in the log, and the default effects call the real owners with
--- exactly what they are given.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.log_export", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"core.fs.engine.zip_writer", "diagnostics.adapters.log_export_files", "clipboard.adapters.clipboard",
	"diagnostics.ui.healthcheck.report", "platform.focus.application_notifier" }

local AppDirs = require("core.fs._generated.app_dirs")
local PREFIX = require("core.logger._generated.log_export_data").name_prefix

local STAMP = { year = 2027, month = 1, day = 5, hour = 4, min = 3, sec = 2 }
local LOG_NAME = AppDirs.files.unified_prefix .. "2027-01-05" .. AppDirs.files.extension
local ARCHIVE = PREFIX .. "2027-01-05_04-03-02" .. require("core.logger._generated.log_export_data").extension

--- Loads the export with recording effects over one logs folder.
--- @param setup table Overrides of the scripted world.
--- @param body function(Export, world, effects)
local function with_export(setup, body)
	helpers.with_fresh_modules(MODULES, function()
		local world = { errors = {}, warnings = {}, successes = {}, listed = {}, notices = {}, reveals = {},
			written = {}, copies = {} }
		local logger = helpers.make_logger_stub()
		for field, list in pairs({ error = world.errors, warn = world.warnings, success = world.successes }) do
			logger[field] = function(_, message, ...) list[#list + 1] = string.format(message, ...) end
		end
		logger.start = function(_, message) world.started = message end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key)
			if key == "log_export.done" then return "Saved in %s now" end
			return "[" .. key .. "]"
		end }
		package.loaded["core.fs.engine.zip_writer"] = { build = function(entries, stamp)
			world.entries, world.zip_stamp = entries, stamp
			if setup.zip_error then error(setup.zip_error, 0) end
			return "ZIP"
		end }
		local files = {
			list_regular_files = function(dir)
				world.listed[#world.listed + 1] = dir
				if setup.unlistable == dir then return nil, "cannot list it" end
				if dir == "/logs/" then return setup.names or { LOG_NAME } end
				return {}
			end,
			read = function(path)
				world.read_path = path
				if setup.read_error then return nil, setup.read_error end
				if setup.read_raises then error("disk gone", 0) end
				return "line\n"
			end,
			target_folder = function(home)
				world.home = home
				return setup.target == nil and "/dl" or setup.target or nil
			end,
			write_atomic = function(dir, name, bytes)
				world.written = { dir = dir, name = name, bytes = bytes }
				if setup.write_error then return nil, setup.write_error end
				return setup.path or (dir .. "/" .. name)
			end,
		}
		local effects = {
			files = function() return files end,
			logs_dir = function() return "/logs//" end,
			default_logs_dir = function() return "/default" end,
			home = function() return "/Users/t" end,
			now = function() return STAMP end,
			copy = function(text) world.copies[#world.copies + 1] = text; return setup.copy ~= false end,
			reveal = function(path, done) world.reveals[#world.reveals + 1] = path; done(setup.receipt or { ok = true }) end,
			notify = function(title, body_text, kind)
				world.notices[#world.notices + 1] = { title, body_text, kind }
				return true
			end,
		}
		body(require("diagnostics.ui.log_export"), world, effects)
	end)
end

local FAILED = { "[log_export.failed_title]", "[log_export.failed]", "error" }

helpers.describe("log export behaviour", function()
	helpers.it("lists the three folders, writes under the padded date and answers the path", function()
		with_export({}, function(Export, world, effects)
			local path = Export.export(effects)
			helpers.assert_eq(world.started, "Exporting the logs as one archive…")
			table.sort(world.listed)
			helpers.assert_eq(world.listed, { "/default/", "/logs/", "/logs/crash_reports/" })
			helpers.assert_eq(world.read_path, "/logs/" .. LOG_NAME)
			helpers.assert_eq(world.entries, { { name = LOG_NAME, data = "line\n" } })
			helpers.assert_eq(world.zip_stamp, STAMP)
			helpers.assert_eq(world.home, "/Users/t")
			helpers.assert_eq(world.written, { dir = "/dl", name = ARCHIVE, bytes = "ZIP" })
			helpers.assert_eq(path, "/dl/" .. ARCHIVE)
			helpers.assert_eq(world.copies, { path })
			helpers.assert_eq(world.reveals, { path })
			helpers.assert_eq(world.notices, { { "[log_export.done_title]", "Saved in " .. path .. " now", "info" } })
			helpers.assert_eq(world.successes, { "Exported 1 log file(s) to " .. path .. "." })
			helpers.assert_eq(#world.warnings, 0)
		end)
	end)

	helpers.it("names a path holding percent signs literally", function()
		with_export({ path = "/dl/100%1.zip" }, function(Export, world, effects)
			Export.export(effects)
			helpers.assert_eq(world.notices[1][2], "Saved in /dl/100%1.zip now")
		end)
	end)

	local failures = {
		{ "an unlistable logs folder", { unlistable = "/logs/" }, "cannot list it" },
		{ "an unlistable crash folder", { unlistable = "/logs/crash_reports/" }, "cannot list it" },
		{ "a refused read", { read_error = "denied" }, "cannot read " .. LOG_NAME .. ": denied" },
		{ "a read that raises", { read_raises = true }, "disk gone" },
		{ "a failed archive build", { zip_error = "too big" }, "too big" },
		{ "no destination folder", { target = false }, "neither ~/Downloads nor ~/Desktop is a folder" },
		{ "a refused write", { write_error = "full" }, "full" },
	}
	for _, case in ipairs(failures) do
		helpers.it("fails aloud on " .. case[1], function()
			with_export(case[2], function(Export, world, effects)
				helpers.assert_nil(Export.export(effects))
				helpers.assert_eq(world.errors, { "The logs could not be exported: " .. case[3] .. "." })
				helpers.assert_eq(world.notices, { FAILED })
				helpers.assert_eq(#world.copies + #world.reveals + #world.successes, 0)
			end)
		end)
	end

	helpers.it("warns, without an error, when there is nothing to export", function()
		with_export({ names = { "notes.txt" } }, function(Export, world, effects)
			helpers.assert_nil(Export.export(effects))
			helpers.assert_eq(world.warnings, { "No log file to export in /logs//." })
			helpers.assert_eq(world.notices, { { "[log_export.failed_title]", "[log_export.empty]", "warn" } })
			helpers.assert_eq(#world.errors, 0)
			helpers.assert_nil(world.entries)
		end)
	end)

	helpers.it("still succeeds when the clipboard refuses, and says so", function()
		with_export({ copy = false }, function(Export, world, effects)
			helpers.assert_type(Export.export(effects), "string")
			helpers.assert_eq(world.warnings, { "The archive path could not be copied to the clipboard." })
			helpers.assert_eq(#world.reveals, 1)
		end)
	end)
end)

helpers.describe("log export behaviour (continued)", function()

	for name, case in pairs({
		["a refused receipt"] = { { ok = false, error = "gone" }, "gone" },
		["a receipt that is no table"] = { "timeout", "timeout" },
		["a truthy but untrue ok"] = { { ok = "yes", error = "odd" }, "odd" },
	}) do
		helpers.it("warns about " .. name .. " from Finder", function()
			with_export({ receipt = case[1] }, function(Export, world, effects)
				helpers.assert_type(Export.export(effects), "string")
				helpers.assert_eq(world.warnings,
					{ "The archive could not be revealed in Finder (reason=" .. case[2] .. ")." })
			end)
		end)
	end

	helpers.it("calls the production owners when no effect is replaced", function()
		with_export({}, function(Export, world, effects)
			local logger = package.loaded["core.logger.engine.logger"]
			logger.logs_dir = function() return "/logs/" end
			logger.FALLBACK_LOG_DIR = "/fallback"
			local files = effects.files()
			package.loaded["diagnostics.adapters.log_export_files"] = files
			package.loaded["clipboard.adapters.clipboard"] = { write = function(text) world.copied = text; return true end }
			package.loaded["diagnostics.ui.healthcheck.report"] = { reveal_in_finder = function(path, done, current)
				world.revealed, world.current = path, current()
				done({ ok = true })
			end }
			package.loaded["platform.focus.application_notifier"] = { send = function(title, options)
				world.sent = { title, options }
				return true
			end }
			local before = os.date("*t")
			local today = AppDirs.files.unified_prefix
				.. string.format("%04d-%02d-%02d", before.year, before.month, before.day) .. AppDirs.files.extension
			files.list_regular_files = function(dir)
				world.listed[#world.listed + 1] = dir
				return dir == "/logs/" and { today } or {}
			end
			local path = Export.export()
			table.sort(world.listed)
			helpers.assert_eq(world.listed, { "/fallback/", "/logs/", "/logs/crash_reports/" })
			helpers.assert_eq(world.home, os.getenv("HOME"))
			helpers.assert_contains(path, PREFIX .. string.format("%04d-%02d-%02d_", before.year, before.month, before.day))
			helpers.assert_eq(world.copied, path)
			helpers.assert_eq(world.revealed, path)
			helpers.assert_eq(world.current, true)
			helpers.assert_eq(world.sent, { "[log_export.done_title]", { body = "Saved in " .. path .. " now", kind = "info" } })
			helpers.assert_eq(#world.warnings, 0)
			package.loaded["clipboard.adapters.clipboard"] = { write = function() return "queued" end }
			Export.export()
			helpers.assert_eq(world.warnings, { "The archive path could not be copied to the clipboard." })
		end)
	end)
end)
