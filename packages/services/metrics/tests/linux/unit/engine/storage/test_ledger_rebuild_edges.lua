--- tests/unit/metrics/engine/storage/test_ledger_rebuild_edges.lua

--- ==============================================================================
--- MODULE: Rows A Rebuild Must Not Over-Read
--- DESCRIPTION:
--- Another device's raw rows may carry a hole, an action this driver does not
--- know or no layout at all. These cases state what the rebuild refuses, what it
--- leaves out of the totals and what it says about rows it had to interpret.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Rebuild = require("metrics.engine.ledger_rebuild")
local Logger = require("core.logger.engine.shim")

local DAY = "2026-11-05"

local function hex(text)
	return (text:gsub(".", function(c) return string.format("%02X", c:byte()) end))
end

--- Walks a store holding one row in one raw table, its columns in query order.
local function walk_one(table_name, values, os_name)
	local store = { query_rows = function(sql)
		if sql:find("FROM devices", 1, true) then return { hex(os_name or "darwin") } end
		if not sql:find("FROM " .. table_name, 1, true) then return {} end
		local fields = {}
		for column in sql:gmatch("hex%(coalesce%(([%w_]+),''%)%)") do fields[#fields + 1] = hex(values[column] or "") end
		return { table.concat(fields, " ") }
	end }
	return Rebuild.walk_device({ store = store, device_id = "other", decrypt = function(value) return value end })
end

local function typing(events_json, layout)
	return walk_one("events_typing", { ts = DAY .. " 09:15:00.000", date = DAY, app = "Safari",
		layout = layout, events_json = events_json })
end

helpers.describe("A typing row with a hole or a foreign shape", function()
	for _, events in ipairs({ '[["a",1,{}],null,["b",1,{}]]', "[5]", "[[5]]" }) do
		it("is refused as a whole: " .. events, function()
			local ok, reason = pcall(typing, events)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("typing event shape refused", 1, true) ~= nil, tostring(reason))
		end)
	end

	it("counts no layout for a row that names none", function()
		local batch = typing('[["a",1,{}]]', "")
		helpers.assert_nil(next(batch.layouts))
	end)
end)

helpers.describe("A system row this driver does not know", function()
	it("adds no sleep to the day", function()
		local batch = walk_one("events_system", { ts = DAY .. " 09:00:00.000", date = DAY, action = "lid_open",
			metadata_json = '{"duration_ms":5000}' })
		helpers.assert_eq(batch.system_day[DAY].sleep_ms, 0)
	end)
end)

helpers.describe("Rows written before the offset column", function()
	it("are reported even when there is only one", function()
		local said, info = {}, Logger.info
		Logger.info = function(_, format, ...) said[#said + 1] = string.format(format, ...) end
		local ok, reason = pcall(walk_one, "events_app_switch",
			{ ts = DAY .. " 09:00:00.000", prev_app = "a", next_app = "b", duration_ms = "10" }, "linux")
		Logger.info = info
		assert(ok, reason)
		helpers.assert_eq(#said, 1)
		helpers.assert_true(said[1]:find("1 row(s)", 1, true) ~= nil, said[1])
	end)
end)

helpers.describe("The derived tables of the schema", function()
	it("accepts a schema with a single one", function()
		helpers.assert_eq(table.concat(Rebuild.derived_tables("CREATE TABLE IF NOT EXISTS agg_one ("), ","), "agg_one")
	end)

	it("says why a schema without any cannot be rebuilt", function()
		local ok, reason = pcall(Rebuild.derived_tables, "CREATE TABLE IF NOT EXISTS events_a (")
		helpers.assert_eq(ok, false)
		helpers.assert_true(reason:find("names no derived table", 1, true) ~= nil, reason)
	end)
end)
