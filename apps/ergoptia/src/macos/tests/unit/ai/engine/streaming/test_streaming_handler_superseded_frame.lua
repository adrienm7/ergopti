--- tests/unit/ai/engine/streaming/test_streaming_handler_superseded_frame.lua

--- ==============================================================================
--- MODULE: Streaming Handler — a partial frame superseded before its paint
--- DESCRIPTION:
--- A request replaced while its partial answer is being parsed publishes
--- nothing: neither a frame nor the rows Tab would accept.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

helpers.describe("streaming handler: a superseded partial frame", function()
	helpers.it("offers no row of the replaced request", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.parse = function(block)
				f.supersede()
				return block
			end
			f.partial("one")
			helpers.assert_eq(#f.parsed, 1, "the request was replaced during the parse")
			helpers.assert_eq({ #f.shows, #f.pending.value, f.visible.value }, { 0, 0, false })
		end)
	end)
end)

return true
