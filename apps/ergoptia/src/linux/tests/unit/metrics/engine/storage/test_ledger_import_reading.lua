--- tests/unit/metrics/engine/storage/test_ledger_import_reading.lua

--- ==============================================================================
--- MODULE: What Another Device's Ledger Text May Say
--- DESCRIPTION:
--- A synced ledger is a file any program can write. These cases feed the reader
--- torn, hostile and unusual text and state what it admits, what it refuses and
--- why, and where the last complete batch ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Import = require("metrics.engine.ledger_import")

local SCHEMA = table.concat({
	"CREATE TABLE IF NOT EXISTS events_a (",
	"  device_id TEXT NOT NULL,",
	"  id INTEGER NOT NULL,",
	"  body TEXT,",
	"  n REAL,",
	"  PRIMARY KEY (device_id, id),",
	"  UNIQUE INDEX (body),",
	"  CHECK NOT (n),",
	"  FOREIGN KEY (device_id) REFERENCES devices",
	");",
}, "\n")

local COLUMNS = Import.raw_columns(SCHEMA)

local function insert(values, names, name)
	return "INSERT OR IGNORE INTO " .. (name or "events_a") .. " (" .. (names or "device_id, id, body")
		.. ") VALUES (" .. values .. ");\n"
end

local function admitted(values, names)
	local statements, reason = Import.admit(insert(values, names), "d", COLUMNS)
	helpers.assert_eq(reason, nil, values)
	return statements[1]
end

local function refused(text, why)
	local statements, reason = Import.admit(text, "d", COLUMNS)
	helpers.assert_nil(statements, text)
	helpers.assert_true(reason:find(why, 1, true) ~= nil, text .. " refused as: " .. tostring(reason))
end

--- The statement the reader renders for one body value.
local function rendered(body)
	return "INSERT OR IGNORE INTO events_a (device_id, id, body) VALUES ('d', 1, " .. body .. ");"
end

