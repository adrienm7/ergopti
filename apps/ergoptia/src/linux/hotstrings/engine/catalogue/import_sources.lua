--- hotstrings/engine/catalogue/import_sources.lua

--- ==============================================================================
--- MODULE: Installed Import Sources (Linux)
--- DESCRIPTION:
--- Binds the shared tool detection (_shared/hotstrings/engine/catalogue/import_detection.lua)
--- to this driver's file ports, for the init payload of the personal hotstrings
--- editor and of the setup wizard.
--- ==============================================================================

local M = {}

local Detection = require("hotstrings.engine.catalogue.import_detection")
local FileSystem = require("core.fs.adapters.file_system")
local NativeDirectory = require("core.fs.engine.native_directory")
local Paths = require("core.fs.engine.paths")
local RegularFileReader = require("core.fs.engine.regular_file_reader")

local SYSTEM = "linux"

--- The names in a folder; none when it cannot be listed.
--- @param folder string Absolute path.
--- @return table names
local function list(folder)
	local names = {}
	for index, entry in ipairs(NativeDirectory.entries(folder) or {}) do names[index] = entry.name end
	return names
end

--- The import_detected value of a page's init payload. Runs while a window
--- opens, never on the typing path.
--- @return table found JSON array of { id, path }.
function M.detected()
	return Detection.payload(SYSTEM, {
		getenv = os.getenv,
		exists = FileSystem.exists,
		list = list,
		read_shared = function(relative) return RegularFileReader.read_source(Paths.shared(relative)) end,
	})
end

return M
