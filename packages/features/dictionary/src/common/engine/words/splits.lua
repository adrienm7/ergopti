--- _shared/dictionary/engine/words/splits.lua

--- ==============================================================================
--- MODULE: Words In Context, Two Words In One (Shared)
--- DESCRIPTION:
--- Two words typed without their space or their apostrophe, or with a key
--- beside the space bar in its place: « bonjourtout », « quil », « bonxjour ».
--- Methods of the engine.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local U = require("dictionary.engine.words.util")

local M = {}

local CERTAIN_SCORE = U.CERTAIN_SCORE
local APOSTROPHE = U.APOSTROPHE
local chars, length = Text.chars, Text.length
local min, slice, has_apostrophe = U.min, U.slice, U.has_apostrophe


function M:split_at(place, context, first, second, between, glued, gain, contest)
	local vocabulary = place.vocabulary
	local head = vocabulary:word(first)
	local tail = vocabulary:word(second)
	local spaced = between ~= ""
	-- « desue » is not « des UE »: initials are typed with their capitals.
	if self.letters:shape(vocabulary:shown_of(second)) == Letters.UPPER and length(tail) > 1 then return end
	local group = glued and ("languages." .. vocabulary.language .. ".glued") or "correction"
	local rules = self.rules
	if spaced and gain == 0
		and min(vocabulary:alone_of(first), vocabulary:alone_of(second)) < rules:number(group .. ".min_part_score") then
		return
	end
	local start = place:followed_by(tail)
	local after = place:after(context, head):score(second)
	-- Both scores are per billion: together they count that twice.
	local score = start:score(first) + after - CERTAIN_SCORE
		- (spaced and rules:number(group .. ".cost_space") or self.cost_apostrophe) + gain
	contest:add(head .. between .. tail, vocabulary:shown_of(first) .. between .. vocabulary:shown_of(second), U.SPLIT,
		score)
end

function M:split(place, context, head, tail, between, glued, contest)
	local vocabulary = place.vocabulary
	local first = vocabulary:place_of(head)
	if first < 0 then return end
	local spaced = between ~= ""
	local second = vocabulary:place_of(tail)
	if second >= 0 and (spaced or not vocabulary:is_only_name(tail)) then
		self:split_at(place, context, first, second, between, glued, 0, contest)
		return
	end
	if spaced then return end
	-- « cetait », « lecole »: who leaves the apostrophe out leaves the accents out too, and « Ecole » is no word.
	local plain = self.letters:fold(tail)
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		if U.keeps_accents(self.letters, tail, vocabulary:word(word)) then
			self:split_at(place, context, first, word, between, glued, 0, contest)
		end
		i = i + 1
	end
end

--- Two words typed without their space, or with a key beside the space bar.
--- @param glued boolean Whether nothing else explains the letters, which makes two words of them likelier.
function M:compare_splits(place, context, typed, glued, contest)
	local near = self.neighbors
	local list = chars(typed)
	local n = #list
	for cut = 1, n - 1 do
		local head = slice(list, 1, cut)
		local tail = slice(list, cut + 1, n)
		self:split(place, context, head .. APOSTROPHE, tail, "", glued, contest)
		-- « qu » never stands alone: « quil » is « qu’il ».
		if cut >= self.min_part_length and place.vocabulary:place_of(head .. APOSTROPHE) < 0 then
			if n - cut >= self.min_part_length then self:split(place, context, head, tail, " ", glued, contest) end
			if n - cut - 1 >= self.min_part_length and near:beside_space(list[cut + 1]) then
				self:split(place, context, head, slice(list, cut + 2, n), " ", glued, contest)
			end
		end
	end
end

--- What these letters write with an apostrophe: two words it joins, or one that holds it (« theres »).
function M:compare_elided(place, context, typed, contest)
	local vocabulary = place.vocabulary
	local plain = self.letters:fold(typed)
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		local held = vocabulary:word(word)
		if has_apostrophe(held) then contest:add(held, vocabulary:shown_of(word), U.ACCENT, place:score(word)) end
		i = i + 1
	end
	local list = chars(typed)
	for cut = 1, #list - 1 do
		self:split(place, context, slice(list, 1, cut) .. APOSTROPHE, slice(list, cut + 1, #list), "", false, contest)
	end
end

return M
