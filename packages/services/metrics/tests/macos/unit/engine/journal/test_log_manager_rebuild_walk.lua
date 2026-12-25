--- tests/unit/metrics/engine/journal/test_log_manager_rebuild_walk.lua

--- ==============================================================================
--- MODULE: Aggregate Rebuild Walk Tests
--- DESCRIPTION:
--- Which stored rows a rebuild counts, which it refuses, how often it commits and
--- what the log says about rows it could not read.
---
--- FEATURES & RATIONALE:
--- 1. A refused partition keeps the old totals; a skipped row loses counts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local TYPING = "SELECT ts, app, title, layout, events_json"
local MAX_ID = "SELECT MAX(id) AS max_id FROM events_typing WHERE"

local function typing(id, events_json)
	return { id = id, ts = "2026-03-04 10:00:00.000", app = "A", title = "T", layout = "L",
		events_json = events_json or '[["a",100,{}]]', utc_offset_min = 60 }
end

--- Rebuilds the cache of this computer over the staged rows given.
local function rebuild(stage_rows, body, before)
	World.with(function(world)
		World.known_device(world)
		World.outdated(world)
		world.stage_rows = stage_rows
		if before then before(world) end
	end, body)
end

local function count(list, wanted)
	local n = 0
	for _, value in ipairs(list) do
		if value == wanted then n = n + 1 end
	end
	return n
end

--- hs.json hands a JSON null inside an array back as a hole.
local function holed_json(world)
	local json = require("hs.json")
	world.hs = { json = {
		encode = json.encode,
		decode = function(text)
			if text == '[["a",1],null,["b",1]]' then return { [1] = { "a", 1 }, [3] = { "b", 1 } } end
			return json.decode(text)
		end,
	} }
end

local function failure(world) return logged(world, "error Aggregate cache recovery failed at") end





-- ============================
-- ============================
-- ======= 1/ Row Kinds =======
-- ============================
-- ============================

