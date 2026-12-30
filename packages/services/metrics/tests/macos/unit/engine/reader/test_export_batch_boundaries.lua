--- tests/unit/metrics/engine/reader/test_export_batch_boundaries.lua

--- ==============================================================================
--- MODULE: Where The Last Whole Batch Of A Ledger Ends
--- DESCRIPTION:
--- Only the bytes up to the last committed batch of data.sql may enter the cache.
--- An apostrophe, a dash or a COMMIT inside typed text or a comment must not move
--- that limit: too early and typing is never counted, too late and a batch cut by
--- the synchronization is imported half.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
local Export = helpers.load_with_stubs("metrics.engine.reader.export")

local BATCH = "BEGIN;\nCOMMIT;\n"
local HIDDEN = "\n\nCOMMIT;\n"
local ROLL = "-- ROLL\n"

local function is_rollover(text) return text:find("^%-%- ROLL") ~= nil end

local function row(id)
	return "INSERT INTO events_typing (device_id, id, app) VALUES ('d', " .. id .. ", 'x');\n"
end

local function facts_of(ledger)
	return assert(Export._typing_rollover_boundaries(ledger, "'d'", true, is_rollover))
end

helpers.describe("the last whole batch of a ledger", function()
	for name, whole in pairs({
		["starts with its COMMIT line"] = "\nCOMMIT;\n",
		["holds a comment with an apostrophe"] = "-- today's\n" .. BATCH,
		["holds an empty comment"] = "--\n" .. BATCH,
		["holds a subtraction on the line before COMMIT"] = "BEGIN;\nSELECT 2-1;\nCOMMIT;\n",
		["holds an empty text"] = "BEGIN;\nSELECT '';\nCOMMIT;\n",
		["holds a text that ends its line"] = "BEGIN;\nSELECT 'a'\nCOMMIT;\n",
		["holds a text that ends with an apostrophe"] = "BEGIN;\nSELECT 'a''';\nCOMMIT;\n",
		["holds a blank line before COMMIT"] = "BEGIN;\n\nCOMMIT;\n",
	}) do
		helpers.it("is read to its end when it " .. name, function()
			helpers.assert_eq(Export._last_complete_batch_offset(whole), #whole)
		end)
	end

	for name, tail in pairs({
		["nothing"] = "",
		["a comment cut by the synchronization"] = "-- cut",
		["a text cut by the synchronization"] = "SELECT 'cut",
		["a COMMIT that starts no line"] = "BEGIN;COMMIT;\n",
		["a COMMIT after a dash"] = "SELECT 1 -COMMIT;\n",
		["a text that opens right behind it and holds a COMMIT"] = "'" .. HIDDEN .. "'",
		["a text that opens a line and holds a COMMIT"] = "x\n'" .. HIDDEN .. "'",
		["a text that opens right behind a comment"] = "-- a\n'" .. HIDDEN .. "'",
		["a text that opens behind an empty comment"] = "--\nSELECT 'a" .. HIDDEN .. "'",
		["a text that opens right behind a dash"] = "SELECT 1 -'" .. HIDDEN .. "'",
		["a text whose apostrophe is doubled"] = "SELECT 'it''s" .. HIDDEN .. "'",
	}) do
		helpers.it("is not moved by " .. name, function()
			helpers.assert_eq(Export._last_complete_batch_offset(BATCH .. tail), #BATCH)
		end)
	end

	helpers.it("ends nowhere without a ledger", function()
		helpers.assert_eq(Export._last_complete_batch_offset(nil), 0)
	end)
end)

helpers.describe("the typing rows of a ledger cut by the synchronization", function()
	helpers.it("are read although the first uncommitted line is cut", function()
		helpers.assert_eq(facts_of("BEGIN;\n" .. row(1) .. "COMMIT;\nINSERT INTO\n").unreadable, false)
	end)

	helpers.it("end where the quick search for the last whole batch ends, after a comment too", function()
		for _, note in ipairs({ "", "-- the last line\n" }) do
			local ledger = "BEGIN;\n" .. row(1) .. note .. "COMMIT;\n"
			helpers.assert_eq(Export._last_complete_batch_offset(ledger) > 0, facts_of(ledger).max_id ~= nil, note)
		end
	end)

	helpers.it("take no change of day from the end of a line", function()
		helpers.assert_eq(facts_of("SELECT 1; " .. ROLL .. "BEGIN;\n" .. row(1) .. "COMMIT;\n").has_markers, false)
	end)

	for name, tail in pairs({
		["a line that follows another in the uncommitted end"] = "-- note\n" .. ROLL,
		["what follows a COMMIT without a transaction"] = "COMMIT;\n" .. ROLL,
	}) do
		helpers.it("take no change of day from " .. name, function()
			helpers.assert_eq(facts_of("BEGIN;\n" .. row(1) .. "COMMIT;\n" .. tail).has_markers, false)
		end)
	end

	helpers.it("are not read on a guess when the caller cannot name a change of day", function()
		for _, case in ipairs({ { nil, nil, "canonical rollover predicate required" }, { is_rollover, 1, "pace must be a function" } }) do
			local ok, reason = pcall(Export._typing_rollover_boundaries, "", "'d'", false, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find(case[3], 1, true) ~= nil, tostring(reason))
		end
	end)
end)
