--- tests/support/core/page_window_fakes.lua

--- The native owners of a page window on macOS, recorded: the window factory and
--- the page's bridge. The tests of the windows opened by
--- core/ui/ui/session_window.lua replace them with these.
local M = {}

--- A window factory whose views record what they are sent.
--- @param context table Receives geometry, frame, focused, options, views, scripts.
--- @param size table { width, height } The geometry the manifest answers.
--- @return table builder
function M.builder(context, size)
	return {
		get_app_geometry = function(app_id) context.geometry = app_id; return size end,
		force_focus = function() context.focused = true; return true end,
		get_centered_frame = function(width, height)
			context.frame = { width, height }
			return { x = 0, y = 0, w = width, h = height }
		end,
		show_webview = function(options)
			context.options = options
			local view = { deleted = 0 }
			function view:delete() self.deleted = self.deleted + 1; return true end
			function view:evaluateJavaScript(script) context.scripts[#context.scripts + 1] = script; return self end
			context.views[#context.views + 1] = view
			options.on_webview_created(view)
			return view
		end,
	}
end

--- A bridge that records its name and its callbacks (hs.webview).
--- @param context table Receives bridge and callbacks.
--- @return table webview
function M.webview(context)
	return { windowMasks = { titled = 1, closable = 2, resizable = 8 }, usercontent = { new = function(name)
		context.bridge = name
		return { setCallback = function(self, callback)
			if callback then context.callbacks[#context.callbacks + 1] = callback end
			return self
		end }
	end } }
end

return M
