--- tests/unit/ai/engine/api/test_common_load_effects.lua

--- ==============================================================================
--- MODULE: llm.api_common Load Effects
--- DESCRIPTION:
--- Loading reads each shared file only when it has a path, closes what it read,
--- says where the constants came from and refuses a broken diversity policy.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")

--- Loads a fresh common module over scripted paths, file reads and logger.
--- @param options table paths = rel -> path
--- @param check function fn(world, load) where load() requires the module.
local function with_common(options, check)
	helpers.with_fresh_modules({ "ai.engine.api.common", "core.fs.engine.paths", "core.fs.adapters.file_system",
		"core.logger.engine.logger" }, function()
		local world = { reads = {}, lines = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "warn" }) do
			logger[level] = function(channel, format, ...)
				world.lines[#world.lines + 1] = level .. " " .. channel .. " " .. string.format(format, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(rel) return options.paths[rel] end }
		package.loaded["core.fs.adapters.file_system"] = { read = function(path)
			world.reads[#world.reads + 1] = tostring(path)
		end }
		check(world, function() return require("ai.engine.api.common") end)
	end)
end

--- Writes a private inference file for the length of one check.
local function with_inference(text, check)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
	local ok, err = pcall(check, path)
	os.remove(path)
	if not ok then error(err, 0) end
end

helpers.describe("llm common shared files", function()
	helpers.it("reads no defaults file when it has no path", function()
		for _, paths in ipairs({ {}, { ["ai/data/defaults.json"] = "" } }) do
			with_common({ paths = paths }, function(world, load)
				load()
				helpers.assert_eq(world.reads, {})
				helpers.assert_eq(world.lines[1], "warn llm.api_common inference.json not found — using hardcoded fallback.")
			end)
		end
	end)

	helpers.it("closes the constants file and names it", function()
		with_inference("{}", function(path)
			with_common({ paths = { ["ai/data/inference.json"] = path } }, function(world, load)
				local native, handle = io.open, nil
				io.open = function(...)
					handle = native(...)
					return handle
				end
				local ok, err = pcall(load)
				io.open = native
				assert(ok, err)
				helpers.assert_eq(io.type(handle), "closed file")
				helpers.assert_eq(world.lines[1], "debug llm.api_common Loaded inference constants from " .. path .. ".")
			end)
		end)
	end)

	helpers.it("refuses to load over a diversity policy that is no number", function()
		with_inference('{ "diversity_temperature": { "max_temperature": "hot" } }', function(path)
			with_common({ paths = { ["ai/data/inference.json"] = path } }, function(_, load)
				helpers.assert_eq(pcall(load), false)
			end)
		end)
	end)
end)

return true
