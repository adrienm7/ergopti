--- tests/support/core/fs/memory_tree.lua

--- ==============================================================================
--- MODULE: In-Memory File Tree
--- DESCRIPTION:
--- The inodes of the in-memory file system and the pathname resolution of a
--- POSIX kernel over them. memory_world.lua puts the native doubles on top.
---
--- FEATURES & RATIONALE:
--- 1. One node per inode: a hard link is the same node under two names.
--- 2. Resolution goes left to right, so `..` applies to a link's target.
--- 3. An injected clock: every change moves it, no wall clock is read.
--- ==============================================================================

local AppDirs = require("core.fs._generated.app_dirs")

local M = {}

M.HOME, M.CWD = "/w/home", "/w/cwd"
M.SUPPORT_DIRECTORY = M.HOME .. "/" .. AppDirs.macos.support_relative
M.LOCK_DIRECTORY = M.SUPPORT_DIRECTORY .. "/write-locks"
M.MISSING = "No such file or directory"

local DEVICE, FIRST_INODE, FIRST_INSTANT = 7, 100, 1000
local MAX_KERNEL_HOPS = 40

--- Splits a path into its components, those naming their own folder left out.
function M.split(path)
	local parts = {}
	for part in path:gmatch("[^/]+") do
		if part ~= "." then parts[#parts + 1] = part end
	end
	return parts
end

--- Hides the per-instance tag of a stage and the digest of a lock name.
function M.readable(path)
	path = path:gsub("%.tmp%.%w+%.(%d+)%.%w+%-stage%-lock", ".STAGE%1")
	if path:sub(1, #M.LOCK_DIRECTORY + 1) == M.LOCK_DIRECTORY .. "/" then return "LOCK" end
	return path
end

--- The attributes hs.fs reports for one node.
function M.describe(found)
	return { mode = found.mode, dev = found.dev, ino = found.ino, size = #(found.content or ""),
		modification = found.modification, change = found.change, permissions = found.permissions,
		uid = found.uid, gid = found.gid, target = found.target }
end

--- Puts a link's target in front of the components still to walk.
local function follow_link(pending, current, target)
	for index, step in ipairs(M.split(target)) do table.insert(pending, index, step) end
	return target:sub(1, 1) == "/" and "" or current
end

local function mode_of(found) return found and found.mode end

--- Resolves as the kernel does.
--- @return string|nil canonical Path of the entry, existing or not.
--- @return table|nil entry Node, nil when the last component is missing.
local function resolve(nodes, path, follow)
	local pending, current, hops = M.split(path:sub(1, 1) == "/" and path or M.CWD .. "/" .. path), "", 0
	while #pending > 0 do
		local part = table.remove(pending, 1)
		local here = current .. "/" .. part
		local found, last = nodes[here], #pending == 0
		if part == ".." then current = current:match("^(.*)/[^/]*$") or ""
		elseif mode_of(found) == "link" and (follow or not last) then
			hops = hops + 1
			if hops > MAX_KERNEL_HOPS then return nil end
			current = follow_link(pending, current, found.target)
		elseif not last and mode_of(found) ~= "directory" then return nil
		else current = here end
	end
	if current == "" then current = "/" end
	return current, nodes[current]
end

--- Fills a new inode with the attributes a fresh file of its type has.
local function new_node(fields, inode, instant)
	fields.dev, fields.ino, fields.modification, fields.change = DEVICE, inode, instant, instant
	fields.permissions = fields.permissions or (fields.mode == "file" and "rw-r--r--" or "rwxr-xr-x")
	fields.uid, fields.gid = fields.uid or 501, fields.gid or 20
	fields.acl, fields.xattrs = fields.acl or "", fields.xattrs or {}
	return fields
end

--- Adds the operations a test uses to arrange and read the tree.
local function add_content_operations(tree, tick)
	function tree.file(path, content, fields)
		fields = fields or {}
		fields.mode, fields.content = "file", content
		return tree.put(path, fields)
	end

	function tree.link(path, target) return tree.put(path, { mode = "link", target = target }) end

	--- Bytes of a file, nil when nothing is there.
	function tree.bytes(path) return tree.nodes[path] and tree.nodes[path].content end

	--- Rewrites a node in place, as an editor that keeps the inode does.
	function tree.rewrite(found, content)
		local instant = tick()
		found.content, found.modification, found.change = content, instant, instant
	end

	function tree.edit(path, content) tree.rewrite(tree.nodes[path], content) end

	--- The path of the nth stage beside a destination, whatever its instance tag.
	function tree.stage(destination, nth)
		for path in pairs(tree.nodes) do
			if M.readable(path) == destination .. ".STAGE" .. nth then return path end
		end
	end
end

--- Builds an empty tree holding only the home and working folders.
--- @return table tree
function M.new()
	local tree = { nodes = {} }
	local inode, instant = FIRST_INODE, FIRST_INSTANT
	local function tick() instant = instant + 1; return instant end
	local function node(fields)
		inode = inode + 1
		return new_node(fields, inode, tick())
	end

	function tree.resolve(path, follow) return resolve(tree.nodes, path, follow) end

	--- Puts a directory, creating its missing ancestors.
	function tree.directory(path)
		local current = ""
		for _, part in ipairs(M.split(path)) do
			current = current .. "/" .. part
			tree.nodes[current] = tree.nodes[current] or node({ mode = "directory" })
		end
		return tree.nodes[path]
	end

	--- Puts one entry in place as a new inode, its parents included.
	function tree.put(path, fields)
		tree.directory(path:match("^(.*)/"))
		tree.nodes[path] = node(fields)
		return tree.nodes[path]
	end

	--- Names directly under a directory, sorted and joined.
	function tree.names(path)
		local names = {}
		for name in pairs(tree.nodes) do
			if name:sub(1, #path + 1) == path .. "/" and not name:find("/", #path + 2, true) then
				names[#names + 1] = name:sub(#path + 2)
			end
		end
		table.sort(names)
		return table.concat(names, ",")
	end

	add_content_operations(tree, tick)
	tree.directory(M.CWD)
	tree.directory(M.HOME)
	return tree
end

return M
