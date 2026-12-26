--- tests/support/core/fs/memory_native.lua

--- ==============================================================================
--- MODULE: In-Memory hs.fs
--- DESCRIPTION:
--- The hs.fs, os.rename and os.remove doubles of the in-memory file system, with
--- the native shapes: hs.fs.dir returns an iterator AND its state, a hard link
--- needs its explicit false, a lock its mode, and a removal refusal carries its
--- message and errno.
--- ==============================================================================

local Tree = require("tests.support.core.fs.memory_tree")

local M = {}

local ROOT = { mode = "directory", dev = 7, ino = 2 }

local function describe(canonical, found)
	if canonical == "/" then return { mode = ROOT.mode, dev = ROOT.dev, ino = ROOT.ino } end
	return found and Tree.describe(found)
end

local function add_probes(world, fs)
	function fs.attributes(path)
		return world.native("attributes", path, function()
			local attributes = describe(world.resolve(path, true))
			if attributes then return attributes end
			return nil, "cannot obtain information from file '" .. path .. "': " .. Tree.MISSING, 2
		end)
	end
	function fs.symlinkAttributes(path)
		world.probes = world.probes + 1
		return world.native("symlinkAttributes", path, function()
			local attributes = describe(world.resolve(path, false))
			if attributes then return attributes end
			return nil, "lstat refused"
		end)
	end
	function fs.dir(path)
		return world.native("dir", path, function()
			local canonical, found = world.resolve(path, true)
			local attributes = describe(canonical, found)
			if not attributes or attributes.mode ~= "directory" then error("cannot open " .. path .. ": " .. Tree.MISSING) end
			local names, state, index = { ".", ".." }, {}, 0
			for name in world.names(canonical == "/" and "" or canonical):gmatch("[^,]+") do names[#names + 1] = name end
			return function(given)
				assert(given == state, "the hs.fs.dir iterator needs its state")
				index = index + 1
				return names[index]
			end, state
		end)
	end
	function fs.pathToAbsolute(path)
		return world.native("pathToAbsolute", path, function()
			if path:sub(1, 1) == "~" then path = Tree.HOME .. path:sub(2) end
			local canonical, found = world.resolve(path, true)
			return found and canonical or nil
		end)
	end
end

local function add_directory_changes(world, fs)
	function fs.mkdir(path)
		return world.native("mkdir", path, function()
			world.record("mkdir", path)
			local canonical, found = world.resolve(path, false)
			if not canonical then return nil, Tree.MISSING end
			if found then return nil, "File exists" end
			world.directory(canonical)
			return true
		end)
	end
	function fs.rmdir(path)
		return world.native("rmdir", path, function()
			world.record("rmdir", path)
			local canonical, found = world.resolve(path, false)
			if not found then return nil, Tree.MISSING end
			if found.mode ~= "directory" then return nil, "Not a directory" end
			if world.names(canonical) ~= "" then return nil, "Directory not empty" end
			world.nodes[canonical] = nil
			return true
		end)
	end
	function fs.link(source, destination, symbolic)
		return world.native("link", source, function()
			assert(symbolic == false, "a hard link needs the explicit false")
			world.record("link", source, destination)
			local _, found = world.resolve(source, true)
			local canonical, taken = world.resolve(destination, false)
			if not found or not canonical then return nil, Tree.MISSING, 2 end
			if taken then return nil, "File exists", 17 end
			world.nodes[canonical] = found
			return true
		end, destination)
	end
end

local function add_locks(world, fs, streams)
	function fs.lock(handle, mode)
		return world.native("lock", streams.path[handle], function()
			assert(streams.open[handle] and mode == "w", "lock needs an open handle and its mode")
			world.record("lock", streams.path[handle])
			streams.locked[handle] = true
			return true
		end)
	end
	function fs.unlock(handle)
		return world.native("unlock", streams.path[handle], function()
			assert(streams.open[handle], "unlock needs an open handle")
			world.record("unlock", streams.path[handle])
			streams.locked[handle] = nil
			return true
		end)
	end
end

local function add_xattrs(world, fs)
	local function xattrs_of(path) return select(2, world.resolve(path, true)).xattrs end
	fs.xattr = {
		list = function(path)
			return world.native("xattr_list", path, function()
				local names = {}
				for name in pairs(xattrs_of(path)) do names[#names + 1] = name end
				-- Never the order a reader wants, so a missing sort always shows.
				table.sort(names, function(left, right) return left > right end)
				return names
			end)
		end,
		get = function(path, name)
			return world.native("xattr_get", path, function() return xattrs_of(path)[name] end, name)
		end,
	}
end

local function add_os_calls(world)
	function world.os_remove(path)
		return world.native("remove", path, function()
			world.record("remove", path)
			local canonical, found = world.resolve(path, false)
			if not found then return nil, path .. ": " .. Tree.MISSING, 2 end
			if world.names(canonical) ~= "" then return nil, path .. ": Directory not empty", 39 end
			world.nodes[canonical] = nil
			return true
		end)
	end
	function world.os_rename(source, destination)
		return world.native("rename", source, function()
			world.record("rename", source, destination)
			local from, found = world.resolve(source, false)
			local to = world.resolve(destination, false)
			if not found or not to then return nil, source .. ": " .. Tree.MISSING, 2 end
			world.nodes[from] = nil
			world.nodes[to] = found
			return true
		end, destination)
	end
end

--- Adds hs.fs and the two os calls to a world.
--- @param world table Tree, hooks and trace.
--- @param streams table Open handles and native locks (memory_streams.lua).
function M.add(world, streams)
	world.fs, world.probes = {}, 0
	add_probes(world, world.fs)
	add_directory_changes(world, world.fs)
	add_locks(world, world.fs, streams)
	add_xattrs(world, world.fs)
	add_os_calls(world)
end

return M
