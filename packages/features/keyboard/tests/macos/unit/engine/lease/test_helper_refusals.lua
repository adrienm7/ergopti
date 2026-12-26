--- tests/unit/keyboard/engine/lease/test_helper_refusals.lua

--- ==============================================================================
--- MODULE: Karabiner Lease Helper Refusals
--- DESCRIPTION:
--- Only the launcher that started this driver may become its lease process. The
--- resolver compares the path and the file identity the launcher exported with the
--- file the application bundle holds, and explains each refusal: no bundle, no
--- export, no canonical identity, or a file that is not the launcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text.engine.identifiers")
local DevSource = require("core.lifecycle.engine.dev_source")

local MODULE = "keyboard.adapters.karabiner.lease_helper"
local DEV_SOURCE = "core.lifecycle.engine.dev_source"
local PATH_ENV = "ERGOPTI_LAUNCHER_EXECUTABLE"
local DEVICE_ENV = "ERGOPTI_LAUNCHER_DEVICE"
local INODE_ENV = "ERGOPTI_LAUNCHER_INODE"
local APP = Identifiers.app.name
local BUNDLE = "/Applications/" .. Identifiers.app.bundle
local RESOURCES = "/Contents/Resources" .. DevSource.DRIVER_SUBPATH
local DRIVER = BUNDLE .. RESOURCES
local HELPER = BUNDLE .. "/Contents/MacOS/" .. APP
local LINK = "/Volumes/Link/" .. APP
-- The messages keep the name the application had when they were written.
local FORMER_NAME = Identifiers.macos_former.bundle:gsub("%.app$", "")

local NOT_BUNDLED = "native helper requires a bundled " .. FORMER_NAME .. " driver tree"
local NO_PATH = "running launcher did not export its exact helper path"
local NO_IDENTITY = "running launcher did not export a canonical helper file identity"
local NOT_THE_LAUNCHER =
	"ERGOPTI_LAUNCHER_EXECUTABLE is not the bundle-owned helper the running launcher identified"

--- Describes the launcher's file, changed by one difference.
local function file(difference)
	local attributes = { mode = "file", permissions = "rwxr-xr-x", dev = 16, ino = 99 }
	for name, value in pairs(difference or {}) do attributes[name] = value end
	return attributes
end

--- Builds the file system the resolver asks, from per-function answers. A plain
--- answer describes the exported and the bundled path only: no other file exists.
local function file_system(world)
	local function answer(name, path)
		local value = world[name]
		if value == "raises" then error(name .. " broke", 0) end
		if type(value) == "function" then return value(path) end
		if path ~= HELPER and path ~= world.path then return nil end
		return value
	end
	return {
		symlinkAttributes = function(path) return answer("link", path) end,
		attributes = function(path) return answer("target", path) end,
		pathToAbsolute = function(path) return answer("resolved", path) end,
	}
end

--- Swaps one function of a library while a callback runs.
local function with_function(library, name, replacement, callback)
	local original = library[name]
	library[name] = replacement
	local outcome = table.pack(pcall(callback))
	library[name] = original
	if not outcome[1] then error(outcome[2], 0) end
	return table.unpack(outcome, 2, outcome.n)
end

--- Resolves the helper of one world: a valid launcher, changed by `changes`.
--- @param changes table|nil Answers of the file system, exported variables, hs and developer source.
--- @return table results Every value `resolve` returned, with its count.
local function resolve(changes)
	local world = { link = file(), target = file(), resolved = HELPER, path = HELPER, device = "16", inode = "99",
		driver = DRIVER, dev_root = function() return nil end }
	for name, value in pairs(changes or {}) do world[name] = value end
	return helpers.with_stub_scope({ MODULE, DEV_SOURCE }, function()
		_G.hs = { fs = file_system(world), processInfo = world.process_info }
		if world.host then world.host() end
		package.loaded[DEV_SOURCE] = {
			root = world.dev_root,
			launcher_executable = world.launcher_executable,
		}
		package.loaded[MODULE] = nil
		local helper = require(MODULE)
		local exported = { [PATH_ENV] = world.path, [DEVICE_ENV] = world.device, [INODE_ENV] = world.inode }
		return with_function(os, "getenv", function(name) return exported[name] or nil end, function()
			return table.pack(helper.resolve(world.driver or nil))
		end)
	end)
end

