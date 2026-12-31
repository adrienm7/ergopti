--- tests/unit/settings/migration/test_legacy_folder_run_mutation.lua

--- ==============================================================================
--- MODULE: Legacy Folder Migration Boot Run
--- DESCRIPTION:
--- The whole Linux run: the exact plan of the four XDG bases, the bootstrap
--- settings that follow a folder or bring it back, the daemon's refusal to
--- start on empty folders, and every message the user or the log receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local MemoryTree = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local LOG = "settings.engine.migration.legacy_folder_migration"
local FORMER = AppDirs.migration.former_linux
local NEWEST = FORMER[1]
local NAME, BACKUP = AppDirs.linux.folder_name, AppDirs.migration.backup_folder
local CONFIG_KEY, LOGS_KEY = "paths.config_dir", AppDirs.linux_storage_key
local CATALOGUE = { profile_folder = "clones", window_class_prefix = "app-clone-" }

--- The bases of a home below `root`.
local function paths_below(root)
	return {
		config_home = function() return root .. "/config" end, state_home = function() return root .. "/state" end,
		data_home = function() return root .. "/data" end, cache_home = function() return root .. "/cache" end,
		cache = function() return root .. "/cache/" .. NAME end,
		LOCATOR_STORAGE_KEYS = { CONFIG_KEY, LOGS_KEY },
	}
end

--- Runs fn with some modules replaced.
local function with_modules(modules, fn)
	local saved = {}
	for name, value in pairs(modules) do saved[name] = package.loaded[name]; package.loaded[name] = value end
	local ok, answer = pcall(fn)
	for name in pairs(modules) do package.loaded[name] = saved[name] end
	if not ok then error(answer, 0) end
	return answer
end

