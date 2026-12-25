--- tests/unit/core/fs/test_engine_source_directory.lua

--- ==============================================================================
--- MODULE: Module Construction Directory
--- DESCRIPTION:
--- module_source_directory reads the working directory from hs.fs.currentDir
--- where Hammerspoon offers it, else from lfs.currentdir, and answers nil for
--- anything but an absolute path. Both providers are modelled here.
--- ==============================================================================

local helpers = require("tests.helpers")
local Directory = require("core.fs.engine.module_source_directory")

--- Captures with `hs` as the global and `lfs` as the require result.
--- @param native any The hs global.
--- @param lfs any Module value, or a function used as the lfs preload.
local function capture(native, lfs)
	local saved_hs, saved_loaded, saved_preload = rawget(_G, "hs"), package.loaded.lfs, package.preload.lfs
	rawset(_G, "hs", native)
	package.loaded.lfs = nil
	package.preload.lfs = type(lfs) == "function" and lfs or function() return lfs end
	local ok, result = pcall(Directory.capture)
	rawset(_G, "hs", saved_hs)
	package.loaded.lfs, package.preload.lfs = saved_loaded, saved_preload
	helpers.assert_true(ok, tostring(result))
	return result
end

local function answering(value) return function() return value end end
local function raising() error("modelled refusal") end

local LFS = { currentdir = answering("/from/lfs") }

helpers.describe("module construction directory: Hammerspoon (engine-source-directory)", function()
	helpers.it("answers the absolute directory of hs.fs.currentDir", function()
		helpers.assert_eq(capture({ fs = { currentDir = answering("/from/hs") } }, LFS), "/from/hs")
	end)

	helpers.it("answers nil, without falling back, for a refused or relative directory", function()
		for label, current in pairs({ relative = answering("dir"), empty = answering(""), nothing = answering(nil),
			number = answering(5), table = answering({}), raised = raising }) do
			helpers.assert_nil(capture({ fs = { currentDir = current } }, LFS), label)
		end
		helpers.assert_nil(capture({ fs = { currentDir = function() error("/not/a/directory", 0) end } }, LFS),
			"an error text that looks like a path")
	end)

	helpers.it("answers nil for an hs whose fs cannot be read as declared", function()
		local hostile = setmetatable({}, { __index = raising })
		helpers.assert_nil(capture(hostile, LFS), "hs.fs raises")
		helpers.assert_nil(capture({ fs = 5 }, LFS), "hs.fs is not a table")
		helpers.assert_nil(capture({ fs = hostile }, LFS), "currentDir raises")
		helpers.assert_nil(capture({ fs = { currentDir = "/text" } }, LFS), "currentDir is not a function")
		helpers.assert_nil(capture(setmetatable({}, { __index = function() error({}) end }), LFS))
	end)

	helpers.it("does not fall back after a refusal that carries no error value", function()
		local function silent() error() end
		helpers.assert_nil(capture(setmetatable({}, { __index = silent }), LFS), "hs.fs raises nil")
		helpers.assert_nil(capture({ fs = setmetatable({}, { __index = silent }) }, LFS), "currentDir raises nil")
	end)

	helpers.it("falls back to lfs only when Hammerspoon offers no directory", function()
		for label, native in pairs({ ["no fs"] = {}, ["no currentDir"] = { fs = {} }, ["hs is not a table"] = 5 }) do
			helpers.assert_eq(capture(native, LFS), "/from/lfs", label)
		end
		helpers.assert_eq(capture(nil, LFS), "/from/lfs")
	end)
end)

helpers.describe("module construction directory: lfs (engine-source-directory)", function()
	helpers.it("answers nil for a refused or relative directory", function()
		for label, currentdir in pairs({ relative = answering("dir"), nothing = answering(nil),
			number = answering(5), raised = raising }) do
			helpers.assert_nil(capture(nil, { currentdir = currentdir }), label)
		end
		helpers.assert_nil(capture(nil, { currentdir = function() error("/not/a/directory", 0) end }))
	end)

	helpers.it("answers nil for a provider that is absent or incomplete", function()
		helpers.assert_nil(capture(nil, {}), "no currentdir")
		helpers.assert_nil(capture(nil, { currentdir = "/text" }), "not a function")
		helpers.assert_nil(capture(nil, { currentdir = setmetatable({}, { __call = answering("/from/object") }) }),
			"a callable object is not the native function")
		helpers.assert_nil(capture(nil, true), "not a table")
		helpers.assert_nil(capture(nil, setmetatable({}, { __index = LFS })), "an inherited currentdir")
		helpers.assert_nil(capture(nil, function() error(LFS) end), "a refused require")
	end)
end)
