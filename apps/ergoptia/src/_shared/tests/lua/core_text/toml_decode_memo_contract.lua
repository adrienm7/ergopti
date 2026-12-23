--- _shared/tests/lua/core_text/toml_decode_memo_contract.lua

--- ==============================================================================
--- MODULE: TOML Decode Memo Contract
--- DESCRIPTION:
--- One boot decodes the same config.toml in six independent owners. A text
--- decoded again costs a copy, each owner still gets a document of its own, and
--- a changed text is always decoded. Both drivers replay these cases.
---
--- FEATURES & RATIONALE:
--- 1. Instructions, not a clock: the ratio is the same on a busy host.
--- ==============================================================================

local M = {}

local ROWS = 400
-- A copy costs a twentieth of a decode; an eighth leaves room for either runtime.
local REPEAT_SHARE_MAX = 1 / 8

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Codec = require("core.text.engine.toml_codec.codec")
	local Instructions = require("tests.lua.core.instruction_count")

	helpers.describe("TOML decode memo", function()
		helpers.it("(toml-decode-memo) copies a text it has just decoded", function()
			local lines = { "[measured]" }
			for row = 1, ROWS do lines[#lines + 1] = "key_" .. row .. ' = "value ' .. row .. '"' end
			local text = table.concat(lines, "\n")
			local first = Instructions.of(function() Codec.decode(text) end)
			local again = Instructions.of(function() Codec.decode(text) end)
			helpers.assert_true(first > 0, "the counter must count")
			helpers.assert_true(again < first * REPEAT_SHARE_MAX,
				string.format("the first decode took %d instructions, the second %d", first, again))
			helpers.assert_eq(Codec.decode(text).measured["key_" .. ROWS], "value " .. ROWS)
		end)

		helpers.it("(toml-decode-memo) gives each owner a document of its own", function()
			local text = '[owner]\nlist = ["a", "b"]\nname = "kept"\n'
			local mine = Codec.decode(text)
			mine.owner.name = "changed"
			mine.owner.list[1] = "changed"
			mine.extra = true
			local other = Codec.decode(text)
			helpers.assert_eq(other.owner.name, "kept")
			helpers.assert_eq(other.owner.list[1], "a")
			helpers.assert_eq(other.extra, nil)
		end)

		helpers.it("(toml-decode-memo) decodes a changed text, and refuses a malformed one each time", function()
			helpers.assert_eq(Codec.decode("value = 1\n").value, 1)
			helpers.assert_eq(Codec.decode("value = 2\n").value, 2, "a same-length edit must be read")
			helpers.assert_eq(Codec.decode("value = 1\n").value, 1)
			for _ = 1, 2 do helpers.assert_eq(Codec.decode("value = 1\nvalue = 2\n"), nil) end
			helpers.assert_eq(next(Codec.decode("")), nil)
			helpers.assert_eq(next(Codec.decode(nil)), nil)
		end)
	end)
end

return M