--- A bootstrap storage over a table; every accepted or refused set is recorded.
local function storage_of(values, refuses)
	local sets = {}
	return { sets = sets,
		get = function(key, default) local value = values[key]; if value == nil then return default end; return value end,
		set = function(key, value)
			sets[#sets + 1] = key .. "=" .. value
			if refuses then return false end
			values[key] = value
			return true
		end }
end

local function run(tree, storage, prepare)
	local ports, snapshot = MemoryTree.memory_ports(tree)
	if prepare then prepare(ports) end
	return Migration.run({ config_paths = paths_below("/h"), ports = ports, storage = storage,
		cloner_catalogue = CATALOGUE }), snapshot, ports
end

--- A translation catalogue of the given templates; any other key is refused.
--- As at boot, it knows nothing before its init, which may fail and still leave
--- the bundled texts.
local function i18n_of(templates)
	local catalogue = { started = 0 }
	function catalogue.init() catalogue.started = catalogue.started + 1; error("no locale file") end
	function catalogue.get(key)
		return catalogue.started > 0 and templates[key] or error("no text for " .. key)
	end
	return catalogue
end





-- ===========================
-- ===========================
-- ======= 1/ The plan =======
-- ===========================
-- ===========================

helpers.describe("legacy folder run: the plan", function()
	helpers.it("merges every former name of each base, clones left to their own move", function()
		local function step(base, legacy, left)
			return { from_dir = "/h/" .. base .. "/" .. legacy, to_dir = "/h/" .. base .. "/" .. NAME,
				backup_dir = "/h/" .. base .. "/" .. NAME .. "/" .. BACKUP .. "/" .. legacy, left = left }
		end
		local expected = {}
		for _, base in ipairs({ "config", "state", "data", "cache" }) do
			for _, legacy in ipairs(FORMER) do
				expected[#expected + 1] = step(base, legacy, base == "data" and { "clones" } or nil)
			end
		end
		helpers.assert_eq(Migration.plan(paths_below("/h"), CATALOGUE), expected)
	end)

	helpers.it("runs on the real home, its settings and its folders by default", function()
		local root = os.tmpname()
		os.remove(root)
		local config = root .. "/config/" .. NEWEST
		assert(os.execute("mkdir -p -- '" .. config .. "/custom'"))
		local file = assert(io.open(config .. "/custom/config.toml", "wb"))
		assert(file:write("mine"))
		assert(file:close())
		local values = { [CONFIG_KEY] = config .. "/custom" }
		local ok, err = pcall(with_modules, { ["settings.engine.paths"] = paths_below(root),
			["core.fs.adapters.storage"] = storage_of(values) }, function()
			local report = Migration.run()
			local moved = root .. "/config/" .. NAME .. "/custom"
			helpers.assert_eq(report.moved, { { from = config .. "/custom", to = moved } })
			helpers.assert_eq(report.removed, { config })
			helpers.assert_eq(report.relocated, { { key = CONFIG_KEY, from = config .. "/custom", to = moved } })
			helpers.assert_eq({ report.failures, report.kept, report.cache_ready }, { {}, {}, true })
			helpers.assert_eq(values[CONFIG_KEY], moved)
			local kept = assert(io.open(moved .. "/config.toml", "rb"))
			local text = kept:read("*a")
			kept:close()
			helpers.assert_eq(text, "mine")
			helpers.assert_eq(require("luv").fs_stat(root .. "/cache/" .. NAME).type, "directory")
		end)
		os.execute("rm -rf -- '" .. root .. "'")
		assert(ok, err)
	end)

	helpers.it("reports a cache folder it could not create, without a failure", function()
		local report = run({ "/h/cache/" }, storage_of({}), function(ports) ports.make_dir = function() return false end end)
		helpers.assert_eq({ report.cache_ready, report.failures }, { false, {} })
		local report_ready, _, ports = run({ "/h/cache/" }, storage_of({}))
		helpers.assert_eq({ report_ready.cache_ready, ports.exists("/h/cache/" .. NAME) }, { true, true })
	end)

	helpers.it("moves the clones of the data folder with the rest", function()
		local from = "/h/data/" .. NEWEST .. "/clones/x"
		local report, snapshot = run({ from .. "/profile/", "/h/data/" .. NEWEST .. "/db" }, storage_of({}))
		helpers.assert_eq(report.moved, {
			{ from = "/h/data/" .. NEWEST .. "/db", to = "/h/data/" .. NAME .. "/db" },
			{ from = from, to = "/h/data/" .. NAME .. "/clones/x" } })
		helpers.assert_eq(report.clones_kept, {})
		for _, path in ipairs(snapshot()) do
			helpers.assert_eq(path:find("/" .. NEWEST .. "/", 1, true), nil, path)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Bootstrap settings =======
-- =====================================
-- =====================================

helpers.describe("legacy folder run: the bootstrap settings", function()
	local OLD, NEW = "/h/config/" .. NEWEST .. "/custom", "/h/config/" .. NAME .. "/custom"
	local OLD_LOGS, NEW_LOGS = "/h/state/" .. NEWEST .. "/logs", "/h/state/" .. NAME .. "/logs"

	helpers.it("follows both settings where their folders went, the backup included", function()
		local values = { [CONFIG_KEY] = OLD .. "/deep/", [LOGS_KEY] = OLD_LOGS }
		local report = run({ OLD .. "/deep/a", OLD_LOGS .. "/x", NEW_LOGS .. "/y" }, storage_of(values))
		local backup = "/h/state/" .. NAME .. "/" .. BACKUP .. "/" .. NEWEST .. "/logs"
		helpers.assert_eq(values, { [CONFIG_KEY] = NEW .. "/deep", [LOGS_KEY] = backup })
		helpers.assert_eq(report.relocated, { { key = CONFIG_KEY, from = OLD .. "/deep/", to = NEW .. "/deep" },
			{ key = LOGS_KEY, from = OLD_LOGS, to = backup } })
		helpers.assert_eq({ report.restored, report.failures }, { {}, {} })
	end)

	helpers.it("follows a setting when the only move was to the backup", function()
		local values = { [LOGS_KEY] = OLD_LOGS }
		local report = run({ OLD_LOGS .. "/x", NEW_LOGS .. "/y" }, storage_of(values))
		helpers.assert_eq({ #report.moved, #report.backed_up, #report.relocated }, { 0, 1, 1 })
	end)

	helpers.it("stores nothing for a setting that names no moved folder", function()
		for _, value in ipairs({ "/h/elsewhere", "", OLD:sub(2), 5, false }) do
			local storage = storage_of({ [CONFIG_KEY] = value })
			local report = run({ OLD .. "/a" }, storage)
			helpers.assert_eq({ #report.moved, report.relocated, storage.sets }, { 1, {}, {} }, tostring(value))
		end
	end)

	helpers.it("never reads the settings when nothing moved", function()
		local report = run({ "/h/config/" .. NAME .. "/a" }, {
			get = function() error("the bootstrap storage is not loaded for nothing") end })
		helpers.assert_eq({ report.relocated, report.restored, report.failures }, { {}, {}, {} })
	end)

	helpers.it("moves the folder back when its setting cannot be stored", function()
		local values = { [CONFIG_KEY] = OLD .. "/deep" }
		local report, snapshot = run({ OLD .. "/deep/a", "/h/config/" .. NEWEST .. "/" }, storage_of(values, true),
			function(ports)
				-- The emptied former folder is still there: a rename needs it.
				ports.remove_empty_dir = function() return false end
			end)
		helpers.assert_eq(values[CONFIG_KEY], OLD .. "/deep")
		helpers.assert_eq(report.restored, { { from = NEW, to = OLD } })
		helpers.assert_eq({ report.relocated, report.failures }, { {}, {} })
		helpers.assert_true((" " .. table.concat(snapshot(), " ") .. " "):find(" " .. OLD .. "/deep/a ", 1, true) ~= nil,
			"the setting names a folder that holds the user's files")
	end)

	helpers.it("stops the boot when the folder cannot come back either", function()
		local report = run({ OLD .. "/a" }, storage_of({ [CONFIG_KEY] = OLD }, true), function(ports)
			local rename = ports.rename
			ports.rename = function(from, to) if from == NEW then return false, "EBUSY" end return rename(from, to) end
		end)
		local stuck = { from = NEW, to = OLD, reason = "restore_failed", detail = "EBUSY" }
		helpers.assert_eq({ report.kept, report.failures, report.restored, report.relocated }, { { stuck }, { stuck }, {}, {} })
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Refusing to start =======
-- ====================================
-- ====================================

helpers.describe("legacy folder run: refusing to start", function()
	local TEXTS = { ["launcher.fatal.title"] = "Can't start",
		["startup.folder_migration_failed"] = "{1} to {2} ({3}), {1} & {4}" }
	local FAILED = { failures = { { from = "/o%1", to = "/n", reason = "rename_failed", detail = "EBUSY" },
		{ from = "/second", to = "/other", reason = "list_failed" } } }

	helpers.it("starts when no move failed", function()
		local function never() error("no dialog without a failure") end
		for _, report in ipairs({ {}, { failures = {} }, "absent" }) do
			helpers.assert_eq(Migration.stop_on_failure(report, never, { error = never }), false)
		end
		helpers.assert_eq(Migration.stop_on_failure(nil, never), false)
	end)

	helpers.it("shows the first refused move and logs why the daemon stops", function()
		local shown, logged = {}, {}
		local function show(title, body) shown[#shown + 1] = { title, body } end
		with_modules({ ["core.i18n.engine.i18n"] = i18n_of(TEXTS) }, function()
			helpers.assert_eq(Migration.stop_on_failure(FAILED, show,
				{ error = function(module, text) logged[#logged + 1] = { module, text } end }), true)
			helpers.assert_eq(Migration.stop_on_failure({ failures = { FAILED.failures[2] } }, show), true)
		end)
		helpers.assert_eq(shown, { { "Can't start", "/o%1 to /n (EBUSY), /o%1 & {4}" },
			{ "Can't start", "/second to /other (list_failed), /second & {4}" } })
		helpers.assert_eq(logged, { { LOG,
			"Daemon not started: a legacy folder could not be moved; the next start retries." } })
	end)

	helpers.it("still stops, naming the texts, when no translation loads", function()
		local shown
		with_modules({ ["core.i18n.engine.i18n"] = i18n_of({}) }, function()
			helpers.assert_eq(Migration.stop_on_failure(FAILED, function(title, body) shown = { title, body } end), true)
		end)
		helpers.assert_eq(shown, { "launcher.fatal.title", "startup.folder_migration_failed" })
	end)

	--- Stops through the dialog host answering `status`; returns the commands
	--- started and the text that reached stderr.
	local function stop_with_host(status)
		local execute, stderr = os.execute, io.stderr
		local commands, written = {}, {}
		os.execute = function(command) commands[#commands + 1] = command; return status end
		io.stderr = { write = function(_, text) written[#written + 1] = text end }
		local ok, stopped = pcall(with_modules, { ["core.i18n.engine.i18n"] = i18n_of(TEXTS) },
			function() return Migration.stop_on_failure(FAILED) end)
		os.execute, io.stderr = execute, stderr
		assert(ok, stopped)
		helpers.assert_eq(stopped, true)
		return commands, written
	end

	helpers.it("opens the owned dialog, or writes the same text without a display", function()
		local NativeDialog = require("core.ui.ui.native_dialog")
		local commands, written = stop_with_host(0)
		helpers.assert_eq(commands, { NativeDialog.command() .. " --error --title='Can'\\''t start'"
			.. " --text='/o%1 to /n (EBUSY), /o%1 &amp; {4}' >/dev/null 2>&1" })
		helpers.assert_eq(written, {}, "the dialog said it")
		commands, written = stop_with_host(NativeDialog.EXIT_UNAVAILABLE * 256)
		helpers.assert_eq(#commands, 1)
		helpers.assert_eq(written, { "Can't start: /o%1 to /n (EBUSY), /o%1 & {4}\n" })
	end)
end)





-- ========================================
-- ========================================
-- ======= 4/ What the user is told =======
-- ========================================
-- ========================================

helpers.describe("legacy folder run: what the user is told", function()
	local KEY = "apps.cloner.migration_shortcut_kept"
	local ROWS = { clones_kept = { { from = "/a%1", shortcut = "/a.desktop" }, { from = "/b", shortcut = "/b/launch.sh" } } }

	--- The notices sent for a report under one translation catalogue.
	local function notices(report, i18n, notifier)
		local sent = {}
		local function send(text) sent[#sent + 1] = text end
		with_modules({ ["core.i18n.engine.i18n"] = i18n,
			["platform.system.notifier"] = notifier or { send = function() send("sent twice") end } }, function()
			Migration.notify_clones_kept(report, not notifier and send or nil)
		end)
		return sent
	end

	helpers.it("names each clone that stayed and its shortcut", function()
		local translated = i18n_of({ [KEY] = "{1} stays for {2}, {1} {3}" })
		local expected = { "/a%1 stays for /a.desktop, /a%1 {3}", "/b stays for /b/launch.sh, /b {3}" }
		helpers.assert_eq(notices(ROWS, translated), expected)
		helpers.assert_eq(notices({}, translated), {})
		local sent = {}
		notices(ROWS, translated, { send = function(text) sent[#sent + 1] = text end })
		helpers.assert_eq(sent, expected, "through the notifier by default")
		sent = {}
		notices(ROWS, translated, { send = function(text) sent[#sent + 1] = text; error("no notification server") end })
		helpers.assert_eq(sent, expected, "one refused notice does not stop the next")
	end)

	helpers.it("falls back to the key when no translation loads", function()
		helpers.assert_eq(notices(ROWS, i18n_of({})), { KEY, KEY })
		helpers.assert_eq(notices(ROWS, i18n_of({ [KEY] = 5 })), { KEY, KEY })
	end)

	--- The log lines of a report, and the notices it sends.
	local function logged(report)
		local lines, sent = {}, {}
		local function level(name)
			return function(module, format, ...) lines[#lines + 1] = name .. " " .. module .. " " .. format:format(...) end
		end
		for _, kind in ipairs({ "moved", "backed_up", "kept", "removed" }) do report[kind] = report[kind] or {} end
		local i18n = i18n_of({ [KEY] = "{1}" })
		with_modules({ ["core.i18n.engine.i18n"] = i18n,
			["platform.system.notifier"] = { send = function(text) sent[#sent + 1] = text end } }, function()
			Migration.log({ info = level("INFO"), warn = level("WARN") }, report)
		end)
		return lines, sent, i18n.started
	end

	helpers.it("logs the moves, the settings, the clones and the cache, in order", function()
		local lines, sent = logged({ moved = { { from = "/a", to = "/b" } },
			relocated = { { key = "paths.x", from = "/a/x", to = "/b/x" } },
			clones_kept = { { from = "/c", shortcut = "/c.desktop" } }, cache_ready = false })
		helpers.assert_eq(lines, {
			"INFO " .. LOG .. " Moved legacy folder entry /a to /b.",
			"INFO " .. LOG .. " The bootstrap setting paths.x now names /b/x, where /a/x moved.",
			"WARN " .. LOG .. " Left the App Cloner clone /c in place: /c.desktop could not be pointed at its new folder.",
			"WARN " .. LOG .. " The cache folder could not be created; update checks will not be conditional.",
		})
		helpers.assert_eq(sent, { "/c" })
	end)

	helpers.it("says nothing after a boot with nothing to move", function()
		for _, report in ipairs({ { cache_ready = true, relocated = {}, clones_kept = {} }, {} }) do
			local lines, sent, started = logged(report)
			helpers.assert_eq({ lines, sent, started }, { {}, {}, 0 }, "and loads no translation for nothing")
		end
	end)
end)
