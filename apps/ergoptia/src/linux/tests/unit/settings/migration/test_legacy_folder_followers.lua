--- tests/unit/settings/migration/test_legacy_folder_followers.lua

--- ==============================================================================
--- MODULE: Legacy Folder Followers
--- DESCRIPTION:
--- What names a former folder on Linux, a bootstrap setting or a clone's
--- shortcut, must name existing data after the boot. Runs the migration on real
--- folders through its native effects, with a store or a file that refuses, and
--- checks each name against the disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs.engine.app_dirs")

local NEWEST, NAME, BACKUP = AppDirs.migration.former_linux[1], AppDirs.linux.folder_name, AppDirs.migration.backup_folder
local CONFIG_KEY, LOGS_KEY = "paths.config_dir", AppDirs.linux_storage_key
local CATALOGUE = { profile_folder = "clones", window_class_prefix = "app-clone-" }

local function write(path, text)
	assert(os.execute("mkdir -p -- '" .. path:match("^(.*)/") .. "'"))
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs `body` with the root of a private home, removed afterwards.
local function with_home(body)
	local root = os.tmpname()
	os.remove(root)
	assert(os.execute("mkdir -p -- '" .. root .. "'"))
	local ok, err = pcall(body, root)
	os.execute("rm -rf -- '" .. root .. "'")
	if not ok then error(err, 0) end
end

--- A bootstrap store that refuses the `key=value` writes `refuses` names.
local function storage_of(values, refuses)
	return {
		get = function(key, default) local value = values[key]; if value == nil then return default end; return value end,
		set = function(key, value)
			if refuses(key, value) then return false end
			values[key] = value
			return true
		end }
end

--- Runs the migration of the home at `root`; `prepare` may change its ports.
local function run(root, values, refuses, prepare)
	local ports = Migration.native_ports()
	if prepare then prepare(ports) end
	return Migration.run({ ports = ports, storage = storage_of(values, refuses), cloner_catalogue = CATALOGUE,
		config_paths = {
			config_home = function() return root .. "/config" end, state_home = function() return root .. "/state" end,
			data_home = function() return root .. "/data" end, cache_home = function() return root .. "/cache" end,
			cache = function() return root .. "/cache/" .. NAME end } })
end

local function never() return false end
local function always() return true end





-- ====================================
-- ====================================
-- ======= 1/ A refused setting =======
-- ====================================
-- ====================================

