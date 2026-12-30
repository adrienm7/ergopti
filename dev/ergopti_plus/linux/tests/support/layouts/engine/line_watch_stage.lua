--- tests/support/layouts/engine/line_watch_stage.lua

--- ==============================================================================
--- MODULE: Desktop Line Watch Stage
--- DESCRIPTION:
--- The KDE and Hyprland watches both read lines from one native stream and call
--- their owner back on the lines that matter. This stage opens either over fake
--- libuv handles, keeps every line logged by level, and lets a test feed the
--- stream, so one contract can state what both promise.
--- ==============================================================================

local Logged = require("tests.support.layouts.engine.logged_module")

local M = {}

--- A libuv handle that writes down each call it gets.
--- @param name string
--- @param events table
--- @param overrides table|nil Replacements for its methods.
--- @return table handle
function M.handle(name, events, overrides)
	local handle = { closing = false }
	local function note(event) events[#events + 1] = name .. " " .. event end
	function handle:is_closing() return self.closing end
	function handle:close() self.closing = true; note("close") end
	function handle:read_stop() note("read_stop") end
	function handle:kill(signal) note("kill " .. signal) end
	function handle:connect(path, callback) self.path, self.on_connect = path, callback end
	function handle:read_start(callback) self.feed = callback end
	for key, value in pairs(overrides or {}) do handle[key] = value end
	return handle
end

--- The KDE watch over a fake gdbus monitor.
M.KDE = {
	event = "/Layouts: org.kde.KeyboardLayouts.layoutChanged (uint32 1,)",
	other = "/Layouts: org.kde.KeyboardLayouts.longNameChanged ()",
	bound = 1024,
	open = function(events, stream_overrides)
		local Watch, logged = Logged.load("layouts.engine.kde_layout_watch")
		local stream = M.handle("stdout", events, stream_overrides)
		local process = M.handle("process", events)
		local owner = Watch.new({ spawn = function() return { stdout = stream, process = process } end })
		return owner, stream, logged, function() end
	end,
	closed = { "stdout read_stop", "stdout close", "process kill sigterm", "process close" },
}

--- The Hyprland watch over a fake event socket.
M.HYPRLAND = {
	event = "configreloaded>>",
	other = "activewindow>>kitty,~",
	bound = 2048,
	open = function(events, stream_overrides)
		local Watch, logged = Logged.load("layouts.engine.hyprland_reload_watch")
		local pipe = M.handle("pipe", events, stream_overrides)
		local owner = Watch.new({ getenv = function(name) return name == "XDG_RUNTIME_DIR" and "/run" or "abc" end,
			new_pipe = function() return pipe end })
		return owner, pipe, logged, function() pipe.on_connect(nil) end
	end,
	closed = { "pipe read_stop", "pipe close" },
}

--- Opens and starts a watch.
--- @param kind table M.KDE or M.HYPRLAND.
--- @param handler function|nil Called on each event, after it is counted.
--- @return table watch { owner, stream, logged, events, calls, feed(text) }
function M.watching(kind, handler)
	local watch = { events = {}, calls = 0 }
	local connect
	watch.owner, watch.stream, watch.logged, connect = kind.open(watch.events)
	watch.started = watch.owner.start(function(...)
		watch.calls = watch.calls + 1
		if handler then handler(watch, ...) end
	end)
	connect()
	watch.feed = function(text) watch.stream.feed(nil, text) end
	return watch
end

return M
