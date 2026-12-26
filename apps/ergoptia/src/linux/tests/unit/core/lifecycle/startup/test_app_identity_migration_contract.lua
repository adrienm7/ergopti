--- tests/unit/core/lifecycle/startup/test_app_identity_migration_contract.lua

--- ==============================================================================
--- MODULE: Application Identity Migration Contract
--- DESCRIPTION:
--- The refusals of the one-time conversion: a malformed shared table stops it,
--- each list is read through its own owner's interface, and any refused read,
--- write or marker leaves the migration unfinished and says so. The nominal
--- conversion is covered by
--- tests/unit/settings/preferences/test_app_identity_migration.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.app_identity_migration"
local DATA = "apps.engine.linux_app_identities_data"
local METRICS, AI = "metrics.engine.preferences", "ai.engine.preferences"
local MARKER = "fixture_marker"

--- A valid shared table, with some fields replaced.
--- @param changes table|nil
--- @return table data
local function data_with(changes)
	local data = { marker = MARKER, aliases = { chrome = "google-chrome", soffice = "libreoffice" }, same = { "firefox" } }
	for key, value in pairs(changes or {}) do data[key] = value end
	return data
end

--- Loads a private migration over one shared table, with its log records kept.
--- @param data table
--- @return table migration
--- @return table records { { level, ...arguments after the text } }
local function load_migration(data)
	local records, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		-- A line under another tag is not this module's report.
		logger[level] = function(tag, _, ...) records[#records + 1] = { tag == MODULE and level or "untagged", ... } end
	end
	local restore = helpers.keep_loaded({ DATA, "core.logger.engine.shim" })
	package.loaded[DATA], package.loaded["core.logger.engine.shim"] = data, logger
	local ok, migration = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(migration, 0) end
	return migration, records
end

--- Runs the migration over two owners that keep their real, different interfaces.
--- @param world table { metrics = list|nil, ai = { value, status }, refuse = path|nil, refuse_marker = boolean|nil, store = table|nil }
--- @return boolean done
--- @return table outcome { written, store, records }
local function run(world)
	local migration, records = load_migration(data_with())
	local store, written = world.store or {}, {}
	--- Persists one list unless the case refuses it.
	local function set(path, value)
		if world.refuse == path then return false end
		written[path] = value
		return true
	end
	local restore = helpers.keep_loaded({ METRICS, AI })
	-- The metrics owner has no get_with_status, the AI owner no get_list.
	package.loaded[METRICS] = { set = set, get_list = function(path)
		return path == "m" and world.metrics or nil
	end }
	package.loaded[AI] = { set = set, get_with_status = function(path)
		assert(path == "a", "the AI owner is asked for its own list")
		return world.ai[1], world.ai[2]
	end }
	local ok, done = pcall(migration.run, {
		lists = { { path = "m", owner = METRICS }, { path = "a", owner = AI } },
		storage = {
			get = function(key, default) if store[key] == nil then return default end return store[key] end,
			set = function(key, value)
				if world.refuse_marker then return false end
				store[key] = value
				return true
			end,
		},
	})
	restore()
	if not ok then error(done, 0) end
	return done, { written = written, store = store, records = records }
end

helpers.describe("application identity table", function()
	helpers.it("refuses a malformed shared table before it converts anything", function()
		for label, changes in pairs({
			["marker type"] = { marker = 7 }, ["empty marker"] = { marker = "" },
			["aliases type"] = { aliases = "chrome" }, ["same type"] = { same = "firefox" },
			["same entry type"] = { same = { 7 } }, ["same entry case"] = { same = { "Firefox" } },
			["alias name type"] = { aliases = { [7] = "x" } }, ["alias name case"] = { aliases = { Chrome = "x" } },
			["alias target type"] = { aliases = { chrome = 7 } }, ["empty alias target"] = { aliases = { chrome = "" } },
			["alias target case"] = { aliases = { chrome = "Google" } }, ["alias also kept"] = { aliases = { firefox = "x" } },
		}) do
			local ok, detail = pcall(load_migration(data_with(changes)).load_table)
			helpers.assert_eq(ok, false, label .. " is refused")
			helpers.assert_contains(detail, "app identity migration", label)
		end
		helpers.assert_contains(select(2, pcall(load_migration(data_with({ aliases = { Chrome = "x" } })).load_table)),
			"Chrome", "the refusal names the entry to correct")
	end)

	helpers.it("answers the aliases and the unchanged names of a valid table", function()
		local aliases, same = load_migration(data_with()).load_table()
		helpers.assert_eq(aliases, { chrome = "google-chrome", soffice = "libreoffice" })
		helpers.assert_eq(same, { firefox = true })
	end)
end)

helpers.describe("application identity conversion", function()
	helpers.it("drops duplicates whatever their case, and keeps values that are no text", function()
		local converted, changed, unknown = load_migration(data_with()).convert(
			{ "My-Tool", "my-tool", 7, 7, "FIREFOX" }, { chrome = "google-chrome" }, { firefox = true })
		helpers.assert_eq(converted, { "My-Tool", 7, "FIREFOX" })
		helpers.assert_eq(changed, true)
		helpers.assert_eq(unknown, { "My-Tool", "my-tool" })
	end)
end)

helpers.describe("application identity migration run", function()
	helpers.it("reads an absent list as empty and finishes", function()
		local done, outcome = run({ metrics = { "chrome" }, ai = { nil, "absent" } })
		helpers.assert_eq(done, true)
		helpers.assert_eq(outcome.written, { m = { "google-chrome" } })
		helpers.assert_eq(outcome.store, { [MARKER] = 1 }, "the marker a later start looks for")
		helpers.assert_eq(outcome.records, { { "start" }, { "success", 1 } }, "one list was converted")
	end)

	helpers.it("asks each shipped list of the owner of its settings when the daemon starts it", function()
		local STORAGE = "core.fs.adapters.storage"
		local migration = load_migration(data_with())
		local asked, marked = {}, {}
		local function ask(owner, answer, status)
			return function(path) asked[#asked + 1] = owner .. " " .. path:match("^[^.]+"); return answer, status end
		end
		local restore = helpers.keep_loaded({ METRICS, AI, STORAGE })
		package.loaded[METRICS] = { get_list = ask("metrics", {}) }
		package.loaded[AI] = { get_with_status = ask("ai", nil, "absent") }
		package.loaded[STORAGE] = { get = function() end, set = function(key, value) marked[key] = value; return true end }
		local ok, done = pcall(migration.run)
		restore()
		helpers.assert_eq({ ok, done, marked }, { true, true, { [MARKER] = 1 } })
		helpers.assert_eq(asked, { "metrics metrics", "ai llm", "ai llm" })
	end)

	helpers.it("does nothing once a previous start marked it", function()
		local done, outcome = run({ metrics = { "chrome" }, ai = { { "chrome" }, "ok" }, store = { [MARKER] = 1 } })
		helpers.assert_eq(done, true)
		helpers.assert_eq({ outcome.written, outcome.records }, { {}, {} })
	end)

	helpers.it("names the entries it cannot convert", function()
		local _, outcome = run({ metrics = { "tool" }, ai = { { "one", "two" }, "ok" } })
		helpers.assert_eq(outcome.records, { { "start" }, { "info", "m", 1, "y", "tool" },
			{ "info", "a", 2, "ies", "one, two" }, { "success", 0 } })
	end)

	helpers.it("retries at the next start after any refused read, but converts the other list", function()
		for label, ai in pairs({ status = { { "chrome" }, "invalid" }, value = { "chrome", "ok" }, both = { nil, "error" } }) do
			local done, outcome = run({ metrics = { "chrome" }, ai = ai })
			helpers.assert_eq(done, false, label)
			helpers.assert_eq(outcome.store, {}, "no marker before every list was read: " .. label)
			helpers.assert_eq(outcome.written, { m = { "google-chrome" } }, label)
			helpers.assert_eq(outcome.records, { { "start" }, { "error", "a" }, { "warn", 1 } }, label)
		end
		local done, outcome = run({ metrics = nil, ai = { { "chrome", "soffice" }, "ok" } })
		helpers.assert_eq({ done, outcome.store }, { false, {} }, "the metrics owner refused")
		helpers.assert_eq(outcome.written, { a = { "google-chrome", "libreoffice" } })
	end)

	helpers.it("reports a refused write and a refused marker", function()
		local lists = { metrics = { "chrome" }, ai = { { "chrome" }, "ok" } }
		lists.refuse = "m"
		local done, outcome = run(lists)
		helpers.assert_eq({ done, outcome.store }, { false, {} })
		helpers.assert_eq(outcome.records, { { "start" }, { "error", "m" }, { "warn", 1 } })
		lists.refuse, lists.refuse_marker = nil, true
		done, outcome = run(lists)
		helpers.assert_eq({ done, outcome.store }, { false, {} }, "an unmarked migration is not done")
		helpers.assert_eq(outcome.records, { { "start" }, { "error" }, { "warn", 2 } })
	end)
end)
