--- _shared/tests/lua/layouts/layers/layer_store_fixture.lua

--- ==============================================================================
--- MODULE: Layer File Store Fixture
--- DESCRIPTION:
--- The two file sources a layer save or import goes through, in memory: the
--- shipped files io.open reads, whose handle can fail at any step, and the
--- driver's atomic adapter with the FileSystem surface the shared writer calls.
--- ==============================================================================

local M = {}

--- An in-memory atomic adapter. `fault.read`, `fault.write` and `fault.remove`
--- refuse that operation with the given detail; `fault.cleanup` is the owner
--- the refused operation retains.
--- @param files table path -> content, changed by the writes.
--- @return table adapter { fault, calls, read_with_status, write_if_unchanged, remove_if_unchanged }
function M.adapter(files)
	local adapter = { fault = {}, calls = {} }
	local function holds(path, expected)
		if expected.status == "absent" then return files[path] == nil end
		return expected.status == "ok" and files[path] ~= nil and files[path] == expected.content
	end
	function adapter.read_with_status(path)
		if adapter.fault.read then return nil, "error", adapter.fault.read end
		if files[path] == nil then return nil, "absent" end
		return files[path], "ok"
	end
	function adapter.write_if_unchanged(path, content, expected)
		adapter.calls[#adapter.calls + 1] = "write " .. path
		if adapter.fault.write then return false, adapter.fault.write, adapter.fault.cleanup end
		if not holds(path, expected) then return false, "changed" end
		files[path] = content
		return true
	end
	function adapter.remove_if_unchanged(path, expected)
		adapter.calls[#adapter.calls + 1] = "remove " .. path
		if adapter.fault.remove then return false, adapter.fault.remove, adapter.fault.cleanup end
		if not holds(path, expected) then return false, "changed" end
		files[path] = nil
		return true
	end
	return adapter
end

--- Runs a function while io.open serves the given files and nothing else.
--- @param files table path -> content, or { content, read_error, read_raises,
---   close_error, close_raises } for a handle that fails.
--- @param fn function
--- @return table opened Every { path, mode, closed = count } opened.
--- @return boolean ok Whether fn returned.
--- @return any result What fn returned or raised.
function M.with_shipped(files, fn)
	local original, opened = io.open, {}
	io.open = function(path, mode)
		local file = files[path]
		if file == nil then return nil, path .. ": No such file or directory", 2 end
		if type(file) == "string" then file = { content = file } end
		if file.open_error then return nil, file.open_error, 13 end
		local record = { path = path, mode = mode, closed = 0 }
		opened[#opened + 1] = record
		return {
			read = function(_, format)
				assert(format == "*a", "a layer file is read whole")
				if file.read_raises then error(file.read_raises, 0) end
				if file.read_error then return nil, file.read_error, 5 end
				return file.content
			end,
			close = function()
				record.closed = record.closed + 1
				if file.close_raises then error(file.close_raises, 0) end
				if file.close_error then return nil, file.close_error, 5 end
				return true
			end,
		}
	end
	local ok, result = pcall(fn)
	io.open = original
	return opened, ok, result
end

return M
