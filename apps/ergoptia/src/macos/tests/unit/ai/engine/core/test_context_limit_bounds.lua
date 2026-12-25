--- tests/unit/ai/engine/core/test_context_limit_bounds.lua

--- ==============================================================================
--- MODULE: Context length limit
--- DESCRIPTION:
--- One predicate admits a context length typed in the settings window, read
--- from config.toml or applied at runtime. It accepts the text a field holds,
--- and refuses what the context buffer cannot count.
--- ==============================================================================

local helpers = require("tests.helpers")
local ContextLimit = require("ai.engine.context_limit")
local Buffer = require("ai.engine.policy.context_buffer")

helpers.describe("Context length limit", function()
	helpers.it("shares the ceiling of the context buffer", function()
		helpers.assert_eq(ContextLimit.MAX_CHARS, Buffer.MAX_CONTEXT_LENGTH)
	end)

	helpers.it("admits whole numbers up to the ceiling, typed or numeric", function()
		for _, value in ipairs({ 0, 1, 500, 500.0, "500", Buffer.MAX_CONTEXT_LENGTH,
			tostring(Buffer.MAX_CONTEXT_LENGTH) }) do
			helpers.assert_eq(ContextLimit.valid(value), true, tostring(value))
		end
	end)

	helpers.it("refuses a length above the ceiling", function()
		helpers.assert_eq(ContextLimit.valid(Buffer.MAX_CONTEXT_LENGTH + 1), false)
		helpers.assert_eq(ContextLimit.valid(tostring(Buffer.MAX_CONTEXT_LENGTH + 1)), false)
	end)

	helpers.it("refuses a fraction, text, an absent value and a non-finite number", function()
		for label, value in pairs({
			fraction = 499.5, text = "many", empty = "", boolean = true, list = { 500 },
			nan = 0 / 0, infinite = math.huge, negative_infinite = -math.huge,
		}) do
			helpers.assert_eq(ContextLimit.valid(value), false, label)
		end
		helpers.assert_eq(ContextLimit.valid(nil), false, "absent")
	end)
end)