--- Asserts that each world is refused with one explanation.
local function assert_refused(explanation, worlds)
	for index, changes in ipairs(worlds) do
		helpers.assert_eq(resolve(changes), { nil, explanation, n = 2 }, "world " .. index)
	end
end

local function assert_accepted(changes)
	local world = { path = HELPER, device = "16", inode = "99" }
	for name, value in pairs(changes) do world[name] = value end
	helpers.assert_eq(resolve(changes), {
		world.path, nil,
		{ [PATH_ENV] = world.path, [DEVICE_ENV] = world.device, [INODE_ENV] = world.inode },
		n = 3,
	})
end





-- ================================
-- ================================
-- ======= 1/ Driver Bundle =======
-- ================================
-- ================================

--- Runs the resolver as if its source file were elsewhere.
--- @param source string|nil Chunk name of the module, or nil when Lua has none.
local function resolve_from(source)
	local original = debug.getinfo
	return with_function(debug, "getinfo", function(level, what, ...)
		if level == 1 and what == "S" then return source and { source = source } or nil end
		return original(type(level) == "number" and level + 1 or level, what, ...)
	end, function() return resolve({ driver = false }) end)
end

helpers.describe("karabiner lease helper: the bundle that holds the driver", function()
	helpers.it("derives the launcher from its own source file", function()
		helpers.assert_eq(resolve_from("@" .. DRIVER .. "/keyboard/adapters/karabiner/lease_helper.lua")[1], HELPER)
	end)

	helpers.it("refuses a source file at any other place of the bundle", function()
		for _, source in ipairs({
			"@" .. DRIVER .. "/keyboard/adapters/other/lease_helper.lua",
			"@" .. DRIVER .. "/keyboard/other/karabiner/lease_helper.lua",
			"@" .. DRIVER .. "/other/adapters/karabiner/lease_helper.lua",
			"@" .. DRIVER .. "/lease_helper.lua",
			"@karabiner/lease_helper.lua",
			"@adapters/karabiner/lease_helper.lua",
			"@lease_helper.lua",
			"=stdin",
		}) do
			helpers.assert_eq(resolve_from(source), { nil, NOT_BUNDLED, n = 2 }, source)
		end
		helpers.assert_eq(resolve_from(nil), { nil, NOT_BUNDLED, n = 2 })
	end)

	helpers.it("refuses a driver tree outside an application", function()
		assert_refused(NOT_BUNDLED, {
			{ driver = 7 },
			{ driver = "/Users/dev/clone" .. DevSource.DRIVER_SUBPATH },
			{ driver = "/Applications/" .. APP .. RESOURCES },
			{ driver = DRIVER .. "/" },
			{ driver = (DRIVER:gsub("macos$", "linux")) },
		})
	end)

	helpers.it("resolves the clone of a developer application through its runtime bundle", function()
		local asked = {}
		assert_accepted({
			driver = false,
			process_info = { bundlePath = "/runtime.app" },
			dev_root = function() return "/clone" end,
			launcher_executable = function(bundle) asked[#asked + 1] = bundle return HELPER end,
		})
		helpers.assert_eq(asked, { "/runtime.app" })
	end)

	helpers.it("prefers the explicit driver tree to the developer clone", function()
		assert_accepted({ dev_root = function() return "/clone" end })
	end)

	helpers.it("explains a developer runtime it cannot place", function()
		local function nowhere(bundle)
			helpers.assert_eq(bundle, nil)
			return nil
		end
		local clone = function() return "/clone" end
		assert_refused("developer runtime is not inside an " .. FORMER_NAME .. " application bundle", {
			{ driver = false, dev_root = clone, launcher_executable = nowhere },
			{ driver = false, dev_root = clone, launcher_executable = nowhere, process_info = {} },
			{ driver = false, dev_root = clone, launcher_executable = nowhere, host = function() _G.hs = nil end },
		})
		assert_refused("developer source root refused: foreign clone",
			{ { dev_root = function() error("foreign clone", 0) end } })
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Exported Launcher =======
-- ====================================
-- ====================================

helpers.describe("karabiner lease helper: what the launcher exported", function()
	helpers.it("returns the launcher's own spelling with the identity it proved", function()
		assert_accepted({})
		assert_accepted({ path = LINK })
	end)

	helpers.it("explains a missing path", function()
		assert_refused(NO_PATH, { { path = false }, { path = "" } })
	end)

	helpers.it("explains an identity that is not a plain decimal number", function()
		local worlds = {}
		for _, text in ipairs({ false, "", "016", "00", "-1", "1.0", "0x10", "16 ", " 16", "mutated" }) do
			worlds[#worlds + 1] = { device = text }
			worlds[#worlds + 1] = { inode = text }
		end
		assert_refused(NO_IDENTITY, worlds)
	end)

	helpers.it("refuses a launcher under another name", function()
		assert_refused(NOT_THE_LAUNCHER, {
			{ path = BUNDLE .. "/Contents/MacOS/Other" },
			{ path = "/" },
			{ driver = false, dev_root = function() return "/clone" end,
				launcher_executable = function() return BUNDLE .. "/Contents/MacOS/Other" end },
		})
	end)
end)





-- =============================
-- =============================
-- ======= 3/ File Proof =======
-- =============================
-- =============================

--- Answers for the bundled helper only, so the exported path is the one that fails.
local function only_bundled(other)
	return function(path) return path == HELPER and file() or other end
end

helpers.describe("karabiner lease helper: the file behind both paths", function()
	helpers.it("refuses a file that is not the launcher's own", function()
		assert_refused(NOT_THE_LAUNCHER, {
			{ link = "raises" }, { link = false }, { link = "file" },
			{ link = file({ mode = "link" }) }, { link = file({ dev = 17 }) }, { link = file({ ino = 98 }) },
			{ path = LINK, link = only_bundled(nil) },
			{ path = LINK, link = only_bundled(file({ dev = 17 })) },
			{ path = LINK, link = only_bundled(file({ ino = 98 })) },
			{ path = LINK, link = function(path) return path == LINK and file() or nil end },
		})
	end)

	helpers.it("refuses a target that cannot be the running program", function()
		assert_refused(NOT_THE_LAUNCHER, {
			{ target = "raises" }, { target = false }, { target = "file" },
			{ target = file({ mode = "directory" }) },
			{ target = file({ permissions = 755 }) }, { target = file({ permissions = "rw-r--r--" }) },
			{ target = file({ dev = 17 }) }, { target = file({ ino = 98 }) },
		})
	end)

	helpers.it("accepts any executable permission", function()
		assert_accepted({ target = file({ permissions = "xw-------" }) })
	end)

	helpers.it("refuses a real path outside the executables of an application", function()
		assert_refused(NOT_THE_LAUNCHER, {
			{ resolved = "raises" }, { resolved = false }, { resolved = 7 },
			{ resolved = BUNDLE .. "/Contents/MacOS/Other" },
			{ resolved = "/Applications/" .. APP .. "/Contents/MacOS/" .. APP },
			{ resolved = HELPER .. "/x" },
		})
	end)

	helpers.it("refuses a host without one of the three file functions", function()
		local worlds = { { host = function() _G.hs = nil end }, { host = function() _G.hs.fs = nil end } }
		for _, name in ipairs({ "attributes", "symlinkAttributes", "pathToAbsolute" }) do
			worlds[#worlds + 1] = { host = function() _G.hs.fs[name] = nil end }
		end
		assert_refused(NOT_THE_LAUNCHER, worlds)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Identity Numbers =======
-- ===================================
-- ===================================

--- Changes the same component of every observation.
local function observed(name, value)
	return { link = file({ [name] = value }), target = file({ [name] = value }) }
end

helpers.describe("karabiner lease helper: the numbers of a file identity", function()
	helpers.it("accepts zero, a whole float and the largest exact float", function()
		for _, case in ipairs({ { 0, "0" }, { 17.0, "17" }, { 9007199254740991.0, "9007199254740991" } }) do
			local world = observed("dev", case[1])
			world.device = case[2]
			assert_accepted(world)
		end
	end)

	helpers.it("refuses a number that no longer names one file", function()
		for _, case in ipairs({
			{ 9007199254740992.0, "9007199254740992" }, { 1.75, "2" }, { "16", "16" }, { -1, "1" }, { -1.0, "1" },
		}) do
			local world = observed("ino", case[1])
			world.inode = case[2]
			assert_refused(NOT_THE_LAUNCHER, { world })
		end
	end)

	helpers.it("prints whole numbers on a Lua without integer types", function()
		with_function(math, "type", nil, function() assert_accepted({}) end)
	end)
end)
