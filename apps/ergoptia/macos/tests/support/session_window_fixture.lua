--- tests/support/session_window_fixture.lua

--- ==============================================================================
--- MODULE: Session Window Fixture
--- DESCRIPTION:
--- Runs a page window of core/ui/ui/session_window.lua over a recorded WebView
--- factory: what the window asked of the native owners is kept in the context,
--- and every replaced module and `hs` are restored afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local SESSION_WINDOW = "core.ui.ui.session_window"

--- A page window that records the scripts it is given and its deletions.
--- @param context table
--- @return table view
local function recorded_view(context)
	local view = { deleted = 0 }
	function view:delete() self.deleted = self.deleted + 1; return true end
	function view:evaluateJavaScript(script) context.scripts[#context.scripts + 1] = script; return self end
	context.views[#context.views + 1] = view
	return view
end

--- The WebView factory, recording the geometry and the options it is asked.
--- @param context table
--- @param size table { width, height } of the shared manifest.
--- @return table builder
local function recorded_builder(context, size)
	return {
		get_app_geometry = function(app_id) context.geometry = app_id; return size end,
		force_focus = function() context.focused = true; return true end,
		get_centered_frame = function(width, height)
			context.frame = { width, height }
			return { x = 0, y = 0, w = width, h = height }
		end,
		show_webview = function(options)
			context.options = options
			local view = recorded_view(context)
			options.on_webview_created(view)
			return view
		end,
	}
end

--- The native WebView bridge, recording its name and the page callbacks.
--- @param context table
--- @return table webview hs.webview
local function recorded_webview(context)
	return { windowMasks = { titled = 1, closable = 2, resizable = 8 }, usercontent = { new = function(name)
		context.bridge = name
		return { setCallback = function(self, callback)
			if callback then context.callbacks[#context.callbacks + 1] = callback end
			return self
		end }
	end } }
end

--- Runs `run` with a fresh window module over stubbed native owners.
--- @param window_module string The module under test, a session window's host.
--- @param options table { size, stubs? = other modules to replace, hs? = other
---   native modules of the suite's own `hs` to replace }
--- @param context table Receives views, callbacks, scripts, bridge, geometry…
--- @param run function Receives the window module and the context.
function M.with_window(window_module, options, context, run)
	context.views, context.callbacks, context.scripts = {}, {}, {}
	local stubs = { ["core.logger.engine.logger"] = helpers.make_logger_stub(),
		["core.ui.ui.builder"] = recorded_builder(context, options.size) }
	for name, stub in pairs(options.stubs or {}) do stubs[name] = stub end
	local names = { window_module, SESSION_WINDOW }
	for name in pairs(stubs) do names[#names + 1] = name end
	local current_hs, saved = _G.hs, {}
	local native = { webview = recorded_webview(context) }
	for name, stub in pairs(options.hs or {}) do native[name] = stub end
	_G.hs = setmetatable(native, { __index = current_hs })
	for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = stubs[name] end
	local ok, detail = xpcall(function() run(require(window_module), context) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	_G.hs = current_hs
	if not ok then error(detail, 0) end
end

--- The state a page callback last received.
--- @param context table
--- @param receiver string The page's callback name.
--- @return table state
function M.last_state(context, receiver)
	return Json.decode(context.scripts[#context.scripts]:match(receiver .. "%((.*)%)$"))
end

return M
