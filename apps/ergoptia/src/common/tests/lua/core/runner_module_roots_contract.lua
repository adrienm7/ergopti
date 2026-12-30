--- common/tests/lua/core/runner_module_roots_contract.lua

--- ==============================================================================
--- MODULE: Runner Module Roots Contract
--- DESCRIPTION:
--- Pins tests.lua.core.runner_module_roots on the running suite: a mounted module
--- comes from its package under the name of its place in the app, a file in front
--- of package.path wins, and a replaced io.open changes nothing.
--- ==============================================================================

local M = {}

local Native = require("luv")
local Paths = require("core.text.engine.repo_paths")
local RunnerRoots = require("tests.lua.core.runner_module_roots")

-- Mounted in the shared tree by the actions package, without a dependency.
local MODULE = "shortcuts.engine.brightness_actions_data"
local PACKAGES = "/" .. Paths.ids.packages .. "/"
local PLACE = Paths.ids["ergoptia.shared"] .. "/" .. MODULE:gsub("%.", "/") .. ".lua"

--- Loads the module afresh, then gives the cached one back.
--- @param body function Receives the module and the package file it came from.
local function with_fresh_load(body)
	local cached = package.loaded[MODULE]
	package.loaded[MODULE], RunnerRoots.served[MODULE] = nil, nil
	local ok, failure = pcall(function()
		local loaded = require(MODULE)
		body(loaded, RunnerRoots.served[MODULE])
	end)
	package.loaded[MODULE] = cached
	if not ok then error(failure, 0) end
end

--- The loader require() would run for the module, past package.preload.
--- @return function loader
local function loader_of_module()
	local searchers = package.searchers or package.loaders
	for index = 2, #searchers do
		local loader = searchers[index](MODULE)
		if type(loader) == "function" then return loader end
	end
	error("no searcher finds " .. MODULE)
end

--- Whether a text ends with another.
local function ends_with(text, tail)
	return text:sub(-#tail) == tail
end

--- Runs the contract with one driver's helpers.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	helpers.describe("modules loaded from their packages", function()
		helpers.it("(module-roots) reads the package's file, not the copy in the app", function()
			with_fresh_load(function(loaded, file)
				helpers.assert_eq(type(loaded), "table")
				helpers.assert_true(tostring(file):find(PACKAGES, 1, true) ~= nil, tostring(file))
			end)
		end)

		helpers.it("(module-roots) names the module by its place in the app", function()
			local source = debug.getinfo(loader_of_module(), "S").source
			helpers.assert_true(ends_with(source, PLACE), source)
		end)

		helpers.it("(module-roots) yields to a double in front of package.path", function()
			local root = assert(Native.fs_mkdtemp((Native.os_tmpdir():gsub("\\", "/")) .. "/module-roots-XXXXXX"))
			local folder = root
			for part in ("shortcuts/engine"):gmatch("[^/]+") do
				folder = folder .. "/" .. part
				assert(Native.fs_mkdir(folder, 448))
			end
			local handle = assert(io.open(folder .. "/brightness_actions_data.lua", "wb"))
			assert(handle:write("return 'double'\n"))
			assert(handle:close())
			local path = package.path
			package.path = root .. "/?.lua;" .. path
			local ok, failure = pcall(with_fresh_load, function(loaded, file)
				helpers.assert_eq(loaded, "double")
				helpers.assert_eq(file, nil)
			end)
			package.path = path
			if not ok then error(failure, 0) end
		end)

		helpers.it("(module-roots) does not see a replaced io.open", function()
			local open_file = io.open
			io.open = function() error("a module load reads through the native loader") end
			local ok, failure = pcall(with_fresh_load, function(loaded) helpers.assert_eq(type(loaded), "table") end)
			io.open = open_file
			if not ok then error(failure, 0) end
		end)
	end)
end

return M
