--- tests/unit/hotstrings/engine/engine/test_engine_shared_path.lua

--- ==============================================================================
--- MODULE: How the Linux engine wrapper finds the shared library
--- DESCRIPTION:
--- Loading the wrapper from a driver tree puts that tree's shared library first
--- on the search path, once, and never when the literal loader resolves modules.
--- ==============================================================================

local helpers = require("tests.helpers")

local LITERAL_LOADER = "core.lifecycle.engine.literal_module_loader"
local DRIVER = "/opt/fixture-root/driver.d/"
local ENTRY = DRIVER .. "../_shared/?.lua"
local ELSEWHERE = "./elsewhere/?.lua"
local WRAPPER = "hotstrings.engine.engine"
-- One ordinary load: the named loads below run the same source under another
-- chunk name, which does not tell that this file runs the wrapper.
helpers.fresh_module(WRAPPER)

--- Loads the wrapper as the chunk `name`, over the search path `before`.
--- @return boolean ok
--- @return string after The search path the load left.
local function load_as(name, before, literal)
	local source = assert(helpers.read_module_source(WRAPPER))
	local chunk = assert((loadstring or load)(source, name))
	local path, loader = package.path, package.loaded[LITERAL_LOADER]
	-- The modules the wrapper requires resolve on the runner's own path.
	require("hotstrings.engine.matcher")
	require("core.logger.engine.perf_counters")
	require("hotstrings.engine.catalogue.typed_word")
	package.path, package.loaded[LITERAL_LOADER] = before, literal
	local ok, problem = pcall(chunk)
	local after = package.path
	package.path, package.loaded[LITERAL_LOADER] = path, loader
	return ok, ok and after or tostring(problem)
end

--- The same load, from inside the fixture driver tree.
local function load_from_driver(before, literal)
	local ok, after = load_as("@" .. DRIVER .. WRAPPER:gsub("%.", "/") .. ".lua", before, literal)
	helpers.assert_true(ok, after)
	return after
end

helpers.describe("the engine wrapper's shared library path (linux-engine-wrapper)", function()
	helpers.it("puts the shared library of its own tree first", function()
		helpers.assert_eq(load_from_driver(ELSEWHERE, nil), ENTRY .. ";" .. ELSEWHERE)
	end)

	helpers.it("adds it once, wherever the entry already stands", function()
		local first = ENTRY .. ";" .. ELSEWHERE
		helpers.assert_eq(load_from_driver(first, nil), first)
		local last = ELSEWHERE .. ";" .. ENTRY
		helpers.assert_eq(load_from_driver(last, nil), last)
	end)

	helpers.it("leaves the path to the literal module loader", function()
		helpers.assert_eq(load_from_driver(ELSEWHERE, {}), ELSEWHERE)
	end)

	helpers.it("changes nothing when loaded from outside a driver tree", function()
		local ok, after = load_as("=engine", ELSEWHERE, nil)
		helpers.assert_true(ok, after)
		helpers.assert_eq(after, ELSEWHERE)
	end)
end)
