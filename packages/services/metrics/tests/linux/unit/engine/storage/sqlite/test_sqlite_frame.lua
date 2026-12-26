--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_frame.lua

--- The framing the two long-lived sqlite3 of the metrics store share.
local helpers = require("tests.helpers")
local Frame = require("core.fs.engine.sqlite_frame")

helpers.describe("SQLite script framing", function()
	helpers.it("draws a different token for each script, absent from it", function()
		local first, second = Frame.draw_token("SELECT 1;"), Frame.draw_token("SELECT 1;")
		helpers.assert_true(first ~= second)
		helpers.assert_true(first:match("^ERGOPTI_SQL_ACK_%x+$") ~= nil)
	end)

	helpers.it("asks for the token after a check that no transaction is open", function()
		local payload = Frame.payload("SELECT 1", "TOKEN")
		helpers.assert_eq(payload, "SELECT 1\n;\n.output stdout\nBEGIN;\nROLLBACK;\n.print TOKEN\n")
	end)

	helpers.it("splits what a script printed from its acknowledgment", function()
		helpers.assert_eq({ Frame.split("TOKEN\n", "TOKEN") }, { "", "" })
		helpers.assert_eq({ Frame.split("1\n2\nTOKEN\n", "TOKEN") }, { "1\n2\n", "" })
		helpers.assert_eq({ Frame.split("1\nTOKEN\nlate", "TOKEN") }, { "1\n", "late" })
	end)

	helpers.it("takes a token inside a line or a cut one for data", function()
		for _, output in ipairs({ "", "TOK", "1\nTOKEN", "xTOKEN\n", "1\nTOKENS\n" }) do
			helpers.assert_eq(Frame.split(output, "TOKEN"), nil)
		end
	end)
end)
