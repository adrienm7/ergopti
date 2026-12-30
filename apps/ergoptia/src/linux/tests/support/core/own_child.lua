--- tests/support/core/own_child.lua

--- ==============================================================================
--- MODULE: Children Of This Test Process
--- DESCRIPTION:
--- Whether a child was waited for. One that was not, alive or a zombie, is still this
--- process's child. The system gives the number of one that was to the next program
--- anybody starts, so that "/proc/<number>" exists tells nothing about it.
--- Needs no test helper: the native fixtures run in a process of their own.
--- ==============================================================================

local uv = require("luv")

local M = {}

--- @param pid integer The number a child of this process had.
--- @return boolean True when it was waited for, whoever has its number now.
function M.reaped(pid)
	local file = io.open("/proc/" .. pid .. "/stat", "r")
	if not file then return true end
	-- The process may end between the opening and the reading.
	local parent = (file:read("*a") or ""):match("^.*%)%s+%a%s+(%d+)")
	file:close()
	return tonumber(parent) ~= uv.os_getpid()
end

return M
