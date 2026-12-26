--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_rewrite_slices.lua

--- ==============================================================================
--- MODULE: A Purge Rewrite In Slices
--- DESCRIPTION:
--- The rewrite of data.sql yields between statements and waits for the flush of
--- its stage while rows are appended: whatever the slicing, the file it
--- publishes keeps the later rows and the newest consumed position.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rewrite = require("metrics.engine.journal.purge_rewrite")
local LedgerCursor = require("metrics.engine.journal.ledger_cursor")

local PURGE = { ts = "2030-01-01 10:00:00.000", utc = "2030-01-01 10:00:00.000" }
local OLD, LATER = "2029-01-01 10:00:00.000", "2031-01-01 10:00:00.000"
local HEADER = "-- ergopti metrics — device d — schema_version 2\nPRAGMA foreign_keys = OFF;\n"

local function batch(from, to, ts, text)
	return string.format("\n-- === ingest batch %s (offset %d -> %d, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. "INSERT OR IGNORE INTO events_typing (device_id, id, ts, date, text, utc_offset_min) VALUES "
		.. "('d', %d, '%s', '%s', '%s', 0);\nCOMMIT;\n", ts, from, to, to, ts, ts:sub(1, 10), text)
end

--- Runs a rewrite to its end over a ledger held in memory.
--- @param ledger string
--- @param options table|nil { budget_ms, waits, appended } appended is added to
---        the ledger when the first publication is asked to wait.
--- @return string status, string published
local function run(ledger, options)
	options = options or {}
	local source, stage, published, waits, clock = ledger, "", nil, options.waits or 0, 0
	local rewrite = Rewrite.new({
		purges = { PURGE }, is_idle = function() return true end,
		budget_ms = options.budget_ms or 1000000,
		now_ms = function() clock = clock + 1; return clock end,
		files = {
			read = function(offset, count) return source:sub(offset + 1, offset + count) end,
			write = function(offset, text)
				stage = stage:sub(1, offset) .. text .. stage:sub(offset + #text + 1)
				return true
			end,
			discard = function() stage = "" end,
			publish = function(source_size, stage_size)
				if waits > 0 then
					waits = waits - 1
					source = source .. (options.appended or "")
					return "wait"
				end
				if source_size ~= #source then return "wait" end
				helpers.assert_eq(stage_size, #stage, "the stage has the size it is published with")
				published = stage
				return "done"
			end,
		},
	})
	local status
	for _ = 1, 1000 do
		status = rewrite.step()
		if status ~= "more" and status ~= "wait" then break end
	end
	return status, published
end

local function count(text, needle)
	local _, found = text:gsub(needle, "")
	return found
end

helpers.describe("a purge rewrite cut in slices", function()
	local ledger = HEADER .. batch(0, 10, OLD, "oldword") .. batch(10, 20, LATER, "keptfirst")
		.. batch(20, 30, OLD, "oldlast")

	helpers.it("publishes the same bytes whatever the budget of a slice", function()
		local _, whole = run(ledger)
		local status, sliced = run(ledger, { budget_ms = 1 })
		helpers.assert_eq(status, "done")
		helpers.assert_eq(sliced, whole)
		helpers.assert_eq(count(sliced, "oldword") + count(sliced, "oldlast"), 0)
		helpers.assert_eq(count(sliced, "keptfirst"), 1)
	end)

	--- @return table cursor What a rebuilt cache reads from a published file.
	local function cursor(published)
		local last = 0
		for at in published:gmatch("()\nCOMMIT;\n") do last = at + #"\nCOMMIT;\n" - 1 end
		return LedgerCursor.cursor(published, last)
	end

	helpers.it("keeps the newest consumed position of a batch it empties", function()
		local _, published = run(ledger)
		helpers.assert_eq(cursor(published).offset, 30)
		helpers.assert_eq(count(published, "BEGIN TRANSACTION;"), 2)
	end)

	helpers.it("keeps the newest day's position and marker when no row survives", function()
		local rollover = "\n-- === day rollover 2029-01-01 -> 2029-01-02 ===\n"
		local only_old = HEADER .. batch(0, 900, OLD, "oldword") .. rollover .. batch(0, 10, OLD, "oldlast")
		local _, published = run(only_old)
		local found = cursor(published)
		helpers.assert_eq({ found.offset, found.date }, { 10, "2029-01-02" })
		local _, rolled = run(only_old .. rollover:gsub("01%-02", "01-03"):gsub("01%-01 %->", "01-02 ->"))
		found = cursor(rolled)
		helpers.assert_eq({ found.offset, found.date, found.trailing_rollover }, { 0, "2029-01-03", true })
	end)

	for label, appended in pairs({ longer = batch(30, 40, LATER, "keptmeanwhile"),
		shorter = "\n-- === day rollover 2031-01-01 -> 2031-01-02 ===\n" }) do
		helpers.it("keeps what is appended while the flush is awaited, " .. label .. " than the ending", function()
			local status, published = run(ledger, { waits = 1, appended = appended })
			helpers.assert_eq(status, "done")
			helpers.assert_eq(count(published, "keptfirst"), 1)
			helpers.assert_eq(count(published, "oldlast"), 0)
			local lines = 0
			for line in appended:gmatch("[^\n]+") do
				lines = lines + 1
				helpers.assert_true(published:find(line, 1, true) ~= nil, "appended line lost: " .. line)
			end
			helpers.assert_true(lines > 0, "nothing was appended")
		end)
	end

	helpers.it("re-frames a batch never committed with its later rows only", function()
		local torn = HEADER .. batch(0, 10, LATER, "kepttorn"):gsub("COMMIT;\n$", "")
			.. batch(10, 20, OLD, "oldword")
		local status, published = run(torn)
		helpers.assert_eq(status, "done")
		-- The dropped batch after it stays empty: it holds the newest position
		helpers.assert_eq(count(published, "BEGIN TRANSACTION;"), 2)
		helpers.assert_eq(count(published, "COMMIT;"), 2)
		helpers.assert_eq(count(published, "kepttorn"), 1)
		helpers.assert_eq(count(published, "oldword"), 0)
	end)

	helpers.it("leaves a file with nothing to erase as it is", function()
		helpers.assert_eq(run(HEADER .. batch(0, 10, LATER, "keptfirst")), "unchanged")
	end)
end)
