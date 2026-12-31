--- tests/unit/core/fs/adapters/test_legacy_folder_migration.lua

--- ==============================================================================
--- MODULE: Legacy Folder Migration (macOS)
--- DESCRIPTION:
--- Replays the shared migration contract, then runs the macOS plan over an
--- in-memory home, every old name taken from the generated former names
--- (products.json app.former, newest first): every entry of an old support
--- folder leaves it and the emptied folder is removed, the old default
--- configuration folders move for a user who kept the default (and nothing
--- moves for a custom path), the old logs and cache folders merge (a clash goes
--- to the backup folder, the newer old folder winning), paths.toml is
--- rewritten after a backup, a custom LogsDirPath is kept, and a refused move
--- stops the boot with a localized message. Nothing here touches a real user
--- folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("core.fs.adapters.legacy_folder_migration")
local Core = require("settings.engine.migration.legacy_folder_migration_core")
local AppDirs = require("core.fs._generated.app_dirs")
local NativePath = require("core.fs.engine.native_path")

Contract.run(helpers, helpers.shared(""))

local HOME = "/Users/u"
-- Every old name comes from the generated table (products.json app.former,
-- newest first), so a product rename replays these cases with no edit.
local FORMER = AppDirs.migration.former_macos
local NEWEST, OLDEST = FORMER[1], FORMER[#FORMER]

--- A home-relative current folder with its application folder replaced by an old name.
local function renamed(relative, name)
	return relative:sub(1, #relative - #AppDirs.macos.folder_name) .. name
end

local NEW = HOME .. "/" .. AppDirs.macos.support_relative
-- The newest old support folder.
local OLD = HOME .. "/" .. renamed(AppDirs.macos.support_relative, NEWEST)
-- The oldest old support folder and configuration folder.
local OLDEST_SUPPORT = HOME .. "/" .. renamed(AppDirs.macos.support_relative, OLDEST)
local XDG_PARENT = NativePath.dirname(AppDirs.config.macos_relative)
local OLD_CONFIG_RELATIVE = XDG_PARENT .. "/" .. OLDEST
local OLD_CONFIG = HOME .. "/" .. OLD_CONFIG_RELATIVE
-- The default configuration folder before 2026-12-01 (an old support folder's
-- config entry), and the one that replaced it.
local PREVIOUS_RELATIVE = renamed(AppDirs.macos.support_relative, NEWEST) .. "/" .. AppDirs.migration.macos_previous_config_entry
local PREVIOUS = HOME .. "/" .. PREVIOUS_RELATIVE
local CONFIG = HOME .. "/" .. AppDirs.config.macos_relative
local MARKER_NAME = AppDirs.migration.macos_config_moved_marker

--- Memory ports that also read and write file contents.
local function ports_with_files(tree, files)
	local ports, snapshot = Contract.memory_ports(tree)
	ports.read = function(path) return files[path] end
	ports.write = function(path, text) files[path] = text; return true end
	local rename = ports.rename
	ports.rename = function(from, to)
		local ok, why = rename(from, to)
		if ok then
			-- Collected first: adding keys while pairs walks a table is undefined.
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
	local exists = ports.exists
	ports.exists = function(path) return files[path] ~= nil or exists(path) end
	ports.replace = function(from, to)
		if files[from] == nil then return false end
		files[to], files[from] = files[from], nil
		return true
	end
	ports.remove = function(path) local had = files[path] ~= nil; files[path] = nil; return had end
	return ports, snapshot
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

--- Runs `body` with hs.fs bound to the real LuaFileSystem, as Hammerspoon's
--- own hs.fs is, so the native ports act on the scratch folder.
--- @param body function
local function with_real_fs(body)
	local lfs = require("lfs")
	local saved = {}
	local real = {
		attributes = lfs.attributes, symlinkAttributes = lfs.symlinkattributes, mkdir = lfs.mkdir,
		rmdir = lfs.rmdir, link = lfs.link, dir = lfs.dir,
	}
	for name, fn in pairs(real) do saved[name] = hs.fs[name]; hs.fs[name] = fn end
	local ok, err = pcall(body)
	for name, fn in pairs(saved) do hs.fs[name] = fn end
	assert(ok, err)
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("a")
	file:close()
	return text
end

helpers.describe("macOS legacy folder migration", function()
	helpers.it("moves paths.toml, the runtime and the old default configuration into the one root (legacy-folder-migration-macos)", function()
		local files = {
			[OLD .. "/paths.toml"] = 'ConfigDirPath = ""\nLogsDirPath = ""\n',
		}
		local ports, snapshot = ports_with_files({
			OLD .. "/paths.toml",
			OLD .. "/RemapRuntime/16.3.0/core.tar",
			OLD .. "/karabiner/karabiner.json",
			OLD .. "/launcher.lock",
			OLD_CONFIG .. "/hammerspoon/config.toml",
			NEW .. "/ollama-native-http/ollama",
		}, files)
		local logged = {}
		local logger = {
			info = function(_, fmt, ...) logged[#logged + 1] = fmt:format(...) end,
			warn = function(_, fmt, ...) logged[#logged + 1] = "WARN " .. fmt:format(...) end,
		}
		local report = Migration.run(logger, { home = HOME, ports = ports })
		local after = table.concat(snapshot(), " ")
		helpers.assert_true(after:find(NEW .. "/paths.toml", 1, true) ~= nil, "paths.toml moved")
		helpers.assert_true(after:find(NEW .. "/RemapRuntime/16.3.0/core.tar", 1, true) ~= nil, "runtime moved")
		helpers.assert_true(after:find(CONFIG .. "/hammerspoon/config.toml", 1, true) ~= nil,
			"the configuration folder moved to the default")
		-- The owned runtime's home is the application root's karabiner entry.
		helpers.assert_true(after:find(NEW .. "/karabiner/karabiner.json", 1, true) ~= nil,
			"the owned runtime's configuration home moves with the rest")
		helpers.assert_true(after:find(NEW .. "/launcher.lock", 1, true) ~= nil,
			"stale runtime state leaves the old support folder too")
		helpers.assert_true(after:find(OLD .. "/", 1, true) == nil, "nothing stays in the old support folder")
		helpers.assert_eq(#report.moved, 5, "paths.toml, the runtime, karabiner, the lock and the configuration")
		helpers.assert_eq(#report.backed_up, 0)
		helpers.assert_eq(report.paths_file, "unchanged", "an empty ConfigDirPath needs no rewrite")
		helpers.assert_true(#logged >= 3, "every move is logged")
	end)

	-- The previous default: an old support folder's config, which became ~/.config/<xdg folder>.
	helpers.it("moves the previous default configuration to ~/.config and leaves a marker (legacy-folder-migration-config-default)",
		function()
		for _, text in ipairs({ false, "", 'ConfigDirPath = ""\n', '# ConfigDirPath = "/custom"\n',
				'ConfigDirPath = "' .. CONFIG .. '/"\n', 'ConfigDirPath = "' .. CONFIG .. '"\n',
				'ConfigDirPath = "~/' .. AppDirs.config.macos_relative .. '"\n' }) do
			local files = { [NEW .. "/paths.toml"] = text or nil }
			local tree = { PREVIOUS .. "/hammerspoon/config.toml", PREVIOUS .. "/metrics/day.bin" }
			if text then tree[#tree + 1] = NEW .. "/paths.toml" end
			local ports, snapshot = ports_with_files(tree, files)
			local logged = {}
			local logger = {
				info = function(_, fmt, ...) logged[#logged + 1] = fmt:format(...) end,
				warn = function(_, fmt, ...) logged[#logged + 1] = "WARN " .. fmt:format(...) end,
			}
			local report = Migration.run(logger, { home = HOME, ports = ports })
			local after = " " .. table.concat(snapshot(), " ") .. " "
			local label = tostring(text)
			helpers.assert_true(after:find(" " .. CONFIG .. "/hammerspoon/config.toml ", 1, true) ~= nil,
				"the configuration is in the default configuration folder: " .. label)
			helpers.assert_true(after:find(" " .. CONFIG .. "/metrics/day.bin ", 1, true) ~= nil, "with its metrics")
			helpers.assert_true(after:find(" " .. PREVIOUS .. "/", 1, true) == nil, "the old folder is gone: " .. label)
			helpers.assert_eq(report.moved[1].from, PREVIOUS, label)
			helpers.assert_eq(#report.backed_up, 0, label)
			local marker = NEW .. "/" .. MARKER_NAME
			helpers.assert_eq(report.marker, marker, label)
			helpers.assert_true((files[marker] or ""):find(CONFIG, 1, true) ~= nil, "the marker names where it went")
			-- Idempotent: the next boot finds nothing to move and keeps the marker.
			local text_before = files[marker]
			local again = Migration.run(logger, { home = HOME, ports = ports })
			helpers.assert_eq(#again.moved + #again.backed_up + #again.kept, 0, "second run: nothing to do")
			helpers.assert_nil(again.marker, "second run writes no marker")
			helpers.assert_eq(files[marker], text_before, "the marker is kept")
		end
	end)

	helpers.it("moves the oldest default configuration to the default configuration folder too (legacy-folder-migration-config-oldest)",
		function()
		local ports, snapshot = ports_with_files({ OLD_CONFIG .. "/hammerspoon/config.toml" }, {})
		local report = Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = ports })
		helpers.assert_true(table.concat(snapshot(), " "):find(CONFIG .. "/hammerspoon/config.toml", 1, true) ~= nil,
			"it lands in the current default")
		helpers.assert_eq(#report.moved, 1)
		helpers.assert_true(report.marker ~= nil, "the marker says where any old configuration went")
	end)

	-- Maintainer constraint: a user on a custom path sees nothing.
	helpers.it("leaves everything alone for a custom configuration path (legacy-folder-migration-config-custom)",
		function()
		for _, custom in ipairs({ "/Volumes/Data/ergopti-config/", "/Volumes/Data/ergopti-config",
				-- The previous default and the oldest one, spelled as paths.toml names them: a chosen
				-- folder, not the default, so the helper treats them as custom (they are not
				-- the new default, and the user keeps the folder they named).
				PREVIOUS, PREVIOUS .. "/", "~/" .. PREVIOUS_RELATIVE,
				OLD_CONFIG .. "/", "~/" .. OLD_CONFIG_RELATIVE }) do
			local text = 'ConfigDirPath = "' .. custom .. '"\n'
			local files = { [NEW .. "/paths.toml"] = text }
			local ports, snapshot = ports_with_files({
				NEW .. "/paths.toml",
				PREVIOUS .. "/hammerspoon/config.toml",
				OLD_CONFIG .. "/hammerspoon/config.toml",
			}, files)
			local before = table.concat(snapshot(), "\n")
			local logged = {}
			local logger = {
				info = function(_, fmt, ...) logged[#logged + 1] = "INFO " .. fmt:format(...) end,
				warn = function(_, fmt, ...) logged[#logged + 1] = "WARN " .. fmt:format(...) end,
			}
			local report = Migration.run(logger, { home = HOME, ports = ports })
			helpers.assert_eq(table.concat(snapshot(), "\n"), before, "no folder or file changed: " .. custom)
			helpers.assert_eq(files[NEW .. "/paths.toml"], text, "paths.toml is untouched: " .. custom)
			helpers.assert_nil(files[NEW .. "/paths.toml" .. AppDirs.migration.backup_suffix], "no backup was needed")
			helpers.assert_eq(#report.moved + #report.backed_up + #report.kept, 0, custom)
			helpers.assert_nil(report.marker, "no marker")
			helpers.assert_eq(report.config_skipped, "custom")
			helpers.assert_true(table.concat(snapshot(), " "):find(CONFIG .. "/", 1, true) == nil,
				"no default configuration folder is created: " .. custom)
			local infos = {}
			for _, line in ipairs(logged) do
				if line:find("INFO Configuration folder migration skipped", 1, true) == 1 then infos[#infos + 1] = line end
			end
			helpers.assert_eq(#infos, 1, "skipped once, at INFO: " .. table.concat(logged, " | "))
			helpers.assert_true(infos[1]:find("custom ConfigDirPath", 1, true) ~= nil, infos[1])
		end
	end)

	helpers.it("refuses to guess when paths.toml cannot be read (legacy-folder-migration-config-unreadable)", function()
		local files = { [NEW .. "/paths.toml"] = 'ConfigDirPath = ""\n' }
		local ports, snapshot = ports_with_files({ NEW .. "/paths.toml", PREVIOUS .. "/a.toml" }, files)
		ports.read = function() return nil end
		local before = table.concat(snapshot(), "\n")
		local warned = {}
		local logger = { info = function() end, warn = function(_, fmt, ...) warned[#warned + 1] = fmt:format(...) end }
		local report = Migration.run(logger, { home = HOME, ports = ports })
		helpers.assert_eq(table.concat(snapshot(), "\n"), before, "nothing moved")
		helpers.assert_eq(report.config_skipped, "unreadable")
		helpers.assert_true(table.concat(warned, "\n"):find("Configuration folder migration skipped", 1, true) ~= nil,
			"and warned")
	end)

	helpers.it("judges a paths.toml still in the old support folder (legacy-folder-migration-config-unmoved-paths)",
		function()
		local files = { [OLD .. "/paths.toml"] = 'ConfigDirPath = "/Volumes/Data/mine/"\n' }
		local ports, snapshot = ports_with_files({ OLD .. "/paths.toml", PREVIOUS .. "/a.toml" }, files)
		local report = Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = ports })
		helpers.assert_eq(report.config_skipped, "custom", "the custom path is read before paths.toml moves")
		helpers.assert_true(table.concat(snapshot(), " "):find(PREVIOUS .. "/a.toml", 1, true) ~= nil, "the folder stays")
	end)

	helpers.it("never replaces an existing default configuration folder: the previous folder goes to the backup (legacy-folder-migration-config-taken)",
		function()
		local ports, snapshot = ports_with_files({
			PREVIOUS .. "/hammerspoon/config.toml",
			CONFIG .. "/hammerspoon/config.toml",
		}, {})
		local warned = {}
		local logger = { info = function() end, warn = function(_, fmt, ...) warned[#warned + 1] = fmt:format(...) end }
		local report = Migration.run(logger, { home = HOME, ports = ports })
		local backup = NEW .. "/" .. AppDirs.migration.backup_folder .. "/" .. PREVIOUS_RELATIVE
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_true(after:find(" " .. CONFIG .. "/hammerspoon/config.toml ", 1, true) ~= nil, "the new one stays")
		helpers.assert_true(after:find(" " .. backup .. "/hammerspoon/config.toml ", 1, true) ~= nil,
			"the previous one is kept in the backup folder")
		helpers.assert_eq(#report.backed_up, 1)
		helpers.assert_eq(#report.moved, 0)
		helpers.assert_true(#warned >= 1 and warned[1]:find(backup, 1, true) ~= nil, "logged as a warning naming it")
		helpers.assert_true(report.marker ~= nil, "the marker says where the previous folder is")
	end)

	helpers.it("reports a refused configuration move and keeps the old folder (legacy-folder-migration-macos-refused)",
		function()
		local ports, snapshot = ports_with_files({ PREVIOUS .. "/hammerspoon/config.toml" }, {})
		local rename = ports.rename
		ports.rename = function(from, to)
			if from == PREVIOUS then return nil, "Cross-device link" end
			return rename(from, to)
		end
		local warned = {}
		local logger = { info = function() end, warn = function(_, fmt, ...) warned[#warned + 1] = fmt:format(...) end }
		local report = Migration.run(logger, { home = HOME, ports = ports })
		helpers.assert_eq(#report.kept, 1)
		helpers.assert_eq(#report.failures, 1, "a refused move is a failure that stops the boot")
		helpers.assert_nil(report.marker, "no marker for a move that did not happen")
		helpers.assert_true(table.concat(snapshot(), " "):find(PREVIOUS .. "/hammerspoon/config.toml", 1, true) ~= nil,
			"the old folder is intact")
		helpers.assert_true(#warned == 1 and warned[1]:find("Cross-device link", 1, true) ~= nil, "warned with the cause")
	end)

	helpers.it("is idempotent and atomic on real folders under a temporary HOME (legacy-folder-migration-config-real)",
		function()
		local dir = scratch()
		local ok, err = pcall(with_real_fs, function()
			local home = dir .. "/home"
			local previous = home .. "/" .. PREVIOUS_RELATIVE
			local target = home .. "/" .. AppDirs.config.macos_relative
			assert(os.execute("mkdir -p -- '" .. previous .. "/hammerspoon'"))
			write(previous .. "/hammerspoon/config.toml", "KEEP")
			local logger = { info = function() end, warn = function() end }
			local report = Migration.run(logger, { home = home })
			helpers.assert_eq(read(target .. "/hammerspoon/config.toml"), "KEEP", "the file reached the default configuration folder")
			helpers.assert_eq(hs.fs.attributes(previous), nil, "the previous folder is gone")
			helpers.assert_eq(#report.moved, 1)
			local marker = home .. "/" .. AppDirs.macos.support_relative .. "/" .. MARKER_NAME
			helpers.assert_true((read(marker) or ""):find(target, 1, true) ~= nil, "the marker names the destination")
			local again = Migration.run(logger, { home = home })
			helpers.assert_eq(#again.moved + #again.backed_up + #again.kept, 0, "nothing left to move")
			helpers.assert_eq(read(target .. "/hammerspoon/config.toml"), "KEEP", "the data is untouched by the second boot")
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("creates nothing for a custom path, on real folders under a temporary HOME (legacy-folder-migration-config-custom-real)",
		function()
		local dir = scratch()
		local ok, err = pcall(with_real_fs, function()
			local home = dir .. "/home"
			local previous = home .. "/" .. PREVIOUS_RELATIVE
			local pathsfile = home .. "/" .. AppDirs.config.macos_paths_file
			assert(os.execute("mkdir -p -- '" .. previous .. "' '" .. dir .. "/mine' '" .. home .. "/" .. AppDirs.macos.support_relative .. "'"))
			write(previous .. "/keep.toml", "OLD")
			write(pathsfile, 'ConfigDirPath = "' .. dir .. '/mine/"\n')
			local logged = {}
			local logger = { info = function(_, fmt, ...) logged[#logged + 1] = fmt:format(...) end, warn = function() end }
			for _ = 1, 2 do
				Migration.run(logger, { home = home })
				helpers.assert_eq(read(previous .. "/keep.toml"), "OLD", "the old default folder is untouched")
				helpers.assert_eq(hs.fs.attributes(home .. "/.config"), nil, "no ~/.config is created")
				helpers.assert_eq(read(pathsfile), 'ConfigDirPath = "' .. dir .. '/mine/"\n', "paths.toml is untouched")
				helpers.assert_eq(hs.fs.attributes(dir .. "/mine", "mode"), "directory")
				helpers.assert_eq(#(function()
					local names = {}
					for name in hs.fs.dir(dir .. "/mine") do
						if name ~= "." and name ~= ".." then names[#names + 1] = name end
					end
					return names
				end)(), 0, "the custom folder receives no marker or copy")
			end
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("config_paths answers whether an override keeps the default folder (legacy-folder-migration-config-helper)",
		function()
		local ConfigPaths = require("settings.engine.paths")
		local default = ConfigPaths.config_override_is_default
		-- Kept default: absent, empty, the default itself with or without a trailing slash, or in the
		-- home-relative spelling dev.108 to dev.117 persisted (the reader expands it).
		for _, value in ipairs({ "", CONFIG, CONFIG .. "/", "~/" .. AppDirs.config.macos_relative }) do
			helpers.assert_true(default(value, HOME), "default: " .. value)
		end
		helpers.assert_true(default(nil, HOME), "absent key")
		-- Custom: any other folder, the previous and the oldest defaults included, a relative or
		-- malformed value (refused by the reader), and the same text below another home.
		for _, value in ipairs({ PREVIOUS, OLD_CONFIG, CONFIG .. "-other", CONFIG .. "/sub", "relative/dir",
				"~other/x", "/a\0b", 42 }) do
			helpers.assert_eq(default(value, HOME), false, "custom: " .. tostring(value))
		end
		helpers.assert_eq(default("/Users/other/" .. AppDirs.config.macos_relative, HOME), false, "another home")
	end)

	helpers.it("merges the old logs, cache and control folders, backing up what clashes (legacy-folder-migration-macos-merge)",
		function()
		local LOGS = HOME .. "/" .. AppDirs.macos.relative
		local OLD_LOGS = HOME .. "/" .. renamed(AppDirs.macos.relative, OLDEST)
		local OLD_CACHE = HOME .. "/" .. renamed(AppDirs.macos.cache_relative, OLDEST)
		local OLD_CONTROL = OLDEST_SUPPORT
		local BACKUP = NEW .. "/" .. AppDirs.migration.backup_folder
		local ports, snapshot = ports_with_files({
			OLD_LOGS .. "/",
			OLD_CACHE .. "/",
			OLD_CONTROL .. "/",
			OLD_LOGS .. "/Ergoptia_2026-11-01.log",
			OLD_LOGS .. "/" .. AppDirs.macos.launcher_log,
			LOGS .. "/" .. AppDirs.macos.launcher_log,
			OLD_CACHE .. "/metrics/day.bin",
			OLD_CONTROL .. "/control/token",
		}, {})
		local logged = {}
		local logger = {
			info = function(_, fmt, ...) logged[#logged + 1] = fmt:format(...) end,
			warn = function(_, fmt, ...) logged[#logged + 1] = "WARN " .. fmt:format(...) end,
		}
		local report = Migration.run(logger, { home = HOME, ports = ports })
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_true(after:find(LOGS .. "/Ergoptia_2026-11-01.log ", 1, true) ~= nil, "an old log moved")
		helpers.assert_true(after:find(BACKUP .. "/" .. renamed(AppDirs.macos.relative, OLDEST) .. "/"
			.. AppDirs.macos.launcher_log .. " ", 1, true) ~= nil, "the clashing launcher log went to the backup")
		helpers.assert_true(after:find(HOME .. "/" .. AppDirs.macos.cache_relative .. "/metrics/day.bin ", 1, true) ~= nil,
			"the cache merged")
		helpers.assert_true(after:find(NEW .. "/control/token ", 1, true) ~= nil, "the control folder merged")
		helpers.assert_true(after:find(OLD_LOGS, 1, true) == nil and after:find(OLD_CACHE, 1, true) == nil
			and after:find(OLD_CONTROL .. "/", 1, true) == nil, "every merged old folder is gone")
		helpers.assert_eq(#report.backed_up, 1)
		helpers.assert_eq(#report.kept, 0)
		helpers.assert_eq(#report.removed, 3)
		local warned = false
		for _, line in ipairs(logged) do
			if line:find("WARN", 1, true) == 1 and line:find(BACKUP, 1, true) then warned = true end
		end
		helpers.assert_true(warned, "the backup is logged as a warning")
	end)

	-- Decided by the agent, 2026-12-16 (coordinator): a custom LogsDirPath is the
	-- user's even when its last name is an old folder name; only an old default
	-- logs folder is rewritten.
	helpers.it("rewrites an old default LogsDirPath and keeps every custom one (legacy-folder-migration-macos-custom-logs)",
		function()
		for _, name in ipairs(FORMER) do
			local old = renamed(AppDirs.macos.relative, name)
			for _, spelling in ipairs({ HOME .. "/" .. old, "~/" .. old, HOME .. "/" .. old .. "/" }) do
				local text = 'LogsDirPath = "' .. spelling .. '"\n'
				local files = { [NEW .. "/paths.toml"] = text }
				local ports = ports_with_files({ NEW .. "/paths.toml" }, files)
				local report = Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = ports })
				helpers.assert_eq(report.paths_file, "rewritten", spelling)
				local trailing = spelling:sub(-1) == "/" and "/" or ""
				helpers.assert_eq(files[NEW .. "/paths.toml"],
					'LogsDirPath = "' .. HOME .. "/" .. AppDirs.macos.relative .. trailing .. '"\n', spelling)
			end
		end
		for _, value in ipairs({ "/Volumes/Data/Logs", "/Volumes/Data/" .. NEWEST, "/Volumes/Data/" .. OLDEST,
			"/Volumes/Data/" .. NEWEST .. "/" .. AppDirs.macos.folder_name, "~/Documents/" .. NEWEST, "" }) do
			local text = 'LogsDirPath = "' .. value .. '"\n'
			local files = { [NEW .. "/paths.toml"] = text }
			local ports, snapshot = ports_with_files({ NEW .. "/paths.toml", "/Volumes/Data/" .. NEWEST .. "/a.log" }, files)
			local report = Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = ports })
			helpers.assert_eq(report.paths_file, "unchanged", value)
			helpers.assert_eq(files[NEW .. "/paths.toml"], text, value)
			helpers.assert_true(table.concat(snapshot(), " "):find("/Volumes/Data/" .. NEWEST .. "/a.log", 1, true) ~= nil,
				"the custom folder's logs stay: " .. value)
		end
	end)

	-- Maintainer decision 2026-12-16: when two old generations hold the same
	-- name, the newer one wins and the older goes to the backup folder.
	helpers.it("moves the newer old folder first, the older clash to the backup (legacy-folder-migration-macos-newest-wins)",
		function()
		local ports, snapshot = ports_with_files({
			OLD .. "/control/token",
			OLDEST_SUPPORT .. "/control/token",
			OLDEST_SUPPORT .. "/RemapRuntime/old.tar",
		}, {})
		local report = Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = ports })
		local after = " " .. table.concat(snapshot(), " ") .. " "
		helpers.assert_true(after:find(" " .. NEW .. "/control/token ", 1, true) ~= nil, "the newer entry is current")
		helpers.assert_eq(report.moved[1].from, OLD .. "/control", "and it moved first")
		helpers.assert_true(after:find(" " .. NEW .. "/" .. AppDirs.migration.backup_folder .. "/"
			.. renamed(AppDirs.macos.support_relative, OLDEST) .. "/control/token ", 1, true) ~= nil,
			"the older clash is in the backup folder")
		helpers.assert_true(after:find(" " .. NEW .. "/RemapRuntime/old.tar ", 1, true) ~= nil, "a free older entry moves")
		helpers.assert_true(after:find(" " .. OLD .. "/", 1, true) == nil
			and after:find(" " .. OLDEST_SUPPORT .. "/", 1, true) == nil, "both old folders are gone")
		helpers.assert_eq(#report.failures, 0, "a clash is no failure")
	end)

	helpers.it("stops the boot with a localized message on a refused move only (legacy-folder-migration-macos-fail-fast)",
		function()
		helpers.assert_eq(Migration.stop_on_failure({ failures = {} }), false, "a clean report starts")
		helpers.assert_eq(Migration.stop_on_failure(nil), false, "no report (no home) starts")
		local shown = {}
		local stopped = Migration.stop_on_failure({ failures = { { from = "/a", to = "/b", reason = "rename_failed",
			detail = "busy" } } }, function(title, body) shown[#shown + 1] = { title, body } end)
		helpers.assert_true(stopped, "a failure stops the boot")
		helpers.assert_eq(#shown, 1, "one blocking message")
		helpers.assert_true(shown[1][2]:find("/a", 1, true) ~= nil and shown[1][2]:find("/b", 1, true) ~= nil
			and shown[1][2]:find("busy", 1, true) ~= nil, "it names both folders and the cause: " .. shown[1][2])
		helpers.assert_true(shown[1][2]:find("startup.folder_migration_failed", 1, true) == nil, "the key is translated")
	end)

	helpers.it("keeps a file or folder published after the check, on real folders (legacy-folder-migration-macos-race)",
		function()
		local dir = scratch()
		local ok, err = pcall(with_real_fs, function()
			assert(os.execute("mkdir -p -- '" .. dir .. "/old/sub' '" .. dir .. "/new'"))
			write(dir .. "/old/paths.toml", "LEGACY")
			write(dir .. "/old/sub/a", "OLD-A")
			local ports = Migration.native_ports()
			local rename = ports.rename
			ports.rename = function(from, to)
				-- Another writer publishes each destination between the check and the rename.
				if to == dir .. "/new/paths.toml" then write(to, "CONCURRENT-NEW") end
				if to == dir .. "/new/sub" then
					assert(os.execute("mkdir -p -- '" .. to .. "'"))
					write(to .. "/b", "NEW-B")
				end
				return rename(from, to)
			end
			local report = Core.apply({
				{ from = dir .. "/old/paths.toml", to = dir .. "/new/paths.toml", backup = dir .. "/bak/paths.toml" },
				{ from = dir .. "/old/sub", to = dir .. "/new/sub", backup = dir .. "/bak/sub" },
			}, ports)
			helpers.assert_eq(read(dir .. "/new/paths.toml"), "CONCURRENT-NEW", "the newer file survives")
			helpers.assert_eq(read(dir .. "/bak/paths.toml"), "LEGACY", "the old file went to the backup")
			helpers.assert_eq(read(dir .. "/new/sub/b"), "NEW-B", "the newer folder survives")
			helpers.assert_eq(read(dir .. "/new/sub/a"), nil, "the old folder did not replace it")
			helpers.assert_eq(read(dir .. "/bak/sub/a"), "OLD-A", "the old folder went to the backup")
			helpers.assert_eq(#report.moved, 0, "no move reported over a newer entry")
			helpers.assert_eq(#report.backed_up, 2, "both backups are reported")
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("reports a folder whose listing raises instead of aborting the boot (legacy-folder-migration-macos-list)",
		function()
		local dir = scratch()
		local ok, err = pcall(with_real_fs, function()
			local home = dir .. "/home"
			local old_logs = home .. "/" .. renamed(AppDirs.macos.relative, OLDEST)
			assert(os.execute("mkdir -p -- '" .. old_logs .. "'"))
			write(old_logs .. "/a.log", "OLD")
			local real_dir = hs.fs.dir
			-- hs.fs.dir raises on a folder it cannot open (permission, gone after the stat).
			hs.fs.dir = function(path)
				if path == old_logs then error(path .. ": Permission denied") end
				return real_dir(path)
			end
			local warned = {}
			local logger = { info = function() end,
				warn = function(_, fmt, ...) warned[#warned + 1] = fmt:format(...) end }
			local run_ok, report = pcall(Migration.run, logger, { home = home })
			helpers.assert_true(run_ok, "the refusal does not escape the migration: " .. tostring(report))
			local reasons = {}
			for _, kept in ipairs(report.kept) do reasons[#reasons + 1] = kept.from .. "=" .. kept.reason end
			helpers.assert_true(table.concat(reasons, " "):find(old_logs .. "=list_failed", 1, true) ~= nil,
				"the unlistable folder is reported: " .. table.concat(reasons, " "))
			helpers.assert_eq(read(old_logs .. "/a.log"), "OLD", "its entry stays")
			helpers.assert_true(#warned >= 1, "and warned")
		end)
		drop(dir)
		assert(ok, err)
	end)

	helpers.it("leaves a legacy logs folder linked to the current one, on real folders (legacy-folder-migration-macos-alias)",
		function()
		local dir = scratch()
		local ok, err = pcall(with_real_fs, function()
			local home = dir .. "/home"
			local logs = home .. "/" .. AppDirs.macos.relative
			local old_logs = home .. "/" .. renamed(AppDirs.macos.relative, OLDEST)
			assert(os.execute("mkdir -p -- '" .. logs .. "'"))
			write(logs .. "/active.log", "CURRENT")
			assert(os.execute("ln -s -- '" .. logs .. "' '" .. old_logs .. "'"))
			local logger = { info = function() end, warn = function() end }
			for _ = 1, 2 do
				local report = Migration.run(logger, { home = home })
				helpers.assert_eq(read(logs .. "/active.log"), "CURRENT", "the live log stays")
				helpers.assert_eq(#report.aliased, 1, "the link is recognised as the current folder")
				helpers.assert_eq(#report.backed_up + #report.kept, 0, "nothing is archived")
			end
		end)
		drop(dir)
		assert(ok, err)
	end)

	-- Maintainer decision 2026-12-14: ~/Library/Application Support never holds
	-- two application folders side by side.
	helpers.it("empties and removes the old support folder, clashes to the backup (legacy-folder-migration-macos-one-support)",
			function()
		local ports, snapshot = ports_with_files({
			OLDEST_SUPPORT .. "/karabiner/karabiner.json",
			OLDEST_SUPPORT .. "/LeaseGuardian/state",
			OLDEST_SUPPORT .. "/write-locks/a.lock",
			OLDEST_SUPPORT .. "/pty-sources/1",
			NEW .. "/write-locks/b.lock",
			NEW .. "/ollama-native-http/ollama",
		}, {})
		local report = Migration.run({ info = function() end, warn = function() end }, { home = HOME, ports = ports })
		local after = table.concat(snapshot(), " ")
		helpers.assert_true(after:find(OLDEST_SUPPORT .. "/", 1, true) == nil, "the old support folder is gone")
		helpers.assert_true(after:find(NEW .. "/karabiner/karabiner.json", 1, true) ~= nil, "karabiner moved")
		helpers.assert_true(after:find(NEW .. "/LeaseGuardian/state", 1, true) ~= nil, "guardian moved")
		helpers.assert_true(after:find(NEW .. "/write-locks/b.lock", 1, true) ~= nil, "a taken entry is never replaced")
		helpers.assert_true(after:find(NEW .. "/" .. AppDirs.migration.backup_folder .. "/"
			.. renamed(AppDirs.macos.support_relative, OLDEST) .. "/write-locks/a.lock", 1, true) ~= nil,
			"the clashing old entry goes to the backup folder, never kept as a second copy")
		helpers.assert_eq(#report.backed_up, 1)
		helpers.assert_eq(#report.kept, 0, "nothing stays in the old support folder")
	end)

	helpers.it("names the owned runtime folder apart from the application root", function()
		local KePaths = require("keyboard.adapters.karabiner.ke_paths")
		helpers.assert_true(KePaths.OWNED.ARTIFACT_HOME:find(AppDirs.macos.support_relative, 1, true) ~= nil,
			"the downloaded runtime lives in the application root")
		helpers.assert_true(KePaths.OWNED.CONFIG_HOME:find(AppDirs.owned_runtime.macos_folder_name, 1, true) ~= nil,
			"the compiled configuration home keeps the owned runtime folder")
	end)

	helpers.it("runs after the instance admission, before the folders are read (legacy-folder-migration-boot-order)", function()
		local call = "LegacyFolderMigration.stop_on_failure(LegacyFolderMigration.run(Logger))"
		local source = assert(helpers.read_driver_source(call), "init.lua runs it and stops on a failure")
		local run_at = source:find(call, 1, true)
		local admission_at = source:find("InstanceAdmission.ADMIT", 1, true)
		local breadcrumb_at = source:find('require("diagnostics.adapters.reload_breadcrumb")', 1, true)
		local paths_at = source:find('require("settings.engine.paths")', 1, true)
		helpers.assert_true(admission_at ~= nil and breadcrumb_at ~= nil and paths_at ~= nil, "init.lua anchors")
		-- A refused process must leave every folder as it found it.
		helpers.assert_true(admission_at < run_at, "after the instance admission")
		helpers.assert_true(run_at < breadcrumb_at and run_at < paths_at,
			"before the reload breadcrumb and the configuration paths")
	end)
end)
