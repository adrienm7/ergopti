--- _shared/dictionary/engine/words/contest.lua

--- ==============================================================================
--- MODULE: Words In Context, Answers That Compete (Shared)
--- DESCRIPTION:
--- The words offered, each at its best score, and the contest between the
--- answers of a correction: its best and second-best, to refuse a guess
--- between two (WordEngine.java's Offers, Contest and Listing).
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local U = require("dictionary.engine.words.util")

local M = {}

local NEVER = U.NEVER
local APOSTROPHE = U.APOSTROPHE
local less = Text.less




-- ===================================
-- ===================================
-- ======= 1/ Offers =================
-- ===================================
-- ===================================

--- The words to offer, each with how it is shown and its best score.
function M.offers()
	return { best = {} }
end

function M.add(offers, word, shown, score)
	local known = offers.best[word]
	if known == nil or known.score < score then offers.best[word] = { text = shown, score = score } end
end

--- The offers, best first, those alike in the order of their words.
--- @return table { { word, text, score }, ... }
function M.ranked(offers)
	local out = {}
	for word, offer in pairs(offers.best) do out[#out + 1] = { word = word, text = offer.text, score = offer.score } end
	table.sort(out, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return less(a.word, b.word)
	end)
	return out
end




-- ===================================
-- ===================================
-- ======= 2/ Contests ===============
-- ===================================
-- ===================================

local Contest = {}
Contest.__index = Contest

--- The best and second-best answers.
function M.contest()
	return setmetatable({ is_far = false, refused = nil, word = nil, shown = nil, kind = nil, score = NEVER,
		second = NEVER }, Contest)
end

function Contest:add(candidate, display, reason, value)
	-- « d’ » leads to a word: it never stands before a space.
	if candidate:sub(-#APOSTROPHE) ~= APOSTROPHE then self:take(candidate, display, reason, value) end
end

function Contest:take(candidate, display, reason, value)
	if candidate == self.word then
		if value <= self.score then return end
		-- Two languages may write it otherwise (« Cloud », « cloud »): the likelier one says how.
		self.shown, self.kind, self.score = display, reason, value
	elseif value > self.score or (value == self.score and less(candidate, self.word)) then
		self.second = self.score
		self.word, self.shown, self.kind, self.score = candidate, display, reason, value
	else
		self.second = U.max(self.second, value)
	end
end

--- Every answer of a contest, not its winner alone.
local Listing = setmetatable({}, { __index = Contest })
Listing.__index = Listing

function M.listing()
	local listing = M.contest()
	listing.offers = M.offers()
	return setmetatable(listing, Listing)
end

function Listing:take(candidate, display, reason, value)
	if reason ~= nil then M.add(self.offers, candidate, display, value) end
end

return M
