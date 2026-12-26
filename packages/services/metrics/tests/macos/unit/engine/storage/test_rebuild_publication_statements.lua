--- tests/unit/metrics/engine/storage/test_rebuild_publication_statements.lua

--- ==============================================================================
--- MODULE: Rebuilt Partition Publication
--- DESCRIPTION:
--- What publication runs on the canonical handle, day by day: the rows it
--- writes keep their value and type, a refusal rolls back and names its step,
--- and a handle it cannot roll back is reported as poisoned.
--- ==============================================================================

local helpers = require("tests.helpers")

local SQLITE = { OK = 0, DONE = 101 }

local function iterator(rows)
	local index = 0
	return function() index = index + 1 return rows[index] end
end

--- A canonical handle and a staging handle over scripted days.
--- @param world table { days = { day = rows }, fail = fragment|nil }
local function fixture(world)
	world.sql, world.changes, world.paces, world.time = {}, 0, 0, 0
	local function next_day(sql)
		local after = sql:match("date>'([^']+)'")
		local found
		for day in pairs(world.days) do
			if (not after or day > after) and (not found or day < found) then found = day end
		end
		return found
	end
	local owner = {
		exec = function(_, sql)
			table.insert(world.sql, sql)
			if world.fail and sql:find(world.fail, 1, true) then return 1 end
			if sql == "ROLLBACK;" and world.rollback then return world.rollback end
			return SQLITE.OK
		end,
		errmsg = function() return "engine said no" end,
		nrows = function(_, sql)
			if sql:find("data_version") then return iterator({ { data_version = world.version or 1 } }) end
			if sql:find("total_changes") then return iterator({ { n = world.changes } }) end
			return iterator({ {} })
		end,
	}
	local stage = { nrows = function(_, sql)
		if sql:find("SELECT MIN") then return iterator({ { day = next_day(sql) } }) end
		return iterator(world.days[sql:match("date='([^']+)'")])
	end }
	local snapshot = { owner = owner, db = stage, sqlite = SQLITE, tables = { "agg" },
		columns = { agg = { "device_id", "date", "v" } }, captured = { version = 1, changes = 0 },
		current = function() return world.current or owner end,
		pace = function() world.paces = world.paces + 1 end,
		clock = function() world.time = world.time + (world.tick or 7) return world.time end }
	return snapshot
end

local function load_module()
	package.loaded["metrics.engine.reader.rebuild_snapshot"] = nil
	return require("metrics.engine.reader.rebuild_snapshot")
end

local function days()
	return {
		["2026-01-02"] = { { device_id = "d", date = "2026-01-02", v = 3 },
			{ device_id = "d", date = "2026-01-02", v = 0.5 } },
		["2026-01-01"] = { { device_id = "d", date = "2026-01-01", v = "it's" },
			{ device_id = "d", date = "2026-01-01" } },
		["2026-01-03"] = {},
	}
end

