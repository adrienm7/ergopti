--- _shared/tests/lua/core_text/inline_table_multiline_array_contract.lua

--- ==============================================================================
--- MODULE: Multi-line Array Inside An Inline Table Contract
--- DESCRIPTION:
--- TOML lets a value of an inline table span lines when the value itself may,
--- as an array does. The decoder deferred only values opening with a bracket,
--- so such a file read as malformed and none of its settings applied.
--- ==============================================================================

return function(helpers)
	local Codec = require("core.text.engine.toml_codec.codec")

	helpers.describe("inline table holding a multi-line array (toml-inline-multiline-array)", function()
		helpers.it("reads the array and the keys around it", function()
			helpers.assert_eq(Codec.decode("t = { a = 1, x = [\n  1, # one\n  2,\n], y = \"z\" }\nnext = 3\n"),
				{ t = { a = 1, x = { 1, 2 }, y = "z" }, next = 3 })
		end)

		helpers.it("still refuses a table that never closes", function()
			helpers.assert_eq(Codec.decode("t = { x = [\n1,\nnext = 3\n"), nil)
		end)
	end)
end
