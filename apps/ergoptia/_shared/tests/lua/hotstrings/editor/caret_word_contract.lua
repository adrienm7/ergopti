--- _shared/tests/lua/hotstrings/editor/caret_word_contract.lua

--- ==============================================================================
--- MODULE: Word at the Caret Contract
--- DESCRIPTION:
--- Replays caret_word_vectors.json against the shared rule, for the macOS and
--- Linux suites. The Windows suite replays the same corpus.
--- ==============================================================================

local M = {}

--- Registers the vector tests.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/hotstrings/caret_word_vectors.json"), "rb"))
	local corpus = require("core.text.engine.json").decode(file:read("*a"))
	file:close()
	local CaretWord = require("hotstrings.engine.catalogue.caret_word")

	helpers.describe("word at the caret", function()
		helpers.it("replays every shared vector", function()
			helpers.assert_true(#corpus.vectors > 20, "the corpus is read")
			for _, vector in ipairs(corpus.vectors) do
				local before, after = vector.text:match("^(.-)|(.*)$")
				local word = CaretWord.find({ before = before, after = after, cut_before = vector.cut_before == true,
					cut_after = vector.cut_after == true })
				local expected = type(vector.word) == "string" and vector.word or nil
				helpers.assert_eq(word or "(none)", expected or "(none)", vector.id)
			end
		end)
	end)
end

return M
