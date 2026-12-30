--- tests/unit/metrics/ui/typing/test_typing_windows_that_cross.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Windows That Open And Close Across Each Other
--- DESCRIPTION:
--- A window can be opened or closed while another one is built, deleted or taken
--- back. A forgotten window would stay on the screen without its figures.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.metrics.typing_scope")
local load_dashboard = require("tests.support.metrics.typing_fixture")

local function scheduler()
	return {
		after = function() return { timer = {} }, true end,
		every = function() return { timer = {} }, true end,
		cancel = function(handle) handle.timer = nil; return true end,
	}
end

--- Opens a new native window each time; `during_delete` runs once, inside a deletion,
--- as the line the window factory logs when a window closes can.
local function windows()
	local opened = {}
	package.loaded["core.ui.ui.builder"].show_webview = function(options)
		local view = { options = options, deleted = 0 }
		function view:delete()
			local during = self.during_delete
			self.during_delete = nil
			if during then during() end
			self.deleted = self.deleted + 1
			options.on_close()
		end
		function view:evaluateJavaScript() return self end
		function view:hswindow() return nil end
		opened[#opened + 1] = view
		if opened.on_new then opened.on_new(view, #opened) end
		return view
	end
	return opened
end

--- Runs an order once, from inside the first line of a level that holds this text.
local function on_line(level, text, order)
	local logger = package.loaded["core.logger.engine.logger"]
	local real = logger[level]
	logger[level] = function(_, template)
		if template:find(text, 1, true) then
			logger[level] = real
			order()
		end
	end
end

helpers.describe("typing dashboard: a window opened during another order", function()
	Scope.it("stays the open one when it came during the deletion of the last", function()
		local dashboard = load_dashboard(scheduler())
		local opened = windows()
		helpers.assert_eq(dashboard.show(), true)
		opened[1].during_delete = function()
			dashboard.close()
			helpers.assert_eq(dashboard.show(), true)
		end
		dashboard.close()
		helpers.assert_eq(#opened, 2)
		helpers.assert_true(dashboard.window() == opened[2], "the window on the screen is still known")
	end)

	Scope.it("stays the open one when the last opening is taken back", function()
		local port = scheduler()
		local after = port.after
		local dashboard = load_dashboard(port)
		local opened = windows()
		port.after = function() return nil, false end
		on_line("error", "continuation timer was not committed", function()
			port.after = after
			dashboard.close()
			helpers.assert_eq(dashboard.show(), true)
		end)
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(#opened, 2)
		helpers.assert_true(dashboard.window() == opened[2], "the window on the screen is still known")
	end)

	Scope.it("is deleted later when macOS kept it during another deletion", function()
		local port = scheduler()
		local dashboard = load_dashboard(port)
		local opened = windows()
		port.after = function() return nil, false end
		opened.on_new = function(view, index)
			if index == 1 then
				view.during_delete = function() helpers.assert_eq(dashboard.show(), false) end
			else
				view.during_delete = function() error("the window server is busy") end
			end
		end
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq({ #opened, opened[2].deleted }, { 2, 0 })
		dashboard.close()
		helpers.assert_eq(opened[2].deleted, 1, "the kept window is deleted at the next occasion")
	end)

	Scope.it("is not forgotten when an older window closes", function()
		local dashboard = load_dashboard(scheduler())
		local opened = windows()
		on_line("start", "Opening typing metrics dashboard", function()
			helpers.assert_eq(dashboard.show(), true)
		end)
		helpers.assert_eq(dashboard.show(), true)
		opened[1].options.on_close()
		helpers.assert_true(dashboard.window() == opened[2], "only the older window closed")
	end)
end)
