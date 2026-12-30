--- tests/support/platform/system_files.lua

--- ==============================================================================
--- MODULE: Files An Adapter Opens
--- DESCRIPTION:
--- Watches the files opened while a body runs: how many are still open at its
--- end, and, when a case asks for it, a disk that refuses what is written.
--- ==============================================================================

local M = {}

--- Runs a body with io.open watched.
--- @param disk table { full = "write"|"first write"|"close"|nil: the call that reports a full disk }
--- @param body function
--- @return integer open How many files the body left open.
function M.watch(disk, body)
	local original, open = io.open, 0
	io.open = function(path, mode)
		local file, reason, code = original(path, mode)
		if not file then return nil, reason, code end
		open = open + 1
		local proxy = {}
		function proxy.read(_, ...) return file:read(...) end
		function proxy.write(_, ...)
			local first = not proxy.written
			proxy.written = true
			if disk.full == "write" or disk.full == "first write" and first then return nil, "No space left on device", 28 end
			assert(file:write(...))
			return proxy
		end
		function proxy.close()
			open = open - 1
			file:close()
			if disk.full == "close" then return nil, "No space left on device", 28 end
			return true
		end
		return proxy
	end
	local ok, failure = xpcall(body, debug.traceback)
	io.open = original
	if not ok then error(failure, 0) end
	return open
end

return M
