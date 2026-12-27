--- hotstrings/engine/catalogue/installed_extensions.lua

--- ==============================================================================
--- MODULE: Installed Extensions (Linux)
--- DESCRIPTION:
--- The extensions installed on this machine that a catalogue can be loaded with.
---
--- FEATURES & RATIONALE:
--- 1. One broken extension costs itself: a root or folder the shared scanner
---    refuses, and one whose file for a bundled category cannot be read, are logged
---    and left out, never the other hotstrings.
--- 2. What is left out is judged again at each load: a repaired file comes back.
--- ==============================================================================

local Extensions = require("hotstrings.engine.extensions")
local NativePath = require("core.fs.engine.native_path")

local LOG = "hotstrings.engine.catalogue.installed_extensions"

local Owner = {}
Owner.__index = Owner





-- ================================
-- ================================
-- ======= 1/ The discovery =======
-- ================================
-- ================================

--- The roots without the broken folders given as roots of their own.
--- @return table roots
function Owner:usable_roots()
	local roots = {}
	for _, root in ipairs(self.ports.Paths.extension_roots()) do
		local single = type(root) == "table" and type(root.pack) == "string" and root.pack
		if not (single and self.broken[NativePath.without_trailing_separators(single)]) then roots[#roots + 1] = root end
	end
	return roots
end

--- The folders of a root without the broken ones: another copy of the same
--- extension, found in an earlier root, serves instead.
--- @param root string
--- @return table dirs
function Owner:usable_dirs(root)
	local dirs = {}
	for _, dir in ipairs(self.ports.Loader.list_subdirs(root) or {}) do
		if not self.broken[dir] then dirs[#dirs + 1] = dir end
	end
	return dirs
end

--- The extensions a load can use, as the shared scanner reports them. Of two that
--- supply one bundled source the first found keeps it, as on Windows and macOS.
--- @return table Array of extension records (toml_files, bound_files, …).
function Owner:discover()
	local ports = self.ports
	if type(ports.Paths.extension_roots) ~= "function" then return {} end
	local function report(where, err)
		ports.Logger.error(LOG, "Extension %s is left out: %s.",
			tostring(where.path or (where.id and ("'" .. where.id .. "'")) or where.root), tostring(err))
	end
	return Extensions.accept_bound_owners(Extensions.scan(self:usable_roots(), {
		list_dirs  = function(root) return self:usable_dirs(root) end,
		list_files = ports.Loader.find_toml_files,
		read_file  = ports.Loader.read_file,
		on_error   = report,
	}), report)
end





-- =================================
-- =================================
-- ======= 2/ What is broken =======
-- =================================
-- =================================

--- Leaves out the extensions whose bound file is what refused a catalogue.
--- @param failed table|nil Set of the source paths that did not commit.
--- @return boolean found Whether a load without them is worth another try.
function Owner:leave_out(failed)
	if type(failed) ~= "table" or next(failed) == nil then return false end
	local found = false
	for _, extension in ipairs(self:discover()) do
		for _, file in ipairs(extension.bound_files or {}) do
			if failed[file.path] then
				self.ports.Logger.error(LOG, "Extension '%s' is left out: its file '%s' cannot be read.", extension.id, file.path)
				self.broken[extension.dir], found = true, true
			end
		end
	end
	return found
end

--- Forgets what was broken, before a new load.
function Owner:judge_again() self.broken = {} end

--- Creates the owner of one catalogue's extensions.
--- @param ports table { Paths, Loader, Logger }, those of the catalogue.
--- @return table owner
return function(ports)
	return setmetatable({ ports = ports, broken = {} }, Owner)
end
