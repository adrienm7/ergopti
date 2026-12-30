--- common/tests/lua/core_text/toml_reader/record_scanner_records_contract.lua

--- ==============================================================================
--- MODULE: TOML Record Scanner Records Contract
--- DESCRIPTION:
--- Fixes which physical lines a record owns and which records may be addressed by
--- a path. toml_quoted_headers_contract.lua covers the same scanner through the
--- batch writer.
--- ==============================================================================

local M = {}

local BOM = "\239\187\191"
-- A save scans the same few texts repeatedly; this many are kept.
local SCANS_KEPT = 4

--- Pins the lines, headers and values of the records.
--- @param helpers table The driver's test helpers.
local function register_spans(helpers)
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("TOML record scanner records", function()
		helpers.it("(toml-record-spans) splits a source into lines that keep their terminators", function()
			for _, case in ipairs({
				{ "", {} },
				{ "a", { { text = "a", eol = "" } } },
				{ "\n", { { text = "", eol = "\n" } } },
				{ "a\nb\r\nc\rd", {
					{ text = "a", eol = "\n" }, { text = "b", eol = "\r\n" }, { text = "c", eol = "\r" }, { text = "d", eol = "" } } },
				{ "a\r\r\nb\n\rc\r", {
					{ text = "a", eol = "\r" }, { text = "", eol = "\r\n" }, { text = "b", eol = "\n" },
					{ text = "", eol = "\r" }, { text = "c", eol = "\r" } } },
			}) do
				helpers.assert_eq(Scanner.scan_records(case[1]).lines, case[2], string.format("%q", case[1]))
			end
		end)

		helpers.it("(toml-record-spans) gives each record its header, exact lines and value", function()
			local scan, detail = Scanner.scan_records(table.concat({
				"top = 1", "[t . u] # note", "", "# x = [", " a.b = [ ", "  1,", "", "[no.header]", " ] ", "word", "[t]", 'c = """', "[x]", '"""', "d = 2",
			}, "\n"))
			helpers.assert_nil(detail)
			local under, plain = scan.headers[1], scan.headers[2]
			helpers.assert_eq(scan.headers, {
				{ array = false, segments = { "t", "u" }, section = "t.u", index = 2 },
				{ array = false, segments = { "t" }, section = "t", index = 11 },
			}, "a header-looking line inside a value is data")
			helpers.assert_eq(scan.records, {
				{ first = 1, last = 1, key_text = "top", key_segments = { "top" }, value_parts = { "1" }, addressable = false },
				{ first = 5, last = 9, header = under, key_text = "a.b", key_segments = { "a", "b" },
					value_parts = { "[", "1,", "", "[no.header]", "]" }, addressable = true,
					section = "t.u", key = "a.b", path = { "t", "u", "a", "b" }, value = "[ 1,  [no.header] ]" },
				{ first = 10, last = 10, header = under, value_parts = { "" }, addressable = false },
				{ first = 12, last = 14, header = plain, key_text = "c", key_segments = { "c" },
					value_parts = { '"""', "[x]", '"""' }, addressable = true,
					section = "t", key = "c", path = { "t", "c" }, value = '""" [x] """' },
				{ first = 15, last = 15, header = plain, key_text = "d", key_segments = { "d" }, value_parts = { "2" },
					addressable = true, section = "t", key = "d", path = { "t", "d" }, value = "2" },
			})
		end)

		helpers.it("(toml-record-spans) refuses a source whose last value never closes", function()
			for _, source in ipairs({ "[t]\na = [", "[t]\na = {\n", "[t]\na = '''\nx", "[t]\na = [\n]\nb = [[\n]" }) do
				local scan, detail = Scanner.scan_records(source)
				helpers.assert_nil(scan, source)
				helpers.assert_eq(detail, "unterminated TOML assignment", source)
			end
			helpers.assert_throws(function() Scanner.scan_records(nil) end, "a missing source is a caller's error, not a refused text")
		end)

		helpers.it("(toml-record-spans) opens no value on a line without an equals sign, as the decoder reads it", function()
			for _, line in ipairs({ "foo [", "foo {", 'foo """', "foo '''" }) do
				local source = "[t]\n" .. line .. "\na = 1\n"
				helpers.assert_eq(require("core.text.engine.toml_codec").decode(source), { t = { a = 1 } }, line)
				local scan = Scanner.scan_records(source)
				helpers.assert_not_nil(scan, line .. " must not refuse the other lines")
				helpers.assert_eq({ #scan.records, scan.records[1].last, scan.records[2].key }, { 2, 2, "a" }, line)
			end
		end)

		helpers.it("(toml-record-spans) drops a byte-order mark from the first line's meaning only", function()
			local scan = Scanner.scan_records(BOM .. "[t]\na = 1\n" .. BOM .. "[u]\n")
			helpers.assert_eq(#scan.headers, 1)
			helpers.assert_eq(scan.headers[1].section, "t")
			helpers.assert_eq(scan.lines[1].text, BOM .. "[t]", "the line keeps its bytes")
			helpers.assert_eq(#scan.records, 2, "a later mark is data")
		end)
	end)
end

--- Pins which headers have a name.
--- @param helpers table The driver's test helpers.
local function register_headers(helpers)
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("TOML record scanner records", function()
		helpers.it("(toml-record-spans) names only the headers it can address", function()
			for _, case in ipairs({
				-- header line, array, bare section, section with quoted headers admitted
				{ "[a]", false, "a", "a" },
				{ "[ a . b-c_9 ]", false, "a.b-c_9", "a.b-c_9" },
				{ "[[a.b]]", true, "a.b", "a.b" },
				{ "[a]# note", false, "a", "a" },
				{ "[[a]]\t# note", true, "a", "a" },
				{ "[a] x", false, nil, nil },
				{ "[a", false, nil, nil },
				{ "[[a]", true, nil, nil },
				{ "[]", false, nil, nil },
				{ "[a..b]", false, nil, nil },
				{ "[a.]", false, nil, nil },
				{ "[a b]", false, nil, nil },
				{ '[a."b.c"]', false, nil, 'a."b.c"' },
				{ "['b']", false, nil, "b" },
			}) do
				for column, options in ipairs({ false, { quoted_headers = true } }) do
					local header = Scanner.scan_records("\n" .. case[1] .. "\nk = 1\n", options or nil).headers[1]
					helpers.assert_eq(header.array, case[2], case[1] .. ": array")
					helpers.assert_eq(header.section, case[2 + column], case[1] .. ": section, grammar " .. column)
					helpers.assert_eq(header.segments ~= nil, case[2 + column] ~= nil, case[1] .. ": segments, grammar " .. column)
					helpers.assert_eq(header.index, 2, case[1] .. ": line")
				end
			end
			helpers.assert_nil(Scanner.scan_records('["a"]\n', { quoted_headers = false }).headers[1].segments,
				"quoted headers are admitted on request only")
		end)
	end)
end

--- Pins which assignments have an address.
--- @param helpers table The driver's test helpers.
local function register_addresses(helpers)
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("TOML record scanner records", function()
		helpers.it("(toml-record-spans) addresses nothing at or under an array of tables", function()
			for _, case in ipairs({
				-- headers, then whether the last one's assignment has an address
				{ "[[a]]", false }, { "[[a]]\n[a]", false }, { "[[a]]\n[a.b]", false }, { "[a.b]\nk = 1\n[[a]]\n[a.c.d]", false },
				{ "[[x]]\n[[a.b]]\n[a.b.c]", false }, { "[[a.b]]\n[[x]]\n[a.b.c]", false },
				{ "[[a]]\n[ab]", true }, { "[[a.b]]\n[a]", true }, { "[[a.b]]\n[a.c]", true }, { "[[a.b]]\n[c.b]", true },
				{ "[[a b]]\n[a]", true }, { "[a b]", false },
				-- The array owns its tables however its name is spelled, blanks included.
				{ '[["a"]]\n[a.b]', false }, { "[['a']]\n[a]", false }, { '[[a."b"]]\n[a.b.c]', false }, { '[["a.b"]]\n[a.b]', true },
				{ "[[\fa\v]]\f# note\n[a.b]", false },
			}) do
				local records = Scanner.scan_records(case[1] .. "\nk = 1\n").records
				local record = records[#records]
				helpers.assert_eq(record.addressable, case[2], case[1])
				helpers.assert_eq(record.path ~= nil, case[2], case[1] .. ": path")
				helpers.assert_nil(record.quoted, case[1])
			end
			local above = Scanner.scan_records("top = 1\n[[a]]\n").records[1]
			helpers.assert_eq(above.addressable, false, "a line above every header has no table to address")
		end)

		helpers.it("(toml-record-spans) exposes one quoted key apart from the addressable ones", function()
			local dotted = { section = "t", key = "a.b" }
			for _, case in ipairs({
				-- source, quoted identity in the bare grammar, with quoted headers admitted
				{ '[t]\n"ext:a" = 1', { section = "t", key = "ext:a" }, { section = "t", key = "ext:a" } },
				{ "[t]\n'plain' = 1", { section = "t", key = "plain" }, { section = "t", key = "plain" } },
				{ '[t]\n"a.b" = 1', nil, dotted },
				{ '[t]\n".a" = 1', nil, { section = "t", key = ".a" } },
				{ '[t]\n"" = 1', nil, nil },
				{ '[t]\n"a"."b" = 1', nil, nil },
				{ "[t]\n\"a\\q\" = 1", nil, nil },
				{ "[t]\nk = 1", nil, nil },
				{ "[t]\nword", nil, nil },
				{ '"a" = 1', nil, nil },
				{ '[[t]]\n"a" = 1', nil, nil },
				{ '["q.r"]\n"a" = 1', nil, { section = '"q.r"', key = "a" } },
			}) do
				for column, options in ipairs({ false, { quoted_headers = true } }) do
					local record = Scanner.scan_records(case[1] .. "\n", options or nil).records[1]
					helpers.assert_eq(record.quoted, case[1 + column], case[1] .. ", grammar " .. column)
					helpers.assert_eq(record.addressable, case[1] == "[t]\nk = 1", case[1] .. " addressable, grammar " .. column)
				end
			end
		end)
	end)
end

--- Pins how many scans are kept.
--- @param helpers table The driver's test helpers.
local function register_memo(helpers)
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("TOML record scanner records", function()
		helpers.it("(toml-record-spans) keeps the newest scans of a save and no more", function()
			--- Counts text searches while one source is scanned; a kept scan needs none.
			local function searches(source)
				local original, calls = string.find, 0
				string.find = function(...) calls = calls + 1; return original(...) end
				local ok, failure = pcall(Scanner.scan_records, source)
				string.find = original
				if not ok then error(failure, 0) end
				return calls
			end
			local function source(index) return "[t]\nmemo_span_" .. index .. " = 1\n" end
			for index = 1, SCANS_KEPT do Scanner.scan_records(source(index)) end
			for index = 1, SCANS_KEPT do
				helpers.assert_eq(searches(source(index)), 0, "scan " .. index .. " is still kept")
			end
			Scanner.scan_records(source(SCANS_KEPT + 1))
			helpers.assert_true(searches(source(1)) > 0, "a newer scan replaces the oldest")
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_spans(helpers)
	register_headers(helpers)
	register_addresses(helpers)
	register_memo(helpers)
end

return M
