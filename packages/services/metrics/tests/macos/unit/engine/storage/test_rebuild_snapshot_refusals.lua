--- tests/unit/metrics/engine/storage/test_rebuild_snapshot_refusals.lua

--- ==============================================================================
--- MODULE: Rebuild Snapshot Refusals
--- DESCRIPTION:
--- What opening and publishing a rebuild snapshot answer when a native step is
--- refused, and which refusals keep every later rebuild out until a restart.
--- ==============================================================================

local helpers = require("tests.helpers")

local SQLITE_OK, SQLITE_BUSY, SQLITE_DONE = 0, 5, 101

local function iterator(rows)
	local index = 0
	return function() index = index + 1; return rows[index] end
end

--- Scripted native handles. `script` names what refuses:
--- steps (backup answers), finish ("raise"), stage_close, release, columns, ddl.
local function native(script)
	local world = { steps = 0, foreign_keys = 1 }
	local steps = script.steps or { SQLITE_OK, SQLITE_DONE }
	world.owner = { nrows = function(_, sql)
		if sql:find("data_version", 1, true) then return iterator({ { data_version = 1 } }) end
		return iterator({ { n = 0 } })
	end }
	local stage = {
		exec = function(_, sql)
			if sql:find("foreign_keys=OFF", 1, true) then world.foreign_keys = 0 end
			return SQLITE_OK
		end,
		close = function() return script.stage_close or SQLITE_OK end,
		nrows = function(_, sql)
			if sql:find("PRAGMA foreign_keys", 1, true) then
				return iterator({ { foreign_keys = world.foreign_keys } })
			end
			if sql:find("sqlite_master", 1, true) then
				return iterator(script.ddl or { { sql = "CREATE TABLE agg (device_id, date)" } })
			end
			if not sql:find("table_info%(agg%)") then return iterator({}) end
			local rows = {}
			for _, name in ipairs(script.columns or { "device_id", "date" }) do rows[#rows + 1] = { name = name } end
			return iterator(rows)
		end,
	}
	world.sqlite = { OK = SQLITE_OK, DONE = SQLITE_DONE, open = function() return stage end,
		backup_init = function()
			return {
				step = function() world.steps = world.steps + 1; return steps[world.steps] end,
				finish = function()
					if script.finish == "raise" then error("finish lost") end
					return SQLITE_OK
				end,
			}
		end }
	world.lease = { acquire = function() return true end,
		release = function() return script.release ~= false end }
	return world
end

--- Opens a snapshot of the table "agg" with a freshly loaded module.
local function open(Snapshot, world, register)
	return Snapshot.open(world.owner, world.sqlite, { "agg" }, function() return world.owner end, nil,
		function() return 0 end, register, world.lease)
end

local function fresh()
	package.loaded["metrics.engine.reader.rebuild_snapshot"] = nil
	local Snapshot = require("metrics.engine.reader.rebuild_snapshot")
	package.loaded["metrics.engine.reader.rebuild_snapshot"] = nil
	return Snapshot
end

helpers.describe("rebuild snapshot: opening", function()
	helpers.it("copies every page and hands its cleanup to the caller", function()
		local Snapshot, world, cleanup = fresh(), native({}), nil
		local snapshot, reason = open(Snapshot, world, function(fn) cleanup = fn end)
		helpers.assert_type(snapshot, "table", tostring(reason))
		helpers.assert_eq(world.steps, 2)
		helpers.assert_eq(world.foreign_keys, 0)
		helpers.assert_type(cleanup, "function")
		helpers.assert_eq(cleanup(), true)
	end)

	for _, case in ipairs({
		{ name = "a page is refused", script = { steps = { SQLITE_BUSY, SQLITE_DONE } }, says = "step refused" },
		{ name = "a derived table is missing", script = { ddl = {} }, says = "missing derived table" },
		{ name = "a table cannot be replaced by day", script = { columns = { "device_id", "n" } },
			says = "no device_id and date" },
	}) do
		helpers.it("refuses, saying so, when " .. case.name, function()
			local snapshot, reason = open(fresh(), native(case.script))
			helpers.assert_nil(snapshot)
			helpers.assert_true(reason:find(case.says, 1, true) ~= nil, reason)
		end)
	end
end)

helpers.describe("rebuild snapshot: a native owner it cannot account for", function()
	for _, case in ipairs({
		{ name = "the staging database does not close", script = { steps = { SQLITE_BUSY }, stage_close = 1 } },
		{ name = "the source lease is not given back", script = { release = false } },
		{ name = "the copy cannot be finished after a refusal",
			script = { steps = { SQLITE_BUSY }, finish = "raise" } },
	}) do
		helpers.it("opens no other snapshot after " .. case.name, function()
			local Snapshot = fresh()
			helpers.assert_nil((open(Snapshot, native(case.script))))
			local again, reason = open(Snapshot, native({}))
			helpers.assert_nil(again)
			helpers.assert_eq(reason, "snapshot capabilities unavailable")
		end)
	end

	helpers.it("does not report a cleanup while an unfinished copy is still held", function()
		local Snapshot, cleanup = fresh(), nil
		helpers.assert_nil((open(Snapshot, native({ finish = "raise" }), function(fn) cleanup = fn end)))
		helpers.assert_eq(cleanup(), false)
	end)
end)

helpers.describe("rebuild snapshot: publishing", function()
	helpers.it("publishes nothing from a day that is not a calendar text", function()
		local world = native({})
		local snapshot = open(fresh(), world)
		local answered = false
		world.owner.exec = function() return SQLITE_OK end
		world.owner.nrows = function(_, sql)
			if sql:find("data_version", 1, true) then return iterator({ { data_version = 1 } }) end
			if sql:find("total_changes", 1, true) then return iterator({ { n = 0 } }) end
			if answered then return iterator({}) end
			answered = true
			return iterator({ { day = 20260101 } })
		end
		snapshot.db.nrows = function() return iterator({}) end
		local published, _, _, detail = fresh().publish(snapshot, "'d'")
		helpers.assert_eq(published, false)
		helpers.assert_true(detail:find("not text", 1, true) ~= nil, detail)
	end)
end)
