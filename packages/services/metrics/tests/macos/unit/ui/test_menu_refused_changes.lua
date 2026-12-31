--- tests/unit/metrics/ui/test_menu_refused_changes.lua

--- ==============================================================================
--- MODULE: Metrics Menu, Refused Changes
--- DESCRIPTION:
--- What the Metrics rows leave ticked, running and logged when the settings,
--- the engine or a capability refuses the change the user clicked.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menu = require("tests.support.metrics.metrics_menu_fixture")
local COMMAND = require("settings._generated.keys").COMMAND

--- Records the errors the menu logs, with the source each names.
local function errors_of()
	local logger = require("core.logger.engine.logger")
	local seen = {}
	logger.error = function(source, message, ...)
		seen[#seen + 1] = { source = source, text = string.format(message, ...) }
	end
	return seen
end

--- Whether any recorded call is the given "name value" line.
local function made(world, name)
	for _, line in ipairs(world.made()) do
		if line:sub(1, #name) == name then return true end
	end
	return false
end

helpers.describe("Metrics menu: a readout row the settings refuse", function()
	helpers.it("stays unchecked, starts nothing and says so", function()
		with_menu({}, function(world)
			local errors = errors_of()
			world.calls, world.saved = {}, false
			helpers.assert_eq(world.commands[COMMAND.WPM_WIDGET](), false)
			helpers.assert_eq(world.state.keystats_float_wpm, false)
			helpers.assert_eq(made(world, "widget.start"), false, "nothing starts on an unsaved tick")
			helpers.assert_true(#errors >= 1)
			helpers.assert_true(errors[1].source:find("metrics", 1, true) ~= nil,
				"the log line says it comes from the Metrics menu")
		end)
	end)
end)

helpers.describe("Metrics menu: a filter this engine cannot apply", function()
	helpers.it("keeps the tick and names the filter in the log", function()
		with_menu({}, function(world)
			local errors = errors_of()
			world.engine.set_private_filter_enabled = nil
			helpers.assert_eq(world.commands[COMMAND.FILTER_PRIVATE](), false)
			helpers.assert_eq(world.state.keystats_private_filter_enabled, false)
			helpers.assert_eq(world.saves, 0)
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1].text:find("Private filter", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("Metrics menu: an engine that refuses to start", function()
	helpers.it("stops both readouts and unchecks Metrics", function()
		with_menu({ state = { keystats_enabled = false, keystats_menubar_wpm = true,
			keystats_float_wpm = true } }, function(world)
			world.calls, world.alert_answer = {}, "button.activate"
			world.answers["engine.start"] = false
			helpers.assert_eq(world.commands[COMMAND.METRICS_TOGGLE](), false)
			helpers.assert_eq(world.state.keystats_enabled, false)
			helpers.assert_eq(made(world, "menubar.stop"), true)
			helpers.assert_eq(made(world, "widget.stop"), true)
			helpers.assert_eq(made(world, "widget.start"), false)
		end)
	end)
end)