helpers.describe("a rebuild walk", function()
	helpers.it("counts every kind of stored row in the local time it was lived", function()
		local at = "2026-03-04 10:00:00.000"
		rebuild({
			[TYPING] = { typing(1), typing(2, "{}") },
			["SELECT ts, prev_app"] = { { id = 1, ts = at, prev_app = "A", next_app = "B", duration_ms = 5,
				utc_offset_min = 60 } },
			["SELECT ts, app, prev_title"] = { { id = 1, ts = at, app = "A", prev_title = "x", next_title = "y",
				duration_ms = 6, utc_offset_min = 60 } },
			["SELECT ts, action"] = { { id = 1, ts = at, action = "lock", metadata_json = '{"k":"v"}',
				utc_offset_min = 60 } },
			["SELECT ts, kind"] = {
				{ id = 1, ts = at, kind = "network_change", utc_offset_min = 60,
					meta_json = '{"connection_state":"disconnected","prev_connection_state":"connected"}' },
				{ id = 2, ts = at, kind = "other", utc_offset_min = 60,
					meta_json = '{"connection_state":"disconnected","prev_connection_state":"connected"}' },
			},
		}, function(_, world)
			helpers.assert_eq(world.walked, { "walk_typing:nil", "walk_typing:nil", "walk_app_switch:nil",
				"walk_window_switch:nil", "walk_system_event:nil", "walk_system_event:nil" })
			local local_time = "2026-03-04 11:00:00.000"
			local first, app, window, system, wifi = world.entries[1], world.entries[3], world.entries[4],
				world.entries[5], world.entries[6]
			helpers.assert_eq({ first.timestamp, first.app, first.title, first.layout, #first.events },
				{ local_time, "A", "T", "L", 1 })
			helpers.assert_eq({ app.prev_app, app.next_app, app.duration_ms }, { "A", "B", 5 })
			helpers.assert_eq({ window.app, window.prev_title, window.next_title, window.duration_ms },
				{ "A", "x", "y", 6 })
			helpers.assert_eq({ system.action, system.k }, { "lock", "v" })
			helpers.assert_eq({ wifi.action, wifi.timestamp }, { "wifi_change", local_time })
			helpers.assert_true(logged(world, "success Rebuilt aggregate cache from durable raw ledgers.") ~= nil)
			helpers.assert_nil(logged(world, "predate the UTC offset column"))
			helpers.assert_nil(logged(world, "sealed row(s)"))
		end)
	end)

	helpers.it("notes the Linux rows that carry no UTC offset", function()
		local bare = typing(1)
		bare.utc_offset_min = nil
		rebuild({ [TYPING] = { bare, typing(2) }, ["SELECT os FROM devices"] = { { os = "linux" } } },
			function(_, world)
				helpers.assert_true(logged(world, "info 1 row(s) of Linux device mine predate") ~= nil)
			end)
	end)

	for _, case in ipairs({
		{ "is not an array", '{"a":1}', "shape refused" }, { "holds a bare value", "[1]", "shape refused" },
		{ "names no key", "[[1,100]]", "shape refused" }, { "has a hole", '[["a",1],null,["b",1]]', "shape refused" },
		{ "is not JSON", "[{", "decoding failed" },
	}) do
		helpers.it("refuses a typing row whose event list " .. case[1], function()
			rebuild({ [TYPING] = { typing(1, case[2]) } }, function(_, world)
				helpers.assert_true(logged(world, "Device aggregate recovery failed:") ~= nil)
				helpers.assert_true(logged(world, case[3]) ~= nil, case[3])
				helpers.assert_true(failure(world):find("walk of the local partition 1 of 1", 1, true) ~= nil)
				helpers.assert_eq({ #world.publications, #world.entries }, { 0, 0 })
			end, holed_json)
		end)
	end
end)





-- ==============================
-- ==============================
-- ======= 2/ Sealed Rows =======
-- ==============================
-- ==============================

helpers.describe("sealed rows in a rebuild", function()
	helpers.it("counts the unopened ones for nothing, warns and remembers them", function()
		rebuild({ [TYPING] = { typing(1, "sealed"), typing(2), typing(3, "sealed") } }, function(_, world)
			helpers.assert_eq(#world.entries[1].events + #world.entries[3].events, 0)
			helpers.assert_eq(#world.entries[2].events, 1)
			helpers.assert_true(logged(world, "warn 2 sealed row(s) of a local device cannot be opened") ~= nil)
			helpers.assert_true(world.publications[1].sql:find(
				"INSERT OR REPLACE INTO meta(key,value) VALUES('aggregate_unread:mine'", 1, true) ~= nil)
		end, function(world)
			world.decrypt = function(value) return value == "sealed" and "" or value end
		end)
	end)

	for _, case in ipairs({
		{ "raises", function() error("no key") end }, { "answers no text", function() return nil end },
	}) do
		helpers.it("refuses the partition when the cipher " .. case[1], function()
			rebuild({ [TYPING] = { typing(1) } }, function(_, world)
				helpers.assert_true(logged(world, "typing event decryption failed") ~= nil)
				helpers.assert_eq(#world.publications, 0)
			end, function(world) world.decrypt = case[2] end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 3/ Commit Pacing =======
-- ================================
-- ================================

local function rows(n)
	local list = {}
	for id = 1, n do list[id] = typing(id) end
	return list
end

helpers.describe("the commits of a rebuild walk", function()
	for _, case in ipairs({ { 1, 1 }, { 500, 1 }, { 1001, 3 } }) do
		helpers.it("commits " .. case[1] .. " row(s) in " .. case[2] .. " transaction(s)", function()
			local flushes = 0
			rebuild({ [TYPING] = rows(case[1]) }, function(_, world)
				helpers.assert_eq({ flushes, #world.entries }, { case[2], case[1] })
			end, function()
				package.loaded["metrics.engine.aggregator.aggregator"].flush = function()
					flushes = flushes + 1
					return true
				end
			end)
		end)
	end

	for _, case in ipairs({
		{ "cannot begin", "Cannot begin aggregate recovery transaction: disk I/O error.",
			function(world) world.stage_refuse_walk = "BEGIN TRANSACTION;" end },
		{ "cannot commit", "Cannot commit aggregate recovery transaction: disk I/O error.",
			function(world) world.stage_refuse_walk = "COMMIT;" end },
		{ "leaves totals pending", "Aggregate recovery flush failed: pending aggregate rows.",
			function(world) world.aggregate_pending = true end },
	}) do
		helpers.it("refuses the partition when a transaction " .. case[1], function()
			rebuild({ [TYPING] = rows(2) }, function(_, world)
				helpers.assert_true(logged(world, "error " .. case[2]) ~= nil, case[2])
				helpers.assert_true(logged(world, "final aggregate flush failed") ~= nil)
				helpers.assert_eq(#world.publications, 0)
			end, case[3])
		end)
	end

	helpers.it("stops at the row whose flush was refused", function()
		rebuild({ [TYPING] = rows(600) }, function(_, world)
			helpers.assert_eq(#world.entries, 500)
			helpers.assert_true(logged(world, "typing aggregate flush failed") ~= nil)
		end, function(world) world.stage_refuse_walk = "BEGIN TRANSACTION;" end)
	end)
end)
