--- tests/unit/core/fs/engine/bounds/test_paths_resolution.lua

--- ==============================================================================
--- MODULE: Path Resolution
--- DESCRIPTION:
--- The exact candidates the upward walk probes, how far it climbs, the
--- script-relative fallback, and the paths built inside the shared tree.
---
--- WHY: every shared resource (locales, models, timings) is reached through this
--- module. A walk that stops one level early only fails on a packaged app or a
--- ~/.hammerspoon link, never on a developer checkout.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs one scenario with a fresh resolver over a modelled disk.
--- @param world table { configdir, script = chunk path, disk = { path = attributes } }.
--- @param scenario function Receives Paths and the observations.
local function with_paths(world, scenario)
	local seen = { probed = {}, logs = {} }
	local previous_hs = rawget(_G, "hs")
	local ran, failure = xpcall(helpers.with_fresh_modules, debug.traceback,
		{ "core.fs.engine.paths", "core.logger.engine.logger" }, function()
			-- Read before the disk is replaced: the module runs under the chunk name
			-- the scenario installs it at.
			local source = assert(helpers.read_module_source("core.fs.engine.paths"))
			local logger = helpers.make_logger_stub()
			for _, level in ipairs({ "debug", "warn" }) do
				logger[level] = function(tag, format, ...)
					seen.logs[#seen.logs + 1] = tag .. " " .. level
					seen.text = string.format(format, ...)
				end
			end
			package.loaded["core.logger.engine.logger"] = logger
			_G.hs = { configdir = world.configdir, fs = { attributes = function(path)
				seen.probed[#seen.probed + 1] = path
				local entry = (world.disk or {})[path]
				if type(entry) == "function" then return entry() end
				return entry
			end } }
			scenario(assert(load(source, world.script or "@/app/engine/paths.lua"))(), seen)
		end)
	_G.hs = previous_hs
	if not ran then error(failure, 0) end
end

local DIRECTORY, FILE = { mode = "directory" }, { mode = "file" }





-- ==============================
-- ==============================
-- ======= 1/ Upward Walk =======
-- ==============================
-- ==============================

helpers.describe("upward path walk", function()
	helpers.it("probes every level up to the disk root, nearest first", function()
		with_paths({}, function(Paths, seen)
			helpers.assert_nil(Paths.find_upward("/a/b//", "x/y"))
			helpers.assert_eq(seen.probed, { "/a/b/x/y", "/a/x/y", "/x/y" })
			helpers.assert_eq(seen.logs, { "paths debug" })
		end)
	end)

	for _, case in ipairs({ { nil, 8 }, { 1, 1 }, { 3, 3 }, { 9, 9 }, { 0, 0 } }) do
		helpers.it("climbs " .. case[2] .. " levels for a limit of " .. tostring(case[1]), function()
			with_paths({}, function(Paths, seen)
				helpers.assert_nil(Paths.find_upward("/1/2/3/4/5/6/7/8/9/10", "x", case[1]))
				helpers.assert_eq(#seen.probed, case[2])
				helpers.assert_eq(seen.probed[1], case[2] > 0 and "/1/2/3/4/5/6/7/8/9/10/x" or nil)
			end)
		end)
	end

	helpers.it("returns the nearest match and stops there", function()
		with_paths({ disk = { ["/a/x"] = FILE, ["/x"] = DIRECTORY } }, function(Paths, seen)
			helpers.assert_eq(Paths.find_upward("/a/b", "x"), "/a/x")
			helpers.assert_eq(seen.probed, { "/a/b/x", "/a/x" })
			helpers.assert_eq(seen.logs, { "paths debug" })
			helpers.assert_eq(Paths.find_upward("/a/b", "x", 8, "directory"), "/x")
			helpers.assert_eq(Paths.find_upward("/a/b", "x", 8, "file"), "/a/x")
			helpers.assert_nil(Paths.find_upward("/a/b", "x", 2, "directory"))
		end)
	end)

	helpers.it("climbs past a probe that raises or answers no attributes", function()
		with_paths({ disk = {
			["/a/b/c/x"] = function() error({ mode = "file" }) end,
			["/a/b/x"] = function() return "file" end,
			["/a/x"] = FILE,
		} }, function(Paths)
			helpers.assert_eq(Paths.find_upward("/a/b/c", "x"), "/a/x")
		end)
	end)

	helpers.it("starts at the disk root without a base", function()
		with_paths({ disk = { ["/x"] = FILE } }, function(Paths, seen)
			helpers.assert_eq(Paths.find_upward(nil, "x"), "/x")
			helpers.assert_eq(seen.probed, { "/x" })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Script Fallback ========
-- ===================================
-- ===================================

helpers.describe("path walk from the configuration folder", function()
	helpers.it("prefers the configuration folder", function()
		with_paths({ configdir = "/cfg", disk = { ["/cfg/x"] = FILE, ["/app/engine/x"] = FILE } }, function(Paths, seen)
			helpers.assert_eq(Paths.find_from_configdir("x"), "/cfg/x")
			helpers.assert_eq(seen.probed, { "/cfg/x" })
		end)
	end)

	helpers.it("falls back to this module's own folder with the same limits", function()
		with_paths({ configdir = "/c/f/g", disk = {
			["/c/f/g/x"] = FILE, ["/app/engine/x"] = FILE, ["/app/x"] = DIRECTORY,
		} }, function(Paths, seen)
			helpers.assert_eq(Paths.find_from_configdir("x", 2, "directory"), "/app/x")
			helpers.assert_eq(seen.probed, { "/c/f/g/x", "/c/f/x", "/app/engine/x", "/app/x" })
			helpers.assert_eq(seen.logs, { "paths debug", "paths debug", "paths debug" })
			helpers.assert_nil(Paths.find_from_configdir("x", 1, "directory"))
			helpers.assert_eq(seen.logs[#seen.logs], "paths warn", "an unreachable resource is reported")
			helpers.assert_contains(seen.text, "'x'")
		end)
	end)

	helpers.it("works without a configuration folder", function()
		with_paths({ disk = { ["/app/x"] = FILE } }, function(Paths, seen)
			helpers.assert_eq(Paths.find_from_configdir("x"), "/app/x")
			helpers.assert_eq(seen.probed, { "/x", "/app/engine/x", "/app/x" })
		end)
	end)

	helpers.it("skips the fallback when its own folder is unknown", function()
		with_paths({ configdir = "/cfg", script = "=embedded" }, function(Paths, seen)
			helpers.assert_nil(Paths.find_from_configdir("x"))
			helpers.assert_eq(seen.probed, { "/cfg/x", "/x" })
			helpers.assert_eq(seen.logs, { "paths debug", "paths warn" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Shared Tree ========
-- ===============================
-- ===============================

helpers.describe("shared tree paths", function()
	helpers.it("joins every form of request to one resolved root", function()
		with_paths({ configdir = "/src/macos", disk = { ["/src/_shared"] = DIRECTORY } }, function(Paths, seen)
			for _, case in ipairs({
				{ Paths.shared("a/b.json"), "/src/_shared/a/b.json" },
				{ Paths.shared(""), "/src/_shared" }, { Paths.shared(), "/src/_shared" },
				{ Paths.shared_root(), "/src/_shared" },
				{ Paths.shared_llm_path("models.json"), "/src/_shared/ai/data/models.json" },
				{ Paths.shared_llm_path(""), "/src/_shared/ai/data" }, { Paths.shared_llm_path(), "/src/_shared/ai/data" },
			}) do helpers.assert_eq(case[1], case[2]) end
			helpers.assert_eq(seen.probed, { "/src/macos/_shared", "/src/_shared" }, "the root is resolved once")
		end)
	end)

	helpers.it("answers nil for every request when the tree is unreachable", function()
		with_paths({ configdir = "/src/macos", disk = { ["/src/_shared"] = FILE } }, function(Paths)
			helpers.assert_nil(Paths.shared_root())
			helpers.assert_nil(Paths.shared("a"))
			helpers.assert_nil(Paths.shared())
			helpers.assert_nil(Paths.shared_llm_path("models.json"))
			helpers.assert_nil(Paths.shared_llm_path())
		end)
	end)
end)

return true
