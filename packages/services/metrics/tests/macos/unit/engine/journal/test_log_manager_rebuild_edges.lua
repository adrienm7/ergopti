--- tests/unit/metrics/engine/journal/test_log_manager_rebuild_edges.lua

--- ==============================================================================
--- MODULE: Aggregate Rebuild Edge Tests
--- DESCRIPTION:
--- Which derived rows a rebuild clears and in what batches, the order it walks
--- the history in, when it gives the thread back and what it says on a refusal.
---
--- FEATURES & RATIONALE:
--- 1. A table left out keeps counting deleted or doubled keys.
--- 2. The scripted database answers only statements it can read, as SQLite does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local TYPING = "SELECT ts, app, title, layout, events_json"

local function typing(id, events_json, ts)
	return { id = id, ts = ts or "2026-03-04 10:00:00.000", app = "A", title = "T", layout = "L",
		events_json = events_json or '[["a",100,{}]]', utc_offset_min = 60 }
end

--- Rebuilds the cache of this computer, which holds an older revision.
local function rebuild(before, body)
	World.with(function(world)
		World.known_device(world)
		World.outdated(world)
		if before then before(world) end
	end, body)
end

local function rows(n)
	local list = {}
	for id = 1, n do list[id] = typing(id) end
	return list
end

--- A staged copy that holds `held[table]` derived rows of this device and
--- applies only the delete and probe statements it can read.
local function partitioned(world, held, refuse)
	local db, open, batches = {}, false, {}
	function db:exec(sql)
		if refuse and sql == refuse then return 5 end
		if sql == "BEGIN TRANSACTION;" then open = true; return 0 end
		if sql == "COMMIT;" then
			if not open then return 1 end
			open = false
			return 0
		end
		if sql == "" or sql:find("temp.", 1, true) or sql:find("PRAGMA", 1, true) then return 0 end
		local name, limit = sql:match("^DELETE FROM ([%w_]+) WHERE rowid IN %(SELECT rowid FROM %1"
			.. " WHERE device_id='mine' LIMIT (%d+)%);$")
		if not name then name = sql:match("^DELETE FROM ([%w_]+) WHERE device_id='mine';$") end
		if not name then return 1 end
		local removed = math.min(held[name] or 0, tonumber(limit) or math.huge)
		batches[#batches + 1] = removed
		held[name] = (held[name] or 0) - removed
		return 0
	end
	function db:nrows(sql)
		local name, skip = sql:match("^SELECT 1 AS left_over FROM ([%w_]+) WHERE device_id='mine' LIMIT 1 OFFSET (%d+);$")
		if sql:find("left_over", 1, true) and not name then error("syntax error") end
		local answered = not (name and (held[name] or 0) > tonumber(skip))
		return function()
			if answered then return nil end
			answered = true
			return { left_over = 1 }
		end
	end
	function db:errmsg() return "disk I/O error" end
	world.open = function() return { db = db, captured = {} } end
	return batches
end

--- A staged copy whose tables are read back in no particular order unless the
--- query asks for one, which is all SQL promises.
local function unordered(world, stored)
	world.open = function()
		return { captured = {}, db = {
			exec = function() return 0 end,
			errmsg = function() return "" end,
			nrows = function(_, sql)
				local found = {}
				for fragment, list in pairs(stored) do
					if sql:find(fragment, 1, true) then found = { table.unpack(list) } end
				end
				if sql:find("ORDER BY ts, id", 1, true) then
					table.sort(found, function(a, b)
						if a.ts ~= b.ts then return a.ts < b.ts end
						return a.id < b.id
					end)
				end
				local index = 0
				return function() index = index + 1; return found[index] end
			end,
		} }
	end
end





-- ================================
-- ================================
-- ======= 1/ Derived Rows ========
-- ================================
-- ================================

helpers.describe("the derived rows a rebuild clears", function()
	helpers.it("empties every total and n-gram table of the cache schema", function()
		local path = helpers.driver_root() .. "/../_shared/metrics/data/db/schema.sql"
		local file = assert(io.open(path, "rb"))
		local schema = assert(file:read("*a"))
		file:close()
		rebuild(nil, function(_, world)
			local cleared, seen = table.concat(world.stage_sql, "\n"), 0
			for name in schema:gmatch("CREATE TABLE IF NOT EXISTS ([%w_]+)") do
				if name:match("^agg_") or name:match("^ngram_") then
					seen = seen + 1
					helpers.assert_true(cleared:find("DELETE FROM " .. name .. " WHERE device_id='mine';", 1, true)
						~= nil, name)
				end
			end
			helpers.assert_true(seen > 20, "the schema was read: " .. seen)
		end)
	end)

	helpers.it("clears a large partition in committed batches of at most 100 rows", function()
		local held, batches = { agg_app_day_kc_hold = 250, ngram_shortcut_bigrams = 101 }, nil
		rebuild(function(world) batches = partitioned(world, held) end, function(_, world)
			helpers.assert_eq({ held.agg_app_day_kc_hold, held.ngram_shortcut_bigrams }, { 0, 0 })
			for _, removed in ipairs(batches) do helpers.assert_true(removed <= 100, "one delete of " .. removed) end
			helpers.assert_nil(logged(world, "Cannot clear derived device rows"))
			helpers.assert_eq(#world.publications, 1)
		end)
	end)

	helpers.it("names the database's own reason when a batch cannot commit", function()
		rebuild(function(world) partitioned(world, { ngram_chars = 250 }, "COMMIT;") end, function(_, world)
			helpers.assert_true(logged(world, "error Cannot clear derived device rows:") ~= nil)
			helpers.assert_true(logged(world, "Cannot clear derived device rows:"):find("disk I/O error", 1, true) ~= nil)
			helpers.assert_eq(#world.publications, 0)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Walk Order And Pace =======
-- ======================================
-- ======================================

helpers.describe("the walk of the stored history", function()
	helpers.it("replays typing, application switches and system events oldest first", function()
		local early, late = "2026-03-04 08:00:00.000", "2026-03-04 09:00:00.000"
		rebuild(function(world)
			local function system(id, ts) return { id = id, ts = ts, action = "lock", utc_offset_min = 0 } end
			local function switch(id, ts) return { id = id, ts = ts, prev_app = "A", next_app = "B", utc_offset_min = 0 } end
			local late_typing, early_typing = typing(2, nil, late), typing(1, nil, early)
			late_typing.utc_offset_min, early_typing.utc_offset_min = 0, 0
			unordered(world, {
				[TYPING] = { late_typing, early_typing },
				["SELECT ts, prev_app"] = { switch(2, late), switch(1, early) },
				["SELECT ts, action"] = { system(2, late), system(1, early) },
			})
		end, function(_, world)
			local walked = {}
			for index, entry in ipairs(world.entries) do walked[index] = entry.timestamp end
			helpers.assert_eq(walked, { early, late, early, late, early, late })
		end)
	end)

	helpers.it("gives the thread back after 64 rows of a spent slice", function()
		rebuild(function(world)
			world.stage_rows = { [TYPING] = rows(200) }
			local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
			local walk = aggregator.walk_typing
			aggregator.walk_typing = function(entry)
				world.clock = world.clock + World.OVER_SLICE_NS
				return walk(entry)
			end
		end, function(manager, world)
			helpers.assert_eq({ #world.entries, manager.is_recovering() }, { 64, true })
		end)
	end)

	helpers.it("waits, without reading a row, while the Keychain has not answered", function()
		rebuild(function(world)
			world.vault_waiting = true
			world.stage_rows = { [TYPING] = rows(1) }
		end, function(manager, world)
			helpers.assert_eq({ #world.entries, manager.is_recovering() }, { 0, true })
			world.vault_waiting = false
			helpers.assert_eq(World.fire(world), 0.25)
			helpers.assert_eq({ #world.entries, manager.is_recovering() }, { 1, false })
		end)
	end)

	helpers.it("reports a slow tick when a newly added key starts the walk again", function()
		World.with(World.known_device, function(manager, world)
			world.rows["SELECT key FROM meta"] = { { key = "aggregate_unread:mine" } }
			world.stage_rows = { [TYPING] = rows(1) }
			local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
			aggregator.walk_typing = function() world.clock = world.clock + 3600 * 1000000000 end
			manager.reread_sealed()
			manager.ingest_once()
			helpers.assert_true(logged(world, "warn Slow ingest tick") ~= nil)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Refused Rows =======
-- ===============================
-- ===============================

--- hs.json hands a JSON null inside an array back as a hole.
local function holed_json(world)
	local json = require("hs.json")
	world.hs = { json = {
		encode = json.encode,
		decode = function(text)
			if text == '[null,["a",1],["b",1]]' then return { [2] = { "a", 1 }, [3] = { "b", 1 } } end
			return json.decode(text)
		end,
	} }
end

helpers.describe("a typing row the walk refuses", function()
	for _, case in ipairs({
		{ "is an object", '{"a":1}' }, { "holds a bare value", "[1]" },
		{ "starts with a null", '[null,["a",1],["b",1]]' },
	}) do
		helpers.it("says why, and nothing else, when the event list " .. case[1], function()
			rebuild(function(world)
				holed_json(world)
				world.stage_rows = { [TYPING] = { typing(1, case[2]) } }
			end, function(_, world)
				helpers.assert_eq(logged(world, "Device aggregate recovery failed:"),
					"error Device aggregate recovery failed: typing event shape refused.")
				helpers.assert_eq(#world.publications, 0)
			end)
		end)
	end

	helpers.it("stops at the network row whose batch cannot be flushed", function()
		rebuild(function(world)
			world.stage_rows = { [TYPING] = rows(499),
				["SELECT ts, kind"] = { { id = 1, ts = "2026-03-04 10:00:00.000", kind = "other", utc_offset_min = 0 } } }
			world.stage_refuse_walk = "BEGIN TRANSACTION;"
		end, function(_, world)
			helpers.assert_true(logged(world, "network aggregate flush failed") ~= nil)
			helpers.assert_eq(#world.publications, 0)
		end)
	end)

	helpers.it("names the ledger that stopped being readable between two checks", function()
		local ledger = "BEGIN TRANSACTION;\nCOMMIT;\n"
		rebuild(function(world)
			local reads = 0
			world.stage_rows = { ["SELECT MAX(id) AS max_id FROM events_typing WHERE"] = { { max_id = 1 } } }
			world.attributes = function() return { mode = "file", size = #ledger } end
			world.read = function()
				reads = reads + 1
				return reads == 1 and ledger or "short"
			end
		end, function(_, world)
			helpers.assert_eq(logged(world, "Cannot read typing rollover facts"),
				"error Cannot read typing rollover facts: canonical typing ledger could not be read completely.")
			helpers.assert_eq(#world.publications, 0)
		end)
	end)
end)
