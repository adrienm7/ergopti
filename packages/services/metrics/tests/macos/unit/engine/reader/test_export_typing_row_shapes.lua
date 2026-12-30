--- tests/unit/metrics/engine/reader/test_export_typing_row_shapes.lua

--- ==============================================================================
--- MODULE: Which Typing Rows Of A Ledger Are Counted
--- DESCRIPTION:
--- A rebuilt cache starts each day's context again at the ids data.sql gives. A
--- row skipped, or read under another id, joins the typing of two days or cuts one
--- in two; a shape read on a guess does it without a word. Typed text may hold
--- anything, including what looks like SQL.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
local Export = helpers.load_with_stubs("metrics.engine.reader.export")

local ROLL = "-- ROLL\n"
local PACE_BYTES = 16384

local function is_rollover(text) return text:find("^%-%- ROLL") ~= nil end

local function row(id, app)
	return "INSERT INTO events_typing (device_id, id, app) VALUES ('d', " .. id .. ", '" .. (app or "x") .. "');\n"
end

local function batch(body) return "BEGIN;\n" .. body .. "COMMIT;\n" end

local function facts_of(ledger, collect, pace)
	return assert(Export._typing_rollover_boundaries(ledger, "'d'", collect ~= false, is_rollover, pace))
end

helpers.describe("the typing rows of a ledger", function()
	for name, case in pairs({
		["behind a text that opens a block comment"] = { row(1, "a /* b") .. row(2), { [1] = true, [2] = true } },
		["behind a comment that opens a block comment"] = { "-- a /* b\n" .. row(2), { [2] = true } },
		["behind a text whose parentheses do not match"] = { row(1, "a)(b") .. row(2), { [1] = true, [2] = true } },
		["behind a text whose line looks like a statement"] = { row(1, "a\nINSERT INTO\n") .. row(2), { [1] = true, [2] = true } },
		["behind a text that ends with an apostrophe"] = { row(1, "a''") .. row(2), { [1] = true, [2] = true } },
		["behind a division"] = { "SELECT 4/2;\n" .. row(2), { [2] = true } },
		["behind an empty comment"] = { "--\n" .. row(2), { [2] = true } },
		["with the first id of all"] = { row(0), { [0] = true } },
		["written without a blank before the id"] = {
			"INSERT INTO events_typing (device_id, id, app) VALUES ('d',15, 'x');\n", { [15] = true } },
		["written with several blanks in the statement"] = {
			"INSERT  OR   IGNORE INTO events_typing (device_id, id, app) VALUES ('d', 3, 'x');\n", { [3] = true } },
	}) do
		helpers.it("are counted " .. name, function()
			local facts = facts_of(batch(case[1]))
			helpers.assert_eq({ facts.ids, facts.unreadable }, { case[2], false })
		end)
	end

	helpers.it("are counted behind a multiplication that follows a block comment", function()
		helpers.assert_eq(facts_of(batch("SELECT 2 /* two */*3;\n" .. row(2))).max_id, 2)
	end)

	helpers.it("are counted under an id lower than the day before only when ids are asked", function()
		local ledger = batch(row(5)) .. ROLL .. batch(row(3))
		helpers.assert_eq(facts_of(ledger).ids, { [3] = true, [5] = true })
		helpers.assert_eq(facts_of(ledger, false).ids, {})
	end)

	for name, shape in pairs({
		["another device's row"] = "INSERT INTO events_typing (device_id, id, app) VALUES ('e', 1, 'x');\n",
		["an id that no comma precedes"] = "INSERT INTO events_typing (device_id, id, app) VALUES ('d' 12, 'x');\n",
		["a quoted table name"] = 'INSERT INTO "events_typing" (device_id, id, app) VALUES (\'d\', 1, \'x\');\n',
		["a table name between brackets"] = "INSERT INTO [events_typing] (device_id, id, app) VALUES ('d', 1, 'x');\n",
	}) do
		helpers.it("are not read on a guess from " .. name, function()
			helpers.assert_eq(facts_of(batch(shape)).unreadable, true)
		end)
	end

	helpers.it("keep the first refusal when the uncommitted end is unreadable too", function()
		helpers.assert_eq(facts_of(batch("INSERT INTO\n") .. "INSERT INTO\n").unreadable, true)
	end)

	helpers.it("say nothing about a ledger that committed nothing, or that is absent", function()
		helpers.assert_eq(facts_of("INSERT INTO\n").unreadable, false)
		local facts = facts_of(nil)
		helpers.assert_eq({ facts.ids, facts.max_id, facts.has_markers }, { {}, nil, false })
	end)
end)

helpers.describe("the changes of day of a ledger", function()
	helpers.it("are known before the first batch and on a last line without its line feed", function()
		helpers.assert_eq(facts_of(ROLL .. batch(row(1))).has_markers, true)
		local cut = facts_of(batch(row(1)) .. "-- ROLL")
		helpers.assert_eq({ cut.has_markers, cut.cutoffs }, { true, { 1 } })
	end)
end)

helpers.describe("the reading of a long ledger", function()
	local function paces_of(ledger)
		local paces = 0
		facts_of(ledger, false, function() paces = paces + 1 end)
		return paces
	end

	helpers.it("lets the keyboard through once every 16 KiB", function()
		for bytes, wanted in pairs({ [PACE_BYTES - 1] = 0, [PACE_BYTES] = 1, [2 * PACE_BYTES - 1] = 1, [2 * PACE_BYTES] = 2 }) do
			helpers.assert_eq(paces_of(("x"):rep(bytes)), wanted, bytes .. " bytes")
		end
	end)

	helpers.it("counts a doubled apostrophe and the start of a comment as one step", function()
		for _, pair in ipairs({ "''''", "--" }) do
			helpers.assert_eq(paces_of(("x"):rep(PACE_BYTES - #pair) .. pair), 0, pair)
			helpers.assert_eq(paces_of(("x"):rep(PACE_BYTES + 1 - #pair) .. pair), 1, pair)
		end
	end)

	helpers.it("needs nobody to wait for it", function()
		helpers.assert_eq(facts_of(("x"):rep(PACE_BYTES) .. "\n" .. batch(row(1))).max_id, 1)
	end)
end)

helpers.describe("the revision of the cache", function()
	helpers.it("is 0 while the cache holds none that is a number", function()
		for _, rows in ipairs({ {}, { { value = "unknown" } } }) do
			helpers.with_fresh_modules({ "metrics.engine.reader.export" }, function()
				local export = helpers.load_with_stubs("metrics.engine.reader.export")
				export.init({ paths = {}, device_id = "mine", get_db = function()
					return { nrows = function()
						local index = 0
						return function() index = index + 1; return rows[index] end
					end }
				end })
				helpers.assert_eq(export.get_db_rev(), 0)
			end)
		end
	end)
end)
