--- common/hotstrings/engine/catalogue/import_detection.lua

--- ==============================================================================
--- MODULE: Import Tool Detection (Shared)
--- DESCRIPTION:
--- Finds which of the applications the app imports from keep their data in
--- their default folder on this computer: the import dialog and the setup
--- wizard name them, as a page cannot look at the disk itself. The folders are
--- those of hotstrings/data/import_sources.json, the one catalogue.
---
--- FEATURES & RATIONALE:
--- 1. Existence only: a path is tested and, for a last segment ending in *, its
---    folder is listed by name. No file is opened: the user chooses what is read.
--- 2. Bounded: one test per catalogue location of this OS, and at most
---    MAX_LISTED names of a listed folder.
--- 3. Private: the log says how many tools were found, never which nor where.
--- 4. Optional: a failure is logged and answers « none », so neither the wizard
---    nor the editor ever waits for or loses its window to it.
--- 5. Windows mirrors this module in hotstrings/engine/import_detection.ahk and
---    the command line in hotstring-import-file.cjs; the three replay
---    common/tests/corpus/import_detection/cases.json.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "hotstrings.import_detection"

--- The catalogue, relative to the shared root.
M.CATALOGUE = require("core.text._generated.identifiers").hotstring_import.sources_file

--- Names read from a folder a pattern looks into.
M.MAX_LISTED = 1000

--- The folder a location starts from.
--- @param location table Catalogue location.
--- @param getenv function getenv(name) -> string|nil
--- @return string|nil base Nil when its variable is unset and has no fallback.
local function base_of(location, getenv)
	-- The XDG specification has a relative value ignored, as if it were unset.
	local value = getenv(location.base)
	if type(value) == "string" and value:sub(1, 1) == "/" then return (value:gsub("/+$", "")) end
	local home = getenv("HOME")
	if type(location.fallback) ~= "table" or type(home) ~= "string" or home:sub(1, 1) ~= "/" then return nil end
	return (home:gsub("/+$", "")) .. "/" .. table.concat(location.fallback, "/")
end

--- The path a location holds here.
--- @param location table Catalogue location.
--- @param ports table See M.detect.
--- @return string|nil path The path to choose: the folder itself for a pattern.
local function found_at(location, ports)
	local base = base_of(location, ports.getenv)
	if not base then return nil end
	local segments = location.segments
	local prefix = segments[#segments]:match("^(.*)%*$")
	if not prefix then
		local path = base .. "/" .. table.concat(segments, "/")
		return ports.exists(path) and path or nil
	end
	-- The catalogue's generator refuses a pattern that is a location's only segment.
	local folder = base .. "/" .. table.concat(segments, "/", 1, #segments - 1)
	if not ports.exists(folder) then return nil end
	for index, name in ipairs(ports.list(folder)) do
		if index > M.MAX_LISTED then return nil end
		if name:sub(1, #prefix) == prefix then return folder end
	end
	return nil
end

--- The tools of a catalogue whose data is on this computer, in catalogue order.
--- @param catalogue table Decoded import_sources.json.
--- @param system string "macos" or "linux".
--- @param ports table { getenv(name), exists(path), list(folder) -> names }.
--- @return table found Array of { id = string, path = string }, one per tool.
function M.detect(catalogue, system, ports)
	local found = {}
	for _, source in ipairs(catalogue.sources) do
		for _, location in ipairs(source.locations[system] or {}) do
			local path = found_at(location, ports)
			if path then
				found[#found + 1] = { id = source.id, path = path }
				break
			end
		end
	end
	return found
end

--- The import_detected value of a page's init payload.
--- @param system string "macos" or "linux".
--- @param ports table M.detect's ports and read_shared(relative) -> text|nil.
--- @return table found An explicit JSON array, empty when nothing was found or
---   the look-up failed (logged).
function M.payload(system, ports)
	local called, result = pcall(function()
		local text = ports.read_shared(M.CATALOGUE)
		if type(text) ~= "string" then error("the import catalogue is unreadable", 0) end
		local catalogue = Json.decode(text)
		if type(catalogue) ~= "table" then error("the import catalogue is not valid JSON", 0) end
		return M.detect(catalogue, system, ports)
	end)
	if not called then
		Logger.error(LOG, "The installed import sources could not be looked up: %s.", tostring(result))
		return Json.array({})
	end
	Logger.info(LOG, "Import sources found on this computer: %d.", #result)
	return Json.array(result)
end

return M
