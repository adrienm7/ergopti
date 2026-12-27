--- tests/support/metrics/engine/storage/child_kernel.lua

--- ==============================================================================
--- MODULE: A Kernel That Answers The Persistent sqlite3 Child Badly
--- DESCRIPTION:
--- Loads the child module over the real FFI, with the system calls a test names
--- played by a stand-in. The rest reaches the real kernel and a real child, so
--- a case is one interrupted read or one refused send in an exchange that is
--- otherwise genuine.
--- ==============================================================================

local helpers = require("tests.helpers")
local Host = require("tests.support.metrics.engine.storage.child_host")
local Store = require("tests.support.metrics.engine.storage.real_store")

local M = {}

-- Linux error numbers (asm-generic, the same on x86_64 and aarch64).
M.EINTR, M.EIO, M.EAGAIN, M.ENOMEM, M.EPIPE = 4, 5, 11, 12, 32

local PREFIX = "ergopti_sqlite_child_"

--- An FFI whose C library calls `calls[name]` in place of the system call.
--- @param calls table name -> function (real, ...) returning the call's value and,
---   for a refusal, its errno; `real` runs the genuine call.
local function scripted_ffi(calls)
	local ffi = require("ffi")
	local refused_with = nil
	local C = setmetatable({}, { __index = function(_, symbol)
		local real = ffi.C[symbol]
		local stand_in = calls[symbol:sub(#PREFIX + 1)]
		if not stand_in then
			if type(real) ~= "cdata" or symbol == PREFIX .. "environ" then return real end
			return function(...) refused_with = nil return real(...) end
		end
		return function(...)
			refused_with = nil
			local value, errno = stand_in(real, ...)
			refused_with = errno
			return value
		end
	end })
	return setmetatable({ C = C, errno = function() return refused_with or ffi.errno() end }, { __index = ffi })
end

--- Runs a body with a fresh folder and a child module over a scripted kernel.
--- @param calls table See scripted_ffi; a test may change it while it runs.
--- @param body function (child, dir, db)
--- @param read_bytes number|nil The size of one read, when the case needs a small one.
function M.with(calls, body, read_bytes)
	local ffi, Timings = require("ffi"), require("core.timing.engine.timings")
	local count = Timings.count
	local dir = Store.temp_dir()
	if read_bytes then
		Timings.count = function(section, key)
			if key == "sqlite_child_read_bytes" then return read_bytes end
			return count(section, key)
		end
	end
	package.loaded.ffi = scripted_ffi(calls)
	local child = helpers.fresh_module(Host.CHILD)
	local resolved = child.available()
	package.loaded.ffi, Timings.count = ffi, count
	local ok, reason = xpcall(function()
		assert(resolved, "the scripted kernel hosts no child")
		body(child, dir, dir .. "/metrics.sqlite")
	end, debug.traceback)
	for name in pairs(calls) do calls[name] = nil end
	child.close(2000)
	Store.remove(dir)
	if not ok then error(reason, 0) end
end

--- A call refused with each errno in turn, then genuine.
--- @param ... number The errnos, in order.
--- @return function stand_in
--- @return function How many refusals are still to come.
function M.refused_first(...)
	local pending = { ... }
	return function(real, ...)
		if #pending > 0 then return -1, table.remove(pending, 1) end
		return real(...)
	end, function() return #pending end
end

--- A genuine call that is counted.
--- @return function stand_in
--- @return function How many calls were made.
function M.counted()
	local made = 0
	return function(real, ...)
		made = made + 1
		return real(...)
	end, function() return made end
end

--- A poll that is genuine when it only looks, and otherwise counted and answered
--- at once: a case then proves what was waited for without any time passing.
--- @return function stand_in
--- @return function The longest wait asked for each time, in milliseconds.
function M.waits()
	local asked = {}
	return function(real, fds, count, timeout)
		if timeout == 0 then return real(fds, count, timeout) end
		asked[#asked + 1] = timeout
		return 0
	end, function() return asked end
end

--- A monotonic clock that reads these instants, in nanoseconds, then stays on the last.
--- @param ... number
--- @return function stand_in
function M.clock(...)
	local instants, at = { ... }, 0
	return function(_, _, spec)
		at = math.min(at + 1, #instants)
		spec[0], spec[1] = math.floor(instants[at] / 1e9), instants[at] % 1e9
		return 0
	end
end

return M
