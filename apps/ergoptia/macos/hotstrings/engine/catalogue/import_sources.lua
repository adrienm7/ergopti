--- hotstrings/engine/catalogue/import_sources.lua

--- ==============================================================================
--- MODULE: Installed Import Sources (macOS)
--- DESCRIPTION:
--- Binds the shared tool detection (_shared/hotstrings/engine/catalogue/import_detection.lua)
--- to this driver's file ports, for the init payload of the personal hotstrings
--- editor and of the setup wizard.
--- ==============================================================================

local M = {}

local Detection = require("hotstrings.engine.catalogue.import_detection")
local Dir = require("core.fs.engine.dir")
local FileSystem = require("core.fs.adapters.file_system")
local Paths = require("core.fs.engine.paths")

local SYSTEM = "macos"

--- The import_detected value of a page's init payload. Runs in the deferred
--- work that fills a window, never on the typing path.
--- @return table found JSON array of { id, path }.
function M.detected()
	return Detection.payload(SYSTEM, {
		getenv = os.getenv,
		exists = FileSystem.exists,
		-- Quiet: the listing's own error line would name the folder.
		list = function(folder) return (Dir.try_entries_quiet(folder)) end,
		read_shared = function(relative) return FileSystem.read(Paths.shared(relative)) end,
	})
end

return M
