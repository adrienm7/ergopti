--- tests/unit/core/fs/adapters/ledger/test_append_journal_admission.lua

--- ==============================================================================
--- MODULE: Ledger Append Journal Admission
--- DESCRIPTION:
--- A journal left by a stop decides whether statistics are completed, retired or
--- left alone. Each field of both receipt versions is given every value it must
--- refuse, one at a time, around a receipt that is accepted.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local returns = World.assert_returns
local pack = table.pack
local LEDGER, TODAY = LedgerWorld.LEDGER, LedgerWorld.TODAY
local NOTHING = {}

--- Replaces the fields of a table, NOTHING removing one.
local function altered(value, fields)
	for name, field in pairs(fields) do
		if field == NOTHING then value[name] = nil else value[name] = field end
	end
	return value
end

local NOT_COUNTS = { -1, 1.5, 1 / 0, 0 / 0, "4", NOTHING }


helpers.describe("LedgerAppend version 1 journal", function()
	local function admits(fields, expected)
		LedgerWorld.with(function(world, Ledger)
			local value = altered(world.receipt(), fields)
			world.put_journal(value)
			returns(pack(Ledger.recover(LEDGER, "")), expected)
			helpers.assert_eq({ world.ledger(), world.levels() }, { "BASE", expected and "" or "error" })
		end)
	end

	helpers.it("admits a settled receipt as it stands", function()
		admits({}, true)
		admits({ dev = 0, ino = 0, offset = 0 }, true)
		admits({ resolved = "/" }, true)
	end)

	for name, values in pairs({
		path = { "/w/l/other.sql", NOTHING }, resolved = { "w/l/data.sql", "", 5, NOTHING },
		dev = NOT_COUNTS, ino = NOT_COUNTS, offset = NOT_COUNTS, batch = { "", 5, NOTHING },
		version = { 0, 3, "1", NOTHING }, phase = { "done", "", NOTHING },
		kind = { "rollover" }, today = { {} }, consumed_offset = { 0 }, previous_date = { "" }, date = { "2024-01-01" },
		unknown = { true },
	}) do
		helpers.it("refuses a receipt with a wrong " .. name, function()
			for _, value in ipairs(values) do admits({ [name] = value }, false) end
		end)
	end

	helpers.it("refuses what is not a plain table, and a journal it cannot read", function()
		for _, value in ipairs({ "receipt", 5, true }) do
			LedgerWorld.with(function(world, Ledger)
				world.put_journal(value)
				returns(pack(Ledger.recover(LEDGER, "")), false)
			end)
		end
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(setmetatable(world.receipt(), {}))
			returns(pack(Ledger.recover(LEDGER, "")), false)
			world.file(LedgerWorld.JOURNAL, "torn")
			returns(pack(Ledger.recover(LEDGER, "")), false)
			world.put_journal(world.receipt())
			world.before.read = function(path) if path == LedgerWorld.JOURNAL then return world.reply(nil, "denied") end end
			returns(pack(Ledger.recover(LEDGER, "")), false)
			returns(pack(Ledger.flush(LEDGER, "B", function() return true end, function() return true end)), false)
			helpers.assert_eq(world.ledger(), "BASE")
		end)
	end)

	helpers.it("has nothing to recover without a journal", function()
		LedgerWorld.with(function(world, Ledger)
			returns(pack(Ledger.recover(LEDGER, "BATCH")), true)
			helpers.assert_eq({ world.ledger(), world.journal() }, { "BASE" })
		end)
	end)

	helpers.it("resumes a pending receipt for its own outbox or an empty one", function()
		for _, case in ipairs({ { "", true }, { "BATCH", true }, { "OTHER", false } }) do
			LedgerWorld.with(function(world, Ledger)
				world.put_journal(world.receipt({ phase = "pending" }))
				returns(pack(Ledger.recover(LEDGER, case[1])), case[2])
				helpers.assert_eq(world.ledger(), case[2] and "BASEBATCH" or "BASE")
			end)
		end
	end)
end)


helpers.describe("LedgerAppend.recover completion", function()
	local function complete(bytes, journal, completion, expected)
		LedgerWorld.with(function(world, Ledger)
			world.edit(LEDGER, bytes)
			if journal then world.put_journal(altered(world.receipt(), journal)) end
			returns(pack(Ledger.recover(LEDGER, "", nil, nil, altered(world.receipt(), completion))), expected)
			helpers.assert_eq(world.ledger(), bytes)
		end)
	end

	helpers.it("accepts the exact settled receipt over its whole batch", function()
		complete("BASEBATCH", {}, {}, true)
		complete("BASEBATC", {}, {}, false)
		complete("BASE", {}, {}, false)
		complete("BASEBATCHX", {}, {}, false)
		complete("BASEBATCH", nil, {}, false)
	end)

	helpers.it("refuses a completion that differs or is not settled", function()
		for _, fields in ipairs({
			{ offset = 3 }, { batch = "OTHER" }, { dev = 8 }, { ino = 1 }, { resolved = "/w/l/other.sql" }, { path = "/w/l/other.sql" },
			{ phase = "pending" }, { version = 2 }, { unknown = true },
		}) do complete("BASEBATCH", {}, fields, false) end
		-- The same pending receipt is not a completed one.
		complete("BASEBATCH", { phase = "pending" }, { phase = "pending" }, false)
		complete("BASEBATCH", { phase = "pending" }, {}, false)
	end)
end)


