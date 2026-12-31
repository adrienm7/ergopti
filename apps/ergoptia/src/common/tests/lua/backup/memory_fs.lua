--- common/tests/lua/backup/memory_fs.lua

--- The folder tree in memory of the configuration backup contracts.

local function parent(path) return path:match("^(.*)/[^/]+$") or "/" end

--- The children of one folder.
local function list(fs, dir)
	dir = dir:gsub("/+$", "")
	if not fs.dirs[dir] then return nil, "absent" end
	local entries, seen = {}, {}
	for path in pairs(fs.files) do
		local name = path:sub(#dir + 2)
		if path:sub(1, #dir + 1) == dir .. "/" and not name:find("/", 1, true) then
			entries[#entries + 1] = { name = name, kind = "file" }
		end
	end
	for path in pairs(fs.dirs) do
		local name = path:sub(#dir + 2)
		if path:sub(1, #dir + 1) == dir .. "/" and name ~= "" and not name:find("/", 1, true)
			and not seen[name] then
			seen[name] = true
			entries[#entries + 1] = { name = name, kind = "dir" }
		end
	end
	for _, name in ipairs(fs.links or {}) do
		if parent(name) == dir then entries[#entries + 1] = { name = name:match("([^/]+)$"), kind = "other" } end
	end
	return entries
end

--- An in-memory file tree implementing the owner's I/O ports.
--- @return table fs { files, dirs, io, writes, refuse }
return function()
	local fs = { files = {}, dirs = { ["/"] = 1 }, writes = {}, refuse = {} }
	local next_inode = 1
	function fs.add_dir(path)
		while path ~= "" and path ~= "/" and not fs.dirs[path] do
			next_inode = next_inode + 1
			fs.dirs[path] = next_inode
			path = parent(path)
		end
	end
	function fs.add_file(path, content)
		fs.add_dir(parent(path))
		fs.files[path] = content
	end
	fs.io = {
		directory_status = function(path) return fs.dirs[path] and "present" or "absent" end,
		directory_identity = function(path)
			if not fs.dirs[path] then return nil, "absent" end
			return { dev = 1, ino = fs.dirs[path] }
		end,
		list = function(dir) return list(fs, dir) end,
		read = function(path)
			if fs.refuse[path] == "read" then return nil, "permission denied" end
			local content = fs.files[path]
			if content == nil then return nil, "absent" end
			return content
		end,
		make_dir = function(path)
			fs.add_dir(path:gsub("/+$", ""))
			return true
		end,
		make_dir_exclusive = function(path)
			if fs.dirs[path] or fs.files[path] then return nil, "exists" end
			fs.add_dir(path)
			return true
		end,
		create = function(path, content)
			if fs.refuse[path] == "write" then return nil, "disk full" end
			if not fs.dirs[parent(path)] then return nil, "parent absent" end
			if fs.files[path] ~= nil then return nil, "exists" end
			fs.files[path] = content
			fs.writes[#fs.writes + 1] = path
			return true
		end,
		replace = function(path, content)
			if fs.refuse[path] == "write" then return nil, "disk full" end
			fs.files[path] = content
			fs.writes[#fs.writes + 1] = path
			return true
		end,
		remove = function(path)
			if fs.refuse[path] == "remove" then return nil, "busy" end
			fs.files[path] = nil
			return true
		end,
	}
	return fs
end
