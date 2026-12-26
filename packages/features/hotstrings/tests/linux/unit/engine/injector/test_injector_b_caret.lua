--- tests/unit/hotstrings/engine/injector/test_injector_b_caret.lua

--- ==============================================================================
--- MODULE: Caret Steps Over a Rewritten Text
--- DESCRIPTION:
--- A rewrite re-selects what it typed with one Shift+Left per user-perceived
--- character. One step too many selects text the rewrite never typed, so every
--- extending range is pinned at both edges and just outside them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_b_world")

--- The UTF-8 bytes of a code point.
local function utf8_of(code)
	if code < 0x80 then return string.char(code) end
	local bytes, lead = {}, nil
	local size = code < 0x800 and 2 or code < 0x10000 and 3 or 4
	for index = size, 2, -1 do
		bytes[index] = string.char(0x80 + code % 0x40)
		code = math.floor(code / 0x40)
	end
	lead = ({ 0xC0, 0xE0, 0xF0 })[size - 1]
	bytes[1] = string.char(lead + code)
	return table.concat(bytes)
end

local function steps_of(codes)
	local text = {}
	for _, code in ipairs(codes) do text[#text + 1] = utf8_of(code) end
	local result
	World.with(nil, function(injector) result = injector.caret_steps(table.concat(text)) end)
	return result
end

local A = 0x61
local ZWJ = 0x200D
local RI, RI_LAST = 0x1F1E6, 0x1F1FF
local CR, LF = 0x0D, 0x0A

local function check(cases)
	for _, case in ipairs(cases) do
		local names = {}
		for _, code in ipairs(case[1]) do names[#names + 1] = string.format("U+%04X", code) end
		helpers.assert_eq(steps_of(case[1]), case[2], table.concat(names, " "))
	end
end

helpers.describe("caret steps: extending marks (injector-caret)", function()
	helpers.it("(injector-caret) takes both edges of each extending range with the character before", function()
		local cases = {}
		for _, range in ipairs({ { 0x0300, 0x036F }, { 0x1AB0, 0x1AFF }, { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20FF },
			{ 0xFE00, 0xFE0F }, { 0xFE20, 0xFE2F }, { 0x1F3FB, 0x1F3FF }, { 0xE0020, 0xE007F },
			{ 0xE0100, 0xE01EF } }) do
			cases[#cases + 1] = { { A, range[1] }, 1 }
			cases[#cases + 1] = { { A, range[2] }, 1 }
			cases[#cases + 1] = { { A, range[1] - 1 }, 2 }
			cases[#cases + 1] = { { A, range[2] + 1 }, 2 }
		end
		check(cases)
	end)

	helpers.it("(injector-caret) joins across a zero-width joiner, and only across it", function()
		check({
			{ { A, ZWJ }, 1 },
			{ { 0x1F468, ZWJ, 0x1F469, ZWJ, 0x1F467 }, 1 },
			{ { A, ZWJ - 1, A }, 3 },
			{ { A, ZWJ + 1, A }, 3 },
		})
	end)
end)

helpers.describe("caret steps: flags and line ends (injector-caret)", function()
	helpers.it("(injector-caret) counts one step per pair of regional indicators", function()
		check({
			{ { RI, RI }, 1 },
			{ { RI_LAST, RI_LAST }, 1 },
			{ { RI - 1, RI - 1 }, 2 },
			{ { RI_LAST + 1, RI_LAST + 1 }, 2 },
			{ { RI, RI, RI }, 2 },
			{ { RI, RI, RI, RI }, 2 },
			{ { A, RI }, 2 },
			{ { RI, A, RI }, 3 },
			{ { A, ZWJ, RI, RI }, 1 },
		})
	end)

	helpers.it("(injector-caret) takes a CR LF pair as one step, and no other pair", function()
		check({
			{ { CR, LF }, 1 },
			{ { CR, CR }, 2 },
			{ { LF, LF }, 2 },
			{ { A, LF }, 2 },
			{ { CR, A }, 2 },
			{ { LF, CR }, 2 },
		})
	end)

	helpers.it("(injector-caret) refuses what is no text, naming its type", function()
		World.with(nil, function(injector)
			local ok, failure = pcall(injector.caret_steps, 5)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("caret_steps expects a string, got number", 1, true) ~= nil,
				tostring(failure))
		end)
	end)
end)
