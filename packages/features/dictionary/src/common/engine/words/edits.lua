--- _shared/dictionary/engine/words/edits.lua

--- ==============================================================================
--- MODULE: Words In Context, Words A Mistake Away (Shared)
--- DESCRIPTION:
--- The words a typed one may have been, each with what the mistakes between
--- them cost: one key for another beside it (from where the finger fell when
--- it is known), a letter too many or missing, two swapped, accents, sounds,
--- two mistakes (Distant), a touch that wrote nothing. Methods of the engine.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Triples = require("dictionary.engine.words.data.triples")
local Distant = require("dictionary.engine.words.distant")
local Contest = require("dictionary.engine.words.contest")
local U = require("dictionary.engine.words.util")

local M = {}

--- How far from a letter a touch may fall for it, squared, in key widths.
local STRAY_REACH = 1
local APOSTROPHE = U.APOSTROPHE
local VOWELS = { a = true, e = true, i = true, o = true, u = true, y = true }
local chars, length = Text.chars, Text.length
local fround, round = Text.fround, Text.round
local min, max, slice, end_of_run = U.min, U.max, U.slice, U.end_of_run




-- ===================================
-- ===================================
-- ======= 1/ One mistake ============
-- ===================================
-- ===================================

--- The spellings with one letter of the word changed: taken away, swapped with the next one, or another letter.
local function changed_at(self, near, typed, heads, tails, i, between, touches, found)
	local n = #typed
	local c = typed[i]
	local before, after = typed[i - 1] or "", typed[i + 1] or ""
	if i < n and c ~= after then found(heads[i - 1] .. after .. c .. tails[i + 2], self.cost_swapped) end
	local letters = between(i - 1, i + 1)
	if letters == nil then return end
	local cost = self.cost_doubled
	if c ~= before and c ~= after then
		cost = min(self:brushed(near, c, before, touches, i - 1), self:brushed(near, c, after, touches, i - 1))
	end
	found(heads[i - 1] .. tails[i + 1], cost)
	for k = 1, #letters do
		local letter = letters[k]
		if letter ~= c then found(heads[i - 1] .. letter .. tails[i + 1], self:cost_of(near, c, letter, touches, i - 1)) end
	end
end

--- The spellings with one more letter before the letter at a place (from 0), or at the end.
local function added_at(self, typed, heads, tails, i, between, found)
	local before, after = typed[i] or "", typed[i + 1] or ""
	local letters = between(i, i + 1)
	if letters == nil then return end
	for k = 1, #letters do
		local letter = letters[k]
		local cost = self.cost_missing
		if letter == before or letter == after then cost = self.cost_doubled end
		found(heads[i] .. letter .. tails[i + 1], cost)
	end
end

--- Every spelling one mistake away, with what the mistake costs, as Java tries them.
--- @param typed table The characters of the word.
--- @param between function between(last, first): the letters to try after that many letters and before the rest of the
---   word, from that place; nil when no word has both.
--- @param touches table|nil Where the finger fell for each letter.
--- @param found function found(spelling, cost)
function M:collect_edits(typed, between, touches, found)
	local near = self.neighbors
	local n = #typed
	local heads, tails = { [0] = "" }, { [n + 1] = "" }
	for i = 1, n do heads[i] = heads[i - 1] .. typed[i] end
	for i = n, 1, -1 do tails[i] = typed[i] .. tails[i + 1] end
	for i = 1, n do changed_at(self, near, typed, heads, tails, i, between, touches, found) end
	for i = 0, n do added_at(self, typed, heads, tails, i, between, found) end
end

--- What typing one letter for another costs, from where the finger fell when it is known.
function M:cost_of(near, typed, meant, touches, index)
	if self.letters:same_base(typed, meant) then return self.cost_neighbour end
	if touches ~= nil then
		local x, y = touches[2 * index + 1], touches[2 * index + 2]
		local to_meant = near:square_from(meant, x, y)
		local to_typed = near:square_from(typed, x, y)
		if to_meant >= 0 and to_typed >= 0 then
			local product = fround(fround(to_meant - to_typed) * self.cost_touch_square)
			return max(0, min(self.cost_other, round(product)))
		end
	end
	return near:touching(typed, meant) and self.cost_neighbour or self.cost_other
end

--- What a letter too many costs when the finger aimed at the one beside it: nobody brushes a key in its middle.
function M:brushed(near, typed, aimed, touches, index)
	if not near:touching(typed, aimed) then return self.cost_other end
	if touches == nil then return self.cost_brushed end
	return max(self.cost_neighbour, self:cost_of(near, typed, aimed, touches, index))
end

--- Whether these letters are only the start of another word most of the time: « qu » is « qu’ ».
local function is_bare_head(vocabulary, word)
	local head = vocabulary:place_of(vocabulary:word(word) .. APOSTROPHE)
	return head >= 0 and vocabulary:alone_of(head) > vocabulary:alone_of(word)
