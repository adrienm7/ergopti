--- tests/unit/core/fs/engine/bounds/test_paths_loaded_module.lua

--- ==============================================================================
--- MODULE: Path Resolution From The Loaded Module
--- DESCRIPTION:
--- The same resolver as a driver loads it, from its own file: the levels it
--- climbs without a limit, its fallback to its own folder, and every path built
--- in the shared tree.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.engine.paths"
local OWN_FOLDER = assert(package.searchpath(MODULE, package.path)):match("^(.*)/[^/]+$")

--- Loads the resolver over a disk holding only the named folders.
--- @param folders table Paths that exist, as folders.
--- @param scenario function Receives the resolver, the probed paths and the log levels.
local function over(folders, scenario)
	helpers.with_stub_scope({ MODULE, "core.logger.engine.logger" }, function()
		local probed, levels, present = {}, {}, {}
		for _, folder in ipairs(folders) do present[folder] = { mode = "directory" } end
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "warn" }) do
			logger[level] = function(tag) levels[#levels + 1] = tag .. " " .. level end
		end
		package.loaded["core.logger.engine.logger"] = logger
		_G.hs = { configdir = "/cfg/a", fs = { attributes = function(path)
			probed[#probed + 1] = path
			return present[path]
		end } }
		package.loaded[MODULE] = nil
		scenario(require(MODULE), probed, levels)
	end)
end

helpers.describe("path resolution from the loaded module", function()
	helpers.it("climbs eight levels when no limit is given", function()
		over({}, function(Paths, probed, levels)
			helpers.assert_nil(Paths.find_upward("/1/2/3/4/5/6/7/8/9", "x"))
			helpers.assert_eq({ #probed, probed[1], probed[8] }, { 8, "/1/2/3/4/5/6/7/8/9/x", "/1/2/x" })
			helpers.assert_eq(levels, { "paths debug" })
			helpers.assert_nil(Paths.find_upward(nil, "x", 1))
			helpers.assert_eq({ #probed, probed[9] }, { 9, "/x" })
		end)
	end)

	helpers.it("retries from its own folder, says so, and warns when nothing is found", function()
		over({ OWN_FOLDER .. "/here" }, function(Paths, probed, levels)
			helpers.assert_eq(Paths.find_from_configdir("here", 1), OWN_FOLDER .. "/here")
			helpers.assert_eq(probed, { "/cfg/a/here", OWN_FOLDER .. "/here" })
			helpers.assert_eq(levels, { "paths debug", "paths debug", "paths debug" })
			helpers.assert_nil(Paths.find_from_configdir("gone", 1))
			helpers.assert_eq(levels[#levels], "paths warn")
		end)
		over({ "/x" }, function(Paths, probed)
			_G.hs.configdir = nil
			helpers.assert_eq(Paths.find_from_configdir("x", 1), "/x")
			helpers.assert_eq(probed, { "/x" })
		end)
	end)

	helpers.it("builds every shared path on the one shared folder", function()
		over({ "/cfg/_shared" }, function(Paths)
			for request, expected in pairs({ ["a/b.json"] = "/cfg/_shared/a/b.json", [""] = "/cfg/_shared" }) do
				helpers.assert_eq(Paths.shared(request), expected)
			end
			helpers.assert_eq(Paths.shared(), "/cfg/_shared")
			helpers.assert_eq({ Paths.shared_llm_path("m.json"), Paths.shared_llm_path(""), Paths.shared_llm_path() },
				{ "/cfg/_shared/ai/data/m.json", "/cfg/_shared/ai/data", "/cfg/_shared/ai/data" })
		end)
	end)
end)

return true
