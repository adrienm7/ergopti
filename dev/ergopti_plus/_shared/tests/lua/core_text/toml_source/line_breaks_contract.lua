--- _shared/tests/lua/core_text/toml_source/line_breaks_contract.lua

--- ==============================================================================
--- MODULE: TOML Line Break Contract
--- DESCRIPTION:
--- Pins the line breaks of toml_codec/record_scanner.lua and the readers that use it, on both Lua
--- runners: a carriage return alone ends a line, so no reader loses what stands
--- before it. The vectors all three drivers replay are in
--- _shared/tests/corpus/toml (group toml-line-breaks).
--- ==============================================================================

local M = {}

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	local eq = helpers.assert_eq
	local Scanner = require("core.text.engine.toml_codec.record_scanner")
	local Codec = require("core.text.engine.toml_codec.codec")
	local Reader = require("core.text.engine.toml_codec.reader")

	helpers.describe("TOML line breaks", function()
		helpers.it("(toml-line-breaks) spells each of the three breaks as a line feed", function()
			for _, row in ipairs({
				{ "", "" }, { "a\nb\n", "a\nb\n" }, { "a\r\nb", "a\nb" }, { "a\rb\r", "a\nb\n" },
				{ "a\r\r\nb", "a\n\nb" }, { "a\n\rb", "a\n\nb" }, { "\r\n\r\n", "\n\n" },
			}) do
				eq({ Scanner.unify_breaks(row[1]), select("#", Scanner.unify_breaks(row[1])) }, { row[2], 1 })
			end
		end)

		helpers.it("(toml-line-breaks) gives the same lines from a stream as from the whole text", function()
			for _, text in ipairs({ "", "a", "a\nb", "a\r\nb\r\n", "a\rb\rc\nd", "\ra\n", "a\r\r\nb", "a\r\r", "\r", "a\n\nb\r\n\r\nc" }) do
				local streamed, whole = {}, {}
				for line in Scanner.physical_lines((text .. "\n"):gmatch("([^\n]*)\n")) do streamed[#streamed + 1] = line end
				for line in (text:gsub("\r\n", "\n"):gsub("\r", "\n") .. "\n"):gmatch("([^\n]*)\n") do whole[#whole + 1] = line end
				-- A stream cannot tell a carriage return at the very end of the file
				-- from the first half of a pair, and an empty last line says nothing.
				if text:sub(-1) == "\r" then whole[#whole] = nil end
				eq(streamed, whole, ("%q"):format(text))
			end
		end)

		helpers.it("(toml-line-breaks) reads a hotstring file as its text", function()
			local text = '[[one]]\r"a" = { output = "A" }\r[[two]] # note\r"b" = { output = "B" }\r\r\n"c" = { output = "C" }'
			local path = os.tmpname()
			local file = assert(io.open(path, "wb"))
			file:write(text)
			file:close()
			local ok, document, committed = pcall(Reader.parse, path)
			os.remove(path)
			eq({ ok, committed }, { true, true })
			eq(document, (Reader.parse_text(text)))
			eq({ #document.sections.one.entries, #document.sections.two.entries }, { 1, 2 })
		end)

		helpers.it("(toml-line-breaks) ends a comment inside a value at each break", function()
			for _, eol in ipairs({ "\n", "\r\n", "\r" }) do
				local raw = " [ # one, two" .. eol .. " 1, # [" .. eol .. " 'x' ] # end"
				local spans, found = assert(Codec.array_element_spans(raw)), {}
				for index, span in ipairs(spans.elements) do found[index] = raw:sub(span.first, span.last) end
				eq(found, { " # one, two" .. eol .. " 1", " # [" .. eol .. " 'x' " }, ("%q"):format(eol))
				local record = "# {" .. eol .. "{ a = 'v' }"
				local fields = assert(Codec.record_string_spans(record), ("%q"):format(eol))
				eq(record:sub(fields.a.first, fields.a.last), "'v'")
			end
		end)
	end)
end

return M
