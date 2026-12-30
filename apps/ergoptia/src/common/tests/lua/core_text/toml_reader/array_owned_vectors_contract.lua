--- common/tests/lua/core_text/toml_reader/array_owned_vectors_contract.lua

--- ==============================================================================
--- MODULE: TOML Tables Under an Array Contract
--- DESCRIPTION:
--- Replays common/tests/corpus/toml/array_owned_vectors.json through the record
--- scanner the editors write with, against what the decoder holds at each path.
---
--- ROOT CAUSE ENCODED:
--- The scanner knew an array of tables by its plain name only. After `[["a"]]`, a
--- setting of `[a.b]` was offered as one that can be rewritten by its path, though
--- the decoder holds it inside the array, where that path leads nowhere.
--- ==============================================================================

--- @param helpers table Driver test helpers.
return function(helpers)
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/toml/array_owned_vectors.json"), "rb"))
	local corpus = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	local Codec = require("core.text.engine.toml_codec.codec")
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("shared TOML tables under an array", function()
		helpers.it("(toml-array-owned) the corpus holds its cases", function()
			helpers.assert_true(#corpus.vectors >= 8, "got " .. #corpus.vectors)
		end)
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("(toml-array-owned) " .. vector.id, function()
				for _, options in ipairs({ false, { quoted_headers = true } }) do
					local paths = {}
					for _, record in ipairs(Scanner.scan_records(vector.toml, options or nil).records) do
						if record.addressable then
							paths[#paths + 1] = table.concat(record.path, ".")
							local held = Codec.decode(vector.toml)
							for _, segment in ipairs(record.path) do held = type(held) == "table" and held[segment] or nil end
							helpers.assert_eq(held, 1, "the decoder holds the setting at " .. paths[#paths])
						end
					end
					helpers.assert_eq(paths, vector.rewritable, options and "with quoted headers" or "with plain headers")
				end
			end)
		end
	end)
end
