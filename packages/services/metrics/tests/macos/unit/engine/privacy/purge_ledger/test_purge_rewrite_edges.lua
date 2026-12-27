--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_rewrite_edges.lua

--- ==============================================================================
--- MODULE: The Rewrite Of data.sql At Its Edges
--- DESCRIPTION:
--- The end of the file, the answers a later append changes and the work a slice
--- does. A copy started again for nothing holds the ledger longer; one that goes
--- on with old answers keeps purged text or loses a row.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rewrite = require("metrics.engine.journal.purge_rewrite")

local PURGE = { ts = "2030-01-01 10:00:00.000", utc = "2030-01-01 10:00:00.000" }
local OLD, LATER, NEWEST, LAST = "2029-01-01 10:00:00.000", "2031-01-01 10:00:00.000", "2032-01-01 10:00:00.000",
	"2033-01-01 10:00:00.000"
local HEADER = "-- this Mac's metrics; schema_version 2\nPRAGMA foreign_keys = OFF;\n"
local ROLLOVER = "\n-- === day rollover 2031-01-01 -> 2031-01-02 ===\n"
local NEXT_ROLLOVER = "\n-- === day rollover 2031-01-02 -> 2031-01-03 ===\n"
local BLOCK = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")
local LIMIT = 900
--- Far more reads or looks at the clock than any case needs: a slice that goes on past it never ends.
local MOST_READS, MOST_LOOKS = 500, 20000

local function typed(ts, text)
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id, ts, text, utc_offset_min) VALUES "
		.. "('d', 1, '%s', '%s', 0);", ts, text)
end

local function tombstone(ts)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, action, metadata_json, "
		.. "utc_offset_min) VALUES ('d', 2, '%s', 'metrics_purge', '{\"utc\":\"%s\"}', 0);", ts, ts)
end

--- One committed batch of rows, empty without any.
local function batch(to, ...)
	local rows = table.concat({ ... }, "\n")
	return string.format("\n-- === ingest batch 2031-01-01 11:00:00.000 (offset 0 -> %d, 1 entry(ies)) ===\n"
		.. "BEGIN TRANSACTION;\n%s%sCOMMIT;\n", to, rows, rows ~= "" and "\n" or "")
end

