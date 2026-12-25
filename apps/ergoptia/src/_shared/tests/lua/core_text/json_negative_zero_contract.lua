--- _shared/tests/lua/core_text/json_negative_zero_contract.lua

-- Read from its text: a LuaJIT that keeps whole numbers apart, as Alpine builds it,
-- takes -0.0 written in the source for 0.
local NEGATIVE_ZERO = tonumber("-0.0")

--- The sign of a negative zero survives the shared JSON codec on every Lua.
--- Lua 5.4 reads the text "-0" as the integer 0, which has no sign: the encoder
--- wrote "-0" for a negative zero and the decoder gave back a positive one, so
--- on macOS a member edit setting it was refused while Linux accepted it.
--- @param helpers table The driver's test helpers.
--- @param Json table The shared codec.
return function(helpers, Json)
	helpers.describe("shared JSON codec: negative zero", function()
		helpers.it("keeps the sign of every spelling of a negative zero (json-negative-zero)", function()
			for _, decode in ipairs({ Json.decode, Json.decode_lossless }) do
				for _, raw in ipairs({ "-0", "-0.0", "-0e3" }) do
					helpers.assert_eq(1 / decode(raw), -math.huge, raw)
				end
				for _, raw in ipairs({ "0", "0.0", "0e3" }) do
					helpers.assert_eq(1 / decode(raw), math.huge, raw)
				end
			end
		end)

		helpers.it("accepts a member edit that sets a negative zero (json-negative-zero)", function()
			local _, receipt = Json.decode_root_object_source('{"x":0}')
			helpers.assert_eq(Json.splice_root_object_source(receipt, { x = { present = true, value = NEGATIVE_ZERO } }), '{"x":-0}')
		end)

		helpers.it("refuses an encoder that changed the sign of a zero (json-negative-zero)", function()
			local codec = assert(loadfile(debug.getinfo(Json.decode, "S").source:sub(2)))()
			local _, receipt = codec.decode_root_object_source('{"x":1}')
			for _, lie in ipairs({ { 0, "-0" }, { NEGATIVE_ZERO, "0" } }) do
				codec.encode = function() return lie[2] end
				helpers.assert_eq(codec.splice_root_object_source(receipt, { x = { present = true, value = lie[1] } }), nil)
			end
		end)
	end)
end
