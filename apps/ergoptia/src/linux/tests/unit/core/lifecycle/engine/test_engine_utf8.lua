--- tests/unit/core/lifecycle/engine/test_engine_utf8.lua

--- ==============================================================================
--- MODULE: UTF-8 Compatibility Shim Contract
--- DESCRIPTION:
--- Vectors written from the Unicode standard (Table 3-7, well-formed byte
--- sequences) for the shim the LuaJIT daemon installs as utf8. The exhaustive
--- comparison against Lua 5.4's own library is the macOS twin.
---
--- The error position pinned here is the first offending byte; Lua 5.4's
--- utf8.len reports the start of the ill-formed sequence instead.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shim = require("core.lifecycle.engine.compat.utf8")

-- { codepoint, bytes } at every encoding boundary.
local BOUNDARIES = {
	{ 0, "\0" }, { 0x41, "A" }, { 0x7F, "\127" }, { 0x80, "\194\128" }, { 0xE9, "\195\169" },
	{ 0x7FF, "\223\191" }, { 0x800, "\224\160\128" }, { 0xFFF, "\224\191\191" }, { 0x1000, "\225\128\128" },
	{ 0x20AC, "\226\130\172" }, { 0xD7FF, "\237\159\191" }, { 0xE000, "\238\128\128" }, { 0xFFFF, "\239\191\191" },
	{ 0x10000, "\240\144\128\128" }, { 0x1F600, "\240\159\152\128" }, { 0x3FFFF, "\240\191\191\191" },
	{ 0x40000, "\241\128\128\128" }, { 0xFFFFF, "\243\191\191\191" }, { 0x100000, "\244\128\128\128" },
	{ 0x10FFFF, "\244\143\191\191" },
}

-- { bytes, position of the first offending byte }.
local ILL_FORMED = {
	{ "\128", 1 }, { "\191", 1 }, { "\192\128", 1 }, { "\193\191", 1 }, { "\245\128\128\128", 1 }, { "\255", 1 },
	{ "\194", 2 }, { "\194\127", 2 }, { "\194\192", 2 }, { "\223\192", 2 },
	{ "\224\159\128", 2 }, { "\224\192\128", 2 }, { "\225\127\128", 2 }, { "\237\160\128", 2 }, { "\239\192\128", 2 },
	{ "\225", 2 }, { "\225\128", 3 }, { "\225\128\127", 3 }, { "\225\128\192", 3 },
	{ "\240\143\128\128", 2 }, { "\244\144\128\128", 2 }, { "\241\127\128\128", 2 }, { "\241\192\128\128", 2 },
	{ "\241", 2 }, { "\241\128", 3 }, { "\241\128\127\128", 3 }, { "\241\128\192\128", 3 },
	{ "\241\128\128", 4 }, { "\241\128\128\127", 4 }, { "\241\128\128\192", 4 },
}

