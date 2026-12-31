--- _shared/tests/lua/metrics/transfer/token_encoding_edge_contract.lua

--- ==============================================================================
--- MODULE: Token Encoding Edge Contract
--- DESCRIPTION:
--- What the vector corpus does not reach: brackets that open no marker, characters
--- of every UTF-8 length beside a marker, a key no reading fits, how many tokens
--- each n-gram family holds and the order of the rewrites.
--- ==============================================================================

local M = {}

local Encoding = require("metrics.engine.privacy.token_encoding")

--- One character of each UTF-8 length, at the lowest lead byte of the longer ones.
local CHARACTERS = { "a", "\127", "\195\169", "\224\160\128", "\226\130\172", "\240\144\128\128" }

local FAMILIES = { "ngram_chars", "ngram_bigrams", "ngram_trigrams", "ngram_quadgrams", "ngram_pentagrams",
	"ngram_hexagrams", "ngram_heptagrams" }

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("metrics.engine.privacy.token_encoding: edges", function()
		helpers.it("leaves what is no typed text alone", function()
			helpers.assert_eq(Encoding.event_token(12), 12)
			helpers.assert_nil(Encoding.event_token(nil))
		end)

		helpers.it("reads a bracket that opens no marker as a typed bracket", function()
			helpers.assert_eq(Encoding.tokens("[nope]"), { "[", "n", "o", "p", "e", "]" })
			helpers.assert_eq(Encoding.tokens("[ab"), { "[", "a", "b" })
		end)

		helpers.it("splits and migrates characters of every UTF-8 length", function()
			for _, character in ipairs(CHARACTERS) do
				helpers.assert_eq(Encoding.tokens(character .. "z"), { character, "z" })
				helpers.assert_eq(Encoding.migrate_key(character .. "[BS]", 2), character .. "[BS]",
					"the marker reading holds two tokens")
			end
		end)

		helpers.it("reads every stray continuation byte of a damaged key by one rule", function()
			for byte = 0x80, 0xBF do
				local stray = string.char(byte) .. "a"
				helpers.assert_eq(Encoding.tokens(stray .. "z"), { stray, "z" })
				helpers.assert_eq(Encoding.migrate_key(stray .. "[BS]", 2), stray .. "[BS]")
			end
		end)

		helpers.it("escapes every bracket of a key no reading fits", function()
			helpers.assert_eq(Encoding.migrate_key("[BS]", 9), "[[BS]")
			helpers.assert_eq(Encoding.migrate_key("a[b[", 1), "a[[b[[")
		end)

		helpers.it("counts one token more in each family than in the one before", function()
			for count, family in ipairs(FAMILIES) do
				local key = string.rep("a", count - 1) .. "[BS]"
				helpers.assert_eq(Encoding.migration_statements({ [family] = { key } }), {}, family)
			end
		end)

		helpers.it("rewrites a family's keys in their own order", function()
			local statements = Encoding.migration_statements({ ngram_bigrams = { "[b", "[a" } })
			helpers.assert_eq(#statements, 2)
			helpers.assert_contains(statements[1], "WHERE token=CAST(X'5B61' AS TEXT)")
			helpers.assert_contains(statements[2], "WHERE token=CAST(X'5B62' AS TEXT)")
		end)

		helpers.it("refuses a table that glues no tokens", function()
			local ok, failure = pcall(Encoding.migration_statements, { ngram_words = { "[" } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "unknown n-gram family")
		end)
	end)
end

return M