helpers.describe("publishing a rebuilt partition", function()
	helpers.it("replaces one day per transaction in date order, then the cursor", function()
		local world = { days = days() }
		local snapshot = fixture(world)
		local ok, witness, poisoned, detail = load_module().publish(snapshot, "'d'", "UPDATE cursor;")
		helpers.assert_eq({ ok, poisoned }, { true, false })
		helpers.assert_eq(witness, { version = 1, changes = 0 })
		helpers.assert_eq({ detail.days, detail.longest_ns, world.paces }, { 3, 7, 3 })
		local function delete(day) return "DELETE FROM main.agg WHERE device_id='d' AND date='" .. day .. "';" end
		local insert = "INSERT INTO main.agg(device_id,date,v) VALUES "
		helpers.assert_eq(world.sql, {
			"BEGIN IMMEDIATE;", delete("2026-01-01"),
			insert .. "('d','2026-01-01','it''s'),('d','2026-01-01',NULL);", "COMMIT;",
			"BEGIN IMMEDIATE;", delete("2026-01-02"),
			insert .. "('d','2026-01-02',3),('d','2026-01-02',0.5);", "COMMIT;",
			"BEGIN IMMEDIATE;", delete("2026-01-03"), "COMMIT;",
			"BEGIN IMMEDIATE;", "UPDATE cursor;", "COMMIT;",
		})
	end)

	for _, case in ipairs({
		{ fail = "BEGIN", says = "publish transaction refused: engine said no", rollback = false },
		{ fail = "DELETE", says = "old rows of agg could not be removed", rollback = true },
		{ fail = "INSERT", says = "new rows of agg could not be inserted: engine said no", rollback = true },
		{ fail = "COMMIT", says = "publish commit refused: engine said no", rollback = true },
		{ fail = "UPDATE cursor", says = "cursor publication refused: engine said no", rollback = true },
	}) do
		helpers.it("rolls back and names a refused " .. case.fail, function()
			local world = { days = days(), fail = case.fail }
			local ok, witness, poisoned, detail = load_module().publish(fixture(world), "'d'", "UPDATE cursor;")
			helpers.assert_eq({ ok, witness == nil, poisoned }, { false, true, false })
			helpers.assert_true(detail:find(case.says .. " after ", 1, true) == 1, detail)
			helpers.assert_eq(world.sql[#world.sql] == "ROLLBACK;", case.rollback)
		end)
	end

	helpers.it("refuses a changed handle, source or unwritable value without committing", function()
		for _, change in ipairs({
			{ current = {}, says = "the canonical writer handle changed" },
			{ version = 2, says = "source changed" },
			{ value = math.huge, says = "non-finite derived value" },
			{ value = 0 / 0, says = "non-finite derived value" },
			{ value = -math.huge, says = "non-finite derived value" },
			{ value = true, says = "unsupported derived value type boolean" },
		}) do
			local world = { days = days(), current = change.current, version = change.version }
			if change.value ~= nil then world.days["2026-01-01"][1].v = change.value end
			local ok, _, _, detail = load_module().publish(fixture(world), "'d'")
			helpers.assert_eq(ok, false, change.says)
			helpers.assert_true(detail:find(change.says, 1, true) == 1, detail)
			helpers.assert_true(detail:find("after 0 published day(s) (publish day 2026-01-01)", 1, true) ~= nil, detail)
			for _, sql in ipairs(world.sql) do helpers.assert_true(sql ~= "COMMIT;") end
		end
	end)

end)

helpers.describe("publication safety", function()
	helpers.it("reports a handle it cannot roll back as poisoned", function()
		local Snapshot = load_module()
		local _, _, poisoned = Snapshot.publish(fixture({ days = days(), fail = "DELETE", rollback = 1 }), "'d'")
		helpers.assert_eq(poisoned, true)
		load_module()
	end)

	helpers.it("compares witnesses on both numbers", function()
		local Snapshot = load_module()
		local seen = { version = 1, changes = 2 }
		helpers.assert_true(Snapshot.same(seen, { version = 1, changes = 2 }))
		for _, other in ipairs({ { version = 2, changes = 2 }, { version = 1, changes = 3 } }) do
			helpers.assert_eq(Snapshot.same(seen, other), false)
		end
		helpers.assert_true(not Snapshot.same(nil, seen))
		local function witness_of(version, count)
			return Snapshot.witness({ nrows = function(_, sql)
				local field = sql:find("data_version") and "data_version" or "n"
				local rows = {}
				for _ = 1, count do rows[#rows + 1] = { [field] = version } end
				return iterator(rows)
			end })
		end
		helpers.assert_eq(witness_of(0, 1), { version = 0, changes = 0 })
		for _, bad in ipairs({ { -1, 1 }, { 1.5, 1 }, { 1, 0 }, { 1, 2 } }) do
			helpers.assert_nil(witness_of(bad[1], bad[2]))
		end
	end)
end)