local function collect(s)
	local out = {}
	for position, codepoint in Shim.codes(s) do out[#out + 1] = { position, codepoint } end
	return out
end

helpers.describe("utf8 shim (engine-utf8)", function()
	helpers.it("encodes, measures and decodes every boundary", function()
		for _, pair in ipairs(BOUNDARIES) do
			local codepoint, bytes = pair[1], pair[2]
			helpers.assert_eq(Shim.char(codepoint), bytes, tostring(codepoint))
			helpers.assert_eq(Shim.len(bytes), 1, tostring(codepoint))
			helpers.assert_eq(collect(bytes), { { 1, codepoint } })
			helpers.assert_eq(Shim.codepoint(bytes), codepoint)
		end
	end)

	helpers.it("encodes several codepoints into one string", function()
		helpers.assert_eq(Shim.char(0x41, 0xE9, 0x20AC, 0x1F600), "A\195\169\226\130\172\240\159\152\128")
		helpers.assert_eq(Shim.char(), "")
	end)

	helpers.it("refuses codepoints outside Unicode and non-numbers", function()
		for _, case in ipairs({
			{ -1, "bad argument #1 to 'char' (number expected, got number)" },
			{ "65", "bad argument #1 to 'char' (number expected, got string)" },
			{ 0x110000, "bad argument #1 to 'char' (value out of range)" },
		}) do
			local ok, err = pcall(Shim.char, case[1])
			helpers.assert_eq(ok, false, tostring(case[1]))
			helpers.assert_eq((tostring(err):gsub("^.-:%d+: ", "")), case[2])
		end
	end)

	helpers.it("counts and reports the first offending byte of ill-formed input", function()
		helpers.assert_eq(Shim.len(""), 0)
		helpers.assert_eq(Shim.len("a\195\169\226\130\172\240\159\152\128z"), 5)
		for _, case in ipairs(ILL_FORMED) do
			local count, position = Shim.len(case[1])
			helpers.assert_nil(count)
			helpers.assert_eq(position, case[2], (case[1]:gsub(".", function(c) return c:byte() .. " " end)))
			local shifted = { Shim.len("ab" .. case[1]) }
			helpers.assert_eq(shifted[2], case[2] + 2)
		end
		helpers.assert_eq({ Shim.len(5) }, { nil, 0 })
		helpers.assert_eq({ Shim.len(nil) }, { nil, 0 })
	end)

	helpers.it("iterates byte positions", function()
		helpers.assert_eq(collect("a\195\169\226\130\172!"), { { 1, 97 }, { 2, 0xE9 }, { 4, 0x20AC }, { 7, 33 } })
		helpers.assert_eq(collect(""), {})
		local iterator = Shim.codes(12)
		helpers.assert_eq(type(iterator), "function")
		helpers.assert_eq(select("#", iterator()), 0)
	end)

	helpers.it("raises on an ill-formed byte after yielding what precedes it, as Lua 5.4 does", function()
		local seen = {}
		local ok, err = pcall(function()
			for position, codepoint in Shim.codes("ab\255cd") do seen[#seen + 1] = { position, codepoint } end
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "invalid UTF-8 code")
		helpers.assert_eq(seen, { { 1, 97 }, { 2, 98 } })
		for _, case in ipairs(ILL_FORMED) do
			local raised = pcall(collect, case[1])
			helpers.assert_eq(raised, false, (case[1]:gsub(".", function(c) return c:byte() .. " " end)))
		end
	end)
end)

helpers.describe("utf8 shim offsets and ranges (engine-utf8)", function()
	helpers.it("answers the position past the end for one character more than there are", function()
		helpers.assert_eq(Shim.offset("", 1), 1)
		helpers.assert_nil(Shim.offset("", 2))
		helpers.assert_eq(Shim.offset("abc", 4), 4)
		helpers.assert_nil(Shim.offset("abc", 5))
		helpers.assert_eq(Shim.offset("a\195\169", 3), 4)
		helpers.assert_nil(Shim.offset("", 0))
		helpers.assert_nil(Shim.offset("", -1))
	end)

	helpers.it("finds the byte position of a character from either end", function()
		local s = "a\195\169\226\130\172!"
		for index, position in ipairs({ 1, 2, 4, 7 }) do
			helpers.assert_eq(Shim.offset(s, index), position)
			helpers.assert_eq(Shim.offset(s, index - 5), position)
		end
		helpers.assert_nil(Shim.offset(s, 0))
		helpers.assert_eq(Shim.offset(s, 5), 8)
		helpers.assert_nil(Shim.offset(s, 6))
		helpers.assert_nil(Shim.offset(s, -5))
		helpers.assert_nil(Shim.offset(s, -9))
		helpers.assert_nil(Shim.offset("a\255", 2))
		helpers.assert_eq(Shim.offset("a\255", 1), 1)
		helpers.assert_nil(Shim.offset("a\255", -1))
		helpers.assert_nil(Shim.offset(nil, 1))
		helpers.assert_nil(Shim.offset(5, 1))
		helpers.assert_nil(Shim.offset("ab", "1"))
		helpers.assert_nil(Shim.offset("ab", nil))
	end)

	helpers.it("returns the codepoints of a character range", function()
		local s = "a\195\169\226\130\172!"
		helpers.assert_eq({ Shim.codepoint(s) }, { 97 })
		helpers.assert_eq({ Shim.codepoint(s, 2) }, { 0xE9 })
		helpers.assert_eq({ Shim.codepoint(s, 2, 3) }, { 0xE9, 0x20AC })
		helpers.assert_eq({ Shim.codepoint(s, 1, 9) }, { 97, 0xE9, 0x20AC, 33 })
		helpers.assert_eq(select("#", Shim.codepoint(s, 3, 2)), 0)
		helpers.assert_eq(select("#", Shim.codepoint(nil)), 0)
	end)

	helpers.it("answers one nil out of range, and leaks no global while decoding", function()
		helpers.assert_eq(select("#", Shim.offset("a", 5)), 1)
		Shim.len("\195\169\226\130\172\240\159\152\128")
		helpers.assert_nil(rawget(_G, "byte_count"))
		helpers.assert_nil(rawget(_G, "codepoint"))
	end)

	helpers.it("returns nothing for an end before the start and stops at the end of the string", function()
		helpers.assert_eq(select("#", Shim.codepoint("ab", 1, 0)), 0)
		helpers.assert_eq({ Shim.codepoint("ab", 1, math.huge) }, { 97, 98 })
	end)

	helpers.it("installs itself only where the utf8 library is incomplete", function()
		local original = rawget(_G, "utf8")
		local ok, err = pcall(function()
			_G.utf8 = nil
			helpers.assert_eq(Shim.install(), true)
			local installed = rawget(_G, "utf8")
			for _, name in ipairs({ "len", "offset", "codes", "char", "codepoint" }) do
				helpers.assert_true(rawequal(installed[name], Shim[name]), name)
			end
			for _, missing in ipairs({ "codes", "char", "offset", "len" }) do
				local partial = { codes = 1, char = 2, offset = 3, len = 4 }
				partial[missing] = nil
				_G.utf8 = partial
				helpers.assert_eq(Shim.install(), true, "without " .. missing)
				helpers.assert_true(rawequal(rawget(_G, "utf8").len, Shim.len), "without " .. missing)
			end
			local native = { codes = 1, char = 2, offset = 3, len = 4 }
			_G.utf8 = native
			helpers.assert_eq(Shim.install(), false)
			helpers.assert_true(rawequal(rawget(_G, "utf8"), native))
		end)
		_G.utf8 = original
		if not ok then error(err, 0) end
	end)
end)
