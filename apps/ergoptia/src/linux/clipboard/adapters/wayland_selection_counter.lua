--- clipboard/adapters/wayland_selection_counter.lua

--- ==============================================================================
--- MODULE: Wayland Clipboard Change Counter (Linux)
--- DESCRIPTION:
--- A change counter for the Wayland clipboard, so the tap-hold copy check can
--- confirm a copy there as it does on X11, Windows and macOS. One long-lived
--- `wl-paste --watch` child prints a line each time the clipboard changes
--- hands; the counter is the number of lines seen.
---
--- WHY A WATCHER:
--- Wayland gives a client no selection timestamp to read. Only a data-control
--- client sees each new selection, which is what `wl-paste --watch` is. A
--- compositor without data-control (GNOME) makes it exit at once: the counter
--- is then unsupported and the copy goes unchecked, said once in the log.
---
--- FEATURES & RATIONALE:
--- 1. Content never kept: the watched command drains the offered data to
---    /dev/null, so the source application's write completes, and prints a bare
---    newline. Nothing of the clipboard reaches the daemon.
--- 2. Explicit lifecycle: tap_hold/engine/manager.lua starts it with
---    the copy owner and stops it with the copy owner; a second start is refused.
--- 3. One child for two: the history of copies (selection_watch.lua) listens to
---    the same lines, and the child lives as long as one of them needs it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "clipboard.adapters.wayland_selection_counter"
M.OUTPUT_TAIL_BYTES = 64
--- The shell line wl-paste runs per selection change: drain it, count a line.
--- @return string
local function watch_command()
	return SystemCommands.path("cat") .. " >/dev/null; echo"
end

-- The running watcher, the changes it saw and whether it still counts.
local _operation, _count, _running
-- Who needs it: the tap-hold copy check, and the history of copies.
local _held, _listener = false, nil

--- Runs the one watcher both share, unless it already runs.
--- @param ports table See start.
--- @return boolean running
local function launch(ports)
	-- Ended once, it would end again: this compositor has no watch.
	if _operation ~= nil then return _running end
	local has_command = ports.has_command or require("core.process.adapters.shell_runner").has_command
	if not has_command("wl-paste") then
		Logger.info(LOG, "wl-paste is not installed: Wayland copies cannot be confirmed.")
		return false
	end
	local start_process = ports.start_process or require("core.process.adapters.owned_process").start
	_count, _running = 0, true
	local operation = start_process("wl-paste", { "--watch", "/bin/sh", "-c", watch_command() }, {
		owner = "wayland-selection-counter", capture_tail = true, max_output_bytes = M.OUTPUT_TAIL_BYTES,
		on_output = function(chunk, kind)
			if kind ~= "stdout" then return end
			for _ in chunk:gmatch("\n") do
				_count = _count + 1
				if _listener then _listener.on_change() end
			end
		end,
	}, function()
		if _running then
			_running = false
			Logger.info(LOG, "wl-paste --watch ended: this compositor offers no clipboard watch (data-control).")
			if _listener then _listener.on_end() end
		end
	end)
	if type(operation) ~= "table" or operation.started ~= true then
		_running = false
		Logger.warn(LOG, "wl-paste --watch could not start: %s.", tostring(type(operation) == "table" and operation.error))
		return false
	end
	_operation = operation
	return true
end

--- Ends the watcher once nobody needs it.
local function release()
	if _held or _listener then return end
	local operation = _operation
	_operation, _running = nil, false
	if operation and type(operation.cancel) == "function" then pcall(operation.cancel, operation) end
end

--- Starts the watcher.
--- @param ports table|nil { start_process = fn(executable, args, options, callback), has_command = fn(name) } for tests.
--- @return boolean started
function M.start(ports)
	if _held then error("wayland selection counter already started") end
	if not launch(ports or {}) then return false end
	_held = true
	Logger.info(LOG, "Watching the Wayland clipboard for the tap-hold copy check.")
	return true
end

--- Stops the watcher, unless the history of copies still listens; the counter
--- becomes unsupported again once it ended.
function M.stop()
	_held = false
	release()
end

--- Listens to each change, on the watcher the tap-hold check may already run.
--- @param listener table { on_change = fn(), on_end = fn() }
--- @param ports table|nil See start.
--- @return boolean listening
function M.listen(listener, ports)
	if _listener then error("the Wayland clipboard watch already has its listener", 2) end
	_listener = listener
	if launch(ports or {}) then return true end
	_listener = nil
	return false
end

--- Stops listening, and the watcher when nothing else needs it.
function M.unlisten()
	_listener = nil
	release()
end

--- The number of clipboard changes seen since the start.
--- @return number|nil counter
--- @return string|nil reason "unsupported" while no watcher runs.
function M.read()
	if not _operation or not _running then return nil, "unsupported" end
	if type(_operation.is_running) == "function" and not _operation:is_running() then
		_running = false
		return nil, "unsupported"
	end
	return _count
end

return M
