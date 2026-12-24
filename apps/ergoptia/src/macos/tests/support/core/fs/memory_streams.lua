--- tests/support/core/fs/memory_streams.lua

--- ==============================================================================
--- MODULE: In-Memory File Streams
--- DESCRIPTION:
--- The io.open double of the in-memory file system. A stream keeps the native
--- contract the adapters rely on: a method needs its own handle, a closed
--- handle refuses further use, a read at the end answers nil, and a refused
--- close has consumed the stream all the same.
--- ==============================================================================

local M = {}

local CLOSED = "attempt to use a closed file"

local function refusal(path, reason, errno) return nil, path .. ": " .. reason, errno end

--- The position a seek asks for, from the start of the file.
local function seek_target(whence, offset, position, size)
	assert(whence == "set" or whence == "cur" or whence == "end", "invalid seek option")
	local base = whence == "end" and size or whence == "cur" and position or 0
	return base + (offset or 0)
end

--- The operations of one open stream over its node.
local function operations(world, path, mode, found)
	local position = 0
	return {
		read = function(format)
			assert(format == "*a" or math.type(format) == "integer", "read needs a format")
			local rest = found.content:sub(position + 1)
			if format == "*a" then position = #found.content; return rest end
			if rest == "" then return nil end
			position = position + math.min(format, #rest)
			return rest:sub(1, format)
		end,
		write = function(bytes)
			assert(type(bytes) == "string", "write needs bytes")
			world.record("write", #bytes, path)
			if mode:sub(1, 1) == "a" then position = #found.content end
			world.rewrite(found, found.content:sub(1, position) .. bytes .. found.content:sub(position + #bytes + 1))
			position = position + #bytes
			return true
		end,
		seek = function(whence, offset)
			local target = seek_target(whence, offset, position, #found.content)
			if target < 0 then return nil, "Invalid argument", 22 end
			position = target
			return position
		end,
		flush = function() return true end,
	}
end

--- Builds the handle whose methods run between the world's hooks.
local function new_handle(world, streams, path, mode, found)
	local handle = {}
	streams.open[handle], streams.path[handle] = path, path
	for name, call in pairs(operations(world, path, mode, found)) do
		handle[name] = function(self, ...)
			assert(self == handle, "a handle method needs its handle")
			assert(streams.open[handle], CLOSED)
			return world.native(name, path, function(_, ...)
				local result = table.pack(call(...))
				-- Lua answers a write and a flush with the stream itself.
				if name == "write" or name == "flush" then return handle end
				return table.unpack(result, 1, result.n)
			end, ...)
		end
	end
	function handle.close(self)
		assert(self == handle, "a handle method needs its handle")
		if not streams.open[handle] then error(CLOSED, 0) end
		streams.open[handle] = nil
		return world.native("close", path, function() streams.locked[handle] = nil; return true end)
	end
	return handle
end

--- Adds the io.open double to a world.
--- @param world table Tree, hooks and trace.
--- @return table streams Open handles, their paths and the native locks held.
function M.add(world)
	local streams = { open = {}, path = {}, locked = {} }
	local function open(path, mode)
		if mode ~= "r" and mode ~= "rb" then world.record("open", mode, path) end
		local canonical, found = world.resolve(path, true)
		if not canonical then return refusal(path, world.MISSING, 2) end
		if found and found.mode ~= "file" then return refusal(path, "Is a directory", 21) end
		if not found then
			if mode:sub(1, 1) == "r" or not world.nodes[canonical:match("^(.*)/[^/]*$")] then
				return refusal(path, world.MISSING, 2)
			end
			found = world.file(canonical, "")
		elseif mode:sub(1, 1) == "w" then world.edit(canonical, "") end
		return new_handle(world, streams, path, mode, found)
	end
	world.io_open = function(path, mode) return world.native("open", path, open, mode or "r") end
	return streams
end

return M
