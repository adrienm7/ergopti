--- tests/unit/metrics/engine/reader/test_rebuild_snapshot_ownership.lua

--- ==============================================================================
--- MODULE: Who Owns A Rebuild Snapshot
--- DESCRIPTION:
--- A rebuild copies the live statistics, then replaces them. The copy must come
--- from one unchanged source, and each native handle must be given back once: a
--- mixed copy would replace good days with wrong ones, and a handle closed twice
--- or under a pending copy crashes the application.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.reader.rebuild_snapshot"
local OK, BUSY, DONE = 0, 5, 101

local function rows_of(list)
	local index = 0
	return function() index = index + 1; return list[index] end
end

--- The canonical handle: its witness is `world.version` and `world.changes`.
local function scripted_owner(world)
	return { nrows = function(_, sql)
		if sql:find("data_version", 1, true) then return rows_of({ { data_version = world.version } }) end
		return rows_of({ { n = world.changes } })
	end }
end

--- The private database, with one derived table by default.
local function scripted_stage(world)
	local stage = {}
	function stage.exec(_, sql)
		world.staged[#world.staged + 1] = sql
		if world.refused_sql and sql:find(world.refused_sql, 1, true) then return BUSY end
		if sql == "PRAGMA foreign_keys=OFF;" and not world.sticky_keys then world.foreign_keys = 0 end
		return OK
	end
	function stage.nrows(_, sql)
		if sql == "PRAGMA foreign_keys;" then return rows_of({ { foreign_keys = world.foreign_keys } }) end
		if sql:find("sqlite_master", 1, true) then return rows_of({ { sql = world.ddl } }) end
		local list = {}
		for index, name in ipairs(world.columns) do list[index] = { name = name } end
		return rows_of(list)
	end
	function stage.close()
		world.closes = world.closes + 1
		if world.close_raises then error("close lost") end
		return world.close_code
	end
	return stage
end

--- One running copy; `world.on_step(n)` runs before its nth step answers.
local function scripted_backup(world)
	return {
		step = function(_, pages)
			world.steps, world.pages = world.steps + 1, pages
			if world.on_step then world.on_step(world.steps) end
			return world.steps >= world.pages_left and DONE or OK
		end,
		finish = function()
			world.finishes = world.finishes + 1
			if world.finish_raises then error("finish lost") end
			if world.on_finish then world.on_finish() end
			return world.finish_code
		end,
	}
end

--- Every native answer an opening depends on, all favorable by default.
local function new_world(changes)
	local world = { version = 1, changes = 0, foreign_keys = 1, staged = {}, closes = 0, close_code = OK,
		steps = 0, pages_left = 2, finishes = 0, finish_code = OK, opened = 0, acquired = 0, released = 0,
		ddl = "CREATE TABLE agg (device_id, date, v)", columns = { "device_id", "date", "v" } }
	for name, value in pairs(changes or {}) do world[name] = value end
	world.owner = scripted_owner(world)
	world.current = world.owner
	world.lease = {
		acquire = function() world.acquired = world.acquired + 1; return not world.lease_refused end,
		release = function()
			world.released = world.released + 1
			if world.release_raises then error("release lost") end
			return not world.release_refused
		end,
	}
	world.sqlite = { OK = OK, DONE = DONE,
		open = function()
			world.opened = world.opened + 1
			return not world.no_stage and scripted_stage(world) or nil
		end,
		backup_init = function()
			if world.no_backup then return nil end
			return scripted_backup(world)
		end }
	return world
end

local function with_module(body)
	helpers.with_fresh_modules({ MODULE }, function() body(require(MODULE)) end)
end

local function open(Snapshot, world)
	return Snapshot.open(world.owner, world.sqlite, { "agg" }, function() return world.current end, world.pace,
		function() return 0 end, function(cleanup) world.cleanup = cleanup end, world.lease)
end

helpers.describe("a rebuild snapshot that cannot start", function()
	helpers.it("opens nothing without every capability and the live writer handle", function()
		for name, spoil in pairs({
			backup = function(world) world.sqlite.backup_init = nil end,
			writer = function(world) world.current = {} end,
		}) do
			with_module(function(Snapshot)
				local world = new_world()
				spoil(world)
				helpers.assert_eq({ open(Snapshot, world) }, { nil, "snapshot capabilities unavailable" }, name)
				helpers.assert_eq(world.opened, 0, name)
			end)
		end
		with_module(function(Snapshot)
			local world = new_world()
			helpers.assert_eq({ Snapshot.open(world.owner, world.sqlite, { "agg" }, nil) },
				{ nil, "snapshot capabilities unavailable" })
		end)
	end)

	helpers.it("says that the private database did not open, and may try again", function()
		with_module(function(Snapshot)
			helpers.assert_eq({ open(Snapshot, new_world({ no_stage = true })) },
				{ nil, "cannot open private snapshot" })
			helpers.assert_type((open(Snapshot, new_world())), "table")
		end)
	end)

	helpers.it("returns no lease it never had, and closes what it opened", function()
		for _, case in ipairs({
			{ { version = -1 }, "cannot observe source revision", 0 },
			{ { lease_refused = true }, "cannot lease source handle", 0 },
			{ { no_backup = true }, "cannot start source snapshot", 1 },
		}) do
			with_module(function(Snapshot)
				local world = new_world(case[1])
				local snapshot, reason, poisoned = open(Snapshot, world)
				helpers.assert_eq({ snapshot == nil, reason, poisoned }, { true, "snapshot refused: " .. case[2], false })
				helpers.assert_eq({ world.released, world.closes, world.finishes }, { case[3], 1, 0 }, case[2])
			end)
		end
	end)
end)

helpers.describe("a source that changes while it is copied", function()
	--- What each kind of change does to the source.
	local CHANGES = {
		["another process wrote"] = function(world) world.version = 2 end,
		["this process wrote"] = function(world) world.changes = 1 end,
		["the writer was replaced"] = function(world) world.current = {} end,
	}

	helpers.it("stops the copy at the page where it changed", function()
		for name, change in pairs(CHANGES) do
			with_module(function(Snapshot)
				local world = new_world({ pages_left = 3 })
				world.pace = function() change(world) end
				local snapshot, reason = open(Snapshot, world)
				helpers.assert_nil(snapshot, name)
				helpers.assert_eq(reason, "snapshot refused: source changed during snapshot", name)
				helpers.assert_eq({ world.steps, world.finishes, world.released, world.closes }, { 1, 1, 1, 1 }, name)
			end)
		end
	end)

	helpers.it("refuses a copy whose source changed on the last page", function()
		for name, change in pairs(CHANGES) do
			with_module(function(Snapshot)
				local world = new_world()
				world.on_finish = function() change(world) end
				local snapshot, reason = open(Snapshot, world)
				helpers.assert_nil(snapshot, name)
				helpers.assert_eq(reason, "snapshot refused: source changed after snapshot", name)
				helpers.assert_eq({ world.finishes, world.released, world.closes }, { 1, 1, 1 }, name)
			end)
		end
	end)

	helpers.it("has no revision unless both of its numbers are known", function()
		with_module(function(Snapshot)
			for _, unknown in ipairs({ { version = -1 }, { changes = -1 } }) do
				helpers.assert_nil(Snapshot.witness(new_world(unknown).owner))
			end
			helpers.assert_eq(Snapshot.witness(new_world({ version = 4, changes = 9 }).owner), { version = 4, changes = 9 })
		end)
	end)
end)

helpers.describe("a private copy that is not usable", function()
	helpers.it("is refused with the step that failed, and given back whole", function()
		for _, case in ipairs({
			{ { finish_code = BUSY }, "source snapshot finish refused" },
			{ { refused_sql = "foreign_keys=OFF" }, "cannot configure staging constraints" },
			{ { sticky_keys = true }, "staging constraints remain enabled" },
			{ { refused_sql = "CREATE TEMP TABLE" }, "cannot create isolated derived table" },
			{ { ddl = "CREATE VIEW agg AS SELECT 1" }, "cannot create isolated derived table" },
			{ { columns = { "device_id", "date", "v; DROP" } }, "invalid derived column" },
			{ { columns = { "device_id", "date", 5 } }, "invalid derived column" },
			{ { columns = { "date", "v" } }, "derived table agg has no device_id and date columns" },
			{ { columns = { "device_id", "v" } }, "derived table agg has no device_id and date columns" },
		}) do
			with_module(function(Snapshot)
				local world = new_world(case[1])
				local snapshot, reason = open(Snapshot, world)
				helpers.assert_nil(snapshot, case[2])
				helpers.assert_eq(reason, "snapshot refused: " .. case[2])
				helpers.assert_eq({ world.finishes, world.released, world.closes }, { 1, 1, 1 }, case[2])
				helpers.assert_type((open(Snapshot, new_world())), "table", "a clean refusal keeps nothing out")
			end)
		end
	end)

	helpers.it("holds the derived tables apart from the copied ones, with their columns in order", function()
		with_module(function(Snapshot)
			local world = new_world()
			local snapshot = open(Snapshot, world)
			helpers.assert_eq(world.staged, { "PRAGMA foreign_keys=OFF;", "CREATE TEMP TABLE agg (device_id, date, v)" })
			helpers.assert_eq(snapshot.columns, { agg = { "device_id", "date", "v" } })
			helpers.assert_eq(snapshot.captured, { version = 1, changes = 0 })
			helpers.assert_eq(world.released, 1, "the source is free as soon as it is copied")
		end)
	end)
end)

helpers.describe("giving a rebuild snapshot back", function()
	helpers.it("closes the private database once, however often it is asked", function()
		with_module(function(Snapshot)
			local world = new_world()
			local snapshot = open(Snapshot, world)
			helpers.assert_eq(world.closes, 0)
			helpers.assert_eq({ Snapshot.close(snapshot), Snapshot.close(snapshot), world.cleanup() }, { true, true, true })
			helpers.assert_eq({ world.closes, world.finishes, world.released }, { 1, 1, 1 })
		end)
	end)

	helpers.it("ends a running copy before it frees the source and the private database", function()
		with_module(function(Snapshot)
			local world, answers = new_world({ pages_left = 3 }), {}
			world.pace = function()
				answers[#answers + 1] = world.cleanup()
				world.current = nil
			end
			helpers.assert_nil((open(Snapshot, world)))
			helpers.assert_eq(answers, { true })
			helpers.assert_eq({ world.finishes, world.released, world.closes }, { 1, 1, 1 })
		end)
	end)

	helpers.it("never answers yes for a handle it could not give back, and starts nothing after", function()
		for name, refusal in pairs({
			["a refused close"] = { close_code = BUSY },
			["a lost close"] = { close_raises = true },
		}) do
			with_module(function(Snapshot)
				local world = new_world(refusal)
				open(Snapshot, world)
				helpers.assert_eq({ world.cleanup(), world.cleanup() }, { false, false }, name)
				helpers.assert_eq(world.closes, 1, name)
				local later = new_world()
				helpers.assert_eq({ open(Snapshot, later) }, { nil, "snapshot capabilities unavailable" }, name)
				helpers.assert_eq(later.opened, 0, name)
			end)
		end
	end)

	helpers.it("reports the live handle as unsafe when its lease does not come back", function()
		for name, refusal in pairs({ refused = { release_refused = true }, lost = { release_raises = true } }) do
			with_module(function(Snapshot)
				local world = new_world(refusal)
				local snapshot, reason, poisoned = open(Snapshot, world)
				helpers.assert_eq({ snapshot == nil, reason, poisoned },
					{ true, "snapshot refused: cannot release source lease", true }, name)
				helpers.assert_eq(world.cleanup(), false, name)
				helpers.assert_eq(world.closes, 1, name)
				helpers.assert_eq({ open(Snapshot, new_world()) }, { nil, "snapshot capabilities unavailable" }, name)
			end)
		end
	end)
end)

helpers.describe("a copy whose end is unknown", function()
	--- Tells whether the native copy survives a collection, which would end it again.
	local function survives(world)
		local held = setmetatable({}, { __mode = "v" })
		local backup_init = world.sqlite.backup_init
		world.sqlite.backup_init = function() held.backup = backup_init(); return held.backup end
		return function()
			collectgarbage()
			collectgarbage()
			return held.backup ~= nil
		end
	end

	helpers.it("keeps its databases open, since the copy may still use them", function()
		with_module(function(Snapshot)
			local world = new_world({ finish_raises = true })
			local alive = survives(world)
			local snapshot, reason = open(Snapshot, world)
			helpers.assert_eq({ snapshot == nil, reason }, { true, "snapshot refused: source snapshot finish uncertain" })
			helpers.assert_eq({ world.cleanup(), world.closes, world.released, world.finishes }, { false, 0, 0, 1 })
			world.cleanup = nil
			helpers.assert_true(alive(), "the unfinished copy is not collected")
			helpers.assert_eq({ open(Snapshot, new_world()) }, { nil, "snapshot capabilities unavailable" })
		end)
	end)

	helpers.it("keeps them open too when the copy was canceled half way", function()
		with_module(function(Snapshot)
			local world, answers = new_world({ pages_left = 3, finish_raises = true }), {}
			local alive = survives(world)
			world.pace = function()
				answers = { world.cleanup(), world.cleanup() }
				world.current = nil
			end
			helpers.assert_nil((open(Snapshot, world)))
			helpers.assert_eq(answers, { false, false })
			helpers.assert_eq({ world.closes, world.released, world.finishes }, { 0, 0, 1 })
			world.cleanup, world.pace = nil, nil
			helpers.assert_true(alive(), "the unfinished copy is not collected")
			helpers.assert_eq({ open(Snapshot, new_world()) }, { nil, "snapshot capabilities unavailable" })
		end)
	end)
end)

helpers.describe("a cursor committed on a handle that can no longer be checked", function()
	helpers.it("is rolled back, and nothing is claimed as published", function()
		with_module(function(Snapshot)
			local world, ran = new_world(), {}
			local snapshot = open(Snapshot, world)
			snapshot.tables = {}
			world.owner.errmsg = function() return "not an error" end
			world.owner.exec = function(_, sql)
				ran[#ran + 1] = sql
				if sql == "UPDATE progress;" then world.changes = -1 end
				return OK
			end
			local nrows = world.owner.nrows
			world.owner.nrows = function(self, sql)
				if sql:find("MIN(day)", 1, true) then return rows_of({}) end
				return nrows(self, sql)
			end
			snapshot.db.nrows = function() return rows_of({}) end
			helpers.assert_eq({ Snapshot.publish(snapshot, "'m'", "UPDATE progress;") }, { false, nil, false,
				"published source witness unavailable after 0 published day(s) (publish the cursor)" })
			helpers.assert_eq(ran, { "BEGIN IMMEDIATE;", "UPDATE progress;", "ROLLBACK;" })
		end)
	end)
end)

helpers.describe("a copy given back by a cancellation", function()
	helpers.it("is not touched again when the pause ends", function()
		with_module(function(Snapshot)
			local world = new_world({ pages_left = 3 })
			world.pace = function() world.cleanup() end
			local snapshot, reason = Snapshot.open(world.owner, world.sqlite, { "agg" }, function() return world.current end,
				world.pace, function() return 0 end, function(cleanup) world.cleanup = cleanup end, world.lease)
			helpers.assert_eq(snapshot, nil)
			helpers.assert_true(type(reason) == "string")
			helpers.assert_eq({ world.steps, world.finishes, world.closes }, { 1, 1, 1 })
		end)
	end)
end)
