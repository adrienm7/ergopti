--- common/tests/lua/metrics/ledger_ends_contract.lua

--- What the two ends of a data.sql say, over files held in memory: the answers, and
--- the bytes each answer costs, for a ledger can hold years of typing.

return function(helpers)
	local Ends = require("metrics.engine.journal.ledger_ends")

	local ROW = "INSERT OR IGNORE INTO events_typing (device_id, id, ts) VALUES ('d', %d, '2026-12-31 08:15:00.000');\n"
	local function batch(from, to)
		return string.format("\n-- === ingest batch 2026-12-31 08:15:00 (offset %d -> %d, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n",
			from, to) .. ROW:format(to) .. "COMMIT;\n"
	end
	local LEDGER = "-- header\n" .. batch(0, 3) .. batch(3, 12)

	--- Asks one of the readers, with the lengths it reads.
	--- @param damaged function|nil What the disk gives instead of these bytes.
	local function ask(name, file, step, damaged)
		local lengths = {}
		local answer = Ends[name](#file, function(offset, length)
			lengths[#lengths + 1] = length
			helpers.assert_eq(offset, #file - length, "each reading ends with the file")
			local bytes = file:sub(offset + 1)
			if damaged then return damaged(bytes) end
			return bytes
		end, step)
		return answer, lengths
	end

	helpers.describe("the ends of a metrics ledger", function()
		helpers.it("ledger-ends-first-row: names the first row, not a header nor a later one", function()
			helpers.assert_eq({ Ends.first_row(LEDGER) }, { "events_typing", "3", "2026-12-31 08:15:00.000" })
			helpers.assert_eq(Ends.first_row("-- header\n"), nil)
		end)

		helpers.it("ledger-ends-last-row: takes the number the last batch states", function()
			helpers.assert_eq(ask("last_row_id", LEDGER, 16), 12)
			helpers.assert_eq(ask("last_row_id", LEDGER, #LEDGER), 12)
			helpers.assert_eq(ask("last_row_id", "-- header\n", 16), nil)
		end)

		helpers.it("ledger-ends-whole: only comments and blank lines may follow the last batch", function()
			for file, whole in pairs({ [LEDGER] = true, [LEDGER .. "\n-- day 2027-01-01\n\n"] = true,
				[LEDGER .. "BEGIN TRANSACTION;\n"] = false, [LEDGER .. "INSERT OR IG"] = false, ["-- header\n"] = false }) do
				for _, step in ipairs({ 1, 16, #file }) do
					helpers.assert_eq(ask("is_whole", file, step), whole, step .. " bytes at first of " .. file)
				end
			end
		end)

		helpers.it("ledger-ends-whole: looks before a run of comments longer than its first reading", function()
			local days = ("-- day 2027-01-01\n"):rep(4)
			helpers.assert_eq(ask("is_whole", LEDGER .. days, 18), true)
			helpers.assert_eq(ask("is_whole", LEDGER .. "INSERT OR IGNORE\n" .. days, 18), false)
		end)

		helpers.it("ledger-ends-cost: reads twice as much each time, and never more than the file", function()
			local blank = ("\n"):rep(100)
			for step, wanted in pairs({ [1] = { 1, 2, 4, 8, 16, 32, 64, 100 }, [30] = { 30, 60, 100 }, [100] = { 100 }, [400] = { 100 } }) do
				local whole, lengths = ask("is_whole", blank, step)
				helpers.assert_eq({ whole, lengths }, { false, wanted }, step .. " bytes at first")
			end
			local _, lengths = ask("last_row_id", LEDGER, #batch(3, 12))
			helpers.assert_eq(lengths, { #batch(3, 12) }, "the last batch is enough")
		end)

		helpers.it("ledger-ends-unreadable: a file the disk does not give back whole answers nothing", function()
			for what, damaged in pairs({ ["no bytes"] = function() end, ["fewer bytes"] = function(bytes) return bytes:sub(2) end,
				["no text"] = function() return 5 end }) do
				local whole, lengths = ask("is_whole", LEDGER, 40, damaged)
				helpers.assert_eq({ whole, #lengths }, { false, 1 }, what)
				helpers.assert_eq(ask("last_row_id", LEDGER, #LEDGER, damaged), nil, what)
			end
		end)
	end)
end
