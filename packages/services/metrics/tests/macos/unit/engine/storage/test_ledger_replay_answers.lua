--- tests/unit/metrics/engine/storage/test_ledger_replay_answers.lua

--- ==============================================================================
--- MODULE: Ledger Replay: Refusals, Markers And Budget
--- DESCRIPTION:
--- What one replay step answers: a refused or damaged ledger never advances the
--- state, the kept markers name where today.log resumes, and the step only
--- yields once its budget is spent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Replay = require("metrics.engine.reader.ledger_replay")

local function batch_line(day, to)
	return "-- === ingest batch 2026-10-" .. day .. " 12:00:00.000 (offset 0 -> " .. to .. ", 1 entry(ies)) ==="
end
local ROLLOVER = "-- === day rollover 2026-10-20 -> 2026-10-21 ==="

local function batch(line)
	return line .. "\nBEGIN TRANSACTION;\nINSERT INTO t VALUES(1);\nCOMMIT;\n"
end

--- A file over a string, counting closes.
--- @param bytes string
--- @param faults table|nil { seek, short }
local function fake_file(bytes, faults)
	faults = faults or {}
	local world = { closed = 0, at = 0 }
	world.open = function(path, mode)
		world.path, world.mode = path, mode
		return {
			seek = function(_, whence, offset)
				assert(whence == "set")
				if faults.seek then return nil end
				world.at = offset
				return offset
			end,
			read = function(_, count)
				local block = bytes:sub(world.at + 1, world.at + count - (faults.short or 0))
				world.at = world.at + #block
				return block
			end,
			close = function() world.closed = world.closed + 1 end,
		}
	end
	return world
end

--- Steps a replay over a string until it answers something else than "more".
local function run(bytes, overrides)
	local world = fake_file(bytes, overrides and overrides.faults)
	local applied = {}
	local options = {
		path = "data.sql", size = #bytes, state = Replay.new_state(), open = world.open,
		exec = function(sql) table.insert(applied, sql) return true end,
		clock = function() return 0 end, deadline = 1,
		cursor = function(ledger, complete) return { ledger = ledger, complete = complete } end,
	}
	for key, value in pairs(overrides or {}) do options[key] = value end
	local status, detail = Replay.step(options)
	return status, detail, options.state, applied, world
end

local function with_block(size, body)
	local previous = Replay.READ_BYTES
	Replay.READ_BYTES = size
	local ok, err = xpcall(body, debug.traceback)
	Replay.READ_BYTES = previous
	if not ok then error(err, 0) end
end

