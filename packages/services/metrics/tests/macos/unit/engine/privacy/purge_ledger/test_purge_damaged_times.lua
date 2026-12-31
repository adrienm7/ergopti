--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_damaged_times.lua

--- ==============================================================================
--- MODULE: Regression - A Damaged Purge Row Does Not Erase The History (macOS)
--- DESCRIPTION:
--- A purge row's times were compared as texts. One letter, left by a disk or a
--- sync, sorts after every date: data.sql was rewritten without a single row.
--- The shared vectors say what each damaged row counts for, as SQLite applies it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local LocalTime = require("metrics.engine.local_time")
local Entries = require("metrics.engine.journal.purge_entries")
local Memory = require("tests.support.metrics.purge_rewrite_memory")
local World = require("tests.support.metrics.purge_ledger_world")

local row = World.row

local function cases()
	local handle = assert(io.open(assert(Paths.shared("tests/corpus/keystats/purge_damaged_vectors.json")), "rb"))
	local text = handle:read("a")
	handle:close()
	return Json.decode(text).cases
end

local function literal(value)
	if type(value) == "number" then return string.format("%d", value) end
	return type(value) == "string" and "'" .. value:gsub("'", "''") .. "'" or "NULL"
end

local function purge_statement(ts, metadata, offset)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json, utc_offset_min) "
		.. "VALUES ('d', 9, %s, '2026-12-26', 'metrics_purge', %s, %s);", literal(ts), literal(metadata), literal(offset))
end

helpers.describe("a purge row a disk or a sync damaged, read in data.sql", function()
	helpers.it("has cases to replay", function() helpers.assert_true(#cases() >= 35, "the shared vectors were not read") end)

	for _, case in ipairs(cases()) do
		helpers.it("counts for what the shared vectors say when " .. case.name, function()
			local _, purge = Entries.statement(purge_statement(case.ts, case.metadata_json, case.utc_offset_min))
			if not (type(case.instant) == "table" and case.instant.utc) then return helpers.assert_nil(purge) end
			helpers.assert_eq({ purge.utc, LocalTime.local_ts(purge.ts, purge.utc_offset_min) },
				{ case.instant.utc, case.instant["local"] })
		end)
	end

	helpers.it("leaves the rows of data.sql when it tells no time", function()
		local ledger = "\nBEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_typing (device_id, id, ts, text, utc_offset_min) "
			.. "VALUES ('d', 1, '2026-12-26 09:00:00.000', 'kept', 0);\n" .. purge_statement("z", '{"utc":"z"}', 0) .. "\nCOMMIT;\n"
		local _, purge = Entries.statement(purge_statement("z", '{"utc":"z"}', 0))
		local status, published = Memory.run(ledger, { purge })
		helpers.assert_eq({ status, (published or ledger):find("kept", 1, true) ~= nil }, { "unchanged", true })
	end)
end)

--- Adds a purge row to the history file of a device the world has run.
local function damage(world, device, metadata)
	local statement = purge_statement("z", metadata, 0):gsub("'d', 9", "'" .. world.ids[device] .. "', 9000", 1)
	World.append(world.folder(device) .. "data.sql", "\nBEGIN TRANSACTION;\n" .. statement .. "\nCOMMIT;\n")
end

helpers.describe("the history of a Mac that reads a damaged purge", function()
	for name, metadata in pairs({ ["a letter"] = '{"utc":"z"}', ["metadata cut short"] = '{"utc":"z' }) do
		helpers.it("loses the rows of the sound purge alone, beside one with " .. name, function()
			World.with(function(world)
				world.run({ steps = { { "type", rows = { row(World.BEFORE, World.PURGED), row(World.LATER, "keptstored") } } } })
				world.run({ device = "b", steps = { { "purge" } } })
				damage(world, "b", metadata)
				world.run({ device = "a" })
				local left = world.ledger("a")
				helpers.assert_eq({ left:find("keptstored", 1, true) ~= nil, left:find(World.PURGED, 1, true) ~= nil },
					{ true, false })
			end)
		end)

		helpers.it("still answers that its own purge is done, beside one with " .. name, function()
			World.with(function(world)
				world.run({ device = "b" })
				damage(world, "b", metadata)
				local outcome = world.run({ steps = { { "type", rows = { row(World.BEFORE, World.PURGED) } }, { "purge" } } })
				helpers.assert_eq(outcome.replies, { { ok = true } })
				helpers.assert_eq(world.holding(World.PURGED), {})
			end)
		end)
	end
end)