--- A pending rollover receipt whose consumed journal is still there.
local function rollover(world)
	local today = world.nodes[TODAY]
	return world.receipt({ version = 2, kind = "rollover", phase = "pending",
		batch = "\n-- === day rollover 2024-02-29 -> 2024-03-01 ===\n", previous_date = "2024-02-29", date = "2024-03-01",
		consumed_offset = 3, today = { path = TODAY, resolved = TODAY, present = true, dev = 7, ino = today.ino, size = 3 } })
end

local function admits(change, expected)
	LedgerWorld.with(function(world, Ledger)
		world.file(TODAY, "day")
		local value = rollover(world)
		change(value, world)
		world.put_journal(value)
		local resets = 0
		returns(pack(Ledger.recover(LEDGER, "", TODAY, function() resets = resets + 1; return true end)), expected)
		helpers.assert_eq(resets, expected and 1 or 0)
		helpers.assert_eq(world.bytes(TODAY), not expected and world.nodes[TODAY] and "day" or nil)
		helpers.assert_eq(world.ledger(), expected and "BASE" .. value.batch or "BASE")
	end)
end

local function dated(previous, following)
	return function(receipt)
		receipt.previous_date, receipt.date = previous, following
		receipt.batch = "\n-- === day rollover " .. tostring(previous) .. " -> " .. tostring(following) .. " ===\n"
	end
end


helpers.describe("LedgerAppend rollover journal", function()
	helpers.it("admits the exact pending rollover", function() admits(function() end, true) end)

	for name, values in pairs({
		version = { 1, 3 }, kind = { "append", NOTHING }, phase = { "settled", NOTHING }, consumed_offset = NOT_COUNTS,
		batch = { "\n-- === day rollover 2024-02-28 -> 2024-03-01 ===\n", "-- === day rollover 2024-02-29 -> 2024-03-01 ===\n" },
		today = { NOTHING, "today" }, unknown = { 1 },
	}) do
		helpers.it("refuses a rollover with a wrong " .. name, function()
			for _, value in ipairs(values) do admits(function(receipt) altered(receipt, { [name] = value }) end, false) end
		end)
	end

	for name, values in pairs({
		path = { "w/l/today.log", 5, NOTHING }, resolved = { "w/l/today.log", 5, NOTHING }, present = { "yes", 1, NOTHING, false },
		dev = NOT_COUNTS, ino = NOT_COUNTS, size = { -1, 1.5, "3", NOTHING, 2, 4 }, unknown = { 1 },
	}) do
		helpers.it("refuses a consumed journal with a wrong " .. name, function()
			for _, value in ipairs(values) do admits(function(receipt) altered(receipt.today, { [name] = value }) end, false) end
		end)
	end

	helpers.it("admits an absent consumed journal only without an offset or an identity", function()
		local absent = { present = false, dev = NOTHING, ino = NOTHING, size = NOTHING }
		local function without_today(receipt, world, fields)
			world.nodes[TODAY] = nil
			receipt.consumed_offset = 0
			altered(altered(receipt.today, absent), fields or {})
		end
		admits(function(receipt, world) without_today(receipt, world) end, true)
		admits(function(receipt, world) without_today(receipt, world); receipt.consumed_offset = 3 end, false)
		for _, fields in ipairs({ { dev = 7 }, { ino = 8 }, { size = 0 } }) do
			admits(function(receipt, world) without_today(receipt, world, fields) end, false)
		end
	end)

	helpers.it("admits every real calendar date and an empty previous one", function()
		for _, day in ipairs({
			"0001-01-01", "2023-01-31", "2023-02-28", "2024-02-29", "2000-02-29", "2023-03-31", "2023-04-30", "2023-05-31",
			"2023-06-30", "2023-07-31", "2023-08-31", "2023-09-30", "2023-10-31", "2023-11-30", "2023-12-31",
		}) do admits(dated(day, day), true) end
		admits(dated("", "2024-01-01"), true)
	end)

	helpers.it("refuses a day that does not exist or is not written in full", function()
		for _, day in ipairs({
			"0000-01-01", "2023-00-01", "2023-13-01", "2023-01-00", "2023-01-32", "2023-02-29", "1900-02-29", "2024-02-30",
			"2023-03-32", "2023-04-31", "2023-05-32", "2023-06-31", "2023-07-32", "2023-08-32", "2023-09-31", "2023-10-32",
			"2023-11-31", "2023-12-32", "2023-1-01", "x2023-01-01", "2023-01-01x", "2023/01/01",
		}) do
			admits(dated("2024-01-01", day), false)
			admits(dated(day, "2024-01-01"), false)
		end
		admits(dated("2024-01-01", ""), false)
		for _, value in ipairs({ 20240101, true }) do
			admits(dated("2024-01-01", value), false)
			admits(dated(value, "2024-01-01"), false)
		end
	end)
end)

return true
