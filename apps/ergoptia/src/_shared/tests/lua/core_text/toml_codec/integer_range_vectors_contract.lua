--- _shared/tests/lua/core_text/toml_codec/integer_range_vectors_contract.lua

--- ==============================================================================
--- MODULE: TOML Integer Range Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/toml/integer_range_vectors.json through both
--- decoders of the shared codec on macOS and Linux: a document with an integer
--- past the signed 64-bit range is refused whole and the refusal names its line.
--- The Windows suite replays the same corpus through its typed document reader.
---
--- ROOT CAUSE ENCODED:
--- A prefixed integer that large was refused without a reason, a decimal one was
--- read as a rounded float, and Windows read the prefixed one as text.
--- ==============================================================================

--- @param helpers table Driver test helpers.
return function(helpers)
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/toml/integer_range_vectors.json"), "rb"))
	local corpus = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	local Codec = require("core.text.engine.toml_codec.codec")

	helpers.describe("shared TOML integer range", function()
		helpers.it("(toml-integer-range) the corpus holds its cases", function()
			helpers.assert_true(#corpus.vectors >= 30, "got " .. #corpus.vectors)
		end)
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("(toml-integer-range) " .. vector.id, function()
				for name, decode in pairs({ decode = Codec.decode, decode_with_shapes = function(source)
					local document, shapes, detail = Codec.decode_with_shapes(source)
					helpers.assert_eq(shapes == nil, document == nil, "a refused document gives no receipt")
					return document, detail
				end }) do
					local document, detail = decode(vector.toml)
					if vector.refused_line then
						helpers.assert_eq(document, nil, name .. " refuses the document")
						helpers.assert_true(type(detail) == "string"
							and detail:find("line " .. vector.refused_line .. ":", 1, true) ~= nil,
							name .. " names the line, got " .. tostring(detail))
					else
						helpers.assert_eq(type(document), "table", name .. " reads the document: " .. tostring(detail))
						if vector.integer then
							helpers.assert_eq(document.n, tonumber(vector.integer), name .. " value")
						end
					end
				end
			end)
		end
		helpers.it("(toml-integer-range) a document refused for its syntax gives no other result", function()
			helpers.assert_eq(select("#", Codec.decode("a = 1\n")), 1, "an accepted document comes alone")
			helpers.assert_eq(Codec.decode("a = \n"), nil)
		end)
	end)
end
