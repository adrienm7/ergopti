--- settings/engine/leaf_writer.lua

--- ==============================================================================
--- MODULE: Leaf Writer (Linux)
--- DESCRIPTION:
--- Writes one manifest leaf to config.toml for the module that owns its section,
--- against the content that module just read, so an edit made meanwhile by
--- another writer is never overwritten.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")

local M = {}

--- Writes one leaf; its default leaves the file.
--- @param path string The leaf's manifest path.
--- @param value any Its new value.
--- @param read function() -> settings, source The owner's reader; raises on an unreadable file.
--- @param log string The owner's log tag.
--- @return boolean committed
function M.write(path, value, read, log)
	local called, committed, detail = pcall(function()
		local _, source = read()
		return Writer.batch_write(Paths.config("config.toml"), { Manifest.sparse_operation(path, value) }, nil, source)
	end)
	if not called or committed ~= true then
		Logger.error(log, "%s was not persisted: %s.", path, tostring(called and detail or committed))
		return false
	end
	Logger.info(log, "%s updated.", path)
	return true
end

return M
