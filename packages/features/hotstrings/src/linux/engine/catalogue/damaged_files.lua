--- hotstrings/engine/catalogue/damaged_files.lua

--- ==============================================================================
--- MODULE: Damaged Hotstring Files (Linux)
--- DESCRIPTION:
--- Gives the shared reading of damaged hotstring files what only this driver can
--- do: read a file, find the shipped catalogue and notify the user. It also says
--- what the loader is given of each kind of source.
--- ==============================================================================

local Extensions = require("hotstrings.engine.extensions")
local _ok_logger, Logger = pcall(require, "core.logger.engine.logger")
if not _ok_logger or type(Logger) ~= "table" then Logger = require("core.logger.engine.shim") end
local LOG = "hotstrings.engine.catalogue.damaged_files"

local M = require("hotstrings.engine.catalogue.readable_source").new({
	read = function(path) return require("core.text.engine.toml_codec.writer").read_classified(path) end,
	shipped_root = function() return require("core.fs.engine.paths").shared("hotstrings/data/catalogue") end,
	send = function(text)
		return require("platform.focus.application_notifier").send(text, { level = "warning" })
	end,
})

--- Reads one source: a damaged line of a file of the user's own costs only itself,
--- a shipped file is read as a whole.
--- @param source string|table The loader source, a path or { path, category, only_sections }.
--- @param parse function The reader's parse(path).
--- @param healthy boolean Whether the loader still holds a healthy version.
--- @return boolean ok
--- @return table|nil data
--- @return boolean committed False keeps the last healthy version, if there is one.
function M.source(source, parse, healthy)
	if type(source) ~= "table" then source = { path = source } end
	if source.only_sections then
		local bound, _, refusal = M.bound({ path = source.path, sections = source.only_sections }, parse)
		if refusal then Logger.error(LOG, "%s", refusal) end
		return true, bound, bound ~= nil and refusal == nil
	end
	-- An extension file nothing can be read from is left out, its stored choices kept.
	local ok, data, committed = M.read(source.category, source.path, parse,
		healthy or Extensions.parse_category_key(source.category) ~= nil)
	if committed ~= true and not healthy then
		local shipped = M.stand_in(source.category, source.path, parse)
		if shipped then return true, shipped, true end
	end
	return ok, data, committed
end

return M
