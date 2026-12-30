--- common/core/lifecycle/engine/module_roots.lua

--- ==============================================================================
--- MODULE: Module Roots
--- DESCRIPTION:
--- Resolves a module the app tree mounts from a package to the package's own
--- file (restructure-final.md section 3). The mounts copy package files into
--- the app tree so every reader finds them at their old path; this module
--- answers the same question from the generated table of those mounts, so a
--- reader can be pointed at the package and the copy deleted.
---
--- FEATURES & RATIONALE:
--- 1. One table: _generated/module_roots_data.lua is derived from the mounts of
---    manifest/paths.json, longest path first; the mount builder refuses two
---    sources for one file, so the first source holding a path is its owner.
--- 2. Same order as package.path: roots in the order the caller gives (the
---    driver's own, then the shared tree), `?.lua` before `?/init.lua`.
--- 3. Pure Lua: io.open only, so it runs under LuaJIT, Lua 5.4 and Hammerspoon,
---    and in the gate that proves the table against the copies.
--- ==============================================================================

local M = {}

local Data = require("_generated.module_roots_data")
-- The native function: a caller that replaces io.open does not change where a module is.
local open_file = io.open

--- Whether a file can be opened for reading.
--- @param path string Absolute path.
--- @return boolean
local function readable(path)
	local handle = open_file(path, "rb")
	if handle == nil then return false end
	handle:close()
	return true
end

--- The package file a mount copies to a path of one root, or nil.
--- @param repository string Absolute repository root, without a final separator.
--- @param root string "shared", "macos" or "linux".
--- @param relative string POSIX path below that root.
--- @return string|nil file Absolute path of the package file.
function M.file(repository, root, relative)
	local entries = Data[root]
	if entries == nil then error("module_roots: unknown root " .. tostring(root), 2) end
	for _, entry in ipairs(entries) do
		if entry.kind == "file" then
			if relative == entry.path then return repository .. "/" .. entry.sources[1] end
		elseif relative:sub(1, #entry.path + 1) == entry.path .. "/" then
			local rest = relative:sub(#entry.path + 2)
			for _, source in ipairs(entry.sources) do
				local candidate = repository .. "/" .. source .. "/" .. rest
				if readable(candidate) then return candidate end
			end
		end
	end
	return nil
end

--- The package file of a dotted module name, searched root by root.
--- @param repository string Absolute repository root.
--- @param roots string[] Roots in search order.
--- @param name string Dotted module name.
--- @return string|nil file Absolute path of the package file.
function M.module_file(repository, roots, name)
	local base = name:gsub("%.", "/")
	for _, root in ipairs(roots) do
		local file = M.file(repository, root, base .. ".lua") or M.file(repository, root, base .. "/init.lua")
		if file then return file end
	end
	return nil
end

--- A package.searchers entry that loads mounted modules from their packages.
--- @param repository string Absolute repository root.
--- @param roots string[] Roots in search order.
--- @return function searcher
function M.searcher(repository, roots)
	return function(name)
		local file = M.module_file(repository, roots, name)
		if file == nil then return "\n\tno module '" .. name .. "' in the module roots" end
		return assert(loadfile(file)), file
	end
end

return M
