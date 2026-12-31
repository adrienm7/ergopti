--- tests/unit/diagnostics/bench/test_macos_metrics_bench.lua

--- ==============================================================================
--- MODULE: macOS Metrics Reader Bench Unit Tests
--- DESCRIPTION:
--- Runs the macos-metrics bench (init.lua) in a child interpreter with a fake
--- Hammerspoon and a synthetic checkout holding test-owned writer and reader:
--- the database it seeds, the samples it publishes and every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.platform.spawned_script")
local RepoPaths = require("core.text._generated.repo_paths")

local checkout = Spawned.checkout((helpers.driver_root():gsub("/$", "")), "ergoptia.macos")
local SCRIPT = Spawned.tool(checkout, "bench/macos-metrics/init.lua")
local DRIVER, SHARED = RepoPaths.ids["ergoptia.macos"] .. "/", RepoPaths.ids["ergoptia.shared"] .. "/"

-- The doubles share the SQL the bench issues, so the reader answers from it.
local WRITER = [==[
local Logger = require("core.logger.engine.logger")
for _, name in ipairs({ "start", "success", "info", "warn", "debug", "trace", "done" }) do Logger[name]("quiet") end
if BROKEN == "logged" then Logger.error("writer trouble") end
local Paths = require("core.fs.engine.paths")
FACT("shared", Paths.shared("metrics/schema.sql"))
if BROKEN == "cipher" then local _ = require("metrics.engine.privacy.text_cipher").encrypt end
local M = {}
function M.init(options)
	local device = options.device_obj
	FACT("init", options.paths.sqlite_path, options.device_id, device.device_id, device.name, device.os,
		device.os_version, device.host_signature, device.created_at)
end
function M.open_db() return BROKEN ~= "open" end
function M.get_db()
	return { exec = function(_, statement)
		STATEMENTS[#STATEMENTS + 1] = statement
		return statement == REFUSE and 1 or 0
	end }
end
function M.close_db()
	CLOSES = CLOSES + 1
	if BROKEN == "close raises" and CLOSES == 2 then error("disk gone") end
	if BROKEN == "close refuses" and CLOSES == 2 then return false end
	if BROKEN == "first close" and CLOSES == 1 then return false end
	return true
end
return M
]==]

local READER = [==[
local M = {}
function M.read_manifest(path, first, last)
	FACT("read", path, first, last)
	local manifest, seeded = {}, 0
	for _, statement in ipairs(STATEMENTS) do
		local device, date, app, chars, time = statement:match(
			"^INSERT INTO agg_app_day%(device_id,date,app,chars,time_ms%) VALUES%('([%w-]+)','([%d-]+)','(%w+)',(%d+),(%d+)%)$")
		if device == "benchmark-device" then
			seeded = seeded + 1
			manifest[date] = manifest[date] or {}
			assert(not manifest[date][app], "one row a day and application")
			manifest[date][app] = { chars = tonumber(chars), time = tonumber(time) }
		end
	end
	assert(seeded == 224 and manifest["2026-01-01"].Synthetic1 and manifest["2026-01-28"].Synthetic8, "seed")
	if BROKEN == "chars" then manifest["2026-01-09"].Synthetic3.chars = 99 end
	if BROKEN == "time" then manifest["2026-01-09"].Synthetic3.time = 59999 end
	if BROKEN == "row" then manifest["2026-01-09"].Synthetic3 = nil end
	if BROKEN == "query logged" then require("core.logger.engine.logger").error("query trouble") end
	return manifest
end
return M
]==]

local SETUP = [==[
STATEMENTS, CLOSES = {}, 0
local facts = {}
function FACT(...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = tostring((select(index, ...))) end
	facts[#facts + 1] = "FACT " .. table.concat(parts, " ")
end
local reads = 0
hs = {
	fs = { attributes = function(path, what)
		if what then
			assert(what == "mode", what)
			return path == OUTPUT and BROKEN ~= "folder" and "directory" or "file"
		end
		return BROKEN == "exists" and { mode = "file" } or nil
	end },
	timer = { absoluteTime = function()
		reads = reads + 1
		-- Two reads a sample: the n-th lasts n milliseconds.
		local sample = (reads + 1) // 2
		return sample * 1000000000 + (reads % 2 == 0 and sample * 1000000 or 0)
	end },
}
package.preload["hs.sqlite3"] = function() return { OK = 0 } end
package.preload["hs.json"] = function()
	return {
		read = function(path)
			FACT("config", path)
			return CONFIG
		end,
		write = function(result, path, pretty, replace)
			FACT("write", path, pretty, replace)
			local samples = {}
			for index, value in ipairs(result.manifest_ms or {}) do samples[index] = string.format("%g", value) end
			FACT("status", result.status, result.ui)
			FACT("result", result.runtime, result.rows, result.first_sample, result.open_to_painted, result.scope)
			FACT("samples", table.concat(samples, " "))
			FACT("error", (tostring(result.error):gsub("\n.*", "")))
			return BROKEN ~= "publication"
		end,
	}
end
function REPORT()
	FACT("closes", CLOSES)
	FACT("sql", #STATEMENTS, STATEMENTS[1], STATEMENTS[#STATEMENTS])
	for _, line in ipairs(facts) do print(line) end
end
]==]

local function bench(broken, config, refuse)
	local tree = Spawned.tree({
		[DRIVER .. "metrics/engine/journal/sqlite_writer/init.lua"] = WRITER,
		[SHARED .. "metrics/engine/reader/sqlite_reader/init.lua"] = READER,
	})
	local output = tree.root .. "/output"
	config = config or "{ repo_root = %q, output_dir = %q }"
	local setup = table.concat({
		"BROKEN = " .. string.format("%q", broken or ""),
		"REFUSE = " .. string.format("%q", refuse or ""),
		"OUTPUT = " .. string.format("%q", output),
		"CONFIG = " .. config:format(tree.root, output),
		SETUP,
	}, "\n")
	local result = Spawned.run({ script = SCRIPT, setup = setup })
	result.root, result.output = tree.root, output
	tree.remove()
	local seen = {}
	for name, rest in result.out:gmatch("FACT (%S+) ?([^\n]*)") do seen[name] = rest end
	return result, seen
end

helpers.describe("macOS metrics reader bench", function()
	helpers.it("runs a script when another test left a search path through the driver", function()
		local shared = helpers.driver_root():gsub("/$", "") .. "/../common//"
		local reached = assert(loadfile(shared .. "tests/lua/platform/spawned_script.lua"))()
		local tree = reached.tree({ ["said.lua"] = "print('said')" })
		local result = reached.run({ script = tree.root .. "/said.lua" })
		tree.remove()
		helpers.assert_eq(result.out, "said\n")
	end)

	helpers.it("seeds a synthetic database and publishes eleven manifest samples", function()
		local result, seen = bench()
		helpers.assert_eq(result.status, 0, result.err)
		local database = result.output .. "/synthetic.sqlite"
		helpers.assert_eq(seen.config, SCRIPT:match("^(.*)/") .. "/bench-config.json")
		helpers.assert_eq(seen.shared, result.root .. "/" .. SHARED .. "metrics/schema.sql")
		helpers.assert_eq(seen.init, database
			.. " benchmark-device benchmark-device Synthetic macos synthetic synthetic 2026-01-01T00:00:00Z")
		helpers.assert_eq(seen.read, database .. " 2026-01-01 2026-01-28")
		helpers.assert_eq(seen.sql, "226 BEGIN COMMIT")
		helpers.assert_eq(seen.closes, "2")
		helpers.assert_eq(seen.write, result.output .. "/result.json true true")
		helpers.assert_eq(seen.status, "ok unmeasured")
		helpers.assert_eq(seen.result, "native Hammerspoon 224 first reader call, not cold filesystem unmeasured "
			.. "production schema writer and manifest reader; synthetic aggregate rows; "
			.. "no ingestion, range or WebView measurement")
		helpers.assert_eq(seen.samples, "1 2 3 4 5 6 7 8 9 10 11")
	end)

	helpers.it("publishes an error instead of figures when anything goes wrong", function()
		local cases = {
			{ "folder", "output directory missing" },
			{ "exists", "refusing to reuse an existing database" },
			{ "open", "production schema initialization failed" },
			{ "first close", "writer close refused" },
			{ "chars", "projection changed synthetic totals" },
			{ "time", "projection changed synthetic totals" },
			{ "row", "projection omitted synthetic date/application rows" },
			{ "logged", "production query reported an error" },
			{ "query logged", "production query reported an error" },
			{ "cipher", "unexpected text-cipher use in aggregate benchmark" },
			{ "close raises", "native writer cleanup refused" },
			{ "close refuses", "native writer cleanup refused" },
		}
		for _, case in ipairs(cases) do
			local result, seen = bench(case[1])
			helpers.assert_eq(result.status, 0, case[1] .. result.err)
			helpers.assert_eq(seen.status, "error unmeasured", case[1])
			helpers.assert_true(seen.error:find(case[2], 1, true) ~= nil, case[1] .. ": " .. seen.error)
			helpers.assert_eq(seen.samples, "", case[1])
		end
		for _, statement in ipairs({ "BEGIN", "COMMIT" }) do
			local _, seen = bench(nil, nil, statement)
			helpers.assert_true(seen.error:find("synthetic SQL operation failed", 1, true) ~= nil, seen.error)
		end
	end)

	helpers.it("needs both folders of its configuration", function()
		-- Without a checkout the failure is published beside the run's output.
		local result, seen = bench(nil, "{ unused = %q, output_dir = %q }")
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(seen.status, "error unmeasured")
		helpers.assert_true(seen.error:find("assertion failed", 1, true) ~= nil, seen.error)
		-- Without an output folder there is nowhere to publish: the run fails.
		for _, config in ipairs({ "{ repo_root = %q, unused = %q }", "nil --[[ %q %q ]]" }) do
			local failed, facts = bench(nil, config)
			helpers.assert_eq(failed.status, 3, config)
			helpers.assert_eq(facts.write, nil, config)
			local expected = config:find("^nil") and "benchmark configuration missing" or "assertion failed"
			helpers.assert_true(failed.err:find(expected, 1, true) ~= nil, failed.err)
		end
	end)

	helpers.it("fails when the result cannot be published", function()
		local result = bench("publication")
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("result publication failed", 1, true) ~= nil, result.err)
	end)
end)
