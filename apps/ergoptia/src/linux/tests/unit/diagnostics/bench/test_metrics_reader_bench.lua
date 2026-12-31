--- tests/unit/diagnostics/bench/test_metrics_reader_bench.lua

--- ==============================================================================
--- MODULE: Metrics Reader Bench Probe Unit Tests
--- DESCRIPTION:
--- Runs the bench tool linux-metrics-reader.lua in a child interpreter over a
--- synthetic checkout holding a test-owned reader and bridge, with a fake
--- clock: the phases it reports and the data it refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.platform.spawned_script")
local RepoPaths = require("core.text._generated.repo_paths")
local Json = require("core.text.engine.json")

local checkout = Spawned.checkout(helpers.driver_root(), "ergoptia.linux")
local SCRIPT = Spawned.tool(checkout, "bench/linux-metrics-reader.lua")
local DAYS, APPS, EVENTS = 3, 2, 5

local READER = [[
local M = {}
local CODES = { "c", "bg", "tg", "qg", "pg", "hx", "hp", "w", "w_bg" }
local function cost(ms, popens)
	CLOCK = CLOCK + ms
	for _ = 1, popens do assert(io.popen("never run") == "a pipe", "the pipe reaches its caller") end
end
function M.read_manifest(database)
	assert(database == "the database", "database " .. tostring(database))
	cost(1000.000001 * 500, 1)
	local app = { chars = EVENTS * 7 }
	if BROKEN == "chars" then app.chars = EVENTS * 7 + 1 end
	local day = { ["synthetic.app.0"] = BROKEN ~= "app" and app or nil }
	return { [BROKEN == "day" and "1999-01-01" or os.date("%Y-%m-%d")] = day }
end
function M.read_range_split_today(database, first, last, apps)
	assert(database == "the database" and first == nil and last == nil)
	cost(apps and 3 or 20, apps and 3 or 2)
	local selected = apps and #apps or APPS
	local historical, today = {}, {}
	for _, code in ipairs(CODES) do
		historical[code] = { synthetic0 = { c = (DAYS - 1) * selected * 7 } }
		today[code] = { synthetic0 = { c = 7 } }
	end
	if BROKEN == "history " .. (apps and "filtered" or "full") then historical.hp.synthetic0.c = 1 end
	if BROKEN == "today " .. (apps and "filtered" or "full") then today.w_bg.synthetic0.c = 14 end
	return { historical = historical, today = { ["synthetic.app.0"] = today } }
end
return M
]]

