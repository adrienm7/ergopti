--- _shared/ai/engine/api/parser_diff.lua

--- ==============================================================================
--- MODULE: LLM Parser Token Alignment
--- DESCRIPTION:
--- The text primitives and the token alignment the reply parser uses to tell
--- which typed words a correction replaces: UTF-8 characters, spacing and word
--- classes, tokenization, and the weighted alignment with its kept prefix.
--- Pure: it holds no state and reads no file.
--- ==============================================================================

local M = {}

local utils  = require("core.text.engine.utils_core")
-- Cost of putting one token in the place of another it does not resemble.
local UNRELATED_COST = 1000
local native_utf8 = rawget(_G, "utf8")
local utf8_lib = (type(native_utf8) == "table" and native_utf8.len
	and native_utf8.offset and native_utf8.codes and native_utf8.char)
	and native_utf8 or require("core.lifecycle.engine.compat.utf8")

M.NBSP  = "\194\160"
M.NNBSP = "\226\128\175"
local NBSP, NNBSP = M.NBSP, M.NNBSP





-- ========================================
-- ========================================
-- ======= 1/ Characters and Tokens =======
-- ========================================
-- ========================================

--- Returns the exact codepoint count, or nil when the byte sequence is malformed.
--- @param value string Candidate UTF-8 text.
--- @return number|nil length
local function strict_utf8_length(value)
	if type(value) ~= "string" then return nil end
	local ok, length = pcall(utf8_lib.len, value)
	if not ok or type(length) ~= "number" then return nil end
	return length
end

