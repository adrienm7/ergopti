--- tests/unit/diagnostics/ui/test_log_export_privacy.lua

--- ==============================================================================
--- MODULE: Exported Logs Carry No Identity (Linux)
--- DESCRIPTION:
--- The files written outside the logger (bootstrap.log) hold the home folder,
--- the account name and e-mail addresses as written: the export redacts every
--- entry before it leaves the machine, and exports nothing when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local SHARED = helpers.driver_root() .. "/../_shared/"
local HOME = "/home/zorblat"
local MODULE = "diagnostics.ui.log_export"

--- The canonical redactor for an invented account.
local function redactor(home)
	local Json = require("core.text.engine.json")
	local Redact = require("diagnostics.engine.reports.redact")
	local handle = assert(io.open(SHARED .. "diagnostics/data/redaction.json", "rb"))
	local rules = assert(Json.decode(handle:read("*a")))
	handle:close()
	return function(text)
		return Redact.apply(text, rules, { home = home, user = "zorblat", config_dir = home .. "/.config/app" })
	end
end

--- Runs one export whose sink hands out `capture`; returns the archived data.
local function exported(capture)
	local data, outcome = {}, nil
	Doubles.with({
		["core.logger.engine.shim"] = Doubles.logger(),
		["core.logger.engine.sink"] = { capture_redactor = capture },
		["core.fs.engine.native_directory"] = { entries = function(dir)
			if dir == "/l" then return { { name = "bootstrap.log", kind = "file" } } end
			return {}
		end },
		["core.fs.adapters.file_system"] = { read = function()
			return (("launcher started from HOME/Apps by zorblat, mail quimby@example.invalid\nsecond line HOME\n"):gsub("HOME", HOME))
		end },
		["core.fs.engine.zip_writer"] = { build = function(entries)
			for _, entry in ipairs(entries) do data[#data + 1] = entry.data end
			return "ZIP"
		end },
	}, { MODULE }, function()
		local Export = require(MODULE)
		Export._set_services({
			logs_dir = function() return "/l" end,
			default_dir = function() return "/l" end,
			redactor = capture,
			destination_dir = function() return nil, "no folder in this case" end,
			now = function() return { year = 2026, month = 11, day = 25, hour = 1, min = 2, sec = 3 } end,
			translate = function(key) return key end,
			notify = function() end,
			copy = function() return true end,
			reveal = function() return true end,
		})
		outcome = Export.run()
		Export._set_services(nil)
	end)
	return data, outcome
end

helpers.describe("log export: identity (linux)", function()
	helpers.it("redacts the home folder, the account and addresses of each entry", function()
		local data = exported(function() return redactor(HOME) end)
		local text = table.concat(data, "\n")
		helpers.assert_eq(text:find("zorblat", 1, true), nil, text)
		helpers.assert_eq(text:find("quimby", 1, true), nil, text)
		helpers.assert_contains(text, "launcher started")
		helpers.assert_eq(#data, 1)
	end)

	for name, capture in pairs({
		["there is no redactor"] = function() return nil end,
		["the redactor refuses a line"] = function() return function() return nil end end,
	}) do
		helpers.it("archives nothing when " .. name, function()
			local data, outcome = exported(capture)
			helpers.assert_eq(data, {})
			helpers.assert_eq(outcome, false)
		end)
	end
end)
