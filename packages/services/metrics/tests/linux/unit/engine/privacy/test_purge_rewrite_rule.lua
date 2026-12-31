--- tests/unit/metrics/engine/privacy/test_purge_rewrite_rule.lua

--- ==============================================================================
--- MODULE: Which Entries A Purge Keeps In data.sql
--- DESCRIPTION:
--- The shared rule replays the shared vectors, and SQLite's own purge triggers
--- agree with it row by row: what the file keeps is what the store keeps.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Maintenance = require("metrics.engine.maintenance")
local Paths = require("core.fs.engine.paths")
local Store = require("tests.support.metrics.engine.storage.real_store")

local function shared(relative)
	local handle = assert(io.open(assert(Paths.shared(relative)), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local CASES = Json.decode(shared("tests/corpus/keystats/purge_rewrite_vectors.json")).cases

local function quoted(value) return value == nil and "NULL" or ("'" .. tostring(value) .. "'") end

--- Every entry of a case in append order, with whether the case keeps it.
local function flat(case)
	local list = {}
	for index, item in ipairs(case.items) do
		local stays = case.stays[index]
		if item.batch then
			for position, entry in ipairs(item.entries) do list[#list + 1] = { entry, stays.entries[position] } end
		elseif not item.rollover then
			list[#list + 1] = { item, stays }
		end
	end
	return list
end

--- The rows the real triggers leave, as "number,number,..." of the case's entries.
local function kept_by_sqlite(case)
	local dir = Store.temp_dir()
	local db = dir .. "/metrics.sqlite"
	local script = { ".output /dev/null", shared("metrics/data/db/schema.sql"), shared("metrics/data/db/media_schema.sql"),
		"INSERT INTO devices (device_id, name, os, host_signature, created_at, updated_at) VALUES ('d', 'd', '"
			.. (case.linux and "linux" or "darwin") .. "', 'h', '2026-01-01 00:00:00', '2026-01-01 00:00:00');" }
	for index, pair in ipairs(flat(case)) do
		local entry = pair[1]
		if entry.ts then
			script[#script + 1] = string.format(
				"INSERT INTO events_typing (device_id, id, ts, date, app, is_fullscreen, in_meeting, mouse_clicks, mouse_scrolls, "
					.. "mouse_distance_px, text, events_json, utc_offset_min) VALUES ('d', %d, '%s', '%s', 'a', 0, 0, 0, 0, 0, '', '[]', %s);",
				index, entry.ts, entry.ts:sub(1, 10), quoted(entry.utc_offset_min))
		end
	end
	script[#script + 1] = shared("metrics/data/db/purge_schema.sql")
	for index, purge in ipairs(case.purges) do
		script[#script + 1] = string.format("INSERT INTO events_system (device_id, id, ts, date, action, metadata_json, "
			.. "utc_offset_min) VALUES ('d', %d, '%s', '%s', 'metrics_purge', '{\"utc\":\"%s\"}', %s);",
			1000 + index, purge.ts, purge.ts:sub(1, 10), purge.utc, quoted(purge.utc_offset_min))
	end
	script[#script + 1] = ".output stdout\nSELECT id FROM events_typing ORDER BY id;"
	local ok, output = pcall(Store.sql, db, table.concat(script, "\n"))
	Store.remove(dir)
	assert(ok, output)
	local kept = {}
	for id in output:gmatch("%d+") do kept[#kept + 1] = id end
	return table.concat(kept, ",")
end

helpers.describe("purge rewrite: what data.sql keeps", function()
	helpers.it("has cases to replay", function()
		helpers.assert_true(#CASES >= 17, "the shared vectors were not read")
	end)

	for _, case in ipairs(CASES) do
		helpers.it("keeps what the shared vectors say when " .. case.name, function()
			helpers.assert_eq(Maintenance.ledger_survivors(case.items, case.purges, case.linux), case.stays)
		end)

		helpers.it("keeps the rows SQLite itself keeps when " .. case.name, function()
			local expected = {}
			for index, pair in ipairs(flat(case)) do
				if pair[1].ts and pair[2] then expected[#expected + 1] = tostring(index) end
			end
			helpers.assert_eq(kept_by_sqlite(case), table.concat(expected, ","))
		end)
	end
end)

helpers.describe("purge rewrite: what the rule refuses", function()
	local ROW = { { ts = "2026-12-26 09:00:00.000" } }
	local TIMES = { ts = "2026-12-26 11:00:00.000", utc = "2026-12-26 10:00:00.000" }

	--- Why the rule refuses these arguments.
	local function refusal(items, purges)
		local ok, failure = pcall(Maintenance.ledger_survivors, items, purges, false)
		helpers.assert_eq(ok, false)
		return tostring(failure)
	end

	helpers.it("names a purge without both its instants, rather than keep or erase by half of them", function()
		for _, purge in ipairs({ "purge", { ts = TIMES.ts }, { utc = TIMES.utc } }) do
			helpers.assert_contains(refusal(ROW, { purge }), "a purge needs its local and UTC instants")
		end
	end)

	helpers.it("names a file or a list of purges that is missing", function()
		helpers.assert_contains(refusal(nil, { TIMES }), "a rewrite needs items and purges")
		helpers.assert_contains(refusal(ROW, nil), "a rewrite needs items and purges")
	end)
end)
