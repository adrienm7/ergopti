--- tests/unit/core/fs/adapters/test_legacy_folder_followed_paths.lua

--- ==============================================================================
--- MODULE: Legacy Folder Followed Paths (macOS)
--- DESCRIPTION:
--- A paths.toml key may name a folder the user chose inside a former support or
--- cache folder, or that former folder itself. The merge moves it, so the key
--- must name where it went, or the folder must come back when paths.toml cannot
--- be rewritten. Runs the macOS migration over an in-memory home whose rename
--- needs an existing parent.
--- ==============================================================================

local helpers = require("tests.helpers")
local MemoryTree = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("core.fs.adapters.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local HOME = "/Users/u"
local NEWEST = AppDirs.migration.former_macos[1]
local function former(relative) return relative:sub(1, #relative - #AppDirs.macos.folder_name) .. NEWEST end

local SUPPORT, OLD_SUPPORT = HOME .. "/" .. AppDirs.macos.support_relative, HOME .. "/" .. former(AppDirs.macos.support_relative)
local CACHE, OLD_CACHE = HOME .. "/" .. AppDirs.macos.cache_relative, HOME .. "/" .. former(AppDirs.macos.cache_relative)
local PATHS = SUPPORT .. "/paths.toml"
local LOGGER = { info = function() end, warn = function() end }

--- Runs the migration of a home holding `tree` and one paths.toml text.
--- `refuse_replace` refuses the publication of its new text.
local function run(tree, text, refuse_replace)
	local files = { [PATHS] = text }
	tree[#tree + 1] = PATHS
	local ports = MemoryTree.memory_ports(tree)
	local exists, rename = ports.exists, ports.rename
	ports.exists = function(path) return files[path] ~= nil or exists(path) end
	ports.rename = function(from, to)
		if files[from] then files[to], files[from] = files[from], nil; return true end
		if not exists((to:match("^(.*)/"))) then return nil, "ENOENT" end
		return rename(from, to)
	end
	ports.read = function(path) return files[path] end
	ports.write = function(path, content) files[path] = content; return true end
	ports.replace = function(from, to)
		if refuse_replace then return false end
		files[to], files[from] = files[from], nil
		return true
	end
	ports.remove = function(path) local had = files[path] ~= nil; files[path] = nil; return had end
	return Migration.run(LOGGER, { home = HOME, ports = ports }), files[PATHS], ports
end

helpers.describe("macOS legacy folder migration: followed paths", function()
	helpers.it("follows a key naming a former folder itself (legacy-folder-followed-whole)", function()
		for _, case in ipairs({ { OLD_SUPPORT, SUPPORT }, { OLD_CACHE, CACHE },
			{ "~/" .. former(AppDirs.macos.support_relative) .. "/", SUPPORT .. "/" } }) do
			for _, key in ipairs({ AppDirs.config.override_key, AppDirs.override_key }) do
				local report, text = run({ OLD_SUPPORT .. "/", OLD_SUPPORT .. "/a", OLD_CACHE .. "/", OLD_CACHE .. "/b" },
					key .. ' = "' .. case[1] .. '"\n')
				helpers.assert_eq({ report.paths_file, text }, { "rewritten", key .. ' = "' .. case[2] .. '"\n' })
				helpers.assert_eq(report.failures, {})
			end
		end
	end)

	helpers.it("follows both keys of one file", function()
		local first, second = AppDirs.config.override_key, AppDirs.override_key
		local _, text = run({ OLD_SUPPORT .. "/", OLD_SUPPORT .. "/a", OLD_CACHE .. "/", OLD_CACHE .. "/b" },
			first .. ' = "' .. OLD_SUPPORT .. '"\n' .. second .. ' = "' .. OLD_CACHE .. '"\n')
		helpers.assert_eq(text, first .. ' = "' .. SUPPORT .. '"\n' .. second .. ' = "' .. CACHE .. '"\n')
	end)

	helpers.it("follows a folder chosen inside one, the backup included (legacy-folder-followed-inside)", function()
		local key = AppDirs.override_key
		local _, text = run({ OLD_SUPPORT .. "/", OLD_SUPPORT .. "/mine/deep/a" }, key .. ' = "' .. OLD_SUPPORT .. '/mine/deep"\n')
		helpers.assert_eq(text, key .. ' = "' .. SUPPORT .. '/mine/deep"\n')
		_, text = run({ OLD_SUPPORT .. "/", OLD_SUPPORT .. "/mine/a", SUPPORT .. "/mine/b" },
			key .. ' = "' .. OLD_SUPPORT .. '/mine"\n')
		helpers.assert_eq(text, key .. ' = "' .. SUPPORT .. "/" .. AppDirs.migration.backup_folder .. "/"
			.. former(AppDirs.macos.support_relative) .. '/mine"\n')
	end)

	helpers.it("moves the chosen folder back when paths.toml keeps its text (legacy-folder-followed-refused)", function()
		local before = AppDirs.config.override_key .. ' = "' .. OLD_SUPPORT .. '/mine"\n'
			.. AppDirs.override_key .. ' = "' .. OLD_SUPPORT .. '/mine/logs"\n'
		local report, text, ports = run({ OLD_SUPPORT .. "/", OLD_SUPPORT .. "/mine/", OLD_SUPPORT .. "/mine/logs/a" }, before, true)
		helpers.assert_eq({ report.paths_file, text }, { "write_refused", before })
		helpers.assert_eq(report.restored, { { from = SUPPORT .. "/mine", to = OLD_SUPPORT .. "/mine" } })
		helpers.assert_eq({ ports.exists(OLD_SUPPORT .. "/mine/logs/a"), report.failures }, { true, {} })
	end)

	helpers.it("keeps a key naming the previous configuration folder, which stays", function()
		local text = AppDirs.config.override_key .. ' = "' .. OLD_SUPPORT .. "/" .. AppDirs.migration.macos_previous_config_entry .. '"\n'
		local report, after = run({ OLD_SUPPORT .. "/", OLD_SUPPORT .. "/config/a", OLD_SUPPORT .. "/other" }, text)
		helpers.assert_eq({ report.paths_file, after }, { "unchanged", text })
	end)
end)