--- Extracts UTF-8 characters securely into an array.
--- @param s string The input string.
--- @return table Array of characters.
local function get_chars(s)
	local expected_length = strict_utf8_length(s)
	if not expected_length then return nil end
	local chars = {}
	for _, codepoint in utf8_lib.codes(s) do
		chars[#chars + 1] = utf8_lib.char(codepoint)
	end
	if #chars ~= expected_length then return nil end
	return chars
end

--- Tests one complete Unicode character against the parser's spacing contract.
--- @param char string One valid UTF-8 character.
--- @return boolean is_spacing
local function is_spacing_character(char)
	return type(char) == "string"
		and (char:match("^%s$") ~= nil or char == NBSP or char == NNBSP)
end

--- Recognizes only complete apostrophes, not shared UTF-8 bytes of punctuation.
--- @param char string One UTF-8 character.
--- @return boolean apostrophe True for straight and typographic apostrophes.
local function is_apostrophe_character(char)
	return char == "'" or char == "’"
end

--- Applies the existing tokenizer word convention to one complete character.
--- @param char string UTF-8 character or empty string.
--- @return boolean word True for nonspacing Unicode, ASCII word, or apostrophe.
local function is_word_character(char)
	if is_spacing_character(char) then return false end
	return char:match("^[%w']$") ~= nil or is_apostrophe_character(char)
		or (char:byte() or 0) >= 128
end

--- Tests whether a non-empty valid UTF-8 string contains spacing characters only.
--- @param value string Candidate token.
--- @return boolean is_spacing_only
local function is_spacing_only(value)
	local chars = get_chars(value)
	if not chars or #chars == 0 then return false end
	for _, char in ipairs(chars) do
		if not is_spacing_character(char) then return false end
	end
	return true
end

--- Returns the complete Unicode spacing suffix without slicing constituent bytes.
--- @param value string Valid UTF-8 text.
--- @return string suffix
local function trailing_spacing(value)
	local chars = get_chars(value)
	if not chars then return "" end
	local first = #chars + 1
	for index = #chars, 1, -1 do
		if not is_spacing_character(chars[index]) then break end
		first = index
	end
	return table.concat(chars, "", first)
end

--- Removes complete leading Unicode spacing characters.
--- @param value string Valid UTF-8 text.
--- @return string stripped
local function strip_leading_spacing(value)
	local chars = get_chars(value)
	if not chars then return "" end
	local first = 1
	while first <= #chars and is_spacing_character(chars[first]) do first = first + 1 end
	return table.concat(chars, "", first)
end

--- Removes complete trailing Unicode spacing characters.
--- @param value string Valid UTF-8 text.
--- @return string stripped
local function strip_trailing_spacing(value)
	local chars = get_chars(value)
	if not chars then return "" end
	local last = #chars
	while last > 0 and is_spacing_character(chars[last]) do last = last - 1 end
	return table.concat(chars, "", 1, last)
end

--- Removes only complete spacing, period, and ellipsis characters at the edges.
--- @param value string Valid UTF-8 model continuation.
--- @return string stripped Continuation with its meaningful Unicode edges intact.
local function strip_prediction_padding(value)
	local chars = assert(get_chars(value), "prediction padding requires valid UTF-8")
	local function is_padding(char)
		return is_spacing_character(char) or char == "." or char == "…"
	end
	local first, last = 1, #chars
	while first <= last and is_padding(chars[first]) do first = first + 1 end
	while last >= first and is_padding(chars[last]) do last = last - 1 end
	return table.concat(chars, "", first, last)
end

--- Removes a model list prefix without consuming bytes of unrelated punctuation.
--- @param value string Valid UTF-8 model continuation.
--- @return string stripped Text after complete leading bullet markers and spacing.
local function strip_bullet_prefix(value)
	local chars = assert(get_chars(value), "prediction bullet prefix requires valid UTF-8")
	local first = 1
	while first <= #chars and (chars[first] == "-" or chars[first] == "•" or chars[first] == "*") do
		first = first + 1
	end
	if first == 1 then return value end
	while first <= #chars and is_spacing_character(chars[first]) do first = first + 1 end
	return table.concat(chars, "", first)
end

--- Tokenizes a string into semantic elements (words, spaces, punctuation).
--- Keeps typographic apostrophes bound to the word.
--- @param s string The string to tokenize.
--- @return table Array of tokens.
local function tokenize(s)
	local tokens, current, current_type = {}, {}, 0
	local chars = get_chars(s)
	if not chars then return nil end
	local function flush()
		if #current > 0 then tokens[#tokens + 1] = table.concat(current); current = {} end
	end
	for _, c in ipairs(chars) do
		local t = is_spacing_character(c) and 2 or (is_word_character(c) and 1 or 3)
		if t == 3 then
			flush()
			tokens[#tokens + 1] = c
			current_type = 0
		else
			if t ~= current_type then flush() end
			current[#current + 1] = c
			current_type = t
		end
	end
	flush()
	return tokens
end

--- Calculates the cost of substituting two semantic tokens.
-- The shared resource policy bounds work before tokenization or any DP allocation.
-- Byte counts are conservative for both the Lua codepoints and AHK UTF-16 port.





-- ============================
-- ============================
-- ======= 2/ Alignment =======
-- ============================
-- ============================

--- @param token string A token.
--- @return integer class 2 for spacing, 1 for a word, 3 for anything else.
local function token_class(token)
	return (is_spacing_only(token) and 2) or (token:match("[%w’']") and 1) or 3
end

--- Drops the prefix and the suffix two tokens share.
--- @param c1 table Characters of the first token.
--- @param c2 table Characters of the second token.
--- @return table middle1
--- @return table middle2
local function differing_middles(c1, c2)
	local prefix = 0
	while prefix < #c1 and prefix < #c2 and c1[prefix + 1] == c2[prefix + 1] do prefix = prefix + 1 end
	local suffix = 0
	while suffix < #c1 - prefix and suffix < #c2 - prefix
		and c1[#c1 - suffix] == c2[#c2 - suffix] do suffix = suffix + 1 end
	local middle1, middle2 = {}, {}
	for i = prefix + 1, #c1 - suffix do middle1[#middle1 + 1] = c1[i] end
	for i = prefix + 1, #c2 - suffix do middle2[#middle2 + 1] = c2[i] end
	return middle1, middle2
end

--- @param c1 table Characters of the first word.
--- @param c2 table Characters of the second word.
--- @return integer distance Levenshtein distance between them.
local function edit_distance(c1, c2)
	local matrix = {}
	for i = 0, #c1 do matrix[i] = {[0] = i} end
	for j = 0, #c2 do matrix[0][j] = j end
	for i = 1, #c1 do
		for j = 1, #c2 do
			local cost = (c1[i] == c2[j] and 0 or 1)
			matrix[i][j] = math.min(matrix[i-1][j] + 1, matrix[i][j-1] + 1, matrix[i-1][j-1] + cost)
		end
	end
	return matrix[#c1][#c2]
end

--- Implements a strict similarity threshold to avoid scrambling unrelated words.
--- @param t1 string The original token.
--- @param t2 string The target token.
--- @param budget table Remaining work.
--- @param c1 table Characters of the original token.
--- @param c2 table Characters of the target token.
--- @return number|nil The substitution cost, nil when the work budget is spent.
local function token_sub_cost(t1, t2, budget, c1, c2)
	if t1 == t2 then return 0 end
	-- Comparing and trimming long tokens also consumes work even if the
	-- dynamic-programming middle is empty.
	local scan = #c1 + #c2
	if scan > budget.remaining then return nil end
	budget.remaining = budget.remaining - scan
	if token_class(t1) ~= token_class(t2) then return UNRELATED_COST end

	local max_len = math.max(#c1, #c2)
	c1, c2 = differing_middles(c1, c2)
	local cells = #c1 * #c2
	if cells > budget.remaining then return nil end
	budget.remaining = budget.remaining - cells
	local distance = edit_distance(c1, c2)
	if distance > math.max(1, math.floor(max_len * 0.4)) then return UNRELATED_COST end
	return distance
end

--- Performs a precise character-level diff strictly bounded within a single word.
--- Uses a prefix/suffix isolation method to generate clean typo visualisations.
--- @param w1 string The original word.
--- @param w2 string The corrected word.
--- @return table Array of styled chunks.
local function intra_word_diff(w1, w2)
	local c1 = get_chars(w1)
	local c2 = get_chars(w2)
	
	local p_len = 0
	while p_len < #c1 and p_len < #c2 and c1[p_len+1] == c2[p_len+1] do
		p_len = p_len + 1
	end
	
	local s_len = 0
	while s_len < (#c1 - p_len) and s_len < (#c2 - p_len) and c1[#c1 - s_len] == c2[#c2 - s_len] do
		s_len = s_len + 1
	end
	
	local prefix = table.concat(c2, "", 1, p_len)
	local mid    = table.concat(c2, "", p_len + 1, #c2 - s_len)
	local suffix = table.concat(c2, "", #c2 - s_len + 1, #c2)
	
	local chunks = {}
	if prefix ~= "" then table.insert(chunks, {type="equal", text=prefix}) end
	if mid ~= "" then table.insert(chunks, {type="insert", text=mid}) end
	if suffix ~= "" then table.insert(chunks, {type="equal", text=suffix}) end
	
	return chunks
end

--- Tests whether a token is a word, by its first character.
--- @param token string|nil
--- @return boolean is_word
local function is_word_token(token)
	return token ~= nil and is_word_character(utils.utf8_sub(token, 1, 1))
end

--- Prices the text a correction leaves out before it starts.
--- The model was asked to repeat the tail, so leaving out a part of the tail costs
--- as much as erasing it; the text before the tail is always kept, at no cost.
--- @param tokens table Tokens of the text.
--- @param lengths table Characters of each token.
--- @param tail string End of the text the model was asked to correct; "" for all of it.
--- @return table prices Price by the number of tokens kept before the correction.
local function kept_text_prices(tokens, lengths, tail)
	-- Spacing is not compared: the caller rebuilds the tail from its words
	local tail_tokens = tail == "" and math.huge or 0
	for _, token in ipairs(tokenize(tail)) do
		if not is_spacing_only(token) then tail_tokens = tail_tokens + 1 end
	end
	local tail_start = #tokens
	while tail_start > 0 and tail_tokens > 0 do
		if not is_spacing_only(tokens[tail_start]) then tail_tokens = tail_tokens - 1 end
		tail_start = tail_start - 1
	end

	local prices = { [0] = 0 }
	for kept, length in ipairs(lengths) do
		prices[kept] = prices[kept - 1] + (kept > tail_start and length or 0)
	end
	return prices
end

--- Lists the places where the correction may start with a token the text does not
--- hold there: not where its first word would stick to a typed word, and not after
--- the last word, where it would repeat that word instead of correcting it.
--- @param tokens table Tokens of the text.
--- @param first_corrected string First token of the correction.
--- @return table places Set of numbers of tokens kept before the correction.
local function insertion_places(tokens, first_corrected)
	local last_text = #tokens
	while last_text > 0 and is_spacing_only(tokens[last_text]) do last_text = last_text - 1 end
	if last_text == 0 then return { [#tokens] = true } end
	local places = {}
	for kept = 0, last_text - 1 do
		places[kept] = not (is_word_token(first_corrected)
			and (is_word_token(tokens[kept]) or is_spacing_only(tokens[kept + 1])))
	end
	return places
end

--- Tests whether a typed token proves that the correction starts on it.
--- @param typed string Token of the text.
--- @param corrected string First token of the correction.
--- @param cost number Cost of replacing one by the other.
--- @return boolean anchors
local function anchors_correction(typed, corrected, cost)
	return typed == corrected
		or (cost < UNRELATED_COST and is_word_token(typed) and is_word_token(corrected))
end

--- Fills the alignment table of two token lists.
--- Each cell holds cost * unit - kept, where kept counts the tokens left untouched
--- before the correction: at equal cost, the alignment that keeps the most text wins.
--- @param grid table { tokens1, tokens2, lengths1, lengths2, unit, starts, places, sub_cost }.
--- @return table|nil d Cells by typed then corrected token, or nil over the work budget.
local function fill_alignment(grid)
	local d, unit = {}, grid.unit
	for i = 0, #grid.tokens1 do
		local start = grid.places[i] and grid.starts[i] or math.huge
		local erased = i > 0 and d[i - 1][0] + grid.lengths1[i] * unit or math.huge
		d[i] = { [0] = math.min(start, erased) }
	end
	for j = 1, #grid.tokens2 do d[0][j] = d[0][j - 1] + grid.lengths2[j] * unit end
	for i = 1, #grid.tokens1 do
		for j = 1, #grid.tokens2 do
			local cost_sub = grid.sub_cost(d, i, j)
			if cost_sub == nil then return nil end
			d[i][j] = math.min(d[i - 1][j] + grid.lengths1[i] * unit,
				d[i][j - 1] + grid.lengths2[j] * unit, cost_sub)
		end
	end
	return d
end

--- Walks the alignment table back from its end to the start of the correction.
--- @param grid table See fill_alignment.
--- @param d table Filled table.
--- @return table|nil ops Operations in reading order, or nil over the work budget.
--- @return number|nil kept Tokens of the text left untouched before them.
--- @return boolean|nil anchored Whether the correction starts on a token of the text.
local function walk_alignment(grid, d)
	local i, j = #grid.tokens1, #grid.tokens2
	local unit, ops = grid.unit, {}
	while true do
		local typed, corrected = grid.tokens1[i], grid.tokens2[j]
		if j == 0 and grid.places[i] and d[i][0] == grid.starts[i] then return ops, i, false end
		if j == 0 then
			table.insert(ops, 1, { type = "del", t1 = typed })
			i = i - 1
		elseif i == 0 then
			table.insert(ops, 1, { type = "ins", t2 = corrected })
			j = j - 1
		else
			local cost_sub, starts_here = grid.sub_cost(d, i, j)
			if cost_sub == nil then return nil end
			if d[i][j] == cost_sub then
				table.insert(ops, 1, { type = typed == corrected and "equal" or "sub", t1 = typed, t2 = corrected })
				i, j = i - 1, j - 1
				if starts_here then return ops, i, true end
			elseif d[i][j] == d[i - 1][j] + grid.lengths1[i] * unit then
				table.insert(ops, 1, { type = "del", t1 = typed })
				i = i - 1
			else
				table.insert(ops, 1, { type = "ins", t2 = corrected })
				j = j - 1
			end
		end
	end
end

--- Aligns the end of a text with its correction.
--- The correction may leave out the start of the text, which is then kept. The place
--- where it starts is part of the alignment, so a replaced word is always reported
--- as erased, never mistaken for text the model left out.
--- @param orig string The original text.
--- @param corr string The corrected text.
--- @param budget table Remaining work.
--- @param tail string End of the text the model was asked to correct; "" for all of it.
--- @param is_rewrite boolean True when the whole text is replaced: the start is free.
--- @return table|nil ops Operations after the kept text, or nil when refused.
--- @return table|nil kept Tokens of the kept text.
--- @return boolean|nil ambiguous True when the correction left out a part of the tail
---         and starts with a word that tells nowhere where it belongs.
local function token_diff_ops(orig, corr, budget, tail, is_rewrite)
	local tokens1 = tokenize(orig)
	local tokens2 = tokenize(corr)
	if not tokens1 or not tokens2 then return nil end
	local len1, len2 = #tokens1, #tokens2
	local cells = len1 * len2
	if cells > budget.remaining then return nil end
	budget.remaining = budget.remaining - cells
	if len2 == 0 then return {}, tokens1 end

	local chars1, chars2, lengths1, lengths2 = {}, {}, {}, {}
	for i, token in ipairs(tokens1) do chars1[i] = get_chars(token); lengths1[i] = #chars1[i] end
	for j, token in ipairs(tokens2) do chars2[j] = get_chars(token); lengths2[j] = #chars2[j] end
	local unit, starts, places = len1 + 1, {}, {}
	local prices = kept_text_prices(tokens1, lengths1, tail)
	if is_rewrite then
		for i = 0, len1 do starts[i], places[i] = 0, true end
	else
		places = insertion_places(tokens1, tokens2[1])
		for i = 0, len1 do starts[i] = prices[i] * unit - i end
	end
	local grid = { tokens1 = tokens1, tokens2 = tokens2, lengths1 = lengths1, lengths2 = lengths2,
		unit = unit, starts = starts, places = places }
	--- Prices the replacement of a typed token, and tells whether the correction starts there.
	function grid.sub_cost(d, i, j)
		local cost = token_sub_cost(tokens1[i], tokens2[j], budget, chars1[i], chars2[j])
		if cost == nil then return nil end
		local before = d[i - 1][j - 1]
		local starts_here = j == 1 and starts[i - 1] <= before and anchors_correction(tokens1[i], tokens2[1], cost)
		return (starts_here and starts[i - 1] or before) + cost * unit, starts_here
	end

	local d = fill_alignment(grid)
	if not d then return nil end
	local ops, kept_count, anchored = walk_alignment(grid, d)
	if not ops then return nil end
	local kept = {}
	for i = 1, kept_count do kept[i] = tokens1[i] end
	return ops, kept, not is_rewrite and not anchored and prices[kept_count] > 0
end

M.get_chars = get_chars
M.differing_middles = differing_middles
M.edit_distance = edit_distance
M.is_spacing_character = is_spacing_character
M.is_apostrophe_character = is_apostrophe_character
M.is_word_character = is_word_character
M.is_spacing_only = is_spacing_only
M.trailing_spacing = trailing_spacing
M.strip_leading_spacing = strip_leading_spacing
M.strip_trailing_spacing = strip_trailing_spacing
M.strip_prediction_padding = strip_prediction_padding
M.strip_bullet_prefix = strip_bullet_prefix
M.tokenize = tokenize
M.intra_word_diff = intra_word_diff
M.strict_utf8_length = strict_utf8_length
M.token_diff_ops = token_diff_ops

return M
