--- tests/unit/diagnostics/ui/test_log_openers_behaviour.lua

--- ==============================================================================
--- MODULE: Log Openers Behaviour (Linux)
--- DESCRIPTION:
--- The answers of each opener, the default notification, the refused
--- arguments and what is logged when nothing is opened.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local ENOENT = 2

local function with_openers(world, body)
	local logger, lines = Doubles.logger()
	world.lines = lines
	world.sent = {}
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.logger.engine.sink"] = {
			log_dir = function() return "/l" end,
			main_log_path = function() return "/l/main.log" end,
			errors_log_path = function() return "/l/errors.log" end,
		},
		["core.fs.engine.regular_file_reader"] = { ENOENT = ENOENT, open = function(path)
			world.opened_path = path
			if world.exists then
				return { close = function()
					if world.close_value ~= nil then return world.close_value, "close broke" end
					return true
				end }
			end
			return nil, "cannot: " .. path, world.code or ENOENT
		end },
		["diagnostics.engine.reports.error_description"] = { describe = function(value) return "<" .. tostring(value) .. ">" end },
		["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end },
		["platform.focus.application_notifier"] = { send = function(message, opts)
			world.sent[#world.sent + 1] = { message, opts }
			return world.delivery
		end },
	}, { "diagnostics.ui.log_openers" }, function()
		body(require("diagnostics.ui.log_openers"))
	end)
end

helpers.describe("log openers behaviour", function()
	helpers.it("answers true only when the opener answered exactly true", function()
		local world = { exists = true }
		with_openers(world, function(Openers)
			local targets = {}
			local function opener(value) return function(path) targets[#targets + 1] = path; return value end end
			for _, name in ipairs({ "open_logs_folder", "open_today_log", "open_today_errors" }) do
				helpers.assert_eq(Openers[name](opener(true)), true, name)
				helpers.assert_eq(Openers[name](opener(false)), false, name)
				helpers.assert_eq(Openers[name](opener("yes")), false, name)
				helpers.assert_eq(Openers[name](opener(nil)), false, name)
			end
			helpers.assert_eq({ targets[1], targets[5], targets[9] }, { "/l", "/l/main.log", "/l/errors.log" })
			helpers.assert_eq(world.opened_path, "/l/errors.log")
		end)
	end)

	helpers.it("refuses a missing opener or notifier by name", function()
		with_openers({}, function(Openers)
			for _, name in ipairs({ "open_logs_folder", "open_today_log", "open_today_errors" }) do
				local ok, err = pcall(Openers[name], "x")
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(err, "log openers need an opener function")
			end
			local ok, err = pcall(Openers.open_today_errors, function() end, 7)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "log openers need a notification function")
		end)
	end)

	helpers.it("notifies with the localized text by default and reports its delivery", function()
		local world = { delivery = true }
		with_openers(world, function(Openers)
			helpers.assert_eq(Openers.open_today_errors(function() error("no file to open") end), true)
			helpers.assert_eq(world.sent, { { "T:menu.debug.no_errors_today", { level = "info" } } })
			helpers.assert_eq(world.lines, { "info: No errors file for today at '/l/errors.log'; the user is told instead." })
			world.delivery = "ok"
			helpers.assert_eq(Openers.open_today_errors(function() end), false)
			helpers.assert_eq(world.lines[#world.lines], "error: The no-errors-today notification was not delivered.")
		end)
	end)

	helpers.it("answers false when the notice is refused", function()
		with_openers({}, function(Openers)
			helpers.assert_eq(Openers.open_today_errors(function() end, function() return false end), false)
			helpers.assert_eq(Openers.open_today_errors(function() end, function() return nil end), false)
		end)
	end)

	helpers.it("logs why the errors file could not be inspected and does nothing else", function()
		local world = { code = 13 }
		with_openers(world, function(Openers)
			local calls = 0
			local function count() calls = calls + 1; return true end
			helpers.assert_eq(Openers.open_today_errors(count, count), false)
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(world.lines, { "error: Errors file '/l/errors.log' could not be inspected: <cannot: /l/errors.log>." })
			world.exists, world.close_value = true, false
			helpers.assert_eq(Openers.open_today_errors(count, count), false)
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(world.lines[2], "error: Errors file '/l/errors.log' could not be inspected: <close broke>.")
		end)
	end)
end)
