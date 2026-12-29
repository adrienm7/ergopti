--- _shared/tests/lua/core_text/toml_codec/refusal_texts_contract.lua

--- ==============================================================================
--- MODULE: TOML Refusal Texts Contract
--- DESCRIPTION:
--- The words the user's log gets when a configuration is refused: the line, the
--- reason, and the message that carries them.
--- ==============================================================================

local M = {}

function M.register(helpers)
	local Codec = require("core.text.engine.toml_codec.codec")

	helpers.describe("toml codec refusal texts", function()
		helpers.it("names the line and the range of an integer that is too large", function()
			local _, detail = Codec.decode("a = 1\nb = 9223372036854775808\n")
			helpers.assert_eq(detail, "line 2: an integer is outside the signed 64-bit range")
		end)

		helpers.it("puts the reason after the message, in parentheses, when there is one", function()
			helpers.assert_eq(Codec.refusal("The file is refused", "line 2: why"), "The file is refused (line 2: why)")
			helpers.assert_eq(Codec.refusal("The file is refused", nil), "The file is refused")
		end)
	end)
end

return M
