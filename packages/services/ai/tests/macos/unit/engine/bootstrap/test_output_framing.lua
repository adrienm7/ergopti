--- tests/unit/ai/engine/bootstrap/test_output_framing.lua

--- ==============================================================================
--- MODULE: Bootstrap Output Framing
--- DESCRIPTION:
--- A native read callback can cut an installer marker anywhere. The framer may
--- only publish whole lines, keeps each stream's remainder apart, and gives the
--- remainder up when the task ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Output = require("ai.engine.bootstrap.output")

--- Calls one framer and keeps both results together.
local function frame(framer, stdout, stderr, terminal)
	return table.pack(framer(stdout, stderr, terminal))
end

helpers.describe("bootstrap output framing", function()
	helpers.it("holds a marker cut by a read until its line ends", function()
		local framer = Output.new()
		helpers.assert_eq(frame(framer, "[STA", ""), { n = 2, "", "" })
		helpers.assert_eq(frame(framer, "GE] uv\n[ST", ""), { n = 2, "[STAGE] uv\n", "" })
		helpers.assert_eq(frame(framer, "AGE] venv\n", ""), { n = 2, "[STAGE] venv\n", "" })
	end)

	helpers.it("publishes every complete line of one read and keeps only the last partial", function()
		local framer = Output.new()
		helpers.assert_eq(frame(framer, "a\nb\nc", ""), { n = 2, "a\nb\n", "" })
		helpers.assert_eq(frame(framer, nil, nil, true), { n = 2, "c", "" })
	end)

	helpers.it("treats a carriage return as the end of a progress line", function()
		local framer = Output.new()
		helpers.assert_eq(frame(framer, "10 %\r20", ""), { n = 2, "10 %\r", "" })
		helpers.assert_eq(frame(framer, " %\r", ""), { n = 2, "20 %\r", "" })
	end)

	helpers.it("never joins a stdout remainder with a stderr one", function()
		local framer = Output.new()
		helpers.assert_eq(frame(framer, "out", "err"), { n = 2, "", "" })
		helpers.assert_eq(frame(framer, "\n", "or\n"), { n = 2, "out\n", "error\n" })
	end)

	helpers.it("flushes both remainders once when the task ends", function()
		local framer = Output.new()
		frame(framer, "last", "why")
		helpers.assert_eq(frame(framer, " line", " so", true), { n = 2, "last line", "why so" })
		helpers.assert_eq(frame(framer, nil, nil, true), { n = 2, "", "" }, "a flushed remainder came back")
	end)

	helpers.it("flushes only on the literal terminal flag", function()
		local framer = Output.new()
		helpers.assert_eq(frame(framer, "cut", "cut", 1), { n = 2, "", "" })
	end)

	helpers.it("keeps the remainders of two tasks apart", function()
		local first, second = Output.new(), Output.new()
		frame(first, "first", "")
		helpers.assert_eq(frame(second, "\n", ""), { n = 2, "\n", "" })
	end)
end)