helpers.describe("ledger replay refusals", function()
	helpers.it("starts from the first byte with a state it trusts", function()
		helpers.assert_eq(Replay.new_state(), { version = 1, offset = 0 })
		helpers.assert_true(Replay.is_state(Replay.new_state()))
	end)

	helpers.it("refuses a state of another shape or version", function()
		for _, state in ipairs({ "x", {}, { version = 2, offset = 0 }, { version = 1 }, { version = 1, offset = "0" } }) do
			helpers.assert_eq(Replay.is_state(state), false)
		end
		local good = { version = 1, offset = 0, rollover = ROLLOVER, first_batch = batch_line(20, 5),
			last_batch = batch_line(21, 9) }
		helpers.assert_true(Replay.is_state(good))
		for key, bad in pairs({ rollover = batch_line(20, 5), first_batch = ROLLOVER, last_batch = ROLLOVER }) do
			local state = { version = 1, offset = 0, [key] = bad }
			helpers.assert_eq(Replay.is_state(state), false, key)
		end
		for _, bad in ipairs({ 7, ROLLOVER .. "\n", ROLLOVER .. "\r" }) do
			helpers.assert_eq(Replay.is_state({ version = 1, offset = 0, rollover = bad }), false)
		end
	end)

	helpers.it("refuses a size that is not a byte count", function()
		for _, size in ipairs({ -1, 1.5, "3" }) do
			local status, reason = run("abc", { size = size })
			helpers.assert_eq({ status, reason }, { "failed", "invalid ledger size" })
		end
	end)

	helpers.it("names each refusal of the file and applies nothing", function()
		local bytes = batch(batch_line(20, 5))
		local status, reason = run(bytes, { open = function() return nil end })
		helpers.assert_eq({ status, reason }, { "failed", "the ledger cannot be opened" })
		local cases = {
			{ faults = { seek = true }, reason = "the ledger cannot be positioned" },
			{ faults = { short = 1 }, reason = "the ledger ended before its captured size" },
		}
		for _, case in ipairs(cases) do
			local got, why, state, applied, world = run(bytes, { faults = case.faults })
			helpers.assert_eq({ got, why }, { "failed", case.reason })
			helpers.assert_eq(state.offset, 0)
			helpers.assert_eq(#applied, 0)
			helpers.assert_eq(world.closed, 1)
		end
	end)

	helpers.it("keeps the offset when the cache refuses or raises", function()
		local bytes = batch(batch_line(20, 5))
		local cases = {
			{ exec = function() return false, "disk full" end, reason = "disk full" },
			{ exec = function() return false end, reason = "the cache refused a ledger batch" },
			{ exec = function() return nil end, reason = "the cache refused a ledger batch" },
			{ exec = function() error("boom", 0) end, reason = "boom" },
		}
		for _, case in ipairs(cases) do
			local status, reason, state, _, world = run(bytes, { exec = case.exec })
			helpers.assert_eq({ status, reason }, { "failed", case.reason })
			helpers.assert_eq(state.offset, 0)
			helpers.assert_nil(state.first_batch)
			helpers.assert_eq(world.closed, 1)
		end
	end)

	helpers.it("reads the ledger as bytes and closes it once done", function()
		local bytes = batch(batch_line(20, 5))
		local status, _, state, applied, world = run(bytes)
		helpers.assert_eq(status, "done")
		helpers.assert_eq({ world.path, world.mode, world.closed }, { "data.sql", "rb", 1 })
		helpers.assert_eq(state.offset, #bytes)
		helpers.assert_eq(table.concat(applied), bytes)
	end)
end)

helpers.describe("ledger replay markers", function()
	helpers.it("keeps the first and the latest batch before any rollover", function()
		local first, middle, last = batch_line(20, 5), batch_line(20, 8), batch_line(20, 9)
		local _, cursor, state = run(batch(first) .. batch(middle) .. batch(last))
		helpers.assert_eq(state.first_batch, first)
		helpers.assert_eq(state.last_batch, last)
		helpers.assert_nil(state.rollover)
		helpers.assert_eq(cursor.ledger, first .. "\n" .. last .. "\n")
		helpers.assert_eq(cursor.complete, #cursor.ledger)
	end)

	helpers.it("names one batch once", function()
		local only = batch_line(20, 5)
		local _, cursor = run(batch(only))
		helpers.assert_eq(cursor.ledger, only .. "\n")
	end)

	helpers.it("forgets the batches before a rollover and keeps those after it", function()
		local before, after = batch_line(20, 5), batch_line(21, 9)
		local bytes = batch(before) .. ROLLOVER .. "\n" .. batch(before) .. ROLLOVER .. "\n"
			.. "BEGIN TRANSACTION;\nCOMMIT;\n"
		local _, cursor, state = run(bytes)
		helpers.assert_eq(state.rollover, ROLLOVER)
		helpers.assert_nil(state.last_batch, "the previous day's batch is gone")
		helpers.assert_eq(cursor.ledger, ROLLOVER .. "\n")
		local _, later, resumed = run(ROLLOVER .. "\n" .. batch(after))
		helpers.assert_eq(resumed.last_batch, after)
		helpers.assert_nil(resumed.first_batch)
		helpers.assert_eq(later.ledger, ROLLOVER .. "\n" .. after .. "\n")
	end)

	helpers.it("ignores a marker that does not start its line", function()
		local _, cursor, state = run("SELECT 1; " .. batch(batch_line(20, 5)))
		helpers.assert_nil(state.first_batch)
		helpers.assert_eq(cursor.ledger, "")
		helpers.assert_eq(cursor.complete, 0)
	end)

	helpers.it("hands an unfinished tail to the cursor without confirming its markers", function()
		local tail = batch_line(21, 9) .. "\nBEGIN TRANSACTION;\n"
		local done = batch(batch_line(20, 5))
		local status, cursor, state = run(done .. tail)
		helpers.assert_eq(status, "done")
		helpers.assert_eq(state.offset, #done)
		helpers.assert_eq(state.last_batch, batch_line(20, 5))
		helpers.assert_eq(cursor.ledger, batch_line(20, 5) .. "\n" .. tail)
		helpers.assert_eq(cursor.complete, #cursor.ledger - #tail)
	end)

	helpers.it("answers done from the state alone when nothing is left", function()
		local line = batch_line(20, 5)
		local state = { version = 1, offset = 4, first_batch = line, last_batch = line }
		local status, cursor = run("abcd", { state = state, open = function() error("not read") end })
		helpers.assert_eq(status, "done")
		helpers.assert_eq(cursor.ledger, line .. "\n")
		helpers.assert_eq(cursor.complete, #line + 1)
	end)
end)

helpers.describe("ledger replay budget", function()
	local one, two = batch(batch_line(20, 5)), batch(batch_line(20, 9))

	helpers.it("yields at the deadline, not before it", function()
		with_block(#one, function()
			local status, _, state = run(one .. two, { clock = function() return 5 end, deadline = 5 })
			helpers.assert_eq(status, "more")
			helpers.assert_eq(state.offset, #one)
			local finished = run(one .. two, { clock = function() return 4 end, deadline = 5 })
			helpers.assert_eq(finished, "done")
		end)
	end)

	helpers.it("reads on past the deadline until one batch is applied", function()
		with_block(10, function()
			local status, _, state, applied = run(one .. two, { clock = function() return 9 end })
			helpers.assert_eq(status, "more")
			helpers.assert_eq(state.offset, #one)
			helpers.assert_eq(applied, { one })
		end)
	end)
end)
