--- _shared/tests/lua/ai/selector_caption_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Model Selector Caption Behaviour Contract
--- DESCRIPTION:
--- The tray's model button reads "<emoji> <model>", and a missing model text is
--- refused, blaming the caller, instead of drawing a bare emoji.
--- ==============================================================================

local M = {}
local Caption = require("ai.engine.selector_caption")

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared model selector caption", function()
		helpers.it("the emoji and the model are separated by one space", function()
			helpers.assert_eq(Caption.compose("🦙", "qwen3:4b"), "🦙 qwen3:4b")
			helpers.assert_eq(Caption.compose("🌐", "OpenAI/gpt-4o-mini"), "🌐 OpenAI/gpt-4o-mini")
		end)

		helpers.it("a missing model text is the caller's error", function()
			local here = debug.getinfo(1, "S").short_src
			for _, bad in ipairs({ "nil", "empty", 4, {} }) do
				local model = bad
				if bad == "nil" then model = nil elseif bad == "empty" then model = "" end
				local ok, message = pcall(function() local result = Caption.compose("🦙", model) return result end)
				helpers.assert_eq(ok, false, tostring(bad))
				helpers.assert_contains(tostring(message), "model text must be a non-empty string")
				helpers.assert_eq(tostring(message):sub(1, #here), here, "the error blames the caller")
			end
		end)
	end)
end

return M
