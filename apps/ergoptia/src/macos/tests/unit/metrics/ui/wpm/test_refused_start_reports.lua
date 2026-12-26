--- tests/unit/metrics/ui/wpm/test_refused_start_reports.lua

--- ==============================================================================
--- MODULE: WPM Readouts Name A Refused Start
--- DESCRIPTION:
--- When the system refuses the menubar timer or hands back an unusable mouse
--- watcher, start() answers false and the error line says what was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menubar = require("tests.support.metrics.wpm_menubar_fixture")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

helpers.describe("WPM menubar: a timer the system does not commit", function()
	helpers.it("never records the refused timer as a committed one", function()
		with_menubar(function(menubar)
			package.loaded["core.events.timer_scheduler"].every = function()
				return { timer = {} }, false
			end
			local reported
			package.loaded["core.logger.engine.logger"].error = function(_, template, ...)
				reported = string.format(template, ...)
			end
			helpers.assert_eq(menubar.start(), false)
			helpers.assert_true(reported:find("WPM menubar timer acquisition failed: ", 1, true) == 1, reported)
			helpers.assert_true(reported:find("true", 1, true) == nil, reported)
		end)
	end)
end)

--- Starts the widget over a mouse watcher factory and returns the error lines.
local function refused_start(factory)
	local errors = {}
	with_widget(function(widget)
		package.loaded["core.logger.engine.logger"].error = function(_, template, ...)
			errors[#errors + 1] = string.format(template, ...)
		end
		helpers.with_stub_scope({ "keyboard.adapters.event_tap_gate" }, function()
			package.loaded["keyboard.adapters.event_tap_gate"] = { new = factory }
			helpers.assert_eq(widget.start(), false)
		end)
	end)
	return table.concat(errors, " | "), errors
end

helpers.describe("WPM widget: an unusable mouse watcher", function()
	helpers.it("reports a watcher that was never built", function()
		local reported = refused_start(function() return false end)
		helpers.assert_true(reported:find("mouse eventtap construction failed: false", 1, true) ~= nil, reported)
	end)

	helpers.it("reports a watcher that cannot say whether it runs", function()
		local reported, errors = refused_start(function()
			return { start = function(self) return self end, stop = function(self) return self end }
		end)
		local start_line
		for _, line in ipairs(errors) do
			if line:find("WPM widget mouse eventtap start failed", 1, true) then start_line = line end
		end
		helpers.assert_true(start_line ~= nil, reported)
		helpers.assert_true(start_line:find("mouse eventtap has no state probe", 1, true) ~= nil, start_line)
	end)
end)
