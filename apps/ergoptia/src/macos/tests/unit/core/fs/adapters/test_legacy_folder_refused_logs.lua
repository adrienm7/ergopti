--- tests/unit/core/fs/adapters/test_legacy_folder_refused_logs.lua

--- ==============================================================================
--- MODULE: macOS Legacy Folder Refused Logs
--- DESCRIPTION:
--- paths.toml keeps naming the old default logs folder while anything in it
--- could not leave, and follows on the start that moves the rest.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("core.fs.adapters.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local HOME = "/Users/u"
local NEWEST = AppDirs.migration.former_macos[1]
local LOGS = HOME .. "/" .. AppDirs.macos.relative
local OLD_LOGS = LOGS:sub(1, #LOGS - #AppDirs.macos.folder_name) .. NEWEST
local PATHS = HOME .. "/" .. AppDirs.config.macos_paths_file

--- One boot over the shared memory tree; `world.refused` names what stays.
local function boot(world)
	return Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = world.ports })
end

local function build()
	local world = { files = {} }
	local files = world.files
	local ports = Contract.memory_ports({ OLD_LOGS .. "/a.log", OLD_LOGS .. "/b.log", PATHS })
	local rename, exists = ports.rename, ports.exists
	ports.rename = function(from, to)
		if from == world.refused then return nil, "EPERM" end
		return rename(from, to)
	end
	ports.exists = function(path) return files[path] ~= nil or exists(path) end
	ports.read = function(path) return files[path] end
	ports.write = function(path, text) files[path] = text; return true end
	ports.replace = function(from, to) files[to], files[from] = files[from], nil; return true end
	ports.remove = function(path) files[path] = nil; return true end
	world.ports = ports
	return world
end

helpers.describe("macOS legacy folders: a refused logs move", function()
	helpers.it("keeps the old default logs folder named until its last entry left", function()
		for _, refused in ipairs({ OLD_LOGS .. "/a.log", OLD_LOGS .. "/b.log" }) do
			local world = build()
			local text = 'LogsDirPath = "' .. OLD_LOGS .. '"\n'
			world.files[PATHS], world.refused = text, refused
			local report = boot(world)
			helpers.assert_true(#report.failures > 0, "the refused entry is a failure")
			helpers.assert_eq(world.files[PATHS], text, "paths.toml is untouched")
			world.refused = nil
			boot(world)
			helpers.assert_eq(world.files[PATHS], 'LogsDirPath = "' .. LOGS .. '"\n')
		end
	end)
end)
