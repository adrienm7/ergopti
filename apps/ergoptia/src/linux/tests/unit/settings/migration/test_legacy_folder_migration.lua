--- tests/unit/settings/migration/test_legacy_folder_migration.lua

--- ==============================================================================
--- MODULE: Legacy Folder Migration (Linux)
--- DESCRIPTION:
--- Replays the shared migration contract, then runs the Linux plan over an
--- in-memory home, every old name taken from the generated former names
--- (products.json app.former, newest first): the folders of an old name merge
--- into the application folder of the same XDG base, a clashing entry goes to
--- the backup folder of that base (the newer old folder winning), a refused
--- move is a failure, a custom logs folder is kept, the cache folder is created
--- and the daemon runs it before its logger.
--- Nothing here touches a real user folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

Contract.run(helpers, helpers.driver_root() .. "/../common")

-- The oldest and the newest former folder names (products.json app.former).
local FORMER = AppDirs.migration.former_linux
local LEGACY, NEWEST = FORMER[#FORMER], FORMER[1]
local NAME = AppDirs.linux.folder_name

--- Config paths over a fixed fake home.
local fake_paths = {
	config_home = function() return "/home/u/.config" end,
	state_home = function() return "/home/u/.local/state" end,
	data_home = function() return "/home/u/.local/share" end,
	cache_home = function() return "/home/u/.cache" end,
	cache = function() return "/home/u/.cache/" .. NAME end,
}

local function read(path)
	local file = assert(io.open(path, "rb"))
	local content = assert(file:read("*a"))
	assert(file:close())
	return content
end

--- A private scratch folder for the native-port cases, removed by `drop`.
--- @return string dir
local function scratch()
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p -- '" .. dir .. "'"))
	return dir
end

local function drop(dir) os.execute("rm -rf -- '" .. dir .. "'") end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

helpers.describe("Linux legacy folder migration", function()
	helpers.it("merges each XDG base's old folder into its application folder (legacy-folder-migration-linux)", function()
		local ports, snapshot = Contract.memory_ports({
			"/home/u/.config/" .. LEGACY .. "/",
			"/home/u/.local/state/" .. LEGACY .. "/",
			"/home/u/.local/share/" .. LEGACY .. "/",
			"/home/u/.config/" .. LEGACY .. "/storage.json",
			"/home/u/.config/" .. LEGACY .. "/api_keys.json",
			"/home/u/.config/" .. NAME .. "/config.toml",
			"/home/u/.config/" .. NAME .. "/api_keys.json",
			"/home/u/.local/state/" .. LEGACY .. "/logs/a.log",
			"/home/u/.local/share/" .. LEGACY .. "/runtimes/ollama/x",
		})
		local report = Migration.run({ config_paths = fake_paths, ports = ports,
			storage = { get = function(_, default) return default end, set = function() return true end } })
		local after = table.concat(snapshot(), " ")
		helpers.assert_true(after:find("/home/u/.config/" .. NAME .. "/storage.json", 1, true) ~= nil,
			"the bootstrap storage moved beside the configuration")
		helpers.assert_true(after:find("/home/u/.config/" .. NAME .. "/" .. AppDirs.migration.backup_folder .. "/"
			.. LEGACY .. "/api_keys.json", 1, true) ~= nil, "a clashing entry goes to the backup folder")
		helpers.assert_true(after:find("/home/u/.config/" .. LEGACY, 1, true) == nil,
			"the old configuration folder is gone")
		helpers.assert_true(after:find("/home/u/.local/state/" .. NAME .. "/logs/a.log", 1, true) ~= nil,
			"the logs moved with the state folder")
		helpers.assert_true(after:find("/home/u/.local/share/" .. NAME .. "/runtimes/ollama/x", 1, true) ~= nil,
			"the managed runtime moved with the data folder")
		helpers.assert_true(after:find("/home/u/.local/state/" .. LEGACY, 1, true) == nil,
			"an emptied old folder is removed")
		helpers.assert_true(after:find("/home/u/.cache/" .. NAME .. "/", 1, true) ~= nil, "the cache folder exists")
		helpers.assert_eq(#report.moved, 3, "storage, logs and runtimes moved")
		helpers.assert_eq(#report.backed_up, 1, "one entry backed up")
		helpers.assert_eq(#report.kept, 0, "nothing left behind")
		helpers.assert_true(report.cache_ready, "cache folder reported ready")
	end)

	helpers.it("moves a v1.0.9 logs folder beside a current one, every boot (legacy-folder-migration-linux-logs-again)", function()
		-- The stable v1.0.9 still writes ~/.local/state/ergopti_plus/logs, so a
		-- field user who ran it after a newer build holds both logs folders.
		-- The old one is never merged over the new: it goes whole to the backup
		-- folder, the old state folder is removed, and a second boot finds
		-- nothing left to move.
		local ports, snapshot = Contract.memory_ports({
			"/home/u/.local/state/" .. LEGACY .. "/",
			"/home/u/.local/state/" .. LEGACY .. "/logs/2026-11-20.log",
			"/home/u/.local/state/" .. NAME .. "/logs/2026-11-25.log",
		})
		local storage = { get = function(_, default) return default end, set = function() return true end }
		local report = Migration.run({ config_paths = fake_paths, ports = ports, storage = storage })
		local after = table.concat(snapshot(), " ")
		helpers.assert_true(after:find("/home/u/.local/state/" .. NAME .. "/logs/2026-11-25.log", 1, true) ~= nil,
			"the current logs are untouched")
		helpers.assert_true(after:find("/home/u/.local/state/" .. NAME .. "/" .. AppDirs.migration.backup_folder
			.. "/" .. LEGACY .. "/logs/2026-11-20.log", 1, true) ~= nil, "the old logs are kept in the backup: " .. after)
		helpers.assert_eq(after:find("/home/u/.local/state/" .. LEGACY .. "/", 1, true), nil, "the old folder is gone")
		helpers.assert_eq(#report.backed_up, 1)
		helpers.assert_eq(#report.kept, 0)
		local again = Migration.run({ config_paths = fake_paths, ports = ports, storage = storage })
		helpers.assert_eq(#again.moved + #again.backed_up + #again.kept, 0, "a second boot has nothing to move")
	end)

	helpers.it("keeps a file published after the check, on real folders (legacy-folder-migration-linux-race)", function()
		local dir = scratch()
		local ok, err = pcall(function()
			assert(os.execute("mkdir -p -- '" .. dir .. "/old' '" .. dir .. "/new'"))
			write(dir .. "/old/storage.json", "LEGACY")
			local ports = Migration.native_ports()
			local rename = ports.rename
			ports.rename = function(from, to)
				-- Another writer publishes the destination between the check and the rename.
				if to == dir .. "/new/storage.json" then write(to, "CONCURRENT-NEW") end
				return rename(from, to)
			end
			local report = require("settings.engine.migration.legacy_folder_migration_core").apply({
				{ from_dir = dir .. "/old", to_dir = dir .. "/new", backup_dir = dir .. "/new/bak/old" } }, ports)
			helpers.assert_eq(read(dir .. "/new/storage.json"), "CONCURRENT-NEW", "the newer file survives")
			helpers.assert_eq(read(dir .. "/new/bak/old/storage.json"), "LEGACY", "the old file went to the backup")
			helpers.assert_eq(#report.moved, 0, "no move reported over the newer file")
			helpers.assert_eq(#report.backed_up, 1, "the backup is reported")
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("lists exact names and reports an unlistable folder, on real folders (legacy-folder-migration-linux-list)",
		function()
		local dir = scratch()
		local ok, err = pcall(function()
			assert(os.execute("mkdir -p -- '" .. dir .. "/old' '" .. dir .. "/new'"))
			-- A newline is a legal filename byte: line-split listing invented two names.
			write(dir .. "/old/line\nbreak", "NL")
			write(dir .. "/notdir", "FILE")
			local Core = require("settings.engine.migration.legacy_folder_migration_core")
			local ports = Migration.native_ports()
			local report = Core.apply({
				{ from_dir = dir .. "/old", to_dir = dir .. "/new", backup_dir = dir .. "/new/bak/old" },
				{ from_dir = dir .. "/notdir", to_dir = dir .. "/new", backup_dir = dir .. "/new/bak/notdir" },
			}, ports)
			helpers.assert_eq(read(dir .. "/new/line\nbreak"), "NL", "the newline-named entry moved")
			helpers.assert_eq(#report.moved, 1, "one move")
			helpers.assert_eq(#report.removed, 1, "the emptied old folder is removed")
			helpers.assert_eq(#report.kept, 1, "the unlistable source is reported")
			helpers.assert_eq(report.kept[1].reason, "list_failed", "not read as an empty folder")
			helpers.assert_eq(read(dir .. "/notdir"), "FILE", "and left untouched")
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("reports a folder the user cannot read (legacy-folder-migration-linux-permission)", function()
		local id = io.popen("id -u")
		local uid = id and id:read("*l")
		if id then id:close() end
		-- root reads any folder, so the refusal exists only for an ordinary user.
		if uid == "0" then return end
		local dir = scratch()
		local ok, err = pcall(function()
			assert(os.execute("mkdir -p -- '" .. dir .. "/old' '" .. dir .. "/new'"))
			write(dir .. "/old/storage.json", "LEGACY")
			assert(os.execute("chmod 000 -- '" .. dir .. "/old'"))
			local report = require("settings.engine.migration.legacy_folder_migration_core").apply({
				{ from_dir = dir .. "/old", to_dir = dir .. "/new", backup_dir = dir .. "/new/bak/old" } },
				Migration.native_ports())
			assert(os.execute("chmod 700 -- '" .. dir .. "/old'"))
			helpers.assert_eq(#report.kept, 1, "the refusal is reported")
			helpers.assert_eq(report.kept[1].reason, "list_failed", "not read as an empty folder")
			helpers.assert_eq(read(dir .. "/old/storage.json"), "LEGACY", "the old entry stays")
		end)
		os.execute("chmod 700 -- '" .. dir .. "/old' 2>/dev/null")
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("leaves a legacy folder linked to the current one, on real folders (legacy-folder-migration-linux-alias)",
		function()
		local dir = scratch()
		local ok, err = pcall(function()
			local base = dir .. "/config"
			assert(os.execute("mkdir -p -- '" .. base .. "/" .. NAME .. "'"))
			write(base .. "/" .. NAME .. "/config.toml", "ACTIVE")
			assert(os.execute("ln -s -- '" .. base .. "/" .. NAME .. "' '" .. base .. "/" .. LEGACY .. "'"))
			local paths = {
				config_home = function() return base end,
				state_home = function() return dir .. "/state" end,
				data_home = function() return dir .. "/data" end,
				cache_home = function() return dir .. "/cache" end,
				cache = function() return dir .. "/cache/" .. NAME end,
			}
			for _ = 1, 2 do
				local report = Migration.run({ config_paths = paths,
					storage = { get = function(_, default) return default end, set = function() return true end } })
				helpers.assert_eq(read(base .. "/" .. NAME .. "/config.toml"), "ACTIVE", "the live file stays")
				helpers.assert_eq(#report.aliased, 1, "the link is recognised as the current folder")
				helpers.assert_eq(#report.backed_up + #report.kept + #report.moved, 0, "nothing is archived")
			end
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("follows a configuration folder chosen inside the old folder (legacy-folder-migration-linux-locator)",
		function()
		local old_custom = "/home/u/.config/" .. LEGACY .. "/custom"
		local new_custom = "/home/u/.config/" .. NAME .. "/custom"
		local function storage(values, accepts)
			return {
				get = function(key, default) local value = values[key]; if value == nil then return default end; return value end,
				set = function(key, value) if not accepts then return false end; values[key] = value; return true end,
			}
		end
		local values = { ["paths.config_dir"] = old_custom, [AppDirs.linux_storage_key] = "/home/u/Documents/logs" }
		local ports, snapshot = Contract.memory_ports({ old_custom .. "/config.toml", "/home/u/.config/" .. LEGACY .. "/storage.json" })
		local report = Migration.run({ config_paths = fake_paths, ports = ports, storage = storage(values, true) })
		helpers.assert_true(table.concat(snapshot(), " "):find(new_custom .. "/config.toml", 1, true) ~= nil,
			"the chosen folder moved")
		helpers.assert_eq(values["paths.config_dir"], new_custom, "the bootstrap setting names it where it went")
		helpers.assert_eq(values[AppDirs.linux_storage_key], "/home/u/Documents/logs", "an outside folder is untouched")
		helpers.assert_eq(#report.relocated, 1, "the relocation is reported")

		values = { ["paths.config_dir"] = old_custom }
		ports, snapshot = Contract.memory_ports({ old_custom .. "/config.toml" })
		report = Migration.run({ config_paths = fake_paths, ports = ports, storage = storage(values, false) })
		helpers.assert_eq(values["paths.config_dir"], old_custom, "a refused setting keeps its value")
		helpers.assert_true(table.concat(snapshot(), " "):find(old_custom .. "/config.toml", 1, true) ~= nil,
			"and the folder moves back to the path it names")
		helpers.assert_eq(#report.restored, 1, "the move back is reported")
		local lines = {}
		Migration.log({ info = function() end, warn = function(_, fmt, ...) lines[#lines + 1] = fmt:format(...) end },
			report)
		local logged = table.concat(lines, "\n")
		helpers.assert_true(logged:find("back to " .. old_custom, 1, true) ~= nil, "the move back is warned")
		helpers.assert_true(logged:find("paths.toml", 1, true) == nil, "naming the Linux locator, not paths.toml")
	end)

	-- Decided by the agent, 2026-12-16 (coordinator): a logs setting outside the
	-- old folders is the user's even when its last name is an old folder name;
	-- the resolver uses it as it is, with no application folder inside it.
	helpers.it("keeps a custom logs folder named like an old folder (legacy-folder-migration-linux-custom-logs)",
		function()
		for _, old in ipairs(AppDirs.migration.former_linux) do
			local values = { [AppDirs.linux_storage_key] = "/data/" .. old }
			local ports, snapshot = Contract.memory_ports({ "/data/" .. old .. "/a.log" })
			local report = Migration.run({ config_paths = fake_paths, ports = ports, storage = {
				get = function(key, default) local value = values[key]; if value == nil then return default end; return value end,
				set = function() error("a custom logs folder must not be stored") end,
			} })
			helpers.assert_eq(values[AppDirs.linux_storage_key], "/data/" .. old, old)
			helpers.assert_true(table.concat(snapshot(), " "):find("/data/" .. old .. "/a.log", 1, true) ~= nil,
				"its logs stay: " .. old)
			helpers.assert_eq(#report.relocated + #report.moved, 0, old)
			helpers.assert_eq(require("settings.engine.paths").normalize_logs_dir("/data/" .. old), "/data/" .. old,
				"the resolver uses it as it is: " .. old)
		end
		helpers.assert_eq(require("settings.engine.paths").normalize_logs_dir("/data/logs"), "/data/logs/" .. NAME,
			"any other folder still gets the application folder")
	end)

	-- Maintainer decision 2026-12-16: the newer old folder wins over an older one.
	helpers.it("merges the newer old folder first, the older clash to the backup (legacy-folder-migration-linux-newest-wins)",
		function()
		local ports, snapshot = Contract.memory_ports({
			"/home/u/.config/" .. NEWEST .. "/storage.json",
			"/home/u/.config/" .. LEGACY .. "/storage.json",
			"/home/u/.config/" .. LEGACY .. "/api_keys.json",
		})
		local report = Migration.run({ config_paths = fake_paths, ports = ports,
			storage = { get = function(_, default) return default end, set = function() return true end } })
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_eq(report.moved[1].from, "/home/u/.config/" .. NEWEST .. "/storage.json", "the newer moves first")
		helpers.assert_true(after:find(" /home/u/.config/" .. NAME .. "/" .. AppDirs.migration.backup_folder .. "/"
			.. LEGACY .. "/storage.json ", 1, true) ~= nil, "the older clash is in the backup: " .. after)
		helpers.assert_true(after:find(" /home/u/.config/" .. NAME .. "/api_keys.json ", 1, true) ~= nil,
			"a free older entry moves")
		helpers.assert_eq(#report.failures, 0, "a clash is no failure")
	end)

	--- Memory ports that also hold file contents, moved with their folder.
	local function ports_with_files(tree, files)
		local ports, snapshot = Contract.memory_ports(tree)
		ports.read = function(path) return files[path] end
		ports.write = function(path, text)
			if ports.refuse_write and ports.refuse_write(path) then return false end
			files[path] = text
			return true
		end
		local rename = ports.rename
		ports.rename = function(from, to)
			local ok, why = rename(from, to)
			if ok then
				local moved = {}
				for path, text in pairs(files) do
					if path == from or path:sub(1, #from + 1) == from .. "/" then moved[path] = text end
				end
				for path, text in pairs(moved) do
					files[path] = nil
					files[to .. path:sub(#from + 1)] = text
				end
			end
			return ok, why
		end
		return ports, snapshot
	end

	local CATALOGUE = { profile_folder = "clones", window_class_prefix = "app-clone-" }
	local DATA = "/home/u/.local/share"
	local APPS = DATA .. "/applications"

	--- One clone of an old data folder: its launcher and its desktop entry.
	local function clone_files(legacy, id, files, tree)
		local root = DATA .. "/" .. legacy .. "/" .. CATALOGUE.profile_folder .. "/" .. id
		tree[#tree + 1] = root .. "/launch.sh"
		tree[#tree + 1] = root .. "/profile/state"
		tree[#tree + 1] = APPS .. "/" .. CATALOGUE.window_class_prefix .. id .. ".desktop"
		files[root .. "/launch.sh"] = "#!/bin/sh\nexec 'browser' '--user-data-dir=" .. root .. "/profile' \"$@\"\n"
		files[APPS .. "/" .. CATALOGUE.window_class_prefix .. id .. ".desktop"] =
			"[Desktop Entry]\nExec=\"/bin/sh\" \"" .. root .. "/launch.sh\" %U\n"
		return root
	end

	local STORAGE = { get = function(_, default) return default end, set = function() return true end }

	-- Maintainer decision 2026-12-17: the clones move with their shortcuts.
	helpers.it("moves App Cloner clones and points their shortcuts at them (legacy-folder-migration-linux-cloner)",
		function()
		local files, tree = {}, { DATA .. "/" .. NEWEST .. "/metrics/day.bin" }
		local old = clone_files(NEWEST, "chat", files, tree)
		local ports, snapshot = ports_with_files(tree, files)
		local report = Migration.run({ config_paths = fake_paths, ports = ports, storage = STORAGE,
			cloner_catalogue = CATALOGUE })
		local new = DATA .. "/" .. NAME .. "/" .. CATALOGUE.profile_folder .. "/chat"
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_true(after:find(" " .. new .. "/profile/state ", 1, true) ~= nil, "the profile moved: " .. after)
		helpers.assert_true(after:find(" " .. DATA .. "/" .. NEWEST .. "/", 1, true) == nil, "no old folder is left")
		helpers.assert_true(files[new .. "/launch.sh"]:find(new .. "/profile", 1, true) ~= nil, "the launcher follows")
		helpers.assert_true(files[new .. "/launch.sh"]:find(old, 1, true) == nil, "and names the old folder no more")
		local entry = files[APPS .. "/" .. CATALOGUE.window_class_prefix .. "chat.desktop"]
		helpers.assert_true(entry:find(new .. "/launch.sh", 1, true) ~= nil, "the desktop entry follows: " .. entry)
		helpers.assert_eq(#report.clones_kept, 0)
		helpers.assert_eq(#report.failures, 0)
	end)

	helpers.it("leaves a clone whose shortcut cannot be rewritten, with a localized warning (legacy-folder-migration-linux-cloner-kept)",
		function()
		local files, tree = {}, {}
		local old = clone_files(NEWEST, "mail", files, tree)
		local ports, snapshot = ports_with_files(tree, files)
		ports.refuse_write = function(path) return path:find("%.desktop$") ~= nil end
		local report = Migration.run({ config_paths = fake_paths, ports = ports, storage = STORAGE,
			cloner_catalogue = CATALOGUE })
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_true(after:find(" " .. old .. "/profile/state ", 1, true) ~= nil, "the clone stays where its shortcut points")
		helpers.assert_true(files[old .. "/launch.sh"]:find(old .. "/profile", 1, true) ~= nil, "its launcher is restored")
		helpers.assert_eq(#report.clones_kept, 1)
		helpers.assert_eq(#report.failures, 0, "a kept clone does not stop the daemon")
		local sent = {}
		Migration.notify_clones_kept(report, function(text) sent[#sent + 1] = text end)
		helpers.assert_eq(#sent, 1)
		helpers.assert_true(sent[1]:find(old, 1, true) ~= nil and sent[1]:find("apps.cloner", 1, true) == nil,
			"the warning is translated and names the clone: " .. sent[1])
	end)

	helpers.it("keeps the newer clone when two former folders hold the same one (legacy-folder-migration-linux-cloner-newest)",
		function()
		local files, tree = {}, {}
		clone_files(NEWEST, "work", files, tree)
		local older = DATA .. "/" .. LEGACY .. "/" .. CATALOGUE.profile_folder .. "/work"
		tree[#tree + 1] = older .. "/launch.sh"
		files[older .. "/launch.sh"] = "#!/bin/sh\nexec 'old'\n"
		local ports, snapshot = ports_with_files(tree, files)
		local report = Migration.run({ config_paths = fake_paths, ports = ports, storage = STORAGE,
			cloner_catalogue = CATALOGUE })
		local new = DATA .. "/" .. NAME .. "/" .. CATALOGUE.profile_folder .. "/work"
		helpers.assert_true(files[new .. "/launch.sh"]:find("user-data-dir", 1, true) ~= nil, "the newer clone wins")
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_true(after:find("/" .. AppDirs.migration.backup_folder .. "/" .. LEGACY .. "/"
			.. CATALOGUE.profile_folder .. "/work/launch.sh ", 1, true) ~= nil, "the older one is in the backup: " .. after)
		helpers.assert_eq(#report.failures, 0)
	end)

	helpers.it("names a refused move as a failure that stops the daemon (legacy-folder-migration-linux-fail-fast)",
		function()
		local ports = Contract.memory_ports({ "/home/u/.local/state/" .. NEWEST .. "/logs/a.log" })
		ports.rename = function() return nil, "Device or resource busy" end
		local report = Migration.run({ config_paths = fake_paths, ports = ports,
			storage = { get = function(_, default) return default end, set = function() return true end } })
		helpers.assert_eq(#report.failures, 1, "the refused rename is a failure")
		helpers.assert_eq(report.failures[1].from, "/home/u/.local/state/" .. NEWEST .. "/logs")
		local source = read(helpers.driver_root() .. "/ergopti_hotstrings.lua")
		helpers.assert_true(source:find("legacy_folder_report.failures", 1, true) ~= nil,
			"the daemon reads the failures before it starts")
	end)

	helpers.it("logs every move, backup and kept entry", function()
		local lines = {}
		local logger = {
			info = function(_, fmt, ...) lines[#lines + 1] = "INFO " .. fmt:format(...) end,
			warn = function(_, fmt, ...) lines[#lines + 1] = "WARN " .. fmt:format(...) end,
		}
		Migration.log(logger, {
			moved = { { from = "/a", to = "/b" } },
			backed_up = { { from = "/e", to = "/bak/e", taken = "/f" } },
			kept = { { from = "/c", to = "/d", reason = "backup_exists" } },
			removed = {},
			aliased = {},
			cache_ready = true,
		})
		helpers.assert_eq(#lines, 3)
		helpers.assert_true(lines[1]:find("^INFO Moved legacy folder entry /a to /b") ~= nil, lines[1])
		helpers.assert_true(lines[2]:find("^WARN Moved legacy folder entry /e to the backup /bak/e") ~= nil, lines[2])
		helpers.assert_true(lines[3]:find("^WARN Kept legacy folder entry /c") ~= nil, lines[3])
	end)

	helpers.it("answers for a present, absent or dangling entry, and keeps a present folder, without a process (boot-probe-no-fork)", function()
		local dir = scratch()
		write(dir .. "/file", "x")
		assert(require("luv").fs_symlink(dir .. "/nowhere", dir .. "/dangling"))
		local execute, popen, started = os.execute, io.popen, 0
		os.execute = function(...) started = started + 1; return execute(...) end
		io.popen = function(...) started = started + 1; return popen(...) end
		local ports = Migration.native_ports()
		local called, answers = pcall(function()
			return { ports.exists(dir), ports.exists(dir .. "/file"), ports.exists(dir .. "/dangling"),
				ports.exists(dir .. "/absent"), ports.exists(dir .. "/file/below"), ports.make_dir(dir) }
		end)
		local before_create = started
		local created = ports.make_dir(dir .. "/new/nested")
		os.execute, io.popen = execute, popen
		local exists = ports.exists(dir .. "/new/nested")
		drop(dir)
		assert(called, answers)
		helpers.assert_eq(answers, { true, true, true, false, false, true })
		helpers.assert_eq(before_create, 0, "every start asks this for each former folder before the first key is served")
		helpers.assert_eq({ created, exists }, { true, true }, "a missing folder is still created with its parents")
	end)

	helpers.it("runs before the logger sink and the bootstrap storage (legacy-folder-migration-boot-order)", function()
		local source = read(helpers.driver_root() .. "/ergopti_hotstrings.lua")
		local run_at = source:find("LegacyFolderMigration.run()", 1, true)
		local sink_at = source:find("LoggerSink.install(Logger)", 1, true)
		local log_at = source:find("LegacyFolderMigration.log(Logger", 1, true)
		helpers.assert_true(run_at ~= nil and sink_at ~= nil and log_at ~= nil, "the daemon runs and logs it")
		helpers.assert_true(run_at < sink_at, "the migration runs before the logger sink opens its folder")
		helpers.assert_true(sink_at < log_at, "its report is logged once the logger is ready")
		local storage_at = source:find('require("core.fs.adapters.storage")', 1, true)
		helpers.assert_true(storage_at == nil or run_at < storage_at, "and before the bootstrap storage loads")
	end)
end)
