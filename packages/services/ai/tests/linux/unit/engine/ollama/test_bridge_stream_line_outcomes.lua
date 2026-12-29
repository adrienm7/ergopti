--- tests/unit/ai/engine/ollama/test_bridge_stream_line_outcomes.lua

--- ==============================================================================
--- MODULE: Ollama Bridge, One Line Of A Stream
--- DESCRIPTION:
--- Each line of a streamed answer gives its text, a named failure, or the
--- decoded record its reader checks for the end of the stream; a blank line
--- gives nothing at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("ai.engine.bridge")

local BROKEN = "Invalid Ollama stream envelope"

helpers.describe("Ollama bridge: a stream line", function()
	for _, case in ipairs({
		{ name = "with text", line = '{"message":{"content":"He"},"done":false}', text = "He",
			record = { message = { content = "He" }, done = false } },
		{ name = "with an empty text", line = '{"message":{"content":""},"done":true}',
			record = { message = { content = "" }, done = true } },
		{ name = "with no message", line = '{"done":true}', record = { done = true } },
		{ name = "with a message which is no object", line = '{"message":"He"}', record = { message = "He" } },
		{ name = "with a text which is no string", line = '{"message":{"content":5}}',
			record = { message = { content = 5 } } },
		{ name = "with no object", line = "7", failure = BROKEN },
		{ name = "cut in the middle", line = '{"message":{"con', failure = BROKEN },
		{ name = "with an error", line = '{"error":"out of memory"}', failure = "Ollama reported a stream error" },
		{ name = "of blanks", line = " \t" },
		{ name = "of nothing", line = "" },
		{ name = "which is missing" },
	}) do
		helpers.it(case.name .. " answers its text, its failure and its record", function()
			local text, failure, record = Bridge.parse_stream_line(case.line)
			helpers.assert_eq(text, case.text)
			helpers.assert_eq(failure, case.failure)
			helpers.assert_eq(record, case.record)
		end)
	end
end)
