--- tests/unit/core/ui/webview/test_dock_icon.lua

--- ==============================================================================
--- MODULE: Dock Icon While a Window Is Open (macOS)
--- DESCRIPTION:
--- Drives core/ui/engine/dock_icon.lua through the window list that reports an
--- opening: nothing touches the Dock while the setting is off, the icon stays
--- until the last window is gone (minimized and Cmd+H included), and a click on
--- it raises the windows instead of opening the engine's console.
--- ==============================================================================

local helpers = require("tests.helpers")

local KEY = "script.dock_icon_with_windows"

--- Runs a callback on fresh modules over a recorded native Dock.
local function with_dock(stored, callback)
	local names = { "core.ui.engine.dock_icon", "core.ui.adapters.dock_tile", "core.ui.adapters.own_window",
		"platform.focus.running_application", "core.ui.ui.reading_views", "core.fs.adapters.storage",
		"core.events.timer_scheduler" }
	local saved = {}
	for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], nil end
	local saved_hs = _G.hs
	local dock = { shown = false, stored = stored, timers = 0, focused = 0, hidden_app = false }
	_G.hs = setmetatable({
		dockicon = {
			visible = function() return dock.shown end,
			show = function() dock.shown = true end,
			hide = function() dock.shown = false end,
		},
		openConsoleOnDockClick = function(state) dock.console = state end,
		focus = function() dock.focused = dock.focused + 1 end,
	}, { __index = saved_hs })
	package.loaded["core.events.timer_scheduler"] = {
		every = function(_, tick)
			if dock.refuse_timer then return {}, false end
			dock.timers, dock.tick = dock.timers + 1, tick
			return {}, true
		end,
		cancel = function() dock.timers = dock.timers - 1; return true end,
	}
	package.loaded["platform.focus.running_application"] = { current = function()
		return { isHidden = function() return dock.hidden_app end }
	end }
	package.loaded["core.ui.adapters.own_window"] = { for_webview = function(view) return view.window end }
	package.loaded["core.fs.adapters.storage"] = { get = function(key, default)
		if key == KEY and dock.stored ~= nil then return dock.stored end
		return default
	end }
	local ok, err = pcall(callback, dock, require("core.ui.ui.reading_views"), require("core.ui.engine.dock_icon"))
	_G.hs = saved_hs
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- One window double: `visible` and `minimized` are its state, `deleted` makes
--- every call raise as a deleted webview does.
local function window()
	local view = { visible = true, minimized = false, raised = 0 }
	view.isVisible = function(self)
		if self.deleted then error("deleted webview") end
		return self.visible
	end
	view.window = {
		isMinimized = function() return view.minimized end,
		unminimize = function() view.minimized = false end,
		raise = function() view.raised = view.raised + 1 end,
	}
	return view
end

helpers.describe("macOS Dock icon while a window is open (dock-icon-with-windows)", function()
	helpers.it("leaves the Dock alone by default", function()
		with_dock(nil, function(dock, Views)
			local view = window()
			Views.track(view)
			helpers.assert_eq(dock.shown, false)
			helpers.assert_eq(dock.timers, 0, "no timer runs while the setting is off")
			helpers.assert_eq(view.visible, true)
		end)
	end)

	helpers.it("keeps the icon until the last window closes", function()
		with_dock(true, function(dock, Views)
			local first, second = window(), window()
			Views.track(first)
			helpers.assert_eq(dock.shown, true)
			Views.track(second)
			helpers.assert_eq(dock.timers, 1, "one timer follows every window")
			first.deleted = true
			dock.tick()
			helpers.assert_eq(dock.shown, true, "the second window is still open")
			second.visible, second.window = false, nil
			dock.tick()
			helpers.assert_eq(dock.shown, false)
			helpers.assert_eq(dock.timers, 0, "the timer ends with the icon")
		end)
	end)

	helpers.it("keeps the icon of a minimized window and of a hidden app", function()
		with_dock(true, function(dock, Views)
			local view = window()
			Views.track(view)
			view.visible, view.minimized = false, true
			dock.tick()
			helpers.assert_eq(dock.shown, true, "the Dock is the way back to a minimized window")
			view.minimized, dock.hidden_app = false, true
			dock.tick()
			helpers.assert_eq(dock.shown, true, "and to an app hidden by Cmd+H")
		end)
	end)
end)

helpers.describe("macOS Dock icon, its setting, its clicks and its start (dock-icon-with-windows)", function()
	helpers.it("follows the setting while a window is open", function()
		with_dock(false, function(dock, Views)
			local view = window()
			Views.track(view)
			dock.stored = true
			Views.refresh_dock_icon()
			helpers.assert_eq(dock.shown, true, "turned on, the open window counts")
			dock.stored = false
			dock.tick()
			helpers.assert_eq(dock.shown, false, "turned off from any path, the timer sees it")
			helpers.assert_eq(view.visible, true)
		end)
	end)

	helpers.it("raises the windows on a click and drops a reload's leftover icon", function()
		with_dock(true, function(dock, Views, DockIcon)
			dock.shown = true
			DockIcon.start()
			helpers.assert_eq(dock.shown, false, "the previous run's icon goes")
			helpers.assert_eq(dock.console, false, "a click never opens the engine's console")
			local view = window()
			Views.track(view)
			view.visible, view.minimized = false, true
			_G.hs.dockIconClickCallback()
			helpers.assert_eq(view.minimized, false)
			helpers.assert_eq(view.raised, 1)
			helpers.assert_eq(dock.focused, 1)
		end)
	end)

	helpers.it("shows no icon that nothing would remove", function()
		with_dock(true, function(dock, Views)
			dock.refuse_timer = true
			local view = window()
			Views.track(view)
			helpers.assert_eq(dock.shown, false)
			helpers.assert_eq(view.visible, true)
		end)
	end)

	helpers.it("counts a window once it shows, on the windows that build their own webview", function()
		-- Reported before show(), the window is not visible yet and the icon never came.
		for _, show in ipairs({ "return wv:show()", "return webview:show()" }) do
			local source = helpers.read_driver_source(show)
			local shown = assert(source:find(show, 1, true))
			helpers.assert_true(source:find('reading_views").track(', shown, true) ~= nil, show)
			helpers.assert_nil(source:sub(1, shown):find('reading_views").track(', 1, true), show)
		end
	end)

	helpers.it("lets the app start when the Dock refuses", function()
		with_dock(nil, function(_, _, DockIcon)
			_G.hs.openConsoleOnDockClick = function() error("refused") end
			DockIcon.start()
		end)
	end)

	helpers.it("starts at boot and is offered by the Configuration menu", function()
		helpers.assert_contains(helpers.read_driver_source("schedule_boot_deferral(\"WebKit warm-up\""),
			'require("core.ui.engine.dock_icon").start()')
		helpers.assert_contains(helpers.read_driver_source("toggle_dock_icon          = function()"),
			"refresh_dock_icon()", "a window already open counts when the setting is turned on")
	end)
end)
