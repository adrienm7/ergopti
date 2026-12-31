--- tests/unit/core/fs/adapters/legacy_folder_migration/test_legacy_folder_migration_marker_and_stop.lua

--- ==============================================================================
--- MODULE: macOS Legacy Folder Migration Marker, Report and Boot Stop
--- DESCRIPTION:
--- After the folders moved, a user needs three exact things: the marker file that
--- says where the configuration went, a log line for each outcome, and a
--- blocking message when a move was refused. These cases fix the exact text, the
--- staging of the marker, the home folder checks and the message shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("core.fs.adapters.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local HOME = "/Users/u"
local SUPPORT = HOME .. "/" .. AppDirs.macos.support_relative
local CONFIG = HOME .. "/" .. AppDirs.config.macos_relative
local MARKER = SUPPORT .. "/" .. AppDirs.migration.macos_config_moved_marker
local STAGE = MARKER .. ".migration-stage"
local BACKUP = SUPPORT .. "/" .. AppDirs.migration.backup_folder
local PATHS_FILE = HOME .. "/" .. AppDirs.config.macos_paths_file

-- The configuration sources in plan order: the newest name's first.
local SOURCES = Migration.config_sources()
local NEWEST = AppDirs.migration.former_macos[1]
local OLD_SUPPORT = HOME .. "/" .. AppDirs.macos.support_relative:gsub("[^/]+$", NEWEST)

--- Memory ports whose file contents and marker effects are observable.
--- @param tree table Existing entries.
--- @param files table Path -> text.
--- @return table ports
--- @return table effects Marker-side calls, in order.
local function memory(tree, files)
	local ports, effects = Contract.memory_ports(tree), {}
	local exists = ports.exists
	ports.exists = function(path) return files[path] ~= nil or exists(path) end
	ports.read = function(path) return files[path] end
	ports.write = function(path, text)
		effects[#effects + 1] = "write " .. path
		files[path] = text
		return true
	end
	ports.replace = function(from, to)
		effects[#effects + 1] = "replace " .. from .. " " .. to
		files[to], files[from] = files[from], nil
		return true
	end
	ports.remove = function(path)
		effects[#effects + 1] = "remove " .. path
		files[path] = nil
		return true
	end
	return ports, effects
end

--- A logger recording level, module name and the formatted message.
local function recorder()
	local lines = {}
	local function at(level)
		return function(module, format, ...) lines[#lines + 1] = { level, module, format:format(...) } end
	end
	return { info = at("info"), warn = at("warn") }, lines
end

--- Counts the recorded lines of one level naming `path`.
local function count(lines, level, path)
	local total = 0
	for _, line in ipairs(lines) do
		if line[1] == level and line[3]:find(path, 1, true) then total = total + 1 end
	end
	return total
end

--- Runs `body` with one os.getenv answer for HOME.
local function with_home(value, body)
	local saved = os.getenv
	os.getenv = function(name) assert(name == "HOME", "only HOME is read here: " .. tostring(name)); return value end
	local ok, err = xpcall(body, debug.traceback)
	os.getenv = saved
	if not ok then error(err, 0) end
end

helpers.describe("legacy folder migration marker", function()
	helpers.it("is staged beside its name, then renamed over it", function()
		local files = {}
		local source = HOME .. "/" .. SOURCES[1]
		local ports, effects = memory({ source .. "/config.toml" }, files)
		local logger, lines = recorder()
		local report = Migration.run(logger, { home = HOME, ports = ports })
		helpers.assert_eq(effects, { "remove " .. STAGE, "write " .. STAGE, "replace " .. STAGE .. " " .. MARKER },
			"a stale stage goes first, and no other file is touched")
		helpers.assert_eq(files, { [MARKER] = "The configuration folder moved to " .. CONFIG .. "\n" })
		helpers.assert_eq(report.marker, MARKER)
		helpers.assert_nil(report.marker_refused)
		helpers.assert_eq(count(lines, "info", MARKER), 1, "the written marker is logged once")
		helpers.assert_eq(count(lines, "warn", ""), 0, "nothing to warn about")
		for _, line in ipairs(lines) do helpers.assert_eq(line[2], "legacy_folder_migration") end
	end)

	helpers.it("names the backup when the default folder was already taken", function()
		local files = {}
		local source = HOME .. "/" .. SOURCES[1]
		-- paths.toml also moves, and is reported before any backup: it must not be
		-- taken for the configuration folder.
		local ports = memory({ source .. "/config.toml", CONFIG .. "/config.toml", OLD_SUPPORT .. "/karabiner/k.json" },
			files)
		local report = Migration.run(recorder(), { home = HOME, ports = ports })
		helpers.assert_eq(#report.moved, 1, "the unrelated entry moved")
		helpers.assert_eq(files[MARKER], "The configuration folder was kept as the backup " .. BACKUP .. "/" .. SOURCES[1]
			.. " because " .. CONFIG .. " already holds a configuration, which is the one in use.\n")
	end)

	helpers.it("names the folder in use when an older one also went to the backup", function()
		local files = {}
		local ports = memory({ HOME .. "/" .. SOURCES[1] .. "/new.toml", HOME .. "/" .. SOURCES[3] .. "/old.toml" }, files)
		local report = Migration.run(recorder(), { home = HOME, ports = ports })
		helpers.assert_eq(#report.moved + #report.backed_up, 2)
		helpers.assert_eq(files[MARKER], "The configuration folder moved to " .. CONFIG .. "\n")
	end)

	helpers.it("is never rewritten once it exists", function()
		local files = { [MARKER] = "an earlier move" }
		local ports, effects = memory({ HOME .. "/" .. SOURCES[1] .. "/config.toml" }, files)
		local logger, lines = recorder()
		local report = Migration.run(logger, { home = HOME, ports = ports })
		helpers.assert_eq(#report.moved, 1)
		helpers.assert_eq(files[MARKER], "an earlier move")
		helpers.assert_eq(effects, {})
		helpers.assert_nil(report.marker)
		helpers.assert_eq(count(lines, "info", MARKER) + count(lines, "warn", ""), 0, "and nothing is said about it")
	end)

	helpers.it("removes its stage and warns when it cannot be written or renamed", function()
		for _, refused in ipairs({ "write", "replace" }) do
			local files = {}
			local ports, effects = memory({ HOME .. "/" .. SOURCES[1] .. "/config.toml" }, files)
			local real = ports[refused]
			ports[refused] = function(...)
				if refused == "write" then real(...) else effects[#effects + 1] = "replace refused" end
				return false
			end
			local logger, lines = recorder()
			local report = Migration.run(logger, { home = HOME, ports = ports })
			helpers.assert_nil(report.marker, refused)
			helpers.assert_eq(report.marker_refused, MARKER, refused)
			helpers.assert_eq(effects[#effects], "remove " .. STAGE, "the stage does not stay: " .. refused)
			helpers.assert_eq(files, {}, refused)
			helpers.assert_eq(count(lines, "warn", MARKER), 1, refused)
			helpers.assert_eq(count(lines, "info", MARKER), 0, refused)
			helpers.assert_eq(#report.failures, 0, "a missing marker does not stop the boot")
		end
	end)
end)

helpers.describe("legacy folder migration home and report", function()
	helpers.it("does nothing without an absolute home folder", function()
		local logger, lines = recorder()
		for _, home in ipairs({ "relative/home", "", 42 }) do
			helpers.assert_nil(Migration.run(logger, { home = home, ports = memory({}, {}) }))
		end
		for _, home in ipairs({ "relative", false }) do
			with_home(home or nil, function() helpers.assert_nil(Migration.run(logger)) end)
		end
		helpers.assert_eq(lines, {})
	end)

	helpers.it("reads HOME and ignores its trailing separators", function()
		local files = {}
		local ports = memory({ HOME .. "/" .. SOURCES[1] .. "/config.toml" }, files)
		with_home(HOME .. "//", function()
			local report = Migration.run(recorder(), { ports = ports })
			helpers.assert_eq(report.moved, { { from = HOME .. "/" .. SOURCES[1], to = CONFIG } })
			helpers.assert_eq(report.marker, MARKER)
		end)
	end)

	helpers.it("says nothing about a custom folder when no old folder is there", function()
		local files = { [PATHS_FILE] = 'ConfigDirPath = "/Volumes/Data/mine"\n' }
		local logger, lines = recorder()
		local report = Migration.run(logger, { home = HOME, ports = memory({}, files) })
		helpers.assert_eq(report.config_skipped, "custom")
		helpers.assert_eq(lines, {})
	end)

	helpers.it("decides with an exact boolean and reason", function()
		local function decide(files)
			return table.pack(Migration.config_decision(HOME, memory({}, files)))
		end
		helpers.assert_eq(decide({}), { true, n = 1 })
		helpers.assert_eq(decide({ [PATHS_FILE] = "" }), { true, n = 1 })
		helpers.assert_eq(decide({ [PATHS_FILE] = 'ConfigDirPath = "/mine"\n' }), { false, "custom", n = 2 })
		local unreadable = memory({}, { [PATHS_FILE] = "" })
		unreadable.read = function() return nil end
		helpers.assert_eq(table.pack(Migration.config_decision(HOME, unreadable)), { false, "unreadable", n = 2 })
	end)

	helpers.it("returns the support root beside the plan", function()
		local plan, support = Migration.plan(HOME, false)
		helpers.assert_eq(support, SUPPORT)
		helpers.assert_eq(#plan, 3 * #AppDirs.migration.former_macos, "one merge per folder kind and former name")
	end)

	helpers.it("refuses a layout whose folder does not end with the application folder", function()
		local saved = AppDirs.macos.support_relative
		-- Cutting the name off such a folder would aim the moves at a foreign one.
		AppDirs.macos.support_relative = "Library/Application Support/Other" .. AppDirs.macos.folder_name
		local ok, err = pcall(Migration.config_sources)
		AppDirs.macos.support_relative = saved
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "must end with the application folder")
	end)
end)

helpers.describe("legacy folder migration boot stop", function()
	--- Runs stop_on_failure over a recorded i18n and dialog.
	local function stop(report, show)
		local events = {}
		local I18N, LOCALE = "core.i18n.engine.i18n", "core.i18n.engine.locale"
		local saved_dialog = hs.dialog
		local result
		local ok, err = xpcall(function()
			helpers.with_fresh_modules({ I18N, LOCALE }, function()
				package.loaded[LOCALE] = { set_locale = function(code) events[#events + 1] = "locale " .. code end }
				package.loaded[I18N] = {
					set_locale_injector = function(inject) events[#events + 1] = "injector"; inject("fr") end,
					init = function() events[#events + 1] = "init" end,
					get = function(key) return "<" .. key .. ">" end,
					format = function(key, ...) return key .. "|" .. table.concat({ ... }, "|") end,
				}
				hs.dialog = { blockAlert = function(...) events[#events + 1] = { ... } end }
				result = Migration.stop_on_failure(report, show and function(...) events[#events + 1] = { "show", ... } end)
			end)
		end, debug.traceback)
		hs.dialog = saved_dialog
		if not ok then error(err, 0) end
		return result, events
	end

	helpers.it("blocks on the first failure in the user's language", function()
		local failures = {
			{ from = "/a", to = "/b", reason = "rename_failed", detail = "busy" },
			{ from = "/c", to = "/d", reason = "rename_failed" },
		}
		local stopped, events = stop({ failures = failures })
		helpers.assert_eq(stopped, true)
		helpers.assert_eq(events, { "injector", "locale fr", "init",
			{ "<launcher.fatal.title>", "startup.folder_migration_failed|/a|/b|busy", "<common.ok>" } },
			"the locale is resolved before any text, and one native dialog is shown")
	end)

	helpers.it("names the reason when the system gave no detail, through the given window", function()
		local stopped, events = stop({ failures = { { from = "/a", to = "/b", reason = "parent_unavailable" } } }, true)
		helpers.assert_eq(stopped, true)
		helpers.assert_eq(events[#events],
			{ "show", "<launcher.fatal.title>", "startup.folder_migration_failed|/a|/b|parent_unavailable" })
		helpers.assert_eq(#events, 4, "the native dialog is not shown as well")
	end)

	helpers.it("lets the boot continue without a failure", function()
		for _, report in ipairs({ false, {}, { failures = {} } }) do
			local stopped, events = stop(report or nil)
			helpers.assert_eq(stopped, false)
			helpers.assert_eq(events, {})
		end
	end)
end)

return true
