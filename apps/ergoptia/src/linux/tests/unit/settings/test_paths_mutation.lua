--- tests/unit/settings/test_paths_mutation.lua

--- ==============================================================================
--- MODULE: User-Directory Resolver Details
--- DESCRIPTION:
--- Every folder the resolver derives, each base's own fallback, the stored
--- overrides it must refuse, and the order of a change: refuse, prepare the
--- folder, store, then tell the log redactor.
---
--- FEATURES & RATIONALE:
--- 1. The bootstrap storage double keeps one journal with the folder creation
---    and the redactor hand-off, so a store that ran before its folder exists,
---    or a hand-off after a refused store, turns a test red.
--- 2. A storage module that could not load is exercised as a raising loader and
---    as the bare `true` require leaves for a module that returned nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local FOLDER = require("core.fs._generated.app_dirs").linux.folder_name
local CONFIG_KEY, LOGS_KEY = "paths.config_dir", "paths.logs_dir"
local DEFAULT_CONFIG, DEFAULT_LOGS = "/cfg/" .. FOLDER, "/state/" .. FOLDER .. "/logs"
local BASES = { HOME = "/home/u", XDG_CONFIG_HOME = "/cfg", XDG_DATA_HOME = "/data", XDG_CACHE_HOME = "/cache",
	XDG_STATE_HOME = "/state" }

