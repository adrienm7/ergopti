--- tests/unit/metrics/engine/storage/test_ledger_replay_literals.lua

--- ==============================================================================
--- MODULE: Where A Replayed Batch Ends
--- DESCRIPTION:
--- A replay applies data.sql up to its last whole batch. Typed text can hold
--- quotes, dashes, line breaks and the words of a batch's end: a boundary taken
--- inside it applies half a row, one missed leaves the rows after it out of the
--- statistics.
--- ==============================================================================

local helpers = require("tests.helpers")
local Replay = require("metrics.engine.reader.ledger_replay")

local FALSE_END = "\nCOMMIT;\n"
local MARKER = "-- === ingest batch 2026-10-20 12:00:00.000 (offset 0 -> 5, 1 entry(ies)) ==="
local MOST_STEPS = 400

--- Replays a ledger in memory to its end, whatever the size of a block.
--- @param patient boolean|nil True for one step to its end, else a step for each batch.
--- @return string applied, table state, table cursor
local function replay(ledger, block, patient)
	local before, applied, state = Replay.READ_BYTES, "", Replay.new_state()
	Replay.READ_BYTES = block
	local ran, status, cursor = pcall(function()
		for _ = 1, MOST_STEPS do
			local at, reads = 0, 0
			local file = { close = function() end,
				seek = function(_, _, offset) at = offset return offset end,
				read = function(_, count)
					reads = reads + 1
					if reads > #ledger + 1 then error("the ledger is read without end", 0) end
					at = at + count
					return ledger:sub(at - count + 1, at)
				end }
			local answer, detail = Replay.step({ path = "data.sql", size = #ledger, state = state, open = function() return file end,
				exec = function(sql) applied = applied .. sql return true end, clock = function() return 1 end, deadline = patient and 2 or 0,
				cursor = function(markers, complete) return { markers = markers, complete = complete } end })
			if answer ~= "more" then return answer, detail end
		end
		return "endless"
	end)
	Replay.READ_BYTES = before
	helpers.assert_eq({ ran, status }, { true, "done" }, "block of " .. block .. ": " .. tostring(cursor))
	return applied, state, cursor
end

--- Checks that exactly the whole batches are applied.
local function assert_applied(complete, tail)
	for _, block in ipairs({ 1, 2, 5, 9, 4096 }) do
		for _, patient in ipairs({ true, false }) do
			local applied, state = replay(complete .. tail, block, patient)
			helpers.assert_eq({ applied, state.offset }, { complete, #complete }, "block of " .. block)
		end
	end
end

local function batch(statement) return "BEGIN TRANSACTION;\n" .. statement .. FALSE_END end

helpers.describe("the end of a replayed batch", function()
	for name, statement in pairs({
		["a text that ends with a quote"] = "INSERT INTO t VALUES('it''');",
		["an empty text"] = "INSERT INTO t VALUES('', 'a" .. FALSE_END .. "b');",
		["quotes alone"] = "INSERT INTO t VALUES('''', '''''');",
		["a literal at the end of its line"] = "SELECT 'x'",
		["a negative number before a text"] = "INSERT INTO t VALUES(-5, 'a" .. FALSE_END .. "b');",
		["a dash that touches a text"] = "SELECT 1-'a" .. FALSE_END .. "b';",
		["an empty comment before a text"] = "--\nINSERT INTO t VALUES('a" .. FALSE_END .. "b');",
		["a comment with a quote"] = "-- it's a note\nINSERT INTO t VALUES('a');",
		["dashes inside a text"] = "INSERT INTO t VALUES('a -- b" .. FALSE_END .. "');",
		["a blank line before a text"] = "\n'a" .. FALSE_END .. "b';",
	}) do
		helpers.it("is found after " .. name, function()
			assert_applied(batch(statement), "")
			assert_applied(batch(statement) .. batch("SELECT 1;"), "BEGIN TRANSACTION;\n" .. statement)
		end)
	end

	helpers.it("is a line of its own", function()
		assert_applied(batch("SELECT 1;"), "SELECT 2; COMMIT;\nSELECT 3;xCOMMIT;\n")
		assert_applied(batch("SELECT 1;"), "SELECT 2;\nCOMMIT;")
		assert_applied(batch("SELECT 1;"), "SELECT 2;\n-- a note\nCOMMIT;\n")
	end)

	helpers.it("is followed by any tail, even a comment cut short", function()
		for _, tail in ipairs({ "-- cut", "-", "--", "'", "\n", "\n-- === day roll" }) do assert_applied(batch("SELECT 1;"), tail) end
	end)
end)

helpers.describe("the markers of a replayed batch", function()
	helpers.it("are read after a blank line, whatever the block", function()
		local ledger = batch("SELECT 1;") .. "\n" .. MARKER .. "\n" .. batch("SELECT 2;")
		for _, block in ipairs({ 1, 7, 60, 4096 }) do
			for _, patient in ipairs({ true, false }) do
				local _, state, cursor = replay(ledger, block, patient)
				helpers.assert_eq({ state.first_batch, state.last_batch }, { MARKER, MARKER }, "block of " .. block)
				helpers.assert_eq(cursor, { markers = MARKER .. "\n", complete = #MARKER + 1 })
			end
		end
	end)

	helpers.it("are each kept from one block to the next", function()
		local later = MARKER:gsub("0 %-> 5", "5 -> 9")
		local ledger = batch("SELECT 1;") .. MARKER .. "\n" .. "-- a note\n" .. batch("SELECT 2;") .. later .. "\n" .. batch("SELECT 3;")
		for block = 20, 120 do
			local _, state = replay(ledger, block, true)
			helpers.assert_eq({ state.first_batch, state.last_batch }, { MARKER, later }, "block of " .. block)
		end
	end)

	helpers.it("count only once their batch is whole", function()
		local done, tail = batch("SELECT 1;"), "\n" .. MARKER .. "\nBEGIN TRANSACTION;\n"
		for _, block in ipairs({ 1, 60, 4096 }) do
			local _, state, cursor = replay(done .. tail, block)
			helpers.assert_nil(state.last_batch)
			helpers.assert_eq(cursor, { markers = tail, complete = 0 })
		end
	end)
end)

helpers.describe("a replay resumed over another file", function()
	helpers.it("names a ledger shorter than what was replayed", function()
		local state = { version = Replay.STATE_VERSION, offset = 5 }
		helpers.assert_eq({ Replay.step({ state = state, size = 4 }) },
			{ "failed", "the ledger is shorter than the replayed offset" })
	end)

	helpers.it("is done with an empty ledger", function()
		local status, seen = Replay.step({ state = Replay.new_state(), size = 0,
			cursor = function(markers, complete) return { markers, complete } end })
		helpers.assert_eq({ status, seen }, { "done", { "", 0 } })
	end)

	helpers.it("holds its place as a whole number after a JSON round trip", function()
		local state = { version = Replay.STATE_VERSION, offset = 4.0 }
		Replay.step({ state = state, size = 4, cursor = function() return {} end })
		helpers.assert_eq(math.type(state.offset), "integer")
	end)

	helpers.it("reads small blocks: one is scanned within a slice", function()
		helpers.assert_true(Replay.READ_BYTES <= 32 * 1024, "bytes: " .. Replay.READ_BYTES)
	end)
end)
