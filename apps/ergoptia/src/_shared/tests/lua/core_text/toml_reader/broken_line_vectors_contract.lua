--- _shared/tests/lua/core_text/toml_reader/broken_line_vectors_contract.lua

--- ==============================================================================
--- MODULE: TOML Broken Line Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/toml/broken_line_vectors.json through the three
--- shared readers of a TOML text on macOS and Linux: the decoder, the record
--- scanner the editors write with and the hotstring reader see the same headers.
--- The Windows suite replays the same corpus through its two readers.
---
--- ROOT CAUSE ENCODED:
--- The scanner opened a value on every line, one that assigns nothing included:
--- after `junk {` it took the rest of the file for one value, while the decoder
--- skipped the line. A setting was read from a table no editor could find.
--- ==============================================================================

--- @param helpers table Driver test helpers.
return function(helpers)
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/toml/broken_line_vectors.json"), "rb"))
	local corpus = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	local Codec = require("core.text.engine.toml_codec.codec")
	local Reader = require("core.text.engine.toml_codec.reader")
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("shared TOML broken lines", function()
		helpers.it("(toml-broken-line) the corpus holds its cases", function()
			helpers.assert_true(#corpus.vectors >= 11, "got " .. #corpus.vectors)
		end)
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("(toml-broken-line) " .. vector.id, function()
				local document = Codec.decode(vector.toml)
				helpers.assert_eq(document and document.seen, { after = 1 }, "the decoder reads the table after the line")

				local scan, detail = Scanner.scan_records(vector.toml)
				helpers.assert_eq(detail, nil, "the scanner reads the text")
				local headers = {}
				for index, header in ipairs(scan.headers) do headers[index] = header.section end
				helpers.assert_eq(headers, vector.headers, "the scanner sees the headers")
				local last = scan.records[#scan.records]
				helpers.assert_eq({ last.section, last.key, last.value }, { "seen", "after", "1" }, "its last record")

				local entries, committed = Reader.parse_text(vector.toml)
				helpers.assert_eq({ committed, entries.sections.seen ~= nil }, { true, true }, "the hotstring reader sees the table")
			end)
		end
		-- The decoder refuses these keys with the whole file; the hotstring reader leaves out their
		-- value alone. Only a value stays open, never a bracket of its key.
		helpers.it("(toml-broken-line) the hotstring reader opens no value on the bracket of a key", function()
			for _, broken in ipairs({ "a[ = 1", "a{ = 1", "a[ = [\n1,\n]", "a[ = [ # note [\n1,\n]" }) do
				local entries, committed = Reader.parse_text("[first]\n" .. broken .. "\n[seen]\n")
				helpers.assert_eq({ committed, entries.sections.seen ~= nil }, { true, true }, broken)
			end
		end)
	end)
end
