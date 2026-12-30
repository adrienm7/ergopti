--- _shared/dictionary/engine/words/data/keys.lua

--- ==============================================================================
--- MODULE: Words In Context, Keys Nearby (Shared)
--- DESCRIPTION:
--- Where the letters are on the keyboard in use, whatever its layout and shape
--- (KeyNeighbours.java): which are beside each other, which are beside the
--- space bar, and how far a touch fell from each. A computer draws its physical
--- keys in the same unit, a key's width. The numbers are 32-bit floats, as in
--- Java, so that a touch on an edge is read the same way.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")

local M = {}
local Keys = {}
Keys.__index = Keys

local f = Text.fround
--- The share of a key its edge may be away from another, or must overlap it by.
local SLACK = f(0.25)
--- How far from the edge of the space bar a finger that misses it falls, in key widths.
local NEAR = f(0.4)
local SPACE = " "

local function min(a, b) return a < b and a or b end
local function max(a, b) return a > b and a or b end

--- A key as drawn, in widths of a usual key.
--- @param letter string The lower-case letter it types without a modifier, or a space.
--- @param others string|nil What it types besides with Shift, such as « ; » on the key of « , ».
--- @param right number|nil Where the finger falls beside its middle, when the habit of the user is known.
--- @param below number|nil
--- @return table
function M.key(letter, left, top, width, height, others, right, below)
	left, top, width, height = f(left), f(top), f(width), f(height)
	right, below = f(right or 0), f(below or 0)
	return {
		letter = letter,
		left = left,
		top = top,
		width = width,
		height = height,
		aim_x = f(f(left + f(width / 2)) + right),
		aim_y = f(f(top + f(height / 2)) + below),
		others = others or "",
	}
end

--- Whether two keys are close enough for a finger to miss one for the other.
local function touches(a, b)
	local slack_x = f(min(a.width, b.width) * SLACK)
	local slack_y = f(min(a.height, b.height) * SLACK)
	local over_x = f(min(f(a.left + a.width), f(b.left + b.width)) - max(a.left, b.left))
	local over_y = f(min(f(a.top + a.height), f(b.top + b.height)) - max(a.top, b.top))
	return over_x > -slack_x and over_y > -slack_y and (over_x > slack_x or over_y > slack_y)
end

--- The keys of a keyboard.
--- @param drawn table Keys of M.key, in the order they are drawn.
--- @return table
function M.new(drawn)
	local self = setmetatable({ beside = {}, keys = {}, alone = {} }, Keys)
	for _, a in ipairs(drawn) do
		if Text.length(a.letter) == 1 then
			self.keys[a.letter] = a
			-- The keyboard may write the typographic one for this key.
			if a.letter == "'" then self.alone[Letters.APOSTROPHE] = "'" end
			for _, other in ipairs(Text.chars(a.others)) do self.alone[other] = a.letter end
			for _, b in ipairs(drawn) do
				if a ~= b and Text.length(b.letter) == 1 and touches(a, b) and b.letter ~= SPACE then
					local found = self.beside[a.letter]
					if not found then
						found = { list = {}, set = {} }
						self.beside[a.letter] = found
					end
					found.list[#found.list + 1] = b.letter
					found.set[b.letter] = true
				end
			end
		end
	end
	return self
end

--- The keys of a computer layout, as word_keyboards.json lists them: « letter, what Shift types, left, top, width,
--- height » for each.
--- @param rows table
--- @return table
function M.of_rows(rows)
	local drawn = {}
	for _, row in ipairs(rows) do
		drawn[#drawn + 1] = M.key(row[1], row[3], row[4], row[5], row[6], row[2] ~= "" and row[2] or nil)
	end
	return M.new(drawn)
end

--- The keys of any layout, from what each key of the board types without a modifier.
--- @param board table « W3C code, left, top, width, height » of each key (word_keyboards.json).
--- @param typed table W3C code → the character its key types; a key that types none, or several, holds no letter.
--- @return table
function M.of_board(board, typed)
	local drawn = {}
	for _, at in ipairs(board) do
		local letter = typed[at[1]]
		if type(letter) == "string" and Text.length(letter) == 1 then
			drawn[#drawn + 1] = M.key(letter, at[2], at[3], at[4], at[5])
		end
	end
	return M.new(drawn)
end

--- Whether two lower-case letters are on keys that touch.
function Keys:touching(a, b)
	local found = self.beside[a]
	return found ~= nil and found.set[b] == true
end

--- What the key of a character types alone: « , » for « ; »; the character itself when no key types it with Shift.
function Keys:plain(typed)
	if self.keys[typed] then return typed end
	return self.alone[typed] or typed
end

--- What the keys beside the one of a character type alone, in the order they are drawn.
--- @return table
function Keys:around(typed)
	local found = self.beside[self:plain(typed)]
	return found and found.list or {}
end

--- Whether a lower-case letter is on a key beside the space bar.
function Keys:beside_space(letter)
	return self:touching(SPACE, letter)
end

--- Whether a finger that fell here may have missed the space bar, whose middle tells nothing: it is long. Above it,
--- the letters answer.
function Keys:is_beside_space_bar(x, y)
	local bar = self.keys[SPACE]
	if not bar then return false end
	return x > f(bar.left - NEAR) and x < f(f(bar.left + bar.width) + NEAR) and y > bar.top
		and y < f(f(bar.top + bar.height) + NEAR)
end

--- The square of the distance from a point to where a finger falls for a letter, or -1 without such a key.
function Keys:square_from(letter, x, y)
	local key = self.keys[letter]
	if not key then return -1 end
	local dx = f(x - key.aim_x)
	local dy = f(y - key.aim_y)
	return f(f(dx * dx) + f(dy * dy))
end

return M
