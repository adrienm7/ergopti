--- tests/support/hotstrings/extension_packs_world.lua

--- ==============================================================================
--- MODULE: Extension Packs World
--- DESCRIPTION:
--- The extension pack scanner over a recorded disk and logger, with one sample
--- pack on disk and in-memory packs that bind geometry files.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAME = "hotstrings.engine.catalogue.extension_packs"

--- Runs `callback(Packs, log)` over a fresh scanner whose disk is `world`.
function M.with_packs(world, callback)
	helpers.with_fresh_modules({ NAME, "core.logger.engine.logger", "core.fs.engine.dir",
		"core.fs.adapters.file_system", "core.text.engine.toml.reader", "core.fs.engine.paths" }, function()
		local log = { error = {}, warn = {}, success = {}, info = {}, start = {}, debug = {}, sources = {} }
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(source, message, ...)
				log.sources[source] = true
				if log[level] then log[level][#log[level] + 1] = string.format(message, ...) end
			end
		end })
		package.loaded["core.fs.engine.dir"] = { try_entries = function(path)
			if world.unlisted == path then return {}, false end
			return world.dirs[path] or {}, true
		end }
		package.loaded["core.fs.adapters.file_system"] = {
			classify_no_follow = function(path)
				local found = (world.lstat or {})[path]
				if found then return found[1], found[2] end
				return nil, "absent"
			end,
			read_with_status = function(path)
				local found = (world.files or {})[path]
				if found then return found[1], found[2] end
				return nil, "absent"
			end,
		}
		package.loaded["core.text.engine.toml.reader"] = { parse = function(path)
			local data = (world.toml or {})[path]
			if data == "throw" then error("unreadable") end
			if data == "uncommitted" then return { sections = { s = {} } }, false end
			return data, true
		end }
		local saved = hs.fs.attributes
		hs.fs.attributes = function(path)
			if (world.throws or {})[path] then error("stat failed") end
			return (world.attrs or {})[path]
		end
		local ok, detail = pcall(callback, require(NAME), log)
		hs.fs.attributes = saved
		if not ok then error(detail, 0) end
	end)
end

--- The attributes of a folder and of a file.
M.DIR, M.FILE = { mode = "directory" }, { mode = "file" }

local DIR, FILE = M.DIR, M.FILE

--- A disk with one pack "p" under /r, holding two hotstring files.
function M.disk()
	return {
		dirs = { ["/r/"] = { "p", "stray.txt", ".", ".." }, ["/r/p/hotstrings"] = { "b.toml", "a.toml", "sub" } },
		attrs = { ["/r/"] = DIR, ["/r/p"] = DIR, ["/r/stray.txt"] = FILE, ["/r/p/hotstrings"] = DIR,
			["/r/p/hotstrings/a.toml"] = FILE, ["/r/p/hotstrings/b.toml"] = FILE, ["/r/p/hotstrings/sub"] = DIR,
			["/r/."] = DIR, ["/r/.."] = DIR },
		files = { ["/r/p/manifest.toml"] = { '[extension]\nname = "Pack"\n', "ok" } },
	}
end

--- Scanner collaborators over in-memory packs: id -> { manifest, stems }.
function M.memory(packs)
	local io_fns = {}
	io_fns.list_dirs = function(root)
		local out = {}
		for _, p in ipairs(packs) do if p.root == root then out[#out + 1] = root .. "/" .. p.id end end
		return out
	end
	io_fns.list_files = function(dir)
		local out = {}
		for _, p in ipairs(packs) do
			if dir == p.root .. "/" .. p.id .. "/hotstrings" then
				for _, stem in ipairs(p.stems) do out[#out + 1] = dir .. "/" .. stem .. ".toml" end
			end
		end
		return out
	end
	io_fns.read_file = function(path)
		for _, p in ipairs(packs) do
			if path == p.root .. "/" .. p.id .. "/manifest.toml" then return p.manifest end
		end
	end
	return io_fns
end

--- The manifest text that binds `stem` to `category`, whole or by sections.
local function binding(stem, category, sections)
	local text = string.format('[extension.hotstring_bindings.%s]\ncategory = "%s"\n'
		.. 'feature_section = "hotstrings.%s"\nsource = "common"\n', stem, category, category)
	if sections then text = text .. 'sections = ["' .. table.concat(sections, '", "') .. '"]\n' end
	return text
end

--- Three packs binding one whole category and two section sources of another.
M.BOUND = {
	{ root = "/r", id = "whole", stems = { "rolls", "extra" }, manifest = binding("rolls", "rolls") },
	{ root = "/r", id = "parts", stems = { "magic" }, manifest = binding("magic", "magickey", { "one", "two" }) },
	{ root = "/r", id = "other", stems = { "more" }, manifest = binding("more", "magickey", { "three" }) },
}

return M
