--- clipboard/adapters/selection_watch.lua

--- ==============================================================================
--- MODULE: Clipboard Watch (Linux)
--- DESCRIPTION:
--- Tells the history of copies each time the clipboard changes, and by which
--- tool its content is then read. Under Wayland it is the `wl-paste --watch` the
--- tap-hold copy check already uses, shared by both; under X11 a small XFixes
--- worker (x11_selection_watch_worker.lua).
---
--- FEATURES & RATIONALE:
--- 1. GNOME gives a Wayland client no clipboard watch: `wl-paste --watch` ends at
---    once there. GNOME mirrors its clipboard to X11 programs, so the X11 worker
---    then watches through Xwayland, which also reads without a window that
---    flashes, as `wl-paste` needs one on that desktop.
--- 2. The start is told apart from a change: what the clipboard held before the
---    driver is not something copied now.
--- 3. A worker that ends is said once in the log, never restarted in a loop.
--- ==============================================================================

local M = {}

local DisplayServer = require("core.ui.engine.display_server")
local Logger = require("core.logger.engine.shim")
local Runtime = require("_generated.native_runtime")
local Timings = require("core.timing.engine.timings")
local Counter = require("clipboard.adapters.wayland_selection_counter")
local Worker = require("clipboard.adapters.x11_selection_watch_worker")

local LOG = "clipboard.adapters.selection_watch"

--- The tools a content is read with (selection_reader.lua).
M.TOOL = { WAYLAND = "wl-paste", X11 = "xclip" }

-- A desktop without the watch ends it at once; one that keeps it this long has it.
local PROVEN_SEC = Timings.sec("adapters", "clipboard_watch_proven_ms")

-- The running watch: { on_begin, on_change, on_end, began, stopped, operation?, timer?, ports }.
local _watch = nil





-- ============================
-- ============================
-- ======= 1/ Under X11 =======
-- ============================
-- ============================

--- Whether the X11 worker and its reader can run in this session.
--- @param ports table
--- @return string|nil reason Why not.
local function x11_refusal(ports)
	if (ports.getenv("DISPLAY") or "") == "" then return "no X11 display" end
	if not ports.has_command(M.TOOL.X11) then return "xclip is not installed" end
	return nil
end

--- Tells the owner once that the clipboard can be read, and by what.
local function begin(watch, tool)
	if watch.began or watch.stopped then return end
	watch.began = true
	Logger.success(LOG, "Watching the clipboard for the history (%s).", tool)
	watch.on_begin(tool)
end

--- Ends the watch for good: nothing more is recorded.
local function give_up(watch, reason)
	if watch.stopped then return end
	watch.stopped = true
	if _watch == watch then _watch = nil end
	Logger.warn(LOG, "The clipboard cannot be watched: %s. Nothing is added to its history.", reason)
	watch.on_end(reason)
end

local function start_x11(watch)
	local refusal = x11_refusal(watch.ports)
	if refusal then return give_up(watch, refusal) end
	local uv = require("luv")
	local script = require("core.fs.engine.paths").driver_root() .. "/clipboard/adapters/x11_selection_watch_worker.lua"
	local pending = ""
	local operation = watch.ports.start_process(uv.exepath(), { script, Runtime.x11,
		-- Loaded only by the worker; absent, the history does not run on X11.
		Runtime.optional.xfixes, tostring(uv.os_getpid()) }, {
		owner = "clipboard-history-watch", capture_tail = true, max_output_bytes = Counter.OUTPUT_TAIL_BYTES,
		on_output = function(chunk, kind)
			if kind ~= "stdout" or watch.stopped then return end
			pending = pending .. chunk
			local rest = 1
			for line, after in pending:gmatch("([^\n]*)\n()") do
				rest = after
				if line == Worker.LINE.READY then begin(watch, M.TOOL.X11)
				elseif line == Worker.LINE.CHANGE and watch.began then watch.on_change() end
			end
			pending = pending:sub(rest)
		end,
	}, function() give_up(watch, "the X11 watch ended") end)
	if type(operation) ~= "table" or operation.started ~= true then return give_up(watch, "the X11 watch could not start") end
	watch.operation = operation
end





-- ================================
-- ================================
-- ======= 2/ Under Wayland =======
-- ================================
-- ================================

local function start_wayland(watch)
	local listening = Counter.listen({
		-- The first line is what the clipboard already held.
		on_change = function()
			if watch.began then watch.on_change() else begin(watch, M.TOOL.WAYLAND) end
		end,
		on_end = function()
			if watch.stopped then return end
			if watch.began then return give_up(watch, "the Wayland watch ended") end
			-- The same reason as in the header: GNOME, or a compositor like it.
			start_x11(watch)
		end,
	}, { start_process = watch.ports.start_process, has_command = watch.ports.has_command })
	if not listening then return start_x11(watch) end
	-- The tap-hold check already watches: its first line is long gone.
	if (Counter.read() or 0) > 0 then return begin(watch, M.TOOL.WAYLAND) end
	-- An empty clipboard says nothing at the start.
	watch.timer = watch.ports.after(PROVEN_SEC, function()
		if Counter.read() ~= nil then begin(watch, M.TOOL.WAYLAND) end
	end)
end





-- =============================
-- =============================
-- ======= 3/ Public API =======
-- =============================
-- =============================

--- Starts the watch.
--- @param listener table { on_begin = fn(tool), once, when the clipboard can be read;
---   on_change = fn(), on_end = fn(reason), once, when nothing more comes }
--- @param ports table|nil { start_process, has_command, getenv, after, cancel } for tests.
function M.start(listener, ports)
	if _watch then error("the clipboard watch is already started", 2) end
	ports = ports or {}
	local scheduler = require("core.events.timer_scheduler")
	_watch = { on_begin = listener.on_begin, on_change = listener.on_change, on_end = listener.on_end,
		began = false, stopped = false, ports = {
			start_process = ports.start_process or require("core.process.adapters.owned_process").start,
			has_command = ports.has_command or require("core.process.adapters.shell_runner").has_command,
			getenv = ports.getenv or os.getenv,
			after = ports.after or scheduler.after, cancel = ports.cancel or scheduler.cancel,
		} }
	Logger.start(LOG, "Watching the clipboard for the history…")
	if DisplayServer.is_wayland() then start_wayland(_watch) else start_x11(_watch) end
end

--- Stops the watch; safe when none runs.
function M.stop()
	local watch = _watch
	if not watch then return end
	_watch, watch.stopped = nil, true
	if watch.timer then watch.ports.cancel(watch.timer) end
	if watch.operation then watch.operation:cancel() end
	require("clipboard.adapters.wayland_selection_counter").unlisten()
end

return M
