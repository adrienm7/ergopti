--- _shared/tests/lua/layouts/studio/studio_store_disk.lua

--- ==============================================================================
--- MODULE: Studio Store Memory Disk
--- DESCRIPTION:
--- The file ports of _shared/layouts/engine/composer/studio_store.lua over an
--- in-memory disk, shared by the store's contracts.
--- ==============================================================================

local M = {}

local StudioStore = require("layouts.engine.composer.studio_store")
local unpack_values = table.unpack or unpack

--- A factory of stores over the given settings. options: files, read (the
--- values every read answers), write_error.
--- @param settings table The store settings.
--- @return function store(options) -> { operations, files, reads, writes, levels, messages }
function M.store(settings)
	return function(options)
		options = options or {}
		local seen = { files = options.files or {}, reads = {}, writes = {}, levels = {}, messages = {} }
		seen.operations = StudioStore.new({
			settings = settings, config_dir = "/cfg/", shared_dir = "/shared/",
			exists = function(path) return seen.files[path] ~= nil end,
			read_bounded = function(path, max_bytes)
				seen.reads[#seen.reads + 1] = { path, max_bytes }
				if options.read then return unpack_values(options.read) end
				return seen.files[path], "ok"
			end,
			write = function(path, text)
				seen.writes[#seen.writes + 1] = { path, text }
				if options.write_error then return false, options.write_error end
				seen.files[path] = text
				return true
			end,
			log = function(level, message)
				seen.levels[#seen.levels + 1] = level
				seen.messages[#seen.messages + 1] = message
			end,
		})
		return seen
	end
end

--- Runs one operation, which must answer exactly once, and returns that answer.
--- @param operation function
--- @return table answer
function M.call(operation, ...)
	local answers = {}
	local args = { ... }
	args[#args + 1] = function(...) answers[#answers + 1] = { ... } end
	operation(unpack_values(args))
	assert(#answers == 1, "an operation answers exactly once")
	return answers[1]
end

return M
