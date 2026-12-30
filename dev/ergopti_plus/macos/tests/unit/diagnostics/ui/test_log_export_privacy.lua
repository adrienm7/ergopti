--- tests/unit/diagnostics/ui/test_log_export_privacy.lua

--- ==============================================================================
--- MODULE: Exported Logs Carry No Identity (macOS)
--- DESCRIPTION:
--- The files written outside the logger (launcher.log, the boot journal) hold
--- the home folder, the account name and e-mail addresses as written: the
--- export redacts every entry before it leaves the Mac.
--- ==============================================================================

local helpers = require("tests.helpers")

local SHARED = helpers.shared("diagnostics/data/redaction.json")
local HOME = "/Users/zorblat"

--- The canonical redactor for an invented account.
local function redactor(home)
	local Json = require("core.text.engine.json")
	local Redact = require("diagnostics.engine.reports.redact")
	local handle = assert(io.open(SHARED, "rb"))
	local rules = assert(Json.decode(handle:read("*a")))
	handle:close()
	return function(text)
		return Redact.apply(text, rules, { home = home, user = "zorblat", config_dir = home .. "/.config/app" })
	end
end

helpers.describe("log export: identity (macOS)", function()
	helpers.it("redacts the home folder, the account and addresses of each entry", function()
		local data = {}
		local modules = { "diagnostics.ui.log_export", "core.logger.engine.logger", "core.fs.engine.zip_writer",
			"core.i18n.engine.i18n" }
		helpers.with_stub_scope(modules, function()
			local logger = helpers.make_logger_stub()
			logger.redact_message = redactor(HOME)
			package.loaded[modules[2]] = logger
			package.loaded[modules[3]] = { build = function(entries)
				for _, entry in ipairs(entries) do data[#data + 1] = entry.data end
				return "ZIP"
			end }
			package.loaded[modules[4]] = { get = function(key) return key end }
			package.loaded[modules[1]] = nil
			local logs = "/l/"
			require(modules[1]).export({
				files = function() return {
					list_regular_files = function(dir) return dir == logs and { "launcher.log" } or {} end,
					read = function() return ("launcher started from HOME/Apps by zorblat, mail quimby@example.invalid\nsecond line HOME\n"):gsub("HOME", HOME) end,
					target_folder = function() return "/d" end,
					write_atomic = function() return "/d/a.zip" end,
				} end,
				logs_dir = function() return logs end,
				default_logs_dir = function() return logs end,
				home = function() return HOME end,
				now = function() return { year = 2026, month = 11, day = 25, hour = 1, min = 2, sec = 3 } end,
				copy = function() return true end,
				reveal = function() end,
				notify = function() return true end,
			})
		end)
		local text = table.concat(data, "\n")
		helpers.assert_eq(text:find("zorblat", 1, true), nil, text)
		helpers.assert_eq(text:find("quimby", 1, true), nil, text)
		helpers.assert_contains(text, "launcher started")
		helpers.assert_eq(#data, 1)
	end)
end)

helpers.describe("log export: a line that cannot be redacted (macOS)", function()
	helpers.it("writes no archive", function()
		local built, written = 0, 0
		local modules = { "diagnostics.ui.log_export", "core.logger.engine.logger", "core.fs.engine.zip_writer",
			"core.i18n.engine.i18n" }
		helpers.with_stub_scope(modules, function()
			local logger = helpers.make_logger_stub()
			logger.redact_message = function() return nil end
			package.loaded[modules[2]] = logger
			package.loaded[modules[3]] = { build = function() built = built + 1; return "ZIP" end }
			package.loaded[modules[4]] = { get = function(key) return key end }
			package.loaded[modules[1]] = nil
			local path = require(modules[1]).export({
				files = function() return {
					list_regular_files = function() return { "launcher.log" } end,
					read = function() return "a line\n" end,
					target_folder = function() return "/d" end,
					write_atomic = function() written = written + 1; return "/d/a.zip" end,
				} end,
				logs_dir = function() return "/l/" end,
				default_logs_dir = function() return "/l/" end,
				home = function() return HOME end,
				now = function() return { year = 2026, month = 11, day = 25, hour = 1, min = 2, sec = 3 } end,
				notify = function() return true end,
			})
			helpers.assert_nil(path)
		end)
		helpers.assert_eq({ built, written }, { 0, 0 })
	end)
end)
