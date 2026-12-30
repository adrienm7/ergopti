--- tests/support/metrics/engine/storage/child_host.lua

--- ==============================================================================
--- MODULE: Stand-in Programs For The Persistent sqlite3 Child
--- DESCRIPTION:
--- A child module of its own in a fresh folder, shell stand-ins that play what
--- the real sqlite3 cannot be asked for, and what the process table shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local CHILD = "metrics.engine.journal.sqlite_child"
local RUN = 20000

-- A stand-in that answers the token of each script, as sqlite3 does.
local ANSWER_TOKENS = 'while IFS= read -r line; do case "$line" in ".print "*) '

--- Runs a body with a fresh folder and a child module of its own.
local function with_child(body)
	local dir = Store.temp_dir()
	local child = helpers.fresh_module(CHILD)
	local ok, reason = xpcall(function() body(child, dir, dir .. "/metrics.sqlite") end, debug.traceback)
	child.close(2000)
	Store.remove(dir)
	if not ok then error(reason, 0) end
end

--- Writes a shell stand-in for sqlite3 and returns its path.
local function stand_in(dir, name, body)
	local path = dir .. "/" .. name
	local file = assert(io.open(path, "w"))
	assert(file:write("#!/bin/sh\n" .. body .. "\n") and file:close())
	assert(require("luv").fs_chmod(path, 493))
	return path
end

local function alive(pid)
	local file = io.open("/proc/" .. pid .. "/stat", "r")
	if not file then return false end
	local state = file:read("*a"):match("^.*%)%s+(%a)")
	file:close()
	return state ~= "Z" and state ~= "X"
end

--- Whether a child of this process was waited for. One that was not, alive or a zombie,
--- is still this process's child; the system gives the number of one that was to the next
--- program anybody starts, so that the number exists tells nothing.
local function reaped(pid)
	local file = io.open("/proc/" .. pid .. "/stat", "r")
	if not file then return true end
	-- The process may end between the opening and the reading.
	local parent = (file:read("*a") or ""):match("^.*%)%s+%a%s+(%d+)")
	file:close()
	return tonumber(parent) ~= require("luv").os_getpid()
end

local function descriptors()
	local uv, count = require("luv"), 0
	-- A long run holds files and handles of earlier cases until they are collected.
	collectgarbage("collect")
	collectgarbage("collect")
	uv.run("nowait")
	local scan = assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

local function seconds(body)
	local uv = require("luv")
	local started = uv.hrtime()
	body()
	return (uv.hrtime() - started) / 1e9
end

return { CHILD = CHILD, RUN = RUN, ANSWER_TOKENS = ANSWER_TOKENS, with_child = with_child, stand_in = stand_in, alive = alive, reaped = reaped, descriptors = descriptors, seconds = seconds }
