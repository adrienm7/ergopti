--- tests/unit/settings/migration/test_legacy_folder_partial_followers.lua

--- ==============================================================================
--- MODULE: Legacy Folder Followers Of A Partly Refused Move
--- DESCRIPTION:
--- A bootstrap setting that names a former folder keeps naming it while any of
--- its entries could not leave: the new folder does not hold the user's files
--- yet. It follows on the start that moves the rest.
--- ==============================================================================

local helpers = require("tests.helpers")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local NEWEST, NAME = AppDirs.migration.former_linux[1], AppDirs.linux.folder_name
local CONFIG_KEY = "paths.config_dir"

local function write(path, text)
	assert(os.execute("mkdir -p -- '" .. path:match("^(.*)/") .. "'"))
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

--- Runs one boot of the home at `root`; `refused` names the entry that stays.
local function boot(root, values, refused)
	local ports = Migration.native_ports()
	local rename = ports.rename
	ports.rename = function(from, to)
		if refused and from:sub(-#refused) == refused then return nil, "EPERM" end
		return rename(from, to)
	end
	return Migration.run({ ports = ports, cloner_catalogue = { profile_folder = "clones", window_class_prefix = "app-clone-" },
		storage = {
			get = function(key, default) local value = values[key]; if value == nil then return default end; return value end,
			set = function(key, value) values[key] = value; return true end },
		config_paths = {
			config_home = function() return root .. "/config" end, state_home = function() return root .. "/state" end,
			data_home = function() return root .. "/data" end, cache_home = function() return root .. "/cache" end,
			cache = function() return root .. "/cache/" .. NAME end } })
end

helpers.describe("legacy folders: a partly refused move", function()
	helpers.it("keeps the setting on the former folder until its last entry left", function()
		local root = os.tmpname()
		os.remove(root)
		local former = root .. "/config/" .. NEWEST
		local ok, failure = pcall(function()
			write(former .. "/a.txt", "a")
			write(former .. "/config.toml", "mine")
			local values = { [CONFIG_KEY] = former }
			local report = boot(root, values, "/config.toml")
			helpers.assert_true(#report.failures > 0, "the refused entry is a failure")
			helpers.assert_eq(values[CONFIG_KEY], former, "the new folder lacks the user's configuration")
			boot(root, values)
			helpers.assert_eq(values[CONFIG_KEY], root .. "/config/" .. NAME)
		end)
		os.execute("rm -rf -- '" .. root .. "'")
		if not ok then error(failure, 0) end
	end)
end)
