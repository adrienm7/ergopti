--- tests/unit/core/fs/engine/test_sqlite_frame_tokens.lua

--- ==============================================================================
--- MODULE: SQLite Script Framing Tokens
--- DESCRIPTION:
--- A script of the typing history counts as written only when sqlite3 prints
--- its token. No script and no stored row may forge one, so a token is drawn
--- from the kernel, drawn again when the script holds it, and never guessed
--- when the kernel gives none.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "core.fs.engine.sqlite_frame"
local Frame = require(MODULE)

--- Runs a body over a fresh module whose random source gives scripted bytes.
--- @param reads table What each read returns.
--- @param body function Receives the module and the record { opened, asked }.
local function with_random(reads, body)
	local original, record = io.open, { opened = {}, asked = {} }
	io.open = function(path, mode)
		if path ~= "/dev/urandom" then return original(path, mode) end
		record.opened[#record.opened + 1] = mode
		if not reads then return nil, "absent" end
		return { read = function(_, count)
			record.asked[#record.asked + 1] = count
			return reads[#record.asked]
		end }
	end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), record) end)
	io.open = original
	if not ok then error(err, 0) end
end

helpers.describe("SQLite framing: the token", function()
	helpers.it("spells sixteen random bytes, a new draw for each script", function()
		with_random({ "\0\1\15\16\127\128\254\255abcdefgh", string.rep("z", 16) }, function(Fresh, record)
			helpers.assert_eq(Fresh.draw_token("SELECT 1;"), "ERGOPTI_SQL_ACK_00010f107f80feff6162636465666768")
			helpers.assert_eq(Fresh.draw_token("SELECT 1;"), "ERGOPTI_SQL_ACK_" .. string.rep("7a", 16))
			helpers.assert_eq(record.opened, { "rb" }, "the source is opened once")
		end)
		helpers.assert_true(Frame.draw_token("") ~= Frame.draw_token(""))
		helpers.assert_eq(#Frame.draw_token(""), 48)
	end)

	helpers.it("is drawn again when the script already holds it", function()
		local held = "ERGOPTI_SQL_ACK_" .. string.rep("61", 16)
		with_random({ string.rep("a", 16), string.rep("a", 16), string.rep("b", 16) }, function(Fresh, record)
			helpers.assert_eq(Fresh.draw_token("x" .. held), "ERGOPTI_SQL_ACK_" .. string.rep("62", 16))
			helpers.assert_eq(#record.asked, 3)
		end)
		with_random({ string.rep("a", 16), string.rep("b", 16) }, function(Fresh)
			helpers.assert_eq(Fresh.draw_token(held), "ERGOPTI_SQL_ACK_" .. string.rep("62", 16), "at the script's first byte")
		end)
	end)

	helpers.it("is refused when the kernel gives too few bytes or no source", function()
		for _, reads in ipairs({ {}, { "short" }, { string.rep("a", 15) }, { string.rep("a", 17) }, { 1234567890123456 }, false }) do
			with_random(reads, function(Fresh)
				local ok, err = pcall(Fresh.draw_token, "SELECT 1;")
				helpers.assert_eq(ok, false)
				helpers.assert_eq(tostring(err):match("^(sqlite frame: /dev/urandom) "), "sqlite frame: /dev/urandom", tostring(err))
			end)
		end
	end)
end)

helpers.describe("SQLite framing: the script and its answer", function()
	helpers.it("ends the script, checks that no transaction is left open, then prints the token", function()
		helpers.assert_eq(Frame.payload("SELECT 1", "T"), "SELECT 1\n;\n.output stdout\nBEGIN;\nROLLBACK;\n.print T\n")
	end)

	helpers.it("splits what was printed at the token on its own line", function()
		for _, case in ipairs({
			{ "T\n", "", "" }, { "1\n2\nT\n", "1\n2\n", "" }, { "1\nT\nlate", "1\n", "late" }, { "T\nT\n", "", "T\n" },
			{ "\nT\n", "\n", "" }, { "aT\nT\nx", "aT\n", "x" },
		}) do
			helpers.assert_eq({ Frame.split(case[1], "T") }, { case[2], case[3] }, case[1])
		end
	end)

	helpers.it("takes a token inside a line, or a cut one, for data", function()
		for _, output in ipairs({ "", "T", "1\nT", "xT\n", "1\nTS\n", "1\nxT\n" }) do
			helpers.assert_eq({ Frame.split(output, "T") }, {}, output)
		end
	end)
end)
