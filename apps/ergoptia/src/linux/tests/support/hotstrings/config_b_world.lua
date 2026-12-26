--- tests/support/hotstrings/config_b_world.lua

--- ==============================================================================
--- MODULE: Booted Hotstring Configuration World
--- DESCRIPTION:
--- Boots the configuration owner of config_a_world over common categories and
--- real personal files, with a loader that reads each personal file's metadata
--- as published, so a source edit can be checked from the choice to the disk.
--- ==============================================================================

local World = require("tests.support.hotstrings.config_a_world")
local Files = require("hotstrings.engine.catalogue.personal_files")
local Codec = require("core.text.engine.toml_codec")
local Reader = require("core.text.engine.toml_codec.reader")

local M = {}
M.read, M.write, M.logged, M.put, M.run, M.boot = World.read, World.write, World.logged, World.put, World.run, World.boot

M.ID = Files.describe({ "mine", "words.toml" }).id
M.OTHER = Files.describe({ "mine", "other.toml" }).id
M.FILE = "mine/words.toml"
M.SOURCE = "[_meta]\ndescription = \"d\"\n\n[[hc]]\n\"pq\" = { output = \"r\" }\n"

--- Writes a personal file and lists it in the scan of the user's folder.
--- @param w table World.
--- @param relative string Path below the hotstrings folder.
--- @param content string|nil
--- @return string path
function M.add(w, relative, content)
	local path = World.put(w, "hotstrings/" .. relative, content or M.SOURCE)
	w.found[w.hot] = w.found[w.hot] or {}
	table.insert(w.found[w.hot], path)
	return path
end

--- The decoded config.toml of a world.
--- @param w table World.
--- @return table
function M.written(w)
	return Codec.decode(World.read(w.config_path) or "") or {}
end

--- Makes the loader describe the personal category from the bytes it would read.
local function faithful_loader(w)
	local loader = package.loaded["hotstrings.engine.loader"]
	local load = loader.load_catalogue
	loader.load_catalogue = function(paths, options, prepared, ...)
		local content = prepared and prepared[w.source] or World.read(w.source)
		local parsed, committed = Reader.parse_text(content or "")
		if committed == true and not w.blind then
			local meta, record = parsed.meta or {}, { sections = {} }
			for _, field in ipairs({ "delay", "color", "show_tooltip", "priority" }) do record[field] = meta[field] end
			for name in pairs(parsed.sections or {}) do record.sections[name] = (meta.sections or {})[name] or {} end
			w.categories[M.ID] = record
		end
		return load(paths, options, prepared, ...)
	end
end

--- Boots the owner and hands it to the body with its counters at zero.
--- @param options table { choices, overrides, categories, mappings, prepare }
--- @param body function body(world, config)
function M.booted(options, body)
	World.run(function(w)
		if options.choices then World.write(w.config_path, options.choices) end
		if options.overrides then World.write(w.override_path, options.overrides) end
		w.categories = options.categories or {}
		w.mappings = options.mappings or {}
		if options.prepare then options.prepare(w) end
		World.boot(w)
		w.engine.loads, w.changes = 0, 0
		body(w, w.config)
	end)
end

--- Boots over one real personal file, mine/words.toml.
--- @param options table As M.booted, plus source (the file's bytes).
--- @param body function body(world, config)
function M.personal(options, body)
	local prepare = options.prepare
	local booted = {}
	for key, value in pairs(options) do booted[key] = value end
	booted.mappings = options.mappings or { { trigger = "pq", replacement = "r", group = M.ID, section = "hc" } }
	booted.prepare = function(w)
		w.source = M.add(w, M.FILE, options.source)
		faithful_loader(w)
		if prepare then prepare(w) end
	end
	M.booted(booted, body)
end

--- Records the transaction owners the configuration takes a lease for.
--- @param w table World.
--- @return table owners In order of acquisition.
function M.owners(w)
	local owners, acquire = {}, w.config.acquire
	w.config.acquire = function(owner)
		owners[#owners + 1] = owner
		return acquire(owner)
	end
	return owners
end

--- Refuses the next releases of a lease.
--- @param w table World.
--- @param count number
function M.refuse_release(w, count)
	local release = w.config.release
	w.config.release = function(owner)
		if count > 0 then
			count = count - 1
			return false
		end
		return release(owner)
	end
end

--- Runs a hook before each next publication of a file, one hook per publication.
--- @param w table World.
--- @param path string
--- @param ... function Hooks, in order; false skips that publication.
function M.on_publish(w, path, ...)
	local hooks, at = { ... }, 0
	local earlier = w.on.publish
	w.on.publish = function(world, target, ...)
		if earlier then earlier(world, target, ...) end
		if target ~= path then return end
		at = at + 1
		if hooks[at] then hooks[at](w) end
	end
end

return M
