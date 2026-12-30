--- tests/support/core/fs/held_descriptors.lua

--- ==============================================================================
--- MODULE: Descriptors A Body Left Open
--- DESCRIPTION:
--- Tells which descriptors of this process were opened since a moment and are
--- still open.
---
--- FEATURES & RATIONALE:
--- 1. A bare count answers for the whole process: the sockets of a program that an
---    earlier file started, closed meanwhile, made it drop and a leak-free body
---    fail. What is new is the body's own, and a leak hidden by such a close shows.
--- 2. The collector stands still between the two readings: it would close a
---    forgotten file before the second one, now and then.
--- ==============================================================================

local M = {}

local uv = require("luv")

local FOLDER = "/proc/self/fd"

--- Lists what is open now.
--- @return table held Descriptor and what it is open on -> true.
local function list()
	uv.run("nowait")
	local held, scan = {}, assert(uv.fs_scandir(FOLDER))
	for name in uv.fs_scandir_next, scan do
		-- The one the listing itself used is closed by now
		local target = uv.fs_readlink(FOLDER .. "/" .. name)
		if target then held[name .. " " .. target] = true end
	end
	return held
end

--- The descriptors open now, once what nobody holds any more was collected.
--- The collector then waits for since().
--- @return table held For since().
function M.take()
	collectgarbage("collect")
	collectgarbage("collect")
	local held = list()
	collectgarbage("stop")
	return held
end

--- What was opened since and is still open.
--- @param before table What take() answered.
--- @return table left Sorted list, empty when nothing was left open.
function M.since(before)
	local left = {}
	local held = list()
	collectgarbage("restart")
	for descriptor in pairs(held) do
		if not before[descriptor] then left[#left + 1] = descriptor end
	end
	table.sort(left)
	return left
end

return M