helpers.describe("Foreign ledger text", function()
	it("takes a folder name as a device id only when it is one path component", function()
		for _, name in ipairs({ "a", "A-b_c.9", "...", string.rep("x", 255) }) do
			helpers.assert_true(Import.is_foreign_device_id(name), name)
		end
		for _, name in ipairs({ "", ".", "..", string.rep("x", 256), "a/b", "a b", "a'b", "a\n" }) do
			helpers.assert_eq(Import.is_foreign_device_id(name), false, name)
		end
		helpers.assert_eq(Import.is_foreign_device_id(nil), false)
		helpers.assert_eq(Import.is_foreign_device_id(7), false)
	end)

	it("reads the columns of each raw table and none of its constraints", function()
		local names = {}
		for name in pairs(COLUMNS.events_a) do names[#names + 1] = name end
		table.sort(names)
		helpers.assert_eq(table.concat(names, ","), "body,device_id,id,n")
	end)

	it("refuses a schema that could not hold another device's rows", function()
		for _, schema in ipairs({
			"",
			"CREATE TABLE IF NOT EXISTS events_b (\n  id INTEGER,\n  x TEXT\n);",
			"CREATE TABLE IF NOT EXISTS events_b (\n  device_id TEXT,\n  x TEXT\n);",
		}) do
			helpers.assert_eq(pcall(Import.raw_columns, schema), false, schema)
		end
	end)

	it("ends the last complete batch after its own COMMIT only", function()
		local batch = "\nBEGIN TRANSACTION;\n\nCOMMIT;\n"
		local cases = {
			{ "", 0 },
			{ batch, #batch },
			{ batch .. batch, 2 * #batch },
			{ batch .. "\nBEGIN TRANSACTION;\n", #batch },
			{ batch .. "\nCOMMIT;", #batch },
			{ batch .. "x COMMIT;\n", #batch },
			{ "-- a\nCOMMIT;\n", 0 },
			{ "-- a\n\nCOMMIT;\n", 14 },
			{ batch .. "-- a torn comment\nCOMMIT;", #batch },
			{ batch .. "-- a comment without end", #batch },
			{ batch .. "-- it's\n\nCOMMIT;\n", #batch + 17 },
			{ "-\nCOMMIT;\n", 10 },
			{ "-'\nCOMMIT;\n'", 0 },
			{ "\n'a\nCOMMIT;\n'", 0 },
			{ "\n'a''\nCOMMIT;\n'\nCOMMIT;\n", 24 },
			{ "\n''\nCOMMIT;\n", 12 },
			{ batch .. "'unterminated\nCOMMIT;\n", #batch },
			{ batch .. "'a'''\nCOMMIT;\n", #batch + 14 },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Import.last_complete_batch(case[1]), case[2], case[1])
		end
	end)

	it("re-renders every literal form a driver writes", function()
		for _, literal in ipairs({ "NULL", "X'00ff'", "x'0A'", "X''", "CAST(X'6162' AS TEXT)", "0", "-7", "12",
			"1.5", "-0.25", "1e5", "-2E+4", "3e-2", "1.5e-3", "-6.02E23", "''", "'it''s'", "'a, );'" }) do
			helpers.assert_eq(admitted("'d', 1, " .. literal), rendered(literal))
		end
	end)
end)

helpers.describe("Foreign ledger text, continued", function()
	it("joins the CR and NUL concatenations into their exact bytes", function()
		local cases = {
			{ "'a'||char(0)", "CAST(X'6100' AS TEXT)" },
			{ "'a'||char(13)||'b'", "CAST(X'610D62' AS TEXT)" },
			{ "''||char(13)||''||char(0)||''", "CAST(X'0D00' AS TEXT)" },
			{ "'a'''||char(13)||'''b'", "CAST(X'61270D2762' AS TEXT)" },
			{ "'a'||'b'", "CAST(X'6162' AS TEXT)" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(admitted("'d', 1, " .. case[1]), rendered(case[2]), case[1])
		end
	end)

	it("refuses anything that is not one literal", function()
		for _, value in ipairs({ "'open", "'a'||'open", "'a'||", "'a'||char(1)", "'a'||char(x)", "X'0'", "X'zz'",
			"CAST(X'6' AS TEXT)", "CAST('a' AS TEXT)", "abc", "-", ".5", "" }) do
			refused(insert("'d', 1, " .. value), "")
		end
		refused(insert("'d', 1, 'open"), "value is not a literal at byte")
	end)

	it("reads past comments, framing and blank space", function()
		local text = " \t\r\n-- a\nBEGIN TRANSACTION;\nPRAGMA foreign_keys = OFF;\n" .. insert("'d', 1, 'x'")
			.. "COMMIT;\n  "
		local statements, reason = Import.admit(text, "d", COLUMNS)
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(statements[1], rendered("'x'"))
		helpers.assert_eq(#statements, 1)
		helpers.assert_eq(#Import.admit("", "d", COLUMNS), 0)
		helpers.assert_eq(#Import.admit("COMMIT;", "d", COLUMNS), 0)
	end)

	it("admits blank space around the separators of a row", function()
		helpers.assert_eq(admitted("'d' , 1\n,\t'x' ", "device_id , id,  body "), rendered("'x'"))
	end)

	it("says why and at which byte it refused", function()
		refused("-- torn", "unterminated comment at byte 0")
		refused("COMMIT;DROP TABLE meta;", "statement outside the ledger grammar at byte 7")
		refused(insert("'d', 1, 'x'", nil, "events_z"), "unknown raw table events_z")
		refused(insert("'d', 1, 'x'", "device_id, id, rowid"), "column refused: rowid")
		refused(insert("'d', 1, 2, 3", "device_id, id, body, body"), "column refused: body")
		refused(insert("'d', 1", "id, device_id"), "a row must start with device_id, id")
		refused(insert("'d', 1", "device_id, body"), "a row must start with device_id, id")
		refused(insert("'d', 1"), "column and value counts differ")
		refused(insert("'d', 1, 'x', 'y'"), "column and value counts differ")
		refused(insert("'e', 1, 'x'"), "a row of another device")
		refused(insert("'d', '1', 'x'"), "an event id is not an integer")
		refused(insert("'d', 1.0, 'x'"), "an event id is not an integer")
		refused(insert("'d', -1, 'x'"), "an event id is not an integer")
		refused(insert("'d', 1, 'x' 'y'"), "value is not followed by a separator")
		refused("INSERT OR IGNORE INTO events_a (device_id, id) VALUES ('d', 1)", "value is not followed by a separator")
		refused("INSERT OR IGNORE INTO events_a (device_id, id) VALUES ('d', 1) ;x", "value is not followed by a separator")
	end)

	it("takes a device id holding a quote as that device's own text", function()
		local statements = Import.admit(insert("'a''b', 1, 'x'"), "a'b", COLUMNS)
		helpers.assert_eq(#statements, 1)
	end)
end)
