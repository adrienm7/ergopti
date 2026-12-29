--- _shared/dictionary/engine/words/mend.lua

--- ==============================================================================
--- MODULE: Words In Context, A Sign For A Letter (Shared)
--- DESCRIPTION:
--- What letters and one sign or digit among them should have been when the
--- finger missed a letter for the sign's key: « ;e » is « Je » where « ; » is
--- beside « j » (WordEngine.java's mend()). It reads the text in UTF-16 code
--- units, as Java does. Methods of the engine.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Context = require("dictionary.engine.words.context")
local Contest = require("dictionary.engine.words.contest")
local Place = require("dictionary.engine.words.place")
local U = require("dictionary.engine.words.util")

local M = {}

local CERTAIN_SCORE = U.CERTAIN_SCORE
local NEVER = U.NEVER
local START, BREAK = Context.START, Context.BREAK
local DOT_UNIT = 0x2E
--- The signs that end a word, which is then seldom cut short.
local ENDS = { ["."] = true, [","] = true, [";"] = true, [":"] = true, ["!"] = true, ["?"] = true,
	["…"] = true, [")"] = true, ["»"] = true, ['"'] = true }
local length = Text.length
local max, has_apostrophe = U.max, U.has_apostrophe




-- ===================================
-- ===================================
-- ======= 1/ The sign ===============
-- ===================================
-- ===================================

local APOSTROPHE_UNIT, STRAIGHT_UNIT = 0x2019, 0x27

local function is_apostrophe_unit(unit)
	return unit == STRAIGHT_UNIT or unit == APOSTROPHE_UNIT
end

--- Whether a code unit is a part of a word.
local function is_written(unit)
	return Context.is_letter(unit) or is_apostrophe_unit(unit)
end

--- Where the only code unit of a word that is no letter stands (from 0), or -1 when there is none, or several.
local function lone_sign(token)
	local found = -1
	for i = 1, #token do
		if not is_written(token[i]) then
			if found >= 0 then return -1 end
			found = i - 1
		end
	end
	return found
end

local function lone_apostrophe(token)
	local first_straight, first_curly, last_straight, last_curly = -1, -1, -1, -1
	for i = 1, #token do
		if token[i] == STRAIGHT_UNIT then
			if first_straight < 0 then first_straight = i - 1 end
			last_straight = i - 1
		elseif token[i] == APOSTROPHE_UNIT then
			if first_curly < 0 then first_curly = i - 1 end
			last_curly = i - 1
		end
	end
	local at = max(first_straight, first_curly)
	return at == max(last_straight, last_curly) and at or -1
end

--- How likely the sign was meant, both sides of it being words: « fin,il ».
function M:apart(units, at, next_word)
	local letters = self.letters
	local start = at
	while start > 0 and Context.is_letter(units[start]) do start = start - 1 end
	local left = letters:to_lower(Text.from_units(units, start + 1, at))
	local after = Context.of(Text.from_units(units, 1, #units), self.elisions, self.shortened, letters)
	local right = letters:to_lower(after.typed)
	if left == nil or right == nil then return CERTAIN_SCORE end
	local best = NEVER
	for _, vocabulary in ipairs(self.languages) do
		local first = vocabulary:place_of(left)
		local second = vocabulary:place_of(right)
		if not ((first < 0 and left ~= "") or (second < 0 and right ~= "")) then
			local one = left == "" and CERTAIN_SCORE or vocabulary:alone_of(first)
			local two = right == "" and CERTAIN_SCORE or Place.judged(self, vocabulary, after, {}, next_word):score(second)
			best = max(best, one + two - CERTAIN_SCORE)
		end
	end
	return best
end

--- Adds to a contest the words that a text ends with, once a letter stands where the sign was.
local function compare_mended(self, units, start, next_word, cost, contest)
	local letters = self.letters
	local text = Text.from_units(units, 1, #units)
	local context = Context.of(text, self.elisions, self.shortened, letters)
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or typed == "" or shape == Letters.MIXED then return end
	-- « m/s » is no « m’s ».
	if length(typed) == 1 and is_apostrophe_unit(units[#units - 1]) then return end
	local typed_units = #Text.units(context.typed)
	local head = Text.from_units(units, start + 1, #units - typed_units)
	local plain = letters:fold(typed)
	local has_mark = has_apostrophe(typed)
	for _, vocabulary in ipairs(self.languages) do
		local place = Place.judged(self, vocabulary, context, {}, next_word)
		local i = vocabulary:first_fold(plain)
		while vocabulary:fold_is(i, plain) do
			local word = vocabulary:place_at_fold(i)
			local meant = vocabulary:word(word)
			local fits
			if has_mark then fits = typed == meant else fits = U.keeps_accents(self.letters, typed, meant) end
			if fits then
				local shown = head .. letters:write(vocabulary:shown_of(word), shape)
				contest:add(shown, shown, U.EDIT, place:score(word) - cost)
			end
			i = i + 1
		end
	end
end

--- Where what stands since the last space starts (the code units before it), and its code units.
local function token_of(units)
	local start = #units
	while start > 0 and not Context.is_whitespace(units[start]) do start = start - 1 end
	local token = {}
	for i = start + 1, #units do token[#token + 1] = units[i] end
	return start, token
end

--- Where the one sign that stands for a letter is in a word (from 0), or -1.
local function sign_place(self, before, token)
	local at = lone_sign(token)
	if at >= 0 then return at end
	-- « pou' » is « pour », and « g'and » is « grand »: no word stands on both sides of it.
	local mark = lone_apostrophe(token)
	if mark < 0 then return -1 end
	local whole = self.letters:to_lower(Context.of(before, self.elisions, self.shortened, self.letters).typed)
	if mark == 0 or (whole ~= nil and has_apostrophe(whole) and not self:knows(whole)) then return mark end
	return -1
end

--- Whether the sign was surely meant: after a word, in an initial, in a smiley.
local function is_meant(self, units, token, start, at, next_word)
	local letters = self.letters
	local sign = Text.utf8(token[at + 1])
	-- « word, » ends with a sign that was meant, unless what it leaves is no word: « bonjou. ».
	if at == #token - 1 and ENDS[sign] then
		local context = Context.of(Text.from_units(units, 1, start + at), self.elisions, self.shortened, letters)
		local left = letters:to_lower(context.typed)
		if left == nil or left == "" or self:knows(left) then return true end
	end
	-- « M. », « J. »: a letter and its dot are an initial.
	if #token == 2 and token[2] == DOT_UNIT then return true end
	-- « :s » is a smiley, and « ;e » says nothing before the word after it.
	local is_last = next_word == nil or next_word == START or next_word == BREAK
	return #token < self.min_length_accent and is_last
end

--- Adds to a contest every word written with a letter of a key beside the sign's in its place.
local function compare_letters(self, units, token, start, at, next_word, touches, contest)
	local letters = self.letters
	local near = self.neighbors
	local sign = Text.utf8(token[at + 1])
	-- « TO.JOURS » wants a capital; the only one of « .N » tells nothing.
	local written = Letters.LOWER
	if #token > 2 and letters:shape(Text.from_units(token, 1, #token)) == Letters.UPPER then written = Letters.UPPER end
	local plain_sign = near:plain(sign)
	for _, letter in ipairs(near:around(sign)) do
		local unit = Text.code(letter)
		if is_written(unit) and not (at == 0 and is_apostrophe_unit(unit)) then
			local mended = {}
			for i = 1, start + at do mended[i] = units[i] end
			for _, u in ipairs(Text.units(letters:write(letter, written))) do mended[#mended + 1] = u end
			for i = start + at + 2, #units do mended[#mended + 1] = units[i] end
			compare_mended(self, mended, start, next_word, self:cost_of(near, plain_sign, letter, touches, at), contest)
		end
	end
end

--- What letters and one sign or digit among them should have been when the finger missed a letter for the sign's
--- key: « ;e » is « Je » where « ; » is beside « j »; or nil. To ask before correct(), for what stands since the last
--- space.
--- @param before string The text before the cursor, up to the last character of these.
--- @param next_word string|nil As correct() is told it.
--- @param touches table|nil As correct() is told them, for each code unit since the last space.
--- @return table|nil { text, kind }: all that stands since the last space, written right.
function M:mend(before, next_word, strength, touches)
	local letters = self.letters
	local units = Text.units(before)
	local start, token = token_of(units)
	if touches ~= nil and #touches ~= 2 * #token then
		error(math.floor(#touches / 2) .. " touches for « " .. Text.from_units(token, 1, #token) .. " »", 2)
	end
	local at = sign_place(self, before, token)
	if at < 0 or #token == 1 or is_meant(self, units, token, start, at, next_word) then return nil end
	local contest = Contest.contest()
	local apart = self:apart(units, start + at, next_word)
	compare_letters(self, units, token, start, at, next_word, touches, contest)
	if contest.kind == nil or contest.score < self.min_score then return nil end
	if contest.score - max(0, max(apart, contest.second)) < self.rules:number("correction.margin_sign", strength) then
		return nil
	end
	local sign_unit = token[at + 1]
	local sign = Text.utf8(sign_unit)
	local is_capital = at == 0 and ((self.neighbors:plain(sign) ~= sign and not is_apostrophe_unit(sign_unit))
		or Context.of(Text.from_units(units, 1, start), self.elisions, self.shortened, letters):starts_sentence())
	local text = is_capital and letters:write(contest.shown, Letters.TITLE) or contest.shown
	return self:unless_held({ text = text, kind = U.EDIT }, "")
end

return M
