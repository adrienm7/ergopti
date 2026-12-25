--- tests/unit/core/fs/test_engine_sqlite_literal.lua

--- ==============================================================================
--- MODULE: SQLite Literal Encoding Bytes and Bounds
--- DESCRIPTION:
--- Pins the exact SQL text escape() writes, the literals decode() refuses and
--- the exact-integer bound of event cursors.
--- ==============================================================================

local helpers = require("tests.helpers")
local Literal = require("core.fs.engine.sqlite.literal")
local Policy = require("core.fs.engine.sqlite.event_id_policy")

helpers.describe("SQLite literal text (engine-sqlite-literal)", function()
	helpers.it("doubles quotes and spells CR and NUL as char() expressions", function()
		helpers.assert_eq(Literal.escape("a'b"), "a''b")
		helpers.assert_eq(Literal.escape("a\rb\nc\0d"), "a'||char(13)||'b\nc'||char(0)||'d")
		helpers.assert_eq(select("#", Literal.escape("'")), 1)
	end)

	helpers.it("refuses content that is not text", function()
		for _, value in ipairs({ 5, true, {} }) do
			local ok, failure = pcall(Literal.escape, value)
			helpers.assert_eq(ok, false)
			local expected = "SQLite literal content must be a string"
			helpers.assert_eq(tostring(failure):sub(-#expected), expected)
		end
	end)

	helpers.it("decodes a whole literal, quotes included", function()
		helpers.assert_eq(Literal.decode("''"), "")
		helpers.assert_eq(Literal.decode("''''"), "'")
		helpers.assert_eq(Literal.decode("'a''b'"), "a'b")
		helpers.assert_eq(Literal.decode("''||char(0)||''"), "\0")
		helpers.assert_eq(Literal.decode("'a'||char(13)||'b'||char(0)||'c'"), "a\rb\0c")
	end)

	helpers.it("answers nil for anything escape() does not write", function()
		for _, literal in ipairs({ "", "'", "'''", "a'", "'a''", "'a'x", "'a'x||char(0)||'b'", "'a'||char(0)||",
			"'a'||char(0)||b'", "'a'||char(10)||'b'", "'a'||char()||'b'", " 'a'", "'a' " }) do
			helpers.assert_nil(Literal.decode(literal), literal)
		end
		helpers.assert_nil(Literal.decode(nil))
		helpers.assert_nil(Literal.decode(12))
	end)
end)

helpers.describe("SQLite event cursor bound (engine-sqlite-literal)", function()
	helpers.it("is the last integer whose successor a Lua number holds exactly", function()
		helpers.assert_eq(Policy.MAX_EXACT_LUA_CURSOR, 9007199254740991)
	end)
end)
