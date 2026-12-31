--- hotstrings/engine/template/counters.lua

--- ==============================================================================
--- MODULE: Template Counters (Linux)
--- DESCRIPTION:
--- The persistent value of every `{counter:NAME}` of a hotstring output
--- template, one JSON file in the configuration folder
--- (`template_counters.json`, `{"counters":{name: last value used},"version":1}`,
--- the layout the macOS and Windows drivers read and write).
---
--- FEATURES & RATIONALE:
--- 1. Two steps, like the renderer: `next_value` only READS (the value the
---    expansion would use) and `commit` writes the values the renderer
---    returned once every operation ran. A refused or failed expansion
---    therefore never consumes a number.
--- 2. An unreadable or malformed file refuses the counter (`nil`) instead of
---    restarting at 1: a restart would reissue invoice numbers silently.
--- 3. The write is an exact-source publication, so two writers cannot overwrite
---    each other's newer number.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")
local FileSystem = require("core.fs.adapters.file_system")
local Identifiers = require("core.text._generated.identifiers")

local M = {}

local LOG = "hotstrings.engine.template.counters"

--- The file name under the configuration folder.
M.FILE_NAME = Identifiers.hotstring_template.counters_file

-- The last value used before a counter is first read.
local FIRST_VALUE = 0

-- The layout version this driver reads and writes; any other file is refused, never rewritten.
local FORMAT_VERSION = 1

--- Reads the stored values.
--- @param path string Absolute path of the counters file.
--- @return table|nil values name -> integer; nil when the file is unreadable or malformed.
--- @return table|nil source { status, content } precondition of a later write.
local function read(path)
	local content, status, detail = FileSystem.read_with_status(path)
	if status == "absent" then return {}, { status = "absent" } end
	if status ~= "ok" then
		Logger.error(LOG, "The counters file cannot be read: %s.", tostring(detail))
		return nil
	end
	local decoded_ok, decoded = pcall(Json.decode, content)
	if not decoded_ok or type(decoded) ~= "table" or Json.is_array(decoded) then
		Logger.error(LOG, "The counters file is not a JSON object.")
		return nil
	end
	if decoded.version ~= FORMAT_VERSION or type(decoded.counters) ~= "table" or Json.is_array(decoded.counters) then
		Logger.error(LOG, "The counters file is not a version %d counters object.", FORMAT_VERSION)
		return nil
	end
	for name, value in pairs(decoded.counters) do
		if type(name) ~= "string" or type(value) ~= "number" or value % 1 ~= 0 or value < 0 then
			Logger.error(LOG, "The counters file holds an invalid value.")
			return nil
		end
	end
	return decoded.counters, { status = "ok", content = content }
end

--- The value the next use of a counter takes.
--- @param path string Absolute path of the counters file.
--- @param name string Counter name.
--- @return integer|nil value Last value plus one; nil when the file cannot be trusted.
function M.next_value(path, name)
	local values = read(path)
	if not values then return nil end
	return (values[name] or FIRST_VALUE) + 1
end

--- Persists the counter values an expansion used.
--- @param path string Absolute path of the counters file.
--- @param commits table The renderer's `{ counter = name, value = n }` list.
--- @return boolean committed False when nothing was written (logged).
function M.commit(path, commits)
	if #commits == 0 then return true end
	local values, source = read(path)
	if not values then return false end
	for _, commit in ipairs(commits) do values[commit.counter] = commit.value end
	local written, detail = FileSystem.write_if_unchanged(path, Json.encode({ counters = values, version = FORMAT_VERSION }) .. "\n", source)
	if not written then
		Logger.error(LOG, "The counters file was not written: %s.", tostring(detail))
		return false
	end
	Logger.debug(LOG, "Persisted %d counter(s).", #commits)
	return true
end

return M
