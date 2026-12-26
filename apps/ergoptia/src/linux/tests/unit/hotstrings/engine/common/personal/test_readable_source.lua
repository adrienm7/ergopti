--- tests/unit/hotstrings/engine/common/personal/test_readable_source.lua

--- ==============================================================================
--- MODULE: Reading Around the Broken Lines of a Long File
--- DESCRIPTION:
--- The editors read a broken file on the thread that types. Each broken line
--- must cost a few dozen reads of the file, never one read per hotstring.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reader = require("core.text.engine.toml_codec.reader")
local Readable = require("hotstrings.engine.catalogue.readable_source")

local ENTRIES = 1000

local function row(index)
	return '"k' .. index .. '" = { output = "y", is_word = false, auto_expand = false }'
end

--- A file of one section whose broken lines stand before the given entries.
local function source(broken, line)
	local lines = { "[_meta]", 'sections_order = ["a"]', "[[a]]" }
	local before = {}
	for _, index in ipairs(broken) do before[index] = true end
	for index = 1, ENTRIES do
		if before[index] then lines[#lines + 1] = line or "k ] = 3" end
		lines[#lines + 1] = row(index)
	end
	return table.concat(lines, "\n") .. "\n"
end

--- @return table|nil document
--- @return integer left_out
--- @return integer reads Calls of the reader.
local function counted(content)
	local real, calls = Reader.parse_text, 0
	Reader.parse_text = function(...) calls = calls + 1; return real(...) end
	local ok, document, left_out = pcall(Readable.parse, content)
	Reader.parse_text = real
	assert(ok, document)
	return document, left_out, calls
end

-- A binary search among 1,000 lines, then the line itself and the whole rest.
local READS_PER_BROKEN_LINE = math.ceil(math.log(ENTRIES) / math.log(2)) + 3

local CASES = {
	{ name = "one broken line in the middle", broken = { 500 } },
	{ name = "ten broken lines", broken = { 3, 90, 180, 300, 420, 500, 640, 720, 880, 999 } },
	{ name = "a quote never closed on the first entry", broken = { 1 }, line = '"half = { output = 1 }' },
	{ name = "an array never closed", broken = { 1 }, line = '"list" = { output = "x", alternatives = [' },
	{ name = "a text never closed", broken = { 500 }, line = '"long" = { output = """never closed }' },
}

helpers.describe("readable source: a long file with broken lines (personal-broken-lines)", function()
	for _, case in ipairs(CASES) do
		helpers.it("lists every other hotstring in a few reads, " .. case.name, function()
			local document, left_out, reads = counted(source(case.broken, case.line))
			helpers.assert_eq(#document.sections.a.entries, ENTRIES)
			helpers.assert_eq(left_out, #case.broken)
			local bound = #case.broken * READS_PER_BROKEN_LINE + 2
			helpers.assert_true(reads <= bound, reads .. " reads for a bound of " .. bound)
		end)
	end
end)

helpers.describe("readable source: what only the whole file refuses (personal-broken-lines)", function()
	helpers.it("leaves out a trigger written twice and lists the rest", function()
		local content = table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]", row(1), "k ] = 3", row(2),
			row(1), row(3), "" }, "\n")
		local document, left_out = Readable.parse(content)
		helpers.assert_eq(#document.sections.a.entries, 3)
		helpers.assert_eq(left_out, 2)
	end)
end)
