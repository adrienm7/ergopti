--- tests/support/core/await.lua

--- ==============================================================================
--- MODULE: Await
--- DESCRIPTION:
--- Waits for what another process does, and for nothing else.
---
--- FEATURES & RATIONALE:
--- 1. The wait ends on the event. The bound only ends a hang, so a busy host
---    makes the test slower and never red.
--- 2. A stand-in for a daemon lives until the test ends it. One that lived half a
---    second was gone, on a loaded host, before the test had looked at it.
--- 3. Linux drops a stop signal that lands while a process replaces its program
---    (18 of 9,000 on a busy host), so a launcher is stopped once replaced.
--- ==============================================================================

local M = {}

local uv = require("luv")

local HANG_NS, POLL_MS = 60e9, 5

--- Waits until a predicate holds.
--- @param predicate function Returns a truthy value once the event happened.
--- @return any value What the predicate returned, or false after a hang.
function M.event(predicate)
	local deadline = uv.hrtime() + HANG_NS
	repeat
		local value = predicate()
		if value then return value end
		uv.sleep(POLL_MS)
	until uv.hrtime() >= deadline
	return false
end

--- Waits until a file exists.
--- @param path string
--- @return boolean
function M.file(path)
	return M.event(function() return uv.fs_stat(path) ~= nil end)
end

--- Waits until a file is gone.
--- @param path string
--- @return boolean
function M.no_file(path)
	return M.event(function() return uv.fs_stat(path) == nil end)
end

--- Waits for the first whole line of a file. A redirection creates the file
--- before its command writes.
--- @param path string
--- @return string|false line Without its line end.
function M.line(path)
	return M.event(function()
		local handle = io.open(path, "r")
		if not handle then return nil end
		local text = handle:read("*a")
		handle:close()
		return text:match("^([^\n]*)\n")
	end)
end

--- Waits until a launcher has replaced itself with the program it starts.
--- @param pid number
--- @param launcher string A part of the launcher's own command line.
--- @return boolean replaced
function M.replaced(pid, launcher)
	return M.event(function()
		local handle = io.open("/proc/" .. pid .. "/cmdline", "rb")
		if not handle then return nil end
		local words = handle:read("*a")
		handle:close()
		-- Empty while the kernel puts the new program in place
		return words ~= "" and not words:find(launcher, 1, true)
	end)
end

--- Stops a process and waits until it really stopped. The signal is only queued
--- when kill returns: a SIGTERM sent next could still end the process first.
--- A process that replaces its program meanwhile can miss it: see M.replaced().
--- @param pid number
--- @return boolean stopped
function M.stop(pid)
	assert(uv.kill(pid, "sigstop") == 0)
	return M.event(function()
		local handle = io.open("/proc/" .. pid .. "/stat", "r")
		if not handle then return nil end
		local text = handle:read("*a")
		handle:close()
		-- The state follows the name, which can hold any character
		return text:match("^.*%) (%a)") == "T"
	end)
end

--- Starts a process that lives until the test ends it.
--- @return number pid
function M.stand_in()
	-- Its own output, or the pipe would stay open as long as it lives
	local pipe = assert(io.popen("sleep 600 >/dev/null 2>&1 & echo $!"))
	local pid = assert(tonumber(pipe:read("*l")))
	pipe:close()
	return pid
end

--- Ends a stand-in.
--- @param pid number
function M.end_stand_in(pid)
	uv.kill(pid, "sigterm")
end

return M