helpers.describe("legacy folder followers: a refused setting", function()
	helpers.it("moves its folder back into the former folder the merge removed (legacy-folder-followers-parent)", function()
		with_home(function(root)
			local old = root .. "/config/" .. NEWEST .. "/custom"
			write(old .. "/config.toml", "mine")
			local values = { [CONFIG_KEY] = old }
			local report = run(root, values, always)
			helpers.assert_eq(values[CONFIG_KEY], old)
			helpers.assert_eq(read(old .. "/config.toml"), "mine", "the setting names the user's data")
			helpers.assert_eq({ report.restored, report.failures, report.moved, report.relocated },
				{ { { from = root .. "/config/" .. NAME .. "/custom", to = old } }, {}, {}, {} })
		end)
	end)

	--- Two settings inside one former folder; returns the report and both files.
	local function shared(refuses, check)
		with_home(function(root)
			local old, new = root .. "/config/" .. NEWEST .. "/mine", root .. "/config/" .. NAME .. "/mine"
			write(old .. "/config.toml", "mine")
			write(old .. "/logs/a.log", "log")
			local values = { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" }
			local report = run(root, values, refuses)
			helpers.assert_eq(read(values[CONFIG_KEY] .. "/config.toml"), "mine", "the configuration setting: " .. values[CONFIG_KEY])
			helpers.assert_eq(read(values[LOGS_KEY] .. "/a.log"), "log", "the logs setting: " .. values[LOGS_KEY])
			check(report, values, old, new)
		end)
	end

	helpers.it("keeps two settings of one folder together, whichever is refused (legacy-folder-followers-shared)", function()
		for name, refuses in pairs({
			both = always,
			first = function(key) return key == CONFIG_KEY end,
			second = function(key) return key == LOGS_KEY end,
		}) do
			shared(refuses, function(report, values, old, new)
				helpers.assert_eq(values, { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" }, name)
				helpers.assert_eq({ report.restored, report.relocated, report.failures }, { { { from = new, to = old } }, {}, {} }, name)
			end)
		end
	end)

	helpers.it("stops the boot when a stored setting cannot name its folder again", function()
		with_home(function(root)
			local old, new = root .. "/config/" .. NEWEST .. "/mine", root .. "/config/" .. NAME .. "/mine"
			write(old .. "/logs/a.log", "log")
			local values = { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" }
			local report = run(root, values, function(key, value) return key == LOGS_KEY or value == old end)
			helpers.assert_eq(report.failures, { { from = old, to = new, reason = "refused", detail = CONFIG_KEY } })
			helpers.assert_eq(report.relocated, { { key = CONFIG_KEY, from = old, to = new } }, "it still names the new folder")
			-- The next start moves the folder again and both settings name it.
			report = run(root, values, never)
			helpers.assert_eq({ report.failures, values }, { {}, { [CONFIG_KEY] = new, [LOGS_KEY] = new .. "/logs" } })
			helpers.assert_eq(read(new .. "/logs/a.log"), "log")
		end)
	end)

	helpers.it("keeps a stored setting on the folder that could not come back", function()
		with_home(function(root)
			local old, new = root .. "/config/" .. NEWEST .. "/mine", root .. "/config/" .. NAME .. "/mine"
			write(old .. "/logs/a.log", "log")
			local values = { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" }
			local report = run(root, values, function(key) return key == LOGS_KEY end, function(ports)
				local rename = ports.rename
				ports.rename = function(from, to) if from == new then return false, "EBUSY" end return rename(from, to) end
			end)
			helpers.assert_eq(report.failures, { { from = new, to = old, reason = "restore_failed", detail = "EBUSY" } })
			helpers.assert_eq({ values[CONFIG_KEY], report.relocated }, { new, { { key = CONFIG_KEY, from = old, to = new } } })
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 2/ The former folder itself =======
-- ===========================================
-- ===========================================

helpers.describe("legacy folder followers: the former folder itself", function()
	helpers.it("sends a setting naming it to the current folder (legacy-folder-followers-whole)", function()
		with_home(function(root)
			local old, new = root .. "/state/" .. NEWEST, root .. "/state/" .. NAME
			write(old .. "/a.log", "log")
			local values = { [LOGS_KEY] = old .. "/" }
			local report = run(root, values, never)
			helpers.assert_eq({ values[LOGS_KEY], read(new .. "/a.log"), report.failures }, { new, "log", {} })
			helpers.assert_eq(report.relocated, { { key = LOGS_KEY, from = old .. "/", to = new } })
		end)
	end)

	helpers.it("follows a data folder that only held clones", function()
		with_home(function(root)
			local old = root .. "/data/" .. NEWEST
			write(old .. "/clones/x/profile/a", "p")
			local values = { [LOGS_KEY] = old }
			run(root, values, never)
			helpers.assert_eq(values[LOGS_KEY], root .. "/data/" .. NAME)
		end)
	end)

	helpers.it("puts everything back and stops the boot when that setting is refused", function()
		with_home(function(root)
			local old, new = root .. "/config/" .. NEWEST, root .. "/config/" .. NAME
			write(old .. "/config.toml", "mine")
			write(old .. "/storage.json", "{}")
			write(old .. "/logs/a.log", "log")
			-- The logs setting is stored, then its folder leaves with the others.
			local values = { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" }
			local report = run(root, values, function(key) return key == CONFIG_KEY end)
			helpers.assert_eq(values, { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" })
			helpers.assert_eq({ read(old .. "/config.toml"), read(old .. "/storage.json"), read(old .. "/logs/a.log") },
				{ "mine", "{}", "log" })
			helpers.assert_eq(report.failures, { { from = old, to = new, reason = "refused", detail = CONFIG_KEY } })
			helpers.assert_eq({ #report.restored, report.moved, report.relocated }, { 3, {}, {} })
			report = run(root, values, never)
			helpers.assert_eq({ report.failures, values }, { {}, { [CONFIG_KEY] = new, [LOGS_KEY] = new .. "/logs" } })
		end)
	end)

	helpers.it("leaves the whole folder's setting at the new place when only an entry comes back", function()
		with_home(function(root)
			local old, new = root .. "/config/" .. NEWEST, root .. "/config/" .. NAME
			write(old .. "/config.toml", "mine")
			write(old .. "/logs/a.log", "log")
			local values = { [CONFIG_KEY] = old, [LOGS_KEY] = old .. "/logs" }
			local report = run(root, values, function(key) return key == LOGS_KEY end)
			helpers.assert_eq(values, { [CONFIG_KEY] = new, [LOGS_KEY] = old .. "/logs" })
			helpers.assert_eq({ read(new .. "/config.toml"), read(old .. "/logs/a.log"), report.failures }, { "mine", "log", {} })
		end)
	end)

	helpers.it("recreates an empty former folder its refused setting names", function()
		with_home(function(root)
			local old = root .. "/state/" .. NEWEST
			assert(os.execute("mkdir -p -- '" .. old .. "'"))
			local report = run(root, { [LOGS_KEY] = old }, always)
			helpers.assert_eq({ Migration.native_ports().exists(old), #report.failures, report.removed }, { true, 1, {} })
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ A clone's shortcut =======
-- =====================================
-- =====================================

helpers.describe("legacy folder followers: a clone's shortcut", function()
	--- One whole clone of the newest former data folder.
	local function clone(root)
		local data = root .. "/data"
		local c = { from = data .. "/" .. NEWEST .. "/clones/x", to = data .. "/" .. NAME .. "/clones/x",
			backup = data .. "/" .. NAME .. "/" .. BACKUP .. "/" .. NEWEST .. "/clones/x",
			desktop = data .. "/applications/app-clone-x.desktop" }
		c.launcher = c.from .. "/launch.sh"
		write(c.launcher, "exec 'app' '--dir=" .. c.from .. "/profile'\n")
		write(c.desktop, 'Exec="' .. c.from .. '/launch.sh"\n')
		return c
	end

	helpers.it("leaves a clone whose launcher or shortcut exists but cannot be read (legacy-folder-followers-unreadable)", function()
		for _, unreadable in ipairs({ "launcher", "desktop" }) do
			with_home(function(root)
				local c = clone(root)
				local report = run(root, {}, never, function(ports)
					local native_read = ports.read
					ports.read = function(path) if path == c[unreadable] then return nil end return native_read(path) end
				end)
				helpers.assert_eq(report.clones_kept, { { from = c.from, shortcut = c[unreadable] } }, unreadable)
				helpers.assert_eq({ report.moved, report.failures }, { {}, {} }, unreadable)
				helpers.assert_eq({ read(c.launcher), read(c.desktop) }, { "exec 'app' '--dir=" .. c.from .. "/profile'\n",
					'Exec="' .. c.from .. '/launch.sh"\n' }, "nothing was rewritten: " .. unreadable)
			end)
		end
	end)

	helpers.it("names the folder a clone is stuck in when it cannot come back (legacy-folder-followers-stuck-clone)", function()
		with_home(function(root)
			local c = clone(root)
			local report = run(root, {}, never, function(ports)
				local rename, native_write = ports.rename, ports.write
				ports.rename = function(from, to) if from == c.to then return false, "EBUSY" end return rename(from, to) end
				ports.write = function(path, text) return path ~= c.desktop and native_write(path, text) end
			end)
			helpers.assert_eq(report.failures, { { from = c.to, to = c.from, reason = "restore_failed", detail = "EBUSY" } })
			helpers.assert_eq({ report.clones_kept, report.moved }, { {}, {} }, "nothing claims it stayed at its old path")
			helpers.assert_eq(read(c.to .. "/launch.sh"), "exec 'app' '--dir=" .. c.to .. "/profile'\n",
				"its launcher names the folder it is in")
		end)
	end)

	helpers.it("fails when the backup folder of an older clone cannot be created (legacy-folder-followers-backup-parent)", function()
		with_home(function(root)
			local c = clone(root)
			write(c.to .. "/newer", "n")
			-- A file holds the name of the backup folder.
			write(root .. "/data/" .. NAME .. "/" .. BACKUP, "in the way")
			local report = run(root, {}, never)
			helpers.assert_eq(report.failures, { { from = c.from, to = c.backup, reason = "parent_unavailable" } })
			helpers.assert_eq(read(c.launcher), "exec 'app' '--dir=" .. c.from .. "/profile'\n", "the clone stays")
		end)
	end)
end)