end

--- The letters worth trying between the start and the end of a typed word: those of some word of the language there,
--- or all of them when a typed letter folds into none or two.
local function letters_between(vocabulary, typed)
	local alphabet = vocabulary.alphabet
	local numbers = {}
	for i = 1, #typed do
		local number = vocabulary:fold_number(typed[i])
		if not number then return function() return alphabet end end
		numbers[i] = number
	end
	return Triples.between(vocabulary.in_a_row, vocabulary.ends, alphabet, vocabulary.alphabet_folds, numbers)
end

function M:compare_edits(place, typed, capital, touches, contest)
	local vocabulary = place.vocabulary
	local costs = {}
	local keep = U.costs_keeper(costs)
	local index = vocabulary.index
	local list = chars(typed)
	self:collect_edits(list, letters_between(vocabulary, list), touches, function(word, cost)
		local known = index[word]
		if known then keep(known, cost) end
	end)
	local letters = self.letters
	for word, cost in pairs(costs) do
		-- A name is written with its capital: a word without one is no mistake for it. One with a capital may be
		-- another name, which no list has.
		local text = vocabulary:word(word)
		if capital or not vocabulary:is_only_name(text) then
			if is_bare_head(vocabulary, word) then
				-- No answer, but a doubt: « ll » may be « l’ » as well as « il ».
				contest:add(typed, typed, nil, place:score(word) - cost)
			elseif letters:fold(text) ~= contest.refused then
				contest:add(text, vocabulary:shown_of(word), U.EDIT,
					place:score(word) - cost - (self:is_name(vocabulary, word, capital) and self.cost_name or 0))
			end
		end
	end
end

--- The words that differ from the typed one by the accents left out.
function M:compare_accents(place, typed, plain, contest)
	local vocabulary = place.vocabulary
	local typed_length = length(typed)
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		local accented = vocabulary:word(word)
		if accented ~= typed and length(accented) == typed_length and U.keeps_accents(self.letters, typed, accented) then
			contest:add(accented, vocabulary:shown_of(word), U.ACCENT, place:score(word))
		end
		i = i + 1
	end
	local listed = vocabulary:accented(plain)
	if listed == nil or listed == typed or vocabulary:place_of(listed) >= 0 or not U.keeps_accents(self.letters, typed, listed) then
		return
	end
	contest:add(listed, listed, U.ACCENT, 0)
end

--- The words that differ by accents or an apostrophe alone.
function M:compare_same_letters(place, plain, contest)
	local vocabulary = place.vocabulary
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		contest:add(vocabulary:word(word), vocabulary:shown_of(word), U.ACCENT, place:score(word))
		i = i + 1
	end
end

--- The user may have stopped before the end of a longer word: that answer competes, and changes nothing.
function M:compare_unfinished(place, typed, contest)
	local vocabulary = place.vocabulary
	local start = self.letters:fold(typed)
	local at = vocabulary:first_fold(start)
	local stop = vocabulary:end_of_folds(at, start)
	while vocabulary:fold_is(at, start) do at = at + 1 end
	local best = -1
	while at < stop do
		if best < 0 or vocabulary:alone_at_fold(at) > vocabulary:alone_of(best) then best = vocabulary:place_at_fold(at) end
		at = vocabulary:next_reaching(at + 1, vocabulary:alone_of(best) + 1)
	end
	if best >= 0 then contest:add(typed, typed, nil, place:score(best) - self.cost_unfinished) end
end

