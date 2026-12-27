--- tests/support/metrics/category_world.lua

--- ==============================================================================
--- MODULE: App Category File World
--- DESCRIPTION:
--- A scratch config folder and a recording logger around the app category file,
--- with the plain file reads and writes its tests compare bytes with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Store = require("metrics.engine.apps.category_store")

local M = {}

M.LOG_TAG = "keystats.app_category_file"

function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

function M.write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Runs a body over a scratch config folder and a recording logger.
--- @param body function Receives a world { file, path, dir, logs, move }.
function M.with_world(body)
	local root = os.tmpname()
	os.remove(root)
	local world = { dir = root .. "/a", logs = {} }
	assert(os.execute("mkdir -p '" .. root .. "/a' '" .. root .. "/b'"))
	world.path = world.dir .. "/" .. Store.FILE_NAME
	world.other = root .. "/b/" .. Store.FILE_NAME
	local recorder = setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end })
	local names = { "settings.engine.paths", "core.logger.engine.shim", "metrics.engine.apps.category_file" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	-- The folder of each successive question, so a case can move it mid-save.
	world.folders = {}
	package.loaded[names[1]] = { config = function(rel)
		return (table.remove(world.folders, 1) or world.dir) .. "/" .. rel
	end }
	world.folder_b = root .. "/b"
	package.loaded[names[2]] = recorder
	package.loaded[names[3]] = nil
	local ok, err = xpcall(function()
		world.file = require(names[3])
		body(world)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(err, 0) end
end

--- The log lines of one level, each filed under the module's own tag.
function M.logged(world, level)
	local found = {}
	for _, entry in ipairs(world.logs) do
		if entry.level == level then
			helpers.assert_eq(entry.tag, M.LOG_TAG)
			found[#found + 1] = entry.text
		end
	end
	return found
end

--- Replaces one field of a module for the duration of a call.
function M.with_field(object, key, value, body)
	local original = object[key]
	object[key] = value
	local results = { pcall(body, original) }
	object[key] = original
	if not results[1] then error(results[2], 0) end
	return results[2], results[3], results[4]
end

M.ORIGINAL = '{"Other":{"type":"Work","score":2}}'

--- Loads the stored file and adds one application to the model.
function M.edit(world)
	M.write(world.path, M.ORIGINAL)
	local model, _, source = world.file.load()
	assert(Store.set(model, "Firefox", "Browsers", 1))
	return model, source
end

--- Runs a body with another luv answer.
function M.with_luv(fake, body)
	local previous = package.loaded.luv
	package.loaded.luv = fake
	local results = { pcall(body) }
	package.loaded.luv = previous
	if not results[1] then error(results[2], 0) end
	return results[2], results[3], results[4]
end

--- A luv whose stat of the store is rewritten by `alter(call, stat)`.
function M.stat_luv(world, alter)
	local uv, calls = require("luv"), 0
	return setmetatable({ fs_stat = function(target)
		local stat = uv.fs_stat(target)
		if target ~= world.path then return stat end
		calls = calls + 1
		return alter(calls, stat)
	end }, { __index = uv })
end

return M
