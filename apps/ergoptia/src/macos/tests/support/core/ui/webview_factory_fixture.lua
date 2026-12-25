--- tests/support/core/ui/webview_factory_fixture.lua

--- ==============================================================================
--- MODULE: Recorded Webview Factory
--- DESCRIPTION:
--- Runs the real webview factory (core/ui/ui/builder.lua) over a recorded native
--- webview: every native call is one event, in order, which a test may turn into
--- a refusal or into the moment its caller retires. Every replaced module and
--- `hs` are restored afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local M = {}

local OWNERS = { "core.ui.ui.builder", "core.ui.ui.webview_close_owner", "core.logger.engine.logger",
	"core.fs.engine.paths", "core.timing.engine.deferred_work", "core.ui.adapters.first_paint",
	"core.events.timer_scheduler", "core.fs.adapters.json_codec", "core.ui.adapters.own_window",
	"core.i18n.engine.i18n", "core.i18n.engine.locale", "core.ui.ui.reading_views", "hs.spaces" }
M.FRAME = { x = 1, y = 2, w = 3, h = 4 }


local METHODS = { "windowTitle", "windowStyle", "shadow", "level", "allowTextEntry", "allowGestures", "html", "show" }

--- Loads the real builder over a recorded native webview.
--- @param callback function Receives the builder and the record. record.on(event)
---        runs at each native call, and may raise as the native side does.
function M.with_factory(callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record = { events = {}, logs = {}, now = 1000, deferred = {}, views = {}, news = {}, ready = true }
		local function event(text)
			record.events[#record.events + 1] = text
			if record.on then record.on(text) end
		end
		record.event = event
		local logger = Ports.logger({ "debug", "info", "warn", "error" }, function(level, owner, text)
			helpers.assert_eq(owner, "ui_builder")
			record.logs[#record.logs + 1] = level .. ": " .. text:match("^[^\n]+")
		end)
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/Shared/" .. path end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(seconds, work, label)
			record.deferred[#record.deferred + 1] = { seconds, work, label }
			return true
		end }
		package.loaded["core.ui.adapters.first_paint"] = { hold = function() event("hold") end }
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return record.now * 1e6 end }
		package.loaded["core.fs.adapters.json_codec"] = {}
		package.loaded["core.ui.adapters.own_window"] = { for_webview = function() event("lookup"); return record.window end }
		package.loaded["hs.spaces"] = { activeSpaceOnScreen = function() event("space lookup") end }
		package.loaded["core.i18n.engine.i18n"] = {}
		package.loaded["core.i18n.engine.locale"] = { catalogue = function() return record.catalogue or { a = "é" } end }
		package.loaded["core.ui.ui.reading_views"] = { track = function(view)
			record.tracked = view
			event("track")
		end }
		package.loaded["core.ui.ui.webview_close_owner"] = { new = function()
			return {
				retry_cleanup = function() return record.ready end,
				disarm = function() event("disarm") end,
				bind = function(_, closed) event("bind close"); record.closed = closed end,
			}
		end }
		local previous = _G.hs
		_G.hs = {
			webview = { windowMasks = { titled = 1, closable = 2, utility = 16 }, new = function(...)
				record.news[#record.news + 1] = table.pack(...)
				event("new")
				if record.new then return record.new() end
				return record.new_view()
			end },
			drawing = { windowLevels = { normal = 0, floating = 3 } },
			host = { interfaceStyle = function() return record.style() end },
			json = { encode = function(value) if record.encode then return record.encode() end; return "{" .. value.a .. "}" end },
			screen = { mainScreen = function() return "screen" end },
			focus = function() event("focus app") end,
		}
		function record.new_view()
			local methods, view = {}, {}
			for _, method in ipairs(METHODS) do
				methods[method] = function(_, value) event(method .. (value == nil and "" or " " .. tostring(value))) end
			end
			function methods.allowNewWindows(self, state)
				event("allowNewWindows" .. (state == nil and "" or " " .. tostring(state)))
				if state == nil then return record.children == true end
				return record.policy ~= false and self or nil
			end
			function methods.windowCallback(_, work) event("windowCallback"); record.window_callback = work end
			function methods.navigationCallback(_, work) event("navigationCallback"); record.navigate = work end
			function methods.evaluateJavaScript(_, script) event("script " .. script) end
			function methods.delete(self)
				event("delete")
				if record.delete then return record.delete(self) end
				setmetatable(self, nil)
			end
			record.views[#record.views + 1] = setmetatable(view, { __index = methods })
			return view
		end
		local ok, err = xpcall(function() callback(require("core.ui.ui.builder"), record) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

--- Options of a plain window, with overrides.
function M.options(extra)
	local opts = { frame = M.FRAME, title = "Page", html_string = "<p>", focus = false }
	for key, value in pairs(extra or {}) do opts[key] = value end
	return opts
end

--- The native calls of a window that opens unfocused.
M.BUILT = { "new", "allowNewWindows false", "allowNewWindows", "windowTitle " .. Ports.BRAND .. "Page", "windowStyle 19",
	"shadow true", "level 0", "hold", "allowTextEntry true", "allowGestures false", "navigationCallback", "html <p>",
	"show", "track" }

--- A copy of the first `count` items, followed by the given ones.
function M.first(list, count, ...)
	local copy = { table.unpack(list, 1, count) }
	for _, item in ipairs({ ... }) do copy[#copy + 1] = item end
	return copy
end

--- Proves the factory holds nothing back: a plain window opens.
function M.assert_free(Builder, record)
	record.on, record.events, record.new, record.policy, record.children, record.delete = nil, {}, nil, nil, nil, nil
	helpers.assert_true(rawequal(Builder.show_webview(M.options()), record.views[#record.views]), "the next window opens")
	helpers.assert_eq(record.events, M.BUILT)
end


return M