--- The words that sound like these letters: « restorant », « farmacie ».
function M:compare_sounds(place, plain, capital, contest)
	local vocabulary = place.vocabulary
	-- « daß » is « dass », not « das »: these letters are a word already but for its accents.
	if vocabulary:fold_is(vocabulary:first_fold(plain), plain) then return end
	for _, pair in ipairs(self.sounds[vocabulary]) do
		for way = 1, 2 do
			local heard = pair[way]
			local other = pair[3 - way]
			local at = plain:find(heard, 1, true)
			while at do
				local meant = plain:sub(1, at - 1) .. other .. plain:sub(at + #heard)
				local i = vocabulary:has_fold(meant) and vocabulary:first_fold(meant) or vocabulary.count
				while vocabulary:fold_is(i, meant) do
					local word = vocabulary:place_at_fold(i)
					if not (self:is_name(vocabulary, word, capital)
						or (not capital and vocabulary:is_only_name(vocabulary:word(word)))) then
						contest:add(vocabulary:word(word), vocabulary:shown_of(word), U.EDIT, place:score(word) - self.cost_sound)
					end
					i = i + 1
				end
				at = plain:find(heard, at + 1, true)
			end
		end
	end
end

function M:compare_distant(place, typed, touches, mistakes, contest)
	local vocabulary = place.vocabulary
	local plain = self.letters:fold(typed)
	local near = self.neighbors
	-- A letter that folds into two has no touch of its own.
	local fell = (touches ~= nil and #touches == 2 * #plain) and touches or nil
	local slip = {
		cost = function(hit, meant, index) return self:cost_of(near, hit, meant, fell, index) end,
		brushed = function(hit, aimed, index) return self:brushed(near, hit, aimed, fell, index) end,
	}
	local costs = {}
	Distant.find(near, slip, { doubled = self.cost_doubled, swapped = self.cost_swapped, missing = self.cost_missing,
		added = self.cost_added }, vocabulary, plain, mistakes, U.costs_keeper(costs))
	for word, cost in pairs(costs) do
		local text = vocabulary:word(word)
		if not vocabulary:is_only_name(text) then
			local score = place:score(word) - cost - (place:is_followed() and self.cost_second_before or self.cost_second)
			contest:add(text, vocabulary:shown_of(word), U.EDIT, score)
		end
	end
end

--- The words with one more letter, or a space, where a finger touched a key that writes none.
function M:compare_stray(place, context, typed, stray, contest)
	local list = chars(typed)
	if stray.at > #list then return end
	local vocabulary = place.vocabulary
	local letters = self.letters
	local near = self.neighbors
	local lower = letters:to_lower(stray.erased) or "null"
	local head, tail = slice(list, 1, stray.at), slice(list, stray.at + 1, #list)
	if near:is_beside_space_bar(stray.x, stray.y) then
		local first, second = vocabulary:place_of(head), vocabulary:place_of(tail)
		if first >= 0 and second >= 0 then self:split_at(place, context, first, second, " ", true, self.gain_stray, contest) end
	end
	for _, letter in ipairs(vocabulary.alphabet) do
		-- An accented letter without a key of its own is held on the plain one.
		local square = near:square_from(letter, stray.x, stray.y)
		if square < 0 then
			square = near:square_from(letters:fold(letter):match("^[^\128-\191][\128-\191]*"), stray.x, stray.y)
		end
		if square >= 0 and square <= STRAY_REACH then
			local word = vocabulary:place_of(head .. lower .. letter .. tail)
			if word >= 0 and not vocabulary:is_only_name(vocabulary:word(word)) then
				contest:add(vocabulary:word(word), vocabulary:shown_of(word), U.EDIT,
					place:score(word) + self.gain_stray - round(fround(square * self.cost_touch_square)))
			end
		end
	end
end


--- No word has three times the same letter: the likeliest one with two or one of them.
function M:repeated(places, typed, shape, touches)
	local contest = Contest.contest()
	local list = chars(typed)
	local start = 1
	while start <= #list do
		local stop = end_of_run(list, start)
		if stop - start >= 3 then
			for _, place in ipairs(places) do self:compare_edits(place, typed, shape ~= Letters.LOWER, touches, contest) end
			for kept = 1, 2 do
				local shorter = slice(list, 1, start - 1 + kept) .. slice(list, stop, #list)
				for _, place in ipairs(places) do
					local vocabulary = place.vocabulary
					local word = vocabulary:place_of(shorter)
					if word >= 0 then
						contest:add(shorter, vocabulary:shown_of(word), U.EDIT,
							place:score(word) - (stop - start - kept) * self.cost_doubled)
					elseif vocabulary:knows(shorter) then
						contest:add(shorter, shorter, U.EDIT, 0)
					else
						self:compare_accents(place, shorter, self.letters:fold(shorter), contest)
					end
				end
			end
		end
		start = stop
	end
	return contest
end

--- « Brrr », « pfff »: a sound held, without a vowel.
function M:is_sound(typed)
	local list = chars(typed)
	local is_held = false
	for i = 1, #list do
		local first = self.letters:fold(list[i]):sub(1, 1)
		if VOWELS[first] then return false end
		is_held = is_held or end_of_run(list, i) - i >= 3
	end
	return is_held
end

--- The only known word with a doubled letter written once. It may be a word that is never offered: the user is
--- writing it.
function M:without_repeat(typed)
	local list = chars(typed)
	local found = nil
	local start = 1
	while start <= #list do
		local stop = end_of_run(list, start)
		if stop - start >= 2 then
			local shorter = slice(list, 1, start) .. slice(list, stop, #list)
			local known = false
			for _, vocabulary in ipairs(self.languages) do
				local place = vocabulary:place_of(shorter)
				if place < 0 then
					known = known or (length(shorter) >= self.min_length_two and vocabulary:knows(shorter))
				else
					known = known or vocabulary:alone_of(place) >= self.usual
				end
			end
			if known then
				if found ~= nil then return nil end
				found = shorter
			end
		end
		start = stop
	end
	return found
end


return M
