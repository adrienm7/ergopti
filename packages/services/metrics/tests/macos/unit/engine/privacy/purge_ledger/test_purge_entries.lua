--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_entries.lua

--- ==============================================================================
--- MODULE: What A Purge Reads In One Statement Or One Journal Line
--- DESCRIPTION:
--- A row is judged by the instant it holds, a tombstone erases, and what holds no
--- instant is unparsable: it then follows the row before it instead of stopping
--- the whole purge or outliving it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Entries = require("metrics.engine.journal.purge_entries")
local Maintenance = require("metrics.engine.maintenance")

local UNPARSABLE = { unparsable = true }
local TS, UTC = "2026-12-26 11:00:00.000", "2026-12-26 10:00:00.000"
local PURGE = { ts = TS, utc = UTC, utc_offset_min = 60 }

--- A device one hour east of UTC, all year.
local ZONE = {
	local_fields = function(epoch) return os.date("!*t", epoch + 3600) end,
	local_epoch = function(fields)
		-- 26 December 2026 at midnight UTC, the only day these lines stamp
		return 1798243200 + fields.hour * 3600 + fields.min * 60 + fields.sec - 3600
	end,
}

--- @return string statement One identified row whose other values are SQL literals.
local function insert(name, columns)
	local names, values = { "device_id", "id" }, { "'d'", "1" }
	for _, column in ipairs(columns) do names[#names + 1], values[#values + 1] = column[1], column[2] end
	return string.format("INSERT OR IGNORE INTO %s (%s) VALUES (%s);", name, table.concat(names, ", "),
		table.concat(values, ", "))
end

local function quoted(text) return "'" .. text .. "'" end

--- @return table read { entry, purge } of a system row.
local function system_row(ts, action, metadata)
	return { Entries.statement(insert("events_system", { { "ts", ts }, { "action", action },
		{ "metadata_json", metadata }, { "utc_offset_min", "60" } })) }
end

helpers.describe("a statement of data.sql read by a purge", function()
	helpers.it("is a row at its stored instant and offset", function()
		helpers.assert_eq({ Entries.statement(insert("events_typing", { { "ts", quoted(TS) }, { "utc_offset_min", "60" } })) },
			{ { ts = TS, utc_offset_min = 60 } })
		helpers.assert_eq({ Entries.statement(insert("events_typing", { { "ts", quoted(TS) }, { "utc_offset_min", "NULL" } })) },
			{ { ts = TS } })
	end)

	helpers.it("is unparsable when its row holds no instant", function()
		for _, ts in ipairs({ "NULL", "5" }) do
			helpers.assert_eq({ Entries.statement(insert("events_typing", { { "ts", ts }, { "text", "'secret'" } })) },
				{ UNPARSABLE }, ts)
		end
		helpers.assert_eq({ Entries.statement(insert("events_typing", { { "text", "'secret'" } })) }, { UNPARSABLE })
	end)

	helpers.it("is a tombstone with both its instants", function()
		helpers.assert_eq(system_row(quoted(TS), "'metrics_purge'", '\'{"utc":"' .. UTC .. '"}\''),
			{ { tombstone = PURGE }, PURGE })
	end)

	helpers.it("is an ordinary row for any other system action, whatever it carries", function()
		for _, metadata in ipairs({ "NULL", '\'{"utc":"' .. UTC .. '"}\'' }) do
			helpers.assert_eq(system_row(quoted(TS), "'wake'", metadata), { { ts = TS, utc_offset_min = 60 } }, metadata)
		end
	end)

	helpers.it("is an ordinary row when another table names the purge action", function()
		helpers.assert_eq({ Entries.statement(insert("events_shortcuts", { { "ts", quoted(TS) },
			{ "action", "'metrics_purge'" }, { "metadata_json", '\'{"utc":"' .. UTC .. '"}\'' } })) }, { { ts = TS } })
	end)

	helpers.it("is a tombstone at its own time when its UTC instant cannot be read", function()
		local own = { ts = TS, utc = TS, utc_offset_min = 60 }
		for _, metadata in ipairs({ "NULL", "'{'", "'7'", "'{}'", "'{\"utc\":7}'", "'{\"utc\":\"z\"}'" }) do
			helpers.assert_eq(system_row(quoted(TS), "'metrics_purge'", metadata), { { tombstone = own }, own }, metadata)
		end
	end)

	helpers.it("is a tombstone at its UTC instant when its own time cannot be read", function()
		local utc = { ts = UTC, utc = UTC }
		for _, ts in ipairs({ "NULL", "5", "'z'", "'2027-02-30 10:00:00.000'" }) do
			helpers.assert_eq(system_row(ts, "'metrics_purge'", '\'{"utc":"' .. UTC .. '"}\''), { { tombstone = utc }, utc }, ts)
		end
	end)

	helpers.it("erases nothing as a tombstone that tells no time", function()
		for _, ts in ipairs({ "NULL", "5", "'z'", "'2027-02-30 10:00:00.000'" }) do
			for _, metadata in ipairs({ "NULL", "'{'", "'{\"utc\":\"z\"}'" }) do
				helpers.assert_eq(system_row(ts, "'metrics_purge'", metadata), { UNPARSABLE }, ts .. " " .. metadata)
			end
		end
	end)
end)

helpers.describe("a journal line read by a purge", function()
	helpers.it("is a row in UTC with the offset of its instant", function()
		helpers.assert_eq({ Entries.journal_line('{"type":"typing","timestamp":"' .. TS .. '"}', ZONE) },
			{ { ts = UTC, utc_offset_min = 60 } })
	end)

	helpers.it("is unparsable when it is cut short or holds no timestamp", function()
		for _, line in ipairs({ '{"type":"typing","timesta', "7", '{"text":"secret"}', '{"timestamp":7}',
			'{"timestamp":"yesterday","text":"secret"}', '{"timestamp":"","text":"secret"}' }) do
			helpers.assert_eq({ Entries.journal_line(line, ZONE) }, { UNPARSABLE }, line)
		end
	end)

	helpers.it("is a tombstone with both its instants", function()
		local purge = { ts = UTC, utc = UTC, utc_offset_min = 60 }
		helpers.assert_eq({ Entries.journal_line('{"action":"metrics_purge","timestamp":"' .. TS .. '","utc":"' .. UTC .. '"}',
			ZONE) }, { { tombstone = purge }, purge })
	end)

	helpers.it("is a tombstone at the time that can be read", function()
		local own = { ts = UTC, utc = UTC, utc_offset_min = 60 }
		for _, utc in ipairs({ "", ',"utc":7', ',"utc":"z"' }) do
			helpers.assert_eq({ Entries.journal_line('{"action":"metrics_purge","timestamp":"' .. TS .. '"' .. utc .. "}", ZONE) },
				{ { tombstone = own }, own }, utc)
		end
		local told = { ts = UTC, utc = UTC }
		for _, stamp in ipairs({ "", '"timestamp":"z",', '"timestamp":7,', '"timestamp":"2026-14-26 11:00:00.000",' }) do
			helpers.assert_eq({ Entries.journal_line("{" .. stamp .. '"action":"metrics_purge","utc":"' .. UTC .. '"}', ZONE) },
				{ { tombstone = told }, told }, stamp)
		end
	end)

	helpers.it("erases nothing as a tombstone that tells no time", function()
		for _, stamp in ipairs({ "", '"timestamp":"z",', '"timestamp":"2026-14-26 11:00:00.000",' }) do
			helpers.assert_eq({ Entries.journal_line("{" .. stamp .. '"action":"metrics_purge","utc":"z"}', ZONE) },
				{ UNPARSABLE }, stamp)
		end
	end)

	helpers.it("is an ordinary row without the purge action", function()
		for _, fields in ipairs({ '"action":"wake","utc":"' .. UTC .. '"', '"utc":"' .. UTC .. '"' }) do
			helpers.assert_eq({ Entries.journal_line('{"timestamp":"' .. TS .. '",' .. fields .. "}", ZONE) },
				{ { ts = UTC, utc_offset_min = 60 } }, fields)
		end
	end)
end)

helpers.describe("text without a readable instant", function()
	helpers.it("goes with the purged row before it and stays after a kept one", function()
		local later = '{"timestamp":"2026-12-26 11:00:01.000","text":"kept"}'
		local lines = { '{"timestamp":"yesterday"}', '{"timestamp":"' .. TS .. '"}', '{"timestamp":"yesterday"}', "torn",
			later, '{"timestamp":"yesterday"}', "torn" }
		local entries = {}
		for index, line in ipairs(lines) do entries[index] = Entries.journal_line(line, ZONE) end
		helpers.assert_eq(Maintenance.ledger_survivors(entries, { PURGE }, false),
			{ false, false, false, false, true, true, true })
	end)
end)
