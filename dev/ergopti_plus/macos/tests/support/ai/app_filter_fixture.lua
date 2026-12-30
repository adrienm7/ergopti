--- tests/support/ai/app_filter_fixture.lua

--- ==============================================================================
--- MODULE: Application Filter Fixture
--- DESCRIPTION:
--- Loads the real ai/engine/prediction/app_filter.lua over one mutable native
--- desktop: the frontmost application, the focused window and the focused
--- Accessibility element, with every read counted.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local M = {}

local FILTER = "ai.engine.prediction.app_filter"
local LOGGER = "core.logger.engine.logger"
local UTILS = "hotstrings.engine.expander.utils"
local DETECTOR = "platform.focus.secure_field_detector"

--- Builds one Accessibility element over an attribute table.
--- A function value is called, so an attribute can raise or refuse.
--- @param attributes table Attribute name to value.
--- @return table element
function M.element(attributes)
	return { attributeValue = function(_, name)
		local value = attributes[name]
		if type(value) == "function" then return value() end
		return value
	end }
end

--- Builds one hs.application double.
--- @param fields table bundle, path, name and pid; a function value is called.
--- @return table application
function M.application(fields)
	local function reader(key)
		return function()
			local value = fields[key]
			if type(value) == "function" then return value() end
			return value
		end
	end
	return { bundleID = reader("bundle"), path = reader("path"), name = reader("name"), pid = reader("pid") }
end

--- Runs one scenario over a fresh filter.
--- @param callback function Receives the filter and its mutable desktop.
function M.with_filter(callback)
	helpers.with_stub_scope({ FILTER, LOGGER, UTILS, DETECTOR }, function()
		local desktop = {
			ignored = false, unread = false, ignored_arguments = nil,
			front = M.application({ bundle = "test.editor", path = "/Applications/Editor.app",
				name = "Editor", pid = 11 }),
			window = nil, attributes = {}, ax_pids = {}, focus_reads = 0,
		}
		local logger, lines = LogFixture.new()
		package.loaded[LOGGER] = logger
		desktop.lines = lines
		package.loaded[UTILS] = {
			is_ignored_window = function(titles, patterns)
				desktop.ignored_arguments = { titles = titles, patterns = patterns }
				return desktop.ignored
			end,
			window_mode_admits = function() return desktop.unread end,
		}
		local filter = helpers.load_with_stubs(FILTER, {
			application = { frontmostApplication = function()
				if desktop.front_error then error(desktop.front_error, 0) end
				return desktop.front
			end },
			window = { focusedWindow = function() return desktop.window end },
			axuielement = { applicationElementForPID = function(pid)
				desktop.ax_pids[#desktop.ax_pids + 1] = pid
				if desktop.ax_error then error(desktop.ax_error, 0) end
				if desktop.ax_absent then return nil end
				return { attributeValue = function(_, name)
					helpers.assert_eq(name, "AXFocusedUIElement")
					desktop.focus_reads = desktop.focus_reads + 1
					if desktop.focus_error then return nil, desktop.focus_error end
					return desktop.attributes and M.element(desktop.attributes) or nil
				end }
			end },
		})
		callback(filter, desktop)
	end)
end

--- Makes the desktop's frontmost application the named browser.
--- @param desktop table
--- @param bundle string
function M.use_browser(desktop, bundle)
	desktop.front = M.application({ bundle = bundle, path = "/Applications/Browser.app",
		name = "Browser", pid = 4242 })
end

return M
