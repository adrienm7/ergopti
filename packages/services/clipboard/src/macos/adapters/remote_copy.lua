--- clipboard/adapters/remote_copy.lua

--- ==============================================================================
--- MODULE: Copy of Another Device (macOS)
--- DESCRIPTION:
--- Brings here what the user copied on another of their devices (Universal
--- Clipboard), before the history reads it.
---
--- FEATURES & RATIONALE:
--- 1. macOS announces such a copy at once and brings its content at the first
---    read, which waits for the other device. That wait would hold the keyboard,
---    so a child process does the first read.
--- 2. The child hands no content over: it says which copy it saw arrive. The
---    history then reads it as any other, its marks checked again.
--- 3. Only the format the history keeps is asked for.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local ShellRunner = require("core.process.adapters.shell_runner")
local TimerScheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")

local LOG = "clipboard.history"

local OSASCRIPT = "/usr/bin/osascript"
local TIMEOUT_SEC = Timings.sec("adapters", "clipboard_history_remote_timeout_ms")
-- Reads one format of the copy whose number is given, and says which copy the
-- pasteboard holds then. A copy made since is not read.
local SCRIPT = [[ObjC.import("AppKit");
function run(argv) {
	const board = $.NSPasteboard.generalPasteboard;
	if (String(board.changeCount) !== argv[0]) return "";
	return board.dataForType(argv[1]).isNil() ? "" : String(board.changeCount);
}]]

--- Brings the current copy here.
--- @param count integer The change count of the copy.
--- @param uti string The format wanted.
--- @param done function Receives the change count once it is here, or nil.
--- @return function cancel Gives up; `done` is then never called.
function M.fetch(count, uti, done)
	local over, limit = false, nil
	local function finish(result)
		if over then return end
		over = true
		if limit then TimerScheduler.cancel(limit) end
		done(result)
	end
	-- The output holds a number only, but a copy never reaches the log of processes.
	local child = ShellRunner.spawn(OSASCRIPT, { "-l", "JavaScript", "-e", SCRIPT, string.format("%d", count), uti },
		function(code, out) finish(code == 0 and tonumber(out) or nil) end, nil, nil, true)
	limit = TimerScheduler.after(TIMEOUT_SEC, function()
		limit = nil
		Logger.info(LOG, "Another device did not send its copy in time.")
		child.terminate()
		finish(nil)
	end)
	if child.start() ~= true then finish(nil) end
	return function()
		if over then return end
		over = true
		if limit then TimerScheduler.cancel(limit) end
		child.terminate()
	end
end

return M