local BRIDGE = [[
local M = {}
local Log = require("core.logger.engine.shim")
function M.on_message(message, state)
	CLOCK = CLOCK + 0.25
	if message.action == "range" then
		assert(#message.apps == 1 and message.apps[1] == "synthetic.app.0")
		local payload = state.keystats.get_range_payload(nil, nil, message.apps)
		return { range_request_id = BROKEN == "request" and 1 or message.request_id, _prefetch_data = payload }
	end
	Log.debug("tag", "unheard debug")
	Log.info("tag", "unheard info")
	Log.warn("tag", "heard warning")
	if BROKEN == "error" then Log.error("tag", "the bridge gave up") end
	local payload = state.keystats.get_dashboard_payload({ include_prefetch = message.action == "ready" })
	assert(payload.metrics_manifest[os.date("%Y-%m-%d")], "the payload carries the manifest")
	assert((payload._prefetch_data ~= nil) == (message.action == "ready"), "prefetch")
	return payload
end
return M
]]

local SETUP = [[
CLOCK, DAYS, APPS, EVENTS = 5000, %d, %d, %d
BROKEN = %q
package.loaded.ffi = {
	cdef = function(declarations) assert(declarations:find("clock_gettime", 1, true), "declared") end,
	new = function(kind)
		assert(kind == "struct timespec[1]", "one timespec")
		return { [0] = {} }
	end,
	C = { clock_gettime = function(id, value)
		assert(id == 1, "the monotonic clock")
		value[0].tv_sec = math.floor(CLOCK / 1000)
		value[0].tv_nsec = (CLOCK %% 1000) * 1000000
		return 0
	end },
}
io.popen = function() return "a pipe" end
]]

-- The product's own encoder, reached through the synthetic shared tree.
local REAL_SHARED = checkout .. "/" .. RepoPaths.ids["ergoptia.shared"]
local REAL_JSON = string.format("package.path = package.path .. %q\nreturn dofile(%q)",
	";" .. REAL_SHARED .. "/?.lua", REAL_SHARED .. "/core/text/engine/json.lua")

-- Where the bench's `require` of a Linux module looks in the synthetic checkout.
local function stand_in(module_name)
	return RepoPaths.ids["ergoptia.linux"] .. "/" .. module_name:gsub("%.", "/") .. ".lua"
end

local tree = nil
local function probe(broken, args)
	tree = tree or Spawned.tree({
		[stand_in("metrics.engine.reader.sqlite_reader")] = READER,
		[stand_in("metrics.ui.metrics_typing.bridge")] = BRIDGE,
		[RepoPaths.ids["ergoptia.shared"] .. "/core/text/engine/json.lua"] = REAL_JSON,
	})
	return Spawned.run({
		script = SCRIPT,
		args = args or { tree.root, "the database", tostring(DAYS), tostring(APPS), tostring(EVENTS) },
		setup = SETUP:format(DAYS, APPS, EVENTS, broken or ""),
	})
end

local REFUSALS = {
	{ "day", "missing seeded manifest" },
	{ "app", "missing seeded manifest" },
	{ "chars", "incorrect seeded manifest total" },
	{ "history full", "missing or duplicated historical n-grams: hp" },
	{ "today full", "missing or duplicated today n-grams: w_bg" },
	{ "history filtered", "missing or duplicated historical n-grams: hp" },
	{ "today filtered", "missing or duplicated today n-grams: w_bg" },
	{ "request", "assertion failed" },
	{ "error", "the bridge gave up" },
}

helpers.describe("metrics reader bench probe", function()
	helpers.it("times every reader call and every composed bridge action", function()
		local result = probe()
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(result.err, "heard warning\nheard warning\nheard warning\n")
		local report = assert(Json.decode(result.out))
		local rows = {}
		for index, phase in ipairs(report.phases) do
			rows[index] = string.format("%s %.6f %d", phase.name, phase.elapsed_ms, phase.cli_calls)
		end
		helpers.assert_eq(rows, {
			"manifest 500000.000500 1", "range 20.000000 2", "composed_bridge_ready 500020.250500 3",
			"manifest 500000.000500 1", "composed_bridge_refresh 500000.250500 1",
			"manifest 500000.000500 1", "range 20.000000 2", "composed_bridge_ready 500020.250500 3",
			"filtered_range 3.000000 3", "composed_bridge_range 3.250000 3",
		})
		helpers.assert_eq(report.cli_calls, 10)
		helpers.assert_eq(report.painted, false)
		helpers.assert_eq(report.scope,
			"real reader and bridge with synthetic keystats composition; no cache or live delta")
	end)

	helpers.it("refuses data that is not what was seeded", function()
		for _, refusal in ipairs(REFUSALS) do
			local result = probe(refusal[1])
			helpers.assert_eq(result.status, 3, refusal[1])
			helpers.assert_eq(result.out, "", refusal[1])
			helpers.assert_true(result.err:find(refusal[2], 1, true) ~= nil, refusal[1] .. ": " .. result.err)
		end
	end)

	helpers.it("needs a checkout, a database and the three seeded counts", function()
		probe()
		local all = { tree.root, "the database", "3", "2", "5" }
		for count = 0, 4 do
			local args = {}
			for index = 1, count do args[index] = all[index] end
			local result = probe(nil, args)
			helpers.assert_eq(result.status, 3, tostring(count))
			helpers.assert_true(result.err:find("assertion failed", 1, true) ~= nil, result.err)
		end
		tree.remove()
		tree = nil
	end)
end)