--- A ledger in memory and the rewrite over it.
--- @param options table|nil { budget_ms, frozen = true for a clock that stands still }
--- @return table world { source, stage, published, wait, writes, reads, discards, step, run }
local function open(source, options)
	options = options or {}
	local world = { source = source, stage = "", looks = 0, writes = 0, reads = 0, discards = 0 }
	local clock, files = 0, {}
	function files.read(offset, count)
		world.reads = world.reads + 1
		if world.reads > MOST_READS then error("the ledger is read without end") end
		return world.source:sub(offset + 1, offset + count)
	end
	function files.write(offset, text)
		helpers.assert_true(text ~= "", "a write of nothing starts the flush to disk again")
		world.writes = world.writes + 1
		world.stage = world.stage:sub(1, offset) .. text .. world.stage:sub(offset + #text + 1)
		return true
	end
	function files.discard() world.stage, world.discards = "", world.discards + 1 end
	function files.publish(source_size, stage_size)
		if world.wait or source_size ~= #world.source then return "wait" end
		helpers.assert_eq(stage_size, #world.stage, "bytes of an earlier try stay after the end")
		world.published = world.stage
		return "done"
	end
	world.ports = { files = files, purges = { PURGE }, budget_ms = options.budget_ms or math.huge,
		is_idle = function() return true end,
		now_ms = function()
			world.looks = world.looks + 1
			if world.looks > MOST_LOOKS then error("a slice never ends") end
			clock = clock + (options.frozen and 0 or 1)
			return clock
		end }
	world.step = Rewrite.new(world.ports).step
	--- @return string status, integer slices
	function world.run()
		for slices = 1, LIMIT do
			local status = world.step()
			if status ~= "more" then return status, slices end
		end
		error("the rewrite never ends")
	end
	return world
end

--- @return string published What one pass over the whole source gives.
local function rewritten(source, options)
	local world = open(source, options)
	helpers.assert_eq((world.run()), "done")
	return world.published
end

--- Appends to a finished copy that waits to be published, then lets it end.
--- @return table world
local function appended(source, more)
	local world = open(source)
	world.wait = true
	helpers.assert_eq((world.run()), "wait")
	world.wait, world.source, world.discards = false, world.source .. more, 0
	local status = "wait"
	for _ = 1, LIMIT do
		if status ~= "wait" then break end
		status = world.run()
	end
	helpers.assert_eq(status, "done")
	return world
end

helpers.describe("the end of a purged ledger", function()
	local gone, kept = batch(4, typed(OLD, "gone")), batch(9, typed(LATER, "kept"))
	local cut = "INSERT OR IGNORE INTO events_typing VALUES ('cut short"

	for name, case in pairs({
		["day rollovers"] = { gone .. kept .. ROLLOVER .. NEXT_ROLLOVER, kept .. ROLLOVER .. NEXT_ROLLOVER },
		["a marker without its line end"] = { gone .. kept .. ROLLOVER:sub(1, -2), kept .. ROLLOVER },
		["a cut statement after a kept row"] = { gone .. kept .. ROLLOVER .. "-- a note\n" .. cut, kept .. ROLLOVER .. cut },
		["a cut statement after a purged row"] = { kept .. gone .. "-- a note\n" .. cut, kept .. batch(4) },
		["a line of blanks between batches"] = { gone .. "  \n" .. kept, kept },
		["the empty batch of an earlier purge"] = { batch(4) .. kept, kept },
		["a file one byte longer than a block"] = {
			gone .. kept .. cut .. string.rep("x", BLOCK + 1 - #HEADER - #gone - #kept - #cut - 1) .. "z",
			kept .. cut .. string.rep("x", BLOCK + 1 - #HEADER - #gone - #kept - #cut - 1) .. "z" },
	}) do
		helpers.it("keeps its bytes in place: " .. name, function()
			helpers.assert_eq(rewritten(HEADER .. case[1]), HEADER .. case[2])
		end)
	end

	helpers.it("may leave nothing of a file without heading", function()
		helpers.assert_eq(rewritten(typed(OLD, "gone") .. "\n"), "")
	end)
end)

helpers.describe("a ledger with nothing to erase", function()
	helpers.it("is not copied", function()
		for _, source in ipairs({ HEADER, HEADER .. batch(9, typed(LATER, "kept")) .. ROLLOVER }) do
			local world = open(source)
			helpers.assert_eq({ world.run(), world.writes, world.published }, { "unchanged", 0, nil })
		end
	end)

	helpers.it("stays in place when a row to keep arrives before the copy", function()
		local world = open(HEADER .. batch(9, typed(LATER, "kept")))
		helpers.assert_eq(world.step(), "more")
		world.source = world.source .. batch(20, typed(NEWEST, "more"))
		helpers.assert_eq({ (world.run()), world.published }, { "unchanged", nil })
	end)
end)

helpers.describe("an append after the copy", function()
	local source = HEADER .. batch(4, typed(OLD, "gone")) .. batch(9, typed(LATER, "first"), typed(LAST, "second"))

	helpers.it("goes on with the copy when it changes no answer", function()
		for _, more in ipairs({ batch(20, typed(LAST, "more")), ROLLOVER, "\n" .. typed(LAST, "alone") .. "\n" }) do
			local world = appended(source .. "\n" .. typed(LAST, "row alone") .. "\n", more)
			helpers.assert_eq({ world.published, world.discards },
				{ rewritten(source .. "\n" .. typed(LAST, "row alone") .. "\n" .. more), 0 })
		end
	end)

	for name, case in pairs({
		["one row of a batch"] = { source, batch(20, tombstone(NEWEST)) },
		["a row alone"] = { source .. "\n" .. typed(LATER, "row alone") .. "\n", batch(20, tombstone(NEWEST)) },
		["the empty last batch"] = { source .. batch(12, typed(OLD, "gone")), batch(20, typed(LAST, "more")) },
	}) do
		helpers.it("starts the copy again when it drops " .. name, function()
			local world = appended(case[1], case[2])
			helpers.assert_eq({ world.published, world.discards }, { rewritten(case[1] .. case[2]), 1 })
		end)
	end

	helpers.it("reads the markers before it only once", function()
		for _, tail in ipairs({ ROLLOVER, ROLLOVER .. NEXT_ROLLOVER }) do
			helpers.assert_eq(appended(source .. tail, batch(20, typed(LAST, "more"))).published,
				rewritten(source .. tail .. batch(20, typed(LAST, "more"))))
		end
	end)

	helpers.it("is awaited without writing the end again", function()
		local world = open(source .. ROLLOVER)
		world.wait = true
		world.run()
		local writes = world.writes
		helpers.assert_eq({ (world.run()), (world.run()), world.writes }, { "wait", "wait", writes })
	end)
end)

helpers.describe("the work of one slice", function()
	local COUNT = 20
	local rows = {}
	for index = 1, COUNT do rows[index] = typed(index % 2 == 0 and OLD or LATER, "row " .. index) end
	local source = HEADER .. batch(9, table.unpack(rows))

	helpers.it("stops at its deadline, even one already reached", function()
		local _, slices = open(source, { budget_ms = 0, frozen = true }).run()
		helpers.assert_true(slices >= 2 * COUNT, "each pass takes one statement a slice: " .. slices)
	end)

	helpers.it("reads the file by blocks, not once for each statement", function()
		local world = open(source)
		world.run()
		helpers.assert_true(world.reads < COUNT / 2, "reads: " .. world.reads)
	end)
end)

helpers.describe("the tombstones of a ledger", function()
	helpers.it("are found from its first byte", function()
		local world = open(tombstone(NEWEST) .. "\n")
		local status, purges = Rewrite.tombstones(world.ports).step()
		helpers.assert_eq({ status, purges }, { "done", { { ts = NEWEST, utc = NEWEST, utc_offset_min = 0 } } })
	end)
end)