--- Runs body with a fresh resolver over controlled variables and storage.
--- @param options table environment, stored values, storage (replaces the double),
---   existing folders, mkdir answer.
--- @param body function Receives (module, journal, logger, stored values).
local function with_paths(options, body)
	local journal, logger, values = {}, Doubles.logger(), options.stored or {}
	local storage = options.storage or {
		get = function(key, fallback) if values[key] == nil then return fallback end; return values[key] end,
		set = function(key, value)
			journal[#journal + 1] = "set " .. key .. " " .. value
			if options.refuse_store then return options.refuse_store.answer end
			values[key] = value
			return true
		end,
		delete = function(key)
			journal[#journal + 1] = "delete " .. key
			if options.refuse_store then return options.refuse_store.answer end
			values[key] = nil
			return true
		end,
		set_many = function(sets, deletions)
			journal[#journal + 1] = { sets = sets, deletions = deletions }
			if options.refuse_store then
				if options.refuse_store.raise then error("storage raised") end
				return options.refuse_store.answer
			end
			for key, value in pairs(sets) do values[key] = value end
			for _, key in ipairs(deletions) do values[key] = nil end
			return true
		end,
	}
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.fs.adapters.storage"] = storage,
		["core.logger.engine.sink"] = { follow_config_dir = function(dir) journal[#journal + 1] = "follow " .. dir end },
		["core.fs.engine.native_directory"] = { target_kind = function(path)
			local kind = (options.existing or {})[path]
			if kind then return kind end
			return nil, "ENOENT: no such file or directory", "ENOENT"
		end },
		["core.process.engine.system_commands"] = { path = function(name) return "/trusted/" .. name end },
		["core.process.adapters.shell_runner"] = {
			quote = function(value) return "<" .. value .. ">" end,
			run = function(command)
				journal[#journal + 1] = command
				if options.mkdir_raises then error("no shell") end
				return options.mkdir ~= false
			end,
		},
		["settings.engine.paths"] = false,
	}, function()
		Doubles.environment(options.environment or BASES)
		body(require("settings.engine.paths"), journal, logger, values)
	end)
end

--- The command that creates a folder and its missing ancestors.
--- @param path string
--- @return string command
local function mkdir(path) return "/trusted/mkdir -p -- <" .. path .. "> 2>/dev/null" end

--- Storage shapes the resolver must survive.
local BROKEN_STORAGES = {
	["a storage that cannot load"] = Doubles.unavailable(),
	["a storage that returned nothing"] = true,
	["a storage without its functions"] = {},
}

helpers.describe("user directories: bases", function()
	helpers.it("names the two locators the folder migration follows", function()
		with_paths({}, function(Paths) helpers.assert_eq(Paths.LOCATOR_STORAGE_KEYS, { CONFIG_KEY, LOGS_KEY }) end)
	end)

	helpers.it("reads each XDG base from its own variable", function()
		with_paths({}, function(Paths)
			helpers.assert_eq({ Paths.account_home(), Paths.home(), Paths.config_home(), Paths.data_home(), Paths.cache_home(),
				Paths.state_home() }, { "/home/u", "/home/u", "/cfg", "/data", "/cache", "/state" })
		end)
	end)

	helpers.it("falls back under the home for each base", function()
		with_paths({ environment = { HOME = "/home/u//" } }, function(Paths)
			helpers.assert_eq({ Paths.home(), Paths.config_home(), Paths.data_home(), Paths.cache_home(), Paths.state_home() },
				{ "/home/u", "/home/u/.config", "/home/u/.local/share", "/home/u/.cache", "/home/u/.local/state" })
		end)
	end)

	helpers.it("uses the temporary folder without a home and never claims it as the account's", function()
		with_paths({ environment = { TMPDIR = "/run/tmp/" } }, function(Paths)
			helpers.assert_eq(Paths.account_home(), nil)
			helpers.assert_eq(Paths.home(), "/run/tmp")
		end)
		with_paths({ environment = { HOME = "relative", TMPDIR = "relative" } }, function(Paths)
			helpers.assert_eq(Paths.account_home(), nil)
			helpers.assert_eq(Paths.home(), "/tmp")
		end)
	end)

	helpers.it("joins children of the filesystem root with one separator", function()
		with_paths({ environment = { HOME = "//", XDG_DATA_HOME = "/" } }, function(Paths)
			helpers.assert_eq({ Paths.home(), Paths.config_home(), Paths.data() }, { "/", "/.config", "/" .. FOLDER })
		end)
	end)

	helpers.it("places the driver's folders and the files under them", function()
		with_paths({}, function(Paths)
			for name, base in pairs({ config = "/cfg/", data = "/data/", cache = "/cache/", state = "/state/" }) do
				local folder = base .. FOLDER
				helpers.assert_eq(Paths[name](), folder)
				helpers.assert_eq(Paths[name](""), folder)
				helpers.assert_eq(Paths[name](42), folder, "a path that is not text names nothing")
				helpers.assert_eq({ Paths[name]("a/b.toml") }, { folder .. "/a/b.toml" })
				helpers.assert_eq({ Paths[name]("//a/b.toml") }, { folder .. "/a/b.toml" })
			end
			helpers.assert_eq(Paths.metrics_path(), "/data/" .. FOLDER .. "/metrics.sqlite")
			helpers.assert_eq(Paths.default_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(Paths.default_logs_dir(), DEFAULT_LOGS)
		end)
	end)
end)

helpers.describe("user directories: stored configuration folder", function()
	helpers.it("follows an absolute override and drops only its trailing separators", function()
		for stored, expected in pairs({ ["/sync/my cfg//"] = "/sync/my cfg", ["/sync"] = "/sync", ["/"] = "/", ["///"] = "/" }) do
			with_paths({ stored = { [CONFIG_KEY] = stored } }, function(Paths)
				helpers.assert_eq({ Paths.get_config_dir() }, { expected })
				helpers.assert_eq(Paths.config("config.toml"), (expected == "/" and "" or expected) .. "/config.toml")
			end)
		end
	end)

	helpers.it("ignores an override that is not an absolute path", function()
		for _, stored in ipairs({ "relative/cfg", "", 42, "/sync\0/cfg", "~/cfg" }) do
			with_paths({ stored = { [CONFIG_KEY] = stored } }, function(Paths)
				helpers.assert_eq(Paths.get_config_dir(), DEFAULT_CONFIG, tostring(stored))
			end)
		end
	end)

	for name, storage in pairs(BROKEN_STORAGES) do
		helpers.it("keeps every default over " .. name, function()
			with_paths({ storage = storage }, function(Paths, journal)
				helpers.assert_eq(Paths.get_config_dir(), DEFAULT_CONFIG)
				helpers.assert_eq(Paths.get_logs_dir(), DEFAULT_LOGS)
				helpers.assert_eq(Paths.set_config_dir("/new"), false)
				helpers.assert_eq(Paths.set_config_dir(""), false)
				helpers.assert_eq(Paths.set_paths("/new", "/logs"), false)
				-- Only a storage that loaded may lead to a created folder.
				local created = type(storage) == "table" and { mkdir("/new"), mkdir(DEFAULT_CONFIG) } or {}
				helpers.assert_eq(journal, created)
				local unavailable = { false, "bootstrap storage is unavailable" }
				helpers.assert_eq({ Paths.set_logs_dir("/logs") }, type(storage) == "table" and { false } or unavailable)
				helpers.assert_eq({ Paths.set_logs_dir("") }, type(storage) == "table" and { false } or unavailable)
			end)
		end)
	end
end)

helpers.describe("user directories: default folder preparation", function()
	helpers.it("creates the missing default folder and leaves an existing one alone", function()
		with_paths({}, function(Paths, journal)
			helpers.assert_eq(Paths.prepare_default_config_dir(), true)
			helpers.assert_eq(journal, { mkdir(DEFAULT_CONFIG) })
		end)
		with_paths({ existing = { [DEFAULT_CONFIG] = "directory" } }, function(Paths, journal)
			helpers.assert_eq(Paths.prepare_default_config_dir(), true)
			helpers.assert_eq(journal, {}, "a folder already there starts no process")
		end)
	end)

	helpers.it("never creates a custom folder", function()
		with_paths({ stored = { [CONFIG_KEY] = "/sync" }, mkdir = false }, function(Paths, journal, logger)
			helpers.assert_eq(Paths.prepare_default_config_dir(), true)
			helpers.assert_eq({ journal, logger.lines }, { {}, {} })
		end)
	end)

	helpers.it("says when the default folder could not be created", function()
		for _, options in ipairs({ { mkdir = false }, { mkdir_raises = true },
			{ mkdir = false, existing = { [DEFAULT_CONFIG] = "file" } } }) do
			with_paths(options, function(Paths, journal, logger)
				helpers.assert_eq(Paths.prepare_default_config_dir(), false)
				helpers.assert_eq(journal, { mkdir(DEFAULT_CONFIG) })
				helpers.assert_eq(logger.lines, {
					"error settings.engine.paths: The default configuration directory could not be created." })
			end)
		end
	end)
end)

helpers.describe("user directories: changing the configuration folder", function()
	helpers.it("prepares, stores and announces a custom folder in that order", function()
		with_paths({}, function(Paths, journal)
			helpers.assert_eq(Paths.set_config_dir("/sync/cfg//"), true)
			helpers.assert_eq(journal, { mkdir("/sync/cfg"), "set " .. CONFIG_KEY .. " /sync/cfg", "follow /sync/cfg" })
		end)
		with_paths({}, function(Paths, journal)
			helpers.assert_eq(Paths.set_config_dir("///"), true)
			helpers.assert_eq(journal, { mkdir("/"), "set " .. CONFIG_KEY .. " /", "follow /" })
		end)
	end)

	helpers.it("clears the override for an empty or default folder", function()
		for _, path in ipairs({ "", DEFAULT_CONFIG, DEFAULT_CONFIG .. "/" }) do
			with_paths({ stored = { [CONFIG_KEY] = "/sync" } }, function(Paths, journal, _, values)
				helpers.assert_eq(Paths.set_config_dir(path), true)
				helpers.assert_eq(journal, { mkdir(DEFAULT_CONFIG), "delete " .. CONFIG_KEY, "follow " .. DEFAULT_CONFIG })
				helpers.assert_eq(values, {})
			end)
		end
	end)

	helpers.it("refuses a path that is not absolute text before touching anything", function()
		for _, path in ipairs({ "relative", "/a\0b", 42, "~/cfg" }) do
			with_paths({}, function(Paths, journal, logger)
				helpers.assert_eq(Paths.set_config_dir(path), false)
				helpers.assert_eq(Paths.set_paths(path, "/logs"), false)
				helpers.assert_eq({ journal, logger.lines }, { {}, {} })
			end)
		end
	end)

	helpers.it("stores nothing when the folder cannot be made and says so", function()
		local line = "error settings.engine.paths: Configuration directory could not be prepared; bootstrap settings are unchanged."
		with_paths({ mkdir = false }, function(Paths, journal, logger)
			helpers.assert_eq(Paths.set_config_dir("/sync"), false)
			helpers.assert_eq(Paths.set_paths("/sync", "/logs"), false)
			helpers.assert_eq(journal, { mkdir("/sync"), mkdir("/sync") })
			helpers.assert_eq(logger.lines, { line, line })
		end)
	end)

	helpers.it("announces nothing the storage did not confirm", function()
		for _, answer in ipairs({ false, "queued" }) do
			with_paths({ refuse_store = { answer = answer }, existing = { ["/sync"] = "directory", [DEFAULT_CONFIG] = "directory" } },
				function(Paths, journal)
					helpers.assert_eq(Paths.set_config_dir("/sync"), false)
					helpers.assert_eq(Paths.set_config_dir(""), false)
					helpers.assert_eq(journal, { "set " .. CONFIG_KEY .. " /sync", "delete " .. CONFIG_KEY })
				end)
		end
	end)
end)

helpers.describe("user directories: logs folder", function()
	helpers.it("gives a foreign folder the application's own subfolder", function()
		with_paths({}, function(Paths)
			for path, expected in pairs({ ["/logs//"] = "/logs/" .. FOLDER, ["/"] = "/" .. FOLDER, ["//"] = "/" .. FOLDER, [""] = "",
				[DEFAULT_LOGS] = DEFAULT_LOGS, ["/x/" .. FOLDER .. "/"] = "/x/" .. FOLDER }) do
				helpers.assert_eq({ Paths.normalize_logs_dir(path) }, { expected }, path)
			end
			helpers.assert_eq({ Paths.is_app_folder_name(FOLDER), Paths.is_app_folder_name("logs"), Paths.is_app_folder_name(nil) },
				{ true, false, false })
			-- A former Linux folder name is the application's too (2026-12-16).
			local former = require("core.fs._generated.app_dirs").migration.former_linux[1]
			helpers.assert_eq(Paths.normalize_logs_dir("/x/" .. former), "/x/" .. former)
		end)
	end)

	helpers.it("says why a logs folder is refused and stores nothing", function()
		for path, reason in pairs({ relative = "the logs folder must be an absolute path",
			["\0"] = "the logs folder must not contain NUL", ["/a\0b"] = "the logs folder must not contain NUL",
			[42] = "the logs folder must be a string" }) do
			with_paths({}, function(Paths, journal)
				local normalized, message = Paths.normalize_logs_dir(path)
				helpers.assert_eq({ normalized == nil, message }, { true, reason })
				helpers.assert_eq({ Paths.set_logs_dir(path) }, { false, reason })
				helpers.assert_eq(Paths.set_paths("/sync", path), false)
				helpers.assert_eq(journal, {})
			end)
		end
	end)

	helpers.it("follows a usable stored override and ignores the others", function()
		for stored, expected in pairs({ ["/logs/"] = "/logs/" .. FOLDER, relative = DEFAULT_LOGS, [""] = DEFAULT_LOGS, [42] = DEFAULT_LOGS }) do
			with_paths({ stored = { [LOGS_KEY] = stored } }, function(Paths) helpers.assert_eq(Paths.get_logs_dir(), expected) end)
		end
		with_paths({}, function(Paths) helpers.assert_eq(Paths.get_logs_dir(), DEFAULT_LOGS) end)
	end)

	helpers.it("stores a custom logs folder and clears the default one", function()
		with_paths({}, function(Paths, journal)
			helpers.assert_eq({ Paths.set_logs_dir("/logs") }, { true })
			helpers.assert_eq({ Paths.set_logs_dir("") }, { true })
			helpers.assert_eq({ Paths.set_logs_dir(DEFAULT_LOGS .. "/") }, { true })
			helpers.assert_eq(journal, { "set " .. LOGS_KEY .. " /logs/" .. FOLDER, "delete " .. LOGS_KEY, "delete " .. LOGS_KEY })
		end)
		with_paths({ refuse_store = { answer = "queued" } }, function(Paths)
			helpers.assert_eq({ Paths.set_logs_dir("/logs") }, { false })
			helpers.assert_eq({ Paths.set_logs_dir("") }, { false })
		end)
	end)
end)

helpers.describe("user directories: both folders at once", function()
	helpers.it("publishes both custom folders in one batch", function()
		with_paths({}, function(Paths, journal, _, values)
			helpers.assert_eq(Paths.set_paths("/sync/", "/logs"), true)
			helpers.assert_eq(journal, { mkdir("/sync"),
				{ sets = { [CONFIG_KEY] = "/sync", [LOGS_KEY] = "/logs/" .. FOLDER }, deletions = {} }, "follow /sync" })
			helpers.assert_eq(values, { [CONFIG_KEY] = "/sync", [LOGS_KEY] = "/logs/" .. FOLDER })
		end)
	end)

	helpers.it("clears both for their defaults, spelled out or empty", function()
		for _, pair in ipairs({ { "", "" }, { DEFAULT_CONFIG, DEFAULT_LOGS } }) do
			with_paths({ stored = { [CONFIG_KEY] = "/sync", [LOGS_KEY] = "/logs" } }, function(Paths, journal)
				helpers.assert_eq(Paths.set_paths(pair[1], pair[2]), true)
				helpers.assert_eq(journal, { mkdir(DEFAULT_CONFIG), { sets = {}, deletions = { CONFIG_KEY, LOGS_KEY } },
					"follow " .. DEFAULT_CONFIG })
			end)
		end
	end)

	helpers.it("leaves the logs override alone when none is given", function()
		with_paths({ stored = { [LOGS_KEY] = "/logs" } }, function(Paths, journal, _, values)
			helpers.assert_eq(Paths.set_paths(""), true)
			helpers.assert_eq(journal[2], { sets = {}, deletions = { CONFIG_KEY } })
			helpers.assert_eq(values, { [LOGS_KEY] = "/logs" })
		end)
	end)

	helpers.it("reports a batch the storage did not confirm", function()
		for _, refusal in ipairs({ { answer = false }, { answer = "queued" }, { raise = true } }) do
			with_paths({ refuse_store = refusal }, function(Paths, journal)
				helpers.assert_eq(Paths.set_paths("/sync", nil), false)
				helpers.assert_eq(#journal, 2, "nothing follows a refused batch")
			end)
		end
	end)
end)
