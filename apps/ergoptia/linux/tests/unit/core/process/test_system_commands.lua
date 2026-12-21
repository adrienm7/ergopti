--- tests/unit/core/process/test_system_commands.lua

--- ==============================================================================
--- MODULE: Trusted System Command Resolver Tests
--- DESCRIPTION:
--- A user's PATH or remap must never change what the Linux daemon runs: every
--- program resolves in root-owned system folders or the Nix store, checked on
--- its resolved path, once, and a missing one is a logged error, never a bare
--- name (decision-absolute-command-paths).
--- ==============================================================================

local helpers = require("tests.helpers")

local FILE, DIR = "file", "directory"
-- The real logger and the harness's resolver, restored when the module ends.
local REAL_LOGGER = package.loaded["core.logger.engine.shim"]
local HARNESS_RESOLVER = package.loaded["core.process.engine.system_commands"]

--- Loads the resolver over an in-memory file system.
--- @param tree table path → { type, uid, mode, target }
--- @param path_env string|nil PATH value.
--- @return table SystemCommands, table errors
local function load(tree, path_env)
	local errors = {}
	package.loaded["core.logger.engine.shim"] = setmetatable({
		error = function(_, message, ...) errors[#errors + 1] = string.format(message, ...) end,
	}, { __index = function() return function() end end })
	-- The real module, by its file: the harness preloads a double under its name.
	local SystemCommands = assert(loadfile(helpers.driver_root and (helpers.driver_root() .. "/core/process/engine/system_commands.lua")
		or "core/process/engine/system_commands.lua"))()
	SystemCommands._reset()
	local stats = 0
	SystemCommands.init({
		realpath = function(path)
			local seen = 0
			while tree[path] and tree[path].target do
				path = tree[path].target
				seen = seen + 1
				if seen > 8 then return nil end
			end
			return tree[path] and path or nil
		end,
		stat = function(path)
			stats = stats + 1
			local node = tree[path]
			return node and { type = node.type, uid = node.uid, mode = node.mode } or nil
		end,
		getenv = function(name) if name == "PATH" then return path_env end end,
	})
	return SystemCommands, errors, function() return stats end
end

--- A root-owned folder and executable at /usr/bin.
local function system_tree()
	return {
		["/usr/bin"] = { type = DIR, uid = 0, mode = 493 },
		["/usr/bin/xdotool"] = { type = FILE, uid = 0, mode = 493 },
		["/home/u/.local/bin"] = { type = DIR, uid = 1000, mode = 493 },
		["/home/u/.local/bin/ls"] = { type = FILE, uid = 1000, mode = 493 },
	}
end

helpers.describe("trusted system command resolver (linux-system-commands)", function()
	helpers.it("resolves a program in a root-owned system folder", function()
		local SystemCommands = load(system_tree(), "/home/u/.local/bin:/usr/bin")
		helpers.assert_eq(SystemCommands.path("xdotool"), "/usr/bin/xdotool")
	end)

	helpers.it("never reads a user PATH entry, even one that holds the program", function()
		local SystemCommands, errors = load(system_tree(), "/home/u/.local/bin:/usr/bin")
		helpers.assert_eq(SystemCommands.has("ls"), false)
		helpers.assert_contains(tostring(helpers.assert_throws(function() SystemCommands.path("ls") end)), "no trusted ls")
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "'ls' has no trusted copy")
	end)

	helpers.it("refuses a group- or other-writable program and a user-owned one", function()
		local tree = system_tree()
		tree["/usr/bin/grep"] = { type = FILE, uid = 0, mode = 511 }
		tree["/usr/bin/sed"] = { type = FILE, uid = 1000, mode = 493 }
		local SystemCommands = load(tree)
		local path, reason = SystemCommands.resolve("grep")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "group/other-writable")
		helpers.assert_eq((SystemCommands.resolve("sed")), nil)
	end)

	helpers.it("refuses a trusted name that links outside the trusted folders", function()
		local tree = system_tree()
		tree["/usr/bin/find"] = { type = FILE, target = "/home/u/.local/bin/ls" }
		local SystemCommands = load(tree)
		local path, reason = SystemCommands.resolve("find")
		helpers.assert_eq(path, nil)
		helpers.assert_contains(reason, "outside the trusted folders")
	end)

	helpers.it("refuses a folder a user can write", function()
		local tree = system_tree()
		tree["/usr/bin"].mode = 511
		local SystemCommands = load(tree)
		helpers.assert_eq((SystemCommands.resolve("xdotool")), nil)
	end)

	helpers.it("follows NixOS links into the store and trusts the wrapper's store folders", function()
		local store = "/nix/store/abc-coreutils/bin"
		local tree = {
			["/run/current-system/sw/bin/ls"] = { type = FILE, target = store .. "/ls" },
			[store] = { type = DIR, uid = 0, mode = 365 },
			[store .. "/ls"] = { type = FILE, uid = 0, mode = 365 },
			["/nix/store/def-xclip/bin"] = { type = DIR, uid = 0, mode = 365 },
			["/nix/store/def-xclip/bin/xclip"] = { type = FILE, uid = 0, mode = 365 },
		}
		local SystemCommands = load(tree, "/home/u/bin:/nix/store/def-xclip/bin")
		helpers.assert_eq(SystemCommands.path("ls"), store .. "/ls")
		helpers.assert_eq(SystemCommands.path("xclip"), "/nix/store/def-xclip/bin/xclip")
	end)

	helpers.it("looks each name up once", function()
		local SystemCommands, _, stats = load(system_tree())
		SystemCommands.path("xdotool")
		local after_first = stats()
		SystemCommands.path("xdotool")
		helpers.assert_eq(stats(), after_first)
	end)

	helpers.it("refuses an invalid name, a second init and a lookup before init", function()
		local SystemCommands = load(system_tree())
		helpers.assert_throws(function() SystemCommands.resolve("../ls") end)
		helpers.assert_contains(tostring(helpers.assert_throws(function() SystemCommands.init({}) end)), "called twice")
		SystemCommands._reset()
		helpers.assert_contains(tostring(helpers.assert_throws(function() SystemCommands.resolve("ls") end)), "before init()")
	end)
end)

package.loaded["core.logger.engine.shim"] = REAL_LOGGER
package.loaded["core.process.engine.system_commands"] = HARNESS_RESOLVER
