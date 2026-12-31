--- tests/unit/core/lifecycle/engine/test_dev_source_process.lua

--- ==============================================================================
--- MODULE: Developer Source Mode Of This Process
--- DESCRIPTION:
--- Pins how the running process recognises itself: the driver folder it derives
--- from its own source, the one reading of the launcher's root it keeps, and the
--- bundle paths it refuses to derive an application from.
---
--- FEATURES & RATIONALE:
--- 1. A process that misreads its own folder refuses every developer launcher, or
---    admits a clone it does not run from.
--- 2. A launcher path derived from a foreign bundle would be executed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local MODULE = "core.lifecycle.engine.dev_source"
local APP = Identifiers.app.name
local SUFFIX = "/Contents/Frameworks/" .. Identifiers.app.engine_bundle

--- Runs a case over a fresh module whose environment answers `root`.
--- @param root string|nil Value of the launcher's developer root.
--- @param callback function Receives (dev_source, reads).
local function with_process(root, callback)
	helpers.with_fresh_modules({ MODULE }, function()
		local dev_source = require(MODULE)
		local reads, original = {}, os.getenv
		os.getenv = function(name)
			reads[#reads + 1] = name
			return root
		end
		local ok, err = xpcall(callback, debug.traceback, dev_source, reads)
		os.getenv = original
		if not ok then error(err, 0) end
	end)
end

--- The clone this very driver runs from.
local function this_clone(dev_source)
	local driver = helpers.driver_root():gsub("/$", "")
	helpers.assert_eq(driver:sub(-#dev_source.DRIVER_SUBPATH), dev_source.DRIVER_SUBPATH)
	return driver:sub(1, #driver - #dev_source.DRIVER_SUBPATH)
end

helpers.describe("developer source mode: this process", function()
	helpers.it("recognises the clone its own source is in, reading the launcher's root once", function()
		local clone = this_clone(require(MODULE))
		with_process(clone, function(dev_source, reads)
			helpers.assert_eq(dev_source.root(), clone)
			helpers.assert_eq(dev_source.is_active(), true)
			helpers.assert_eq(dev_source.root(), clone)
			helpers.assert_eq(reads, { dev_source.ENVIRONMENT })
		end)
	end)

	helpers.it("remembers that it is no developer runtime", function()
		with_process(nil, function(dev_source, reads)
			helpers.assert_nil(dev_source.root())
			helpers.assert_nil(dev_source.root())
			helpers.assert_eq(dev_source.is_active(), false)
			helpers.assert_eq(#reads, 1, "an ordinary runtime does not read the environment again")
		end)
	end)

	helpers.it("raises, each time, for a root that names another tree", function()
		with_process("/Users/other/ergopti", function(dev_source)
			for _ = 1, 2 do
				local ok, err = pcall(dev_source.root)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "/Users/other/ergopti")
			end
		end)
	end)
end)

helpers.describe("developer source mode: runtime bundles", function()
	for _, case in ipairs({
		{ "a number", 7 },
		{ "a table", {} },
		{ "a bundle of the same length elsewhere", "/Applications/" .. Identifiers.app.bundle .. ("x"):rep(#SUFFIX) },
		{ "a runtime outside an application", "/opt/" .. APP .. SUFFIX },
		{ "an application whose extension is not the last part", "/opt/" .. APP .. ".app.old" .. SUFFIX },
		{ "a folder ending in app without the dot", "/opt/" .. APP .. "app" .. SUFFIX },
	}) do
		helpers.it("derives no path from " .. case[1], function()
			with_process(nil, function(dev_source)
				helpers.assert_nil(dev_source.launcher_executable(case[2]))
				helpers.assert_nil(dev_source.payload_driver_dir(case[2]))
			end)
		end)
	end

	helpers.it("names the module no payload can hold", function()
		with_process(nil, function(dev_source)
			local function never() error("nothing may be loaded without a payload") end
			helpers.assert_eq(dev_source.payload_searcher(nil, never, never)("socket.core"),
				"\n\tno developer app payload holds socket.core (runtime bundle not recognised)")
		end)
	end)
end)

return true
