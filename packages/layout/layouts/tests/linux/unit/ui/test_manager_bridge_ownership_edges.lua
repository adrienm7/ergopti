--- tests/unit/layouts/ui/test_manager_bridge_ownership_edges.lua

--- ==============================================================================
--- MODULE: Layout Manager Bridge, Page Ownership Edges (Linux)
--- DESCRIPTION:
--- Which page layouts/ui/layout_manager/bridge.lua answers, how it closes a
--- window and opens a link when the desktop cannot, and what a window shows
--- once its page is ready after a menu entry asked for a tab.
--- ==============================================================================

local helpers = require("tests.helpers")

local APP = require("settings._generated.keys").COMMAND.LAYOUT_MANAGER

--- A daemon state over a recording manager, shell and registry.
--- @param settings table|nil
--- @return table state
--- @return table record
local function daemon(settings)
	settings = settings or {}
	local record = { pushes = {}, hidden = {}, commands = {}, shown = {} }
	local state = {
		webview_manager = {
			eval_js = function(app, js)
				record.pushes[#record.pushes + 1] = { app = app, js = js }
				return true
			end,
			hide = function(app, epoch)
				record.hidden[#record.hidden + 1] = { app, epoch }
				return true
			end,
			show = function(app)
				record.shown[#record.shown + 1] = app
				if settings.refuse_show then return false end
				return true
			end,
			page_current = settings.page_current,
		},
		shell = {
			has_command = function() return not settings.no_xdg end,
			quote = function(value) return value end,
			run = function(command) record.commands[#record.commands + 1] = command end,
		},
		i18n = { get = function(key) return key end },
		layout_registry = {
			snapshot = function()
				return { platform = "linux", installed = {},
					index = { layouts = { { id = "a", homepage = "https://example.org" } } } }
			end,
			refresh = function() end,
			install = function() end,
			uninstall = function() end,
			select = function() end,
		},
	}
	return state, record
end

--- Loads a fresh bridge.
--- @return table bridge
local function bridge()
	local Bridge = helpers.load_module("layouts.ui.layout_manager.bridge")
	Bridge._reset()
	Bridge.editor._reset()
	return Bridge
end

--- How many pushes hold a fragment.
--- @param record table
--- @param fragment string
--- @return number
local function pushed(record, fragment)
	local total = 0
	for _, push in ipairs(record.pushes) do
		if push.js:find(fragment, 1, true) then total = total + 1 end
	end
	return total
end

--- Runs a body with the shim's error lines counted.
--- @param body function
--- @return number errors
local function errors_of(body)
	local Logger = require("core.logger.engine.shim")
	local real, errors = Logger.error, 0
	Logger.error = function() errors = errors + 1 end
	local ok, err = pcall(body)
	Logger.error = real
	assert(ok, err)
	return errors
end

local CURRENT = function(app, epoch) return app == APP and epoch == 2 end

helpers.describe("layout manager bridge: which page is answered", function()
	helpers.it("answers only the exact native page its context names", function()
		local cases = {
			{ context = { app_name = APP, epoch = 2 }, handled = true },
			{ context = { app_name = "other", epoch = 2 }, handled = false },
			{ context = { app_name = APP, epoch = "2" }, handled = false },
			{ context = { app_name = APP, epoch = 3 }, handled = false },
			{ context = { epoch = 2 }, handled = false },
			{ context = "no context", handled = true },
		}
		for index, case in ipairs(cases) do
			local state, record = daemon({ page_current = CURRENT })
			local answer = bridge().on_message({ action = "ready" }, state, case.context)
			helpers.assert_eq(answer, { handled = case.handled }, "case " .. index)
			helpers.assert_eq(#record.pushes > 0, case.handled, "case " .. index)
		end
		local state = daemon()
		helpers.assert_eq(bridge().on_message("ready", state, { app_name = APP, epoch = 2 }), { handled = false },
			"a manager that cannot prove a page answers no epoch")
	end)

	helpers.it("handles nothing for a registry missing an operation, or no daemon state", function()
		for _, method in ipairs({ "snapshot", "refresh", "install", "uninstall", "select" }) do
			local state, record = daemon()
			state.layout_registry[method] = nil
			local errors = errors_of(function()
				helpers.assert_eq(bridge().on_message({ action = "ready" }, state), { handled = false }, method)
			end)
			helpers.assert_eq({ errors, #record.pushes }, { 1, 0 }, method)
		end
		local state = daemon()
		state.webview_manager.eval_js = nil
		helpers.assert_eq(bridge().on_message({ action = "ready" }, state), { handled = false })
	end)

	helpers.it("closes through the page's own capability, else hides that page", function()
		local closed = 0
		local state, record = daemon({ page_current = CURRENT })
		local context = { app_name = APP, epoch = 2, close_owned_window = function() closed = closed + 1; return true end }
		local Bridge = bridge()
		helpers.assert_eq(Bridge.on_message({ action = "close" }, state, context), { handled = true })
		helpers.assert_eq({ closed, #record.hidden }, { 1, 0 })
		context.close_owned_window = nil
		Bridge.on_message({ action = "close" }, state, context)
		helpers.assert_eq(record.hidden, { { APP, 2 } })
		state, record = daemon()
		state.webview_manager.hide = nil
		bridge().on_message({ action = "close" }, state)
		helpers.assert_eq(record.hidden, {})
	end)

	helpers.it("shows the page one new state once its own change ends", function()
		local finish
		local state, record = daemon({ page_current = CURRENT })
		state.layout_registry.install = function(_, done) finish = done end
		local Bridge, context = bridge(), { app_name = APP, epoch = 2 }
		Bridge.on_message({ action = "ready" }, state, context)
		Bridge.on_message({ action = "install", id = "a" }, state, context)
		local before = pushed(record, "updateState")
		finish(true)
		helpers.assert_eq(pushed(record, "updateState") - before, 1)
	end)

	helpers.it("opens no link without xdg-open", function()
		local state, record = daemon({ no_xdg = true })
		local errors = errors_of(function() bridge().on_message({ action = "open_homepage", id = "a" }, state) end)
		helpers.assert_eq({ record.commands, errors }, { {}, 1 })
		state, record = daemon()
		bridge().on_message({ action = "open_homepage", id = "a" }, state)
		helpers.assert_eq(#record.commands, 1)
	end)
end)

helpers.describe("layout manager bridge: tabs and the editor window", function()
	helpers.it("shows an asked tab once, on the page that is ready or becomes ready", function()
		local Bridge, state, record = bridge(), daemon()
		Bridge.editor.want_tab("compare")
		Bridge.editor.on_message({ action = "ready" }, state)
		helpers.assert_eq(pushed(record, 'window.studioTab("compare")'), 1)
		Bridge.editor.on_message({ action = "ready" }, state)
		helpers.assert_eq(pushed(record, "window.studioTab("), 1, "the request is taken once")
		Bridge.editor.want_tab("optimize")
		helpers.assert_eq(pushed(record, 'window.studioTab("optimize")'), 1, "an open page shows it at once")
	end)

	helpers.it("forgets a closed page only for its own epoch, or any when unnamed", function()
		for _, case in ipairs({ { epoch = 9, kept = true }, { epoch = 2, kept = false }, { kept = false } }) do
			local Bridge, state, record = bridge(), daemon({ page_current = function() return true end })
			Bridge.editor.on_message({ action = "ready" }, state, { app_name = "layout_editor_window", epoch = 2 })
			Bridge.editor.on_window_closed(case.epoch)
			local before = #record.pushes
			Bridge.editor.want_tab("edit")
			helpers.assert_eq(#record.pushes > before, case.kept, tostring(case.epoch))
		end
	end)

	helpers.it("opens the editor window on the asked tab, and refuses without a manager", function()
		local Bridge = bridge()
		local state, record = daemon()
		helpers.assert_eq(Bridge.open_editor_window(state.webview_manager, { tab = "edit" }), true)
		helpers.assert_eq(record.shown, { "layout_editor_window" })
		helpers.assert_eq(Bridge.open_editor_window(daemon({ refuse_show = true }).webview_manager), false)
		local errors = errors_of(function()
			helpers.assert_eq(Bridge.open_editor_window(nil), false)
			helpers.assert_eq(Bridge.open_editor_window({}), false)
		end)
		helpers.assert_eq(errors, 2)
		Bridge.editor.on_message({ action = "ready" }, state)
		helpers.assert_eq(pushed(record, 'window.studioTab("edit")'), 1)
	end)

	helpers.it("hands a window that cannot open to the window-less actions", function()
		local name = "layouts.ui.layout_manager.tray_actions"
		local saved, asked = package.loaded[name], {}
		package.loaded[name] = { offer_without_window = function(info) asked[#asked + 1] = info; return "offered" end }
		local info = { component = "lgi" }
		local ok, answer = pcall(bridge().on_window_unavailable, info)
		package.loaded[name] = saved
		helpers.assert_eq({ ok, answer, asked[1] == info }, { true, "offered", true })
	end)
end)

return true
