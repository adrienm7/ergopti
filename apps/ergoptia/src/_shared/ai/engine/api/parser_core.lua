--- _shared/ai/engine/api/parser_core.lua

--- ==============================================================================
--- MODULE: LLM Output Parser — Shared Lua Implementation
--- DESCRIPTION:
--- Canonical, platform-neutral Lua implementation of the LLM output parser:
--- strips conversational fillers and applies a 2-tier semantic diffing algorithm
--- to align model predictions perfectly with the user's active buffer. This is
--- the canonical cross-driver implementation of the diff-coloring contract:
--- shared between the Hammerspoon driver and any future Lua-based driver (Linux);
--- the AutoHotkey port is windows/ai/engine/api/parser.ahk, and both are pinned to
--- the _shared/tests/corpus/llm/process_prediction_vectors.json golden corpus.
---
--- This module is platform-neutral and reads its fixed shared resource policy
--- once. It contains zero Hammerspoon API references. The only
--- OS-specific inputs — the min/max word limits — are resolved by the caller and
--- threaded in through the `opts` table of process_prediction (the macOS shim
--- reads them from its settings store; a Linux driver would read its own config).
--- Each driver re-exports
--- this module through a thin shim (macOS ai/engine/api/parser.lua), exactly like
--- core/text/engine/utils.lua re-exports shared text_utils.
---
--- FEATURES & RATIONALE:
--- 1. NFD Normalization: Intercepts decomposed macOS characters (e + ´).
--- 2. Decoupled Pipeline: Separates physical typing ops from UI visual chunks.
--- 3. Strict NW Extraction: Guarantees invented words are always orange.
--- ==============================================================================

local M = {}

local utils  = require("core.text.engine.utils_core")
local Logger = require("core.logger.engine.shim")
local LOG    = "ai.engine.api.parser_core"
-- Maximum combined token-comparison scans and dynamic-programming cells per
-- prediction. Beyond this, refuse the prediction rather than freeze input.
local MAX_ALIGNMENT_WORK = 65536
-- Cost of putting one token in the place of another it does not resemble.
local UNRELATED_COST = 1000
local native_utf8 = rawget(_G, "utf8")
local utf8_lib = (type(native_utf8) == "table" and native_utf8.len
	and native_utf8.offset and native_utf8.codes and native_utf8.char)
	and native_utf8 or require("core.lifecycle.engine.compat.utf8")





-- =======================================
-- =======================================
-- ======= 1/ Cleanup & Extraction =======
-- =======================================
-- =======================================

-- U+00A0: used before ":" in French typography
local NBSP  = "\194\160"
-- U+202F: used before "?", "!", ";" in French typography
local NNBSP = "\226\128\175"


--- Returns the exact codepoint count, or nil when the byte sequence is malformed.
--- @param value string Candidate UTF-8 text.
--- @return number|nil length
local function strict_utf8_length(value)
	if type(value) ~= "string" then return nil end
	local ok, length = pcall(utf8_lib.len, value)
	if not ok or type(length) ~= "number" then return nil end
	return length
end


--- Normalizes macOS NFD characters (decomposed) into standard NFC characters.
--- @param s string The input string from the macOS buffer.
--- @return string The normalized string.
local function normalize_nfd(s)
	if type(s) ~= "string" then return s end
	local nfd_map = {
		["a\204\128"] = "à", ["a\204\130"] = "â", ["a\204\136"] = "ä",
		["e\204\128"] = "è", ["e\204\129"] = "é", ["e\204\130"] = "ê", ["e\204\136"] = "ë",
		["i\204\130"] = "î", ["i\204\136"] = "ï",
		["o\204\130"] = "ô", ["o\204\136"] = "ö",
		["u\204\128"] = "ù", ["u\204\130"] = "û", ["u\204\136"] = "ü",
		["c\204\167"] = "ç",
		["A\204\128"] = "À", ["A\204\130"] = "Â", ["A\204\136"] = "Ä",
		["E\204\128"] = "È", ["E\204\129"] = "É", ["E\204\130"] = "Ê", ["E\204\136"] = "Ë",
		["I\204\130"] = "Î", ["I\204\136"] = "Ï",
		["O\204\130"] = "Ô", ["O\204\136"] = "Ö",
		["U\204\128"] = "Ù", ["U\204\130"] = "Û", ["U\204\136"] = "Ü",
		["C\204\167"] = "Ç"
	}
	for nfd, nfc in pairs(nfd_map) do
		s = s:gsub(nfd, nfc)
	end
	return s
end

--- Applies French typographic conventions to predicted output text.
--- Converts straight apostrophes and replaces regular spaces before
--- punctuation with the correct non-breaking space variant.
--- @param s string The raw predicted string.
--- @return string The typographically corrected string.
local function apply_french_typography(s)
	if type(s) ~= "string" then return s end
	-- Straight apostrophe → typographic apostrophe
	s = s:gsub("'", "\226\128\153")
	-- Space before ?, !, ; → narrow no-break space (NNBSP)
	s = s:gsub(" ([?!;])", NNBSP .. "%1")
	-- Space before : → non-breaking space (NBSP)
	s = s:gsub(" :", NBSP .. ":")
	-- Space after opening guillemet → non-breaking space
	s = s:gsub("\194\171 ", "\194\171" .. NBSP)
	-- Space before closing guillemet → non-breaking space
	s = s:gsub(" \194\187", NBSP .. "\194\187")
	return s
end

--- Enforces strict maximum word limits by truncating excess.
--- @param text string The predicted next words.
--- @param max_w number Maximum allowed words (0 for unlimited).
--- @return string The processed string.
local function enforce_word_limits(text, max_w)
	if type(text) ~= "string" or text == "" then return "" end
	if max_w <= 0 then return text:gsub("%s+$", "") end
	
	local count = 0
	local rebuilt = ""
	for w, s in text:gmatch("(%S+)(%s*)") do
		count = count + 1
		if count > max_w then break end
		rebuilt = rebuilt .. w
		if count < max_w then rebuilt = rebuilt .. s end
	end
	return (rebuilt:gsub("%s+$", ""))
end

--- Strips conversational filler and markdown from the model’s raw text.
--- @param text string The raw output from the LLM.
--- @return string The cleaned text.
local function clean_model_output(text)
	if type(text) ~= "string" then return "" end
	
	text = utils.unescape_text(text)
	text = text:gsub("%*%*", ""):gsub("`", ""):gsub("\"", "")
	-- Strip HTML tags, not angle-bracket comparisons such as "1 < 2 > 0".
	text = text:gsub("</?[%a][%w:_%-]*%s*/?>", "")
	text = text:gsub("</?[%a][%w:_%-]*%s+[^<>]->", "")
	
	text = text:gsub("^Voici la suite%s*:?%s*", "")
	text = text:gsub("^Je propose%s*:?%s*", "")
	text = text:gsub("^[Ss]uite%s+[Ff]inale%s*[:%.%-]*%s*", "")
	text = text:gsub("</body>%s*</html>", "")
	text = text:gsub("^[Ss][Uu][Ii][Tt][Ee]%s*:%s*", "")
	
	text = text:gsub("%[[Tt][Aa][Ii][Ll]_[Cc][Oo][Rr][Rr][Ee][Cc][Tt][Ee][Dd]%]", "TAIL_CORRECTED:")
	text = text:gsub("%[[Nn][Ee][Xx][Tt]_[Ww][Oo][Rr][Dd][Ss]%]", "NEXT_WORDS:")
	text = text:gsub("[Tt][Aa][Ii][Ll]_[Cc][Oo][Rr][Rr][Ee][Cc][Tt][Ee][Dd]%s*:", "TAIL_CORRECTED:")
	text = text:gsub("[Nn][Ee][Xx][Tt]_[Ww][Oo][Rr][Dd][Ss]%s*:", "NEXT_WORDS:")
	-- Qwen 3.5 sometimes abbreviates "NEXT_WORDS:" to just "NEXT:" — normalize it
	-- Pattern: line-start (after newline) followed by "NEXT" + optional space + colon
	text = text:gsub("(\n)([Nn][Ee][Xx][Tt])%s*:", "%1NEXT_WORDS:")
	text = text:gsub("%[[Rr][Ee][Ww][Rr][Ii][Tt][Ee]%]", "REWRITE:")
	text = text:gsub("[Rr][Ee][Ww][Rr][Ii][Tt][Ee]%s*:", "REWRITE:")

	return text
end

--- Removes XML-like thinking tags from the model’s response to isolate the final answer.
--- @param text string The raw response containing potential thinking blocks.
--- @return string The response without thinking tags.
function M.strip_thinking(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("<think>.-</think>%s*", "")
	text = text:gsub("</think>%s*", "")
	return text
end

--- Opening and closing thinking tags. Named so the streaming filter below cannot
--- drift from `strip_thinking`'s patterns.
local THINK_OPEN  = "<think>"
local THINK_CLOSE = "</think>"

--- Creates a stateful filter that removes thinking blocks from a STREAM.
---
--- `strip_thinking` needs the whole response, which is useless on a streaming
--- path that injects each delta into the user's document as it arrives: by the
--- time the full text exists, the thinking block has already been typed. This
--- filter is incremental and withholds any tail that could still turn out to be
--- the start of a tag, so a tag split across two chunks is still recognised.
---
--- Usage:
---   local f = Parser.new_thinking_filter()
---   emit(f:feed(delta))   -- for every streamed chunk
---   emit(f:flush())       -- once, when the stream ends
---
--- @return table Filter with :feed(chunk) -> string and :flush() -> string.
function M.new_thinking_filter()
	local filter = {
		_inside  = false,   -- currently between <think> and </think>
		_pending = "",      -- withheld tail that may be a partial tag
	}

	--- Longest suffix of `s` that is a proper prefix of `tag`.
	--- That suffix must be withheld: the rest of the tag may arrive next chunk.
	local function held_back(s, tag)
		local max = math.min(#s, #tag - 1)
		for len = max, 1, -1 do
			if s:sub(-len) == tag:sub(1, len) then return len end
		end
		return 0
	end

	--- Feeds one streamed chunk and returns the text safe to emit now.
	--- @param chunk string|nil
	--- @return string
	function filter:feed(chunk)
		if type(chunk) ~= "string" or chunk == "" then return "" end
		self._pending = self._pending .. chunk

		local out = {}
		while true do
			if self._inside then
				local s, e = self._pending:find(THINK_CLOSE, 1, true)
				if not s then
					-- Drop everything except a possible partial closing tag.
					local keep = held_back(self._pending, THINK_CLOSE)
					self._pending = keep > 0 and self._pending:sub(-keep) or ""
					break
				end
				self._pending = self._pending:sub(e + 1)
				self._inside  = false
			else
				local s, e = self._pending:find(THINK_OPEN, 1, true)
				if not s then
					local keep = held_back(self._pending, THINK_OPEN)
					local cut  = #self._pending - keep
					if cut > 0 then out[#out + 1] = self._pending:sub(1, cut) end
					self._pending = keep > 0 and self._pending:sub(-keep) or ""
					break
				end
				if s > 1 then out[#out + 1] = self._pending:sub(1, s - 1) end
				self._pending = self._pending:sub(e + 1)
				self._inside  = true
			end
		end

		return table.concat(out)
	end

	--- Ends the stream: emits any withheld text that turned out not to be a tag.
	--- Text still inside an unterminated thinking block is dropped — a truncated
	--- block must never reach the document.
	--- @return string
	function filter:flush()
		local rest = self._pending
		self._pending = ""
		if self._inside then return "" end
		return rest
	end

	return filter
end

--- Splits batch output into individual prediction blocks based on separators.
--- @param raw string The concatenated batch output.
--- @return table An array of string blocks.
function M.split_blocks(raw)
	local blocks = {}
	for block in (raw .. "==="):gmatch("(.-)===") do
		local clean = utils.trim(block)
		if clean ~= "" then table.insert(blocks, clean) end
	end
	if #blocks == 0 then table.insert(blocks, raw) end
	return blocks
end





-- ======================================
-- ======================================
-- ======= 2/ Two-Tier Smart Diff =======
-- ======================================
-- ======================================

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
local diff_limits
local function diff_within_limits(original, corrected)
	if not diff_limits then
		local source = debug.getinfo(1, "S").source
		assert(source:sub(1, 1) == "@", "parser resource policy requires its shipped source location")
		local directory = assert(require("core.fs.engine.native_path").dirname(source:sub(2)), "parser source directory is unavailable")
		local file = assert(io.open(directory .. "/../../data/parser_limits.json", "rb"))
		local text = file:read("*a")
		file:close()
		local limits = assert(require("core.text.engine.json").decode(text), "invalid shared parser resource policy")
		assert(type(limits) == "table", "shared parser resource policy must be an object")
		for _, name in ipairs({ "max_operand_bytes", "max_grid_cells" }) do
			local value = limits[name]
			assert(type(value) == "number" and value >= 1 and value < math.huge and value == math.floor(value), "invalid shared parser limit: " .. name)
		end
		diff_limits = limits
	end
	return #original <= diff_limits.max_operand_bytes and #corrected <= diff_limits.max_operand_bytes
		and (#original + 1) * (#corrected + 1) <= diff_limits.max_grid_cells
end

--- Implements a strict similarity threshold to avoid scrambling unrelated words.
--- @param t1 string The original token.
--- @param t2 string The target token.
--- @return number The substitution cost.
local function token_sub_cost(t1, t2, budget, c1, c2)
	if t1 == t2 then return 0 end
	-- Comparing and trimming long tokens also consumes work even if the
	-- dynamic-programming middle is empty.
	local scan = #c1 + #c2
	if scan > budget.remaining then return nil end
	budget.remaining = budget.remaining - scan

	local type1 = (is_spacing_only(t1) and 2) or (t1:match("[%w’']") and 1) or 3
	local type2 = (is_spacing_only(t2) and 2) or (t2:match("[%w’']") and 1) or 3
	
	if type1 ~= type2 then return UNRELATED_COST end
	
	local max_len = math.max(#c1, #c2)
	local prefix = 0
	while prefix < #c1 and prefix < #c2 and c1[prefix + 1] == c2[prefix + 1] do prefix = prefix + 1 end
	local suffix = 0
	while suffix < #c1 - prefix and suffix < #c2 - prefix
		and c1[#c1 - suffix] == c2[#c2 - suffix] do suffix = suffix + 1 end
	local trimmed1, trimmed2 = {}, {}
	for i = prefix + 1, #c1 - suffix do trimmed1[#trimmed1 + 1] = c1[i] end
	for i = prefix + 1, #c2 - suffix do trimmed2[#trimmed2 + 1] = c2[i] end
	c1, c2 = trimmed1, trimmed2
	local cells = #c1 * #c2
	if cells > budget.remaining then return nil end
	budget.remaining = budget.remaining - cells
	local matrix = {}
	for i = 0, #c1 do matrix[i] = {[0] = i} end
	for j = 0, #c2 do matrix[0][j] = j end
	
	for i = 1, #c1 do
		for j = 1, #c2 do
			local cost = (c1[i] == c2[j] and 0 or 1)
			matrix[i][j] = math.min(matrix[i-1][j] + 1, matrix[i][j-1] + 1, matrix[i-1][j-1] + cost)
		end
	end
	
	local dist = matrix[#c1][#c2]
	local threshold = math.max(1, math.floor(max_len * 0.4))
	
	if dist > threshold then return UNRELATED_COST end
	return dist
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
	if tail_tokens > 0 then tail_start = 0 end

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





-- ========================================
-- ========================================
-- ======= 3/ Core Processing Logic =======
-- ========================================
-- ========================================

--- Parses explicit prompt tags to determine insertions and deletions securely.
--- @param full_text string The full user context provided to the LLM.
--- @param tail_text string The current end of the user’s input.
--- @param block string The raw block of text generated by the model.
--- @param opts table|nil Caller-resolved limits: { min_words = number, max_words = number }.
---        Both default to 0 ("no limit") when absent. The macOS shim fills these
---        from its settings store; this keeps the parser free of platform coupling.
--- @return table|nil A table containing prediction data or nil if invalid.
function M.process_prediction(full_text, tail_text, block, opts)
	Logger.debug(LOG, "Parsing model output block…")

	-- The min/max word limits are the only OS-specific inputs the parser needs;
	-- the caller resolves them (the macOS shim from its settings store) and threads
	-- them in so this module stays platform-neutral. 0 means "no limit", matching
	-- the enforce_word_limits guard below.
	opts = opts or {}
	local min_w = tonumber(opts.min_words) or 0
	local max_w = tonumber(opts.max_words) or 0
	if max_w > 0 and max_w < min_w then max_w = min_w end

	full_text = type(full_text) == "string" and full_text or ""
	tail_text = type(tail_text) == "string" and tail_text or ""
	block = type(block) == "string" and block or ""
	local inputs = {
		{ name = "full text", value = full_text },
		{ name = "tail text", value = tail_text },
		{ name = "model output", value = block },
	}
	for _, input in ipairs(inputs) do
		if not strict_utf8_length(input.value) then
			Logger.error(LOG, "Prediction parser refused invalid UTF-8 in %s.", input.name)
			return nil
		end
	end
	
	-- Strict NFD normalization and typography unification to avoid false positive diffs
	full_text = normalize_nfd(type(full_text) == "string" and full_text or ""):gsub("'", "’")
	tail_text = normalize_nfd(type(tail_text) == "string" and tail_text or ""):gsub("'", "’")
	block     = normalize_nfd(type(block) == "string" and block or ""):gsub("'", "’")
	
	block = clean_model_output(block)
	
	-- A rewrite answers a rewrite prompt (ai/engine/prediction/rewrite.lua): it replaces the whole
	-- tail span the caller sent and never appends next words
	local is_rewrite = block:find("REWRITE:", 1, true) ~= nil
	local is_advanced = is_rewrite or block:find("TAIL_CORRECTED") or block:find("NEXT_WORDS")
	
	if is_advanced then
		-- Dynamic-programming alignment runs on the event loop. A single provider
		-- response must not spend unbounded work there, even with a long word.
		local budget = { remaining = MAX_ALIGNMENT_WORK }
		local tc, nw
		-- Only blanks of the label's own line are skipped: an empty value must not
		-- take the next line, which holds another label or a comment of the model.
		if is_rewrite then
			tc = block:match("REWRITE:[ \t]*(.-)[\r\n]+") or block:match("REWRITE:[ \t]*(.-)$") or ""
			nw = ""
		else
			tc = block:match("TAIL_CORRECTED%s*:[ \t]*(.-)[\r\n]+") or block:match("TAIL_CORRECTED%s*:[ \t]*(.-)$") or ""
			nw = block:match("NEXT_WORDS%s*:[ \t]*(.-)[\r\n]+") or block:match("NEXT_WORDS%s*:[ \t]*(.-)$") or ""
		end

		tc = utils.trim((tc:gsub("%s*%]$", ""):gsub("^\"", ""):gsub("\"$", "")))
		nw = utils.trim((nw:gsub("%s*%]$", ""):gsub("^\"", ""):gsub("\"$", "")))
		
		if not diff_within_limits("", tc) or not diff_within_limits("", nw) then
			Logger.warn(LOG, "Prediction refused: model text exceeds the shared parser resource limits.")
			return nil
		end
		tc = apply_french_typography(tc)
		nw = apply_french_typography(nw)
		nw = strip_prediction_padding(nw)

		if not is_rewrite then
			nw = enforce_word_limits(nw, max_w)
			if nw == "" then return nil end
		end

		if tc == "" and nw ~= "" then
			tc = utils.trim(((tail_text or ""):gsub("^\"", ""):gsub("\"$", "")))
		end
		if tc == "" and nw == "" then return nil end

		if not diff_within_limits(full_text, tc) or not diff_within_limits("", nw) then
			Logger.warn(LOG, "Prediction refused: correction exceeds the shared diff resource limits.")
			return nil
		end

		local normalized_full = (full_text or "")
		local tc_norm = tc

		-- Stale-buffer guard: the last word of tc must not be completely disjoint
		-- from the last word of the user buffer. If the Levenshtein distance
		-- between them equals their maximum length (i.e. zero shared characters),
		-- the LLM received a stale snapshot and the prediction must be discarded.
		local function last_word(s)
			return strip_trailing_spacing(s):match("([%w\226\128\153']+)$") or ""
		end
		local function char_lev(a, b)
			local m, n = #a, #b
			if m == 0 then return n end
			if n == 0 then return m end
			local prev, curr = {}, {}
			for j = 0, n do prev[j] = j end
			for i = 1, m do
				curr[0] = i
				for j = 1, n do
					local cost = (a:sub(i, i) == b:sub(j, j)) and 0 or 1
					curr[j] = math.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
				end
				prev, curr = curr, {}
			end
			return prev[n]
		end
		-- A rewrite legitimately replaces the last word ("jd" → "jeudi"), so the
		-- guard only protects continuations
		local orig_last = last_word(normalized_full):lower()
		local tc_last   = last_word(tc_norm):lower()
		if not is_rewrite and orig_last ~= "" and tc_last ~= "" and orig_last ~= tc_last then
			local max_len = math.max(#orig_last, #tc_last)
			local prefix = 0
			while prefix < #orig_last and prefix < #tc_last
				and orig_last:byte(prefix + 1) == tc_last:byte(prefix + 1) do prefix = prefix + 1 end
			local suffix = 0
			while suffix < #orig_last - prefix and suffix < #tc_last - prefix
				and orig_last:byte(#orig_last - suffix) == tc_last:byte(#tc_last - suffix) do suffix = suffix + 1 end
			local orig_mid = orig_last:sub(prefix + 1, #orig_last - suffix)
			local corrected_mid = tc_last:sub(prefix + 1, #tc_last - suffix)
			local cells = #orig_mid * #corrected_mid
			if cells > budget.remaining then
				Logger.warn(LOG, "Prediction refused: correction exceeds alignment work budget.")
				return nil
			end
			budget.remaining = budget.remaining - cells
			local dist = char_lev(orig_mid, corrected_mid)
			-- Fully disjoint last words (ratio == 1.0) → stale snapshot
			if max_len > 0 and dist >= max_len then
				Logger.warn(LOG, "Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding.")
				return nil
			end
		end

		-- Match user's trailing spaces to prevent cutting mid-word
		local tail_trailing_space = trailing_spacing(normalized_full)
		local tc_chars = get_chars(tc_norm)
		local tc_ends_with_spacing = tc_chars and is_spacing_character(tc_chars[#tc_chars])
		if tail_trailing_space ~= "" and not tc_ends_with_spacing then
			tc_norm = tc_norm .. tail_trailing_space
		end
		
		-- Strip overlap between tc_norm and nw_norm to prevent duplicated words
		local function get_word_tokens(text)
			local words = {}
			for _, token in ipairs(assert(tokenize(text), "word overlap requires valid UTF-8")) do
				if is_word_character(utils.utf8_sub(token, 1, 1)) then words[#words + 1] = token end
			end
			return words
		end
		
		local tc_words = get_word_tokens(tc_norm)
		local nw_words = get_word_tokens(nw)
		local overlap_words = 0
		
		for i = 1, math.min(#tc_words, #nw_words) do
			local match = true
			for j = 1, i do
				if tc_words[#tc_words - i + j]:lower() ~= nw_words[j]:lower() then
					match = false
					break
				end
			end
			if match then overlap_words = i end
		end
		
		local nw_norm = nw
		if overlap_words > 0 then
			local nw_toks = tokenize(nw_norm)
			if not nw_toks then
				Logger.error(LOG, "Prediction parser refused invalid UTF-8 in next-word overlap.")
				return nil
			end
			local words_skipped = 0
			local slice_idx = 1
			for idx, t in ipairs(nw_toks) do
				if is_word_character(utils.utf8_sub(t, 1, 1)) then
					words_skipped = words_skipped + 1
				end
				if words_skipped == overlap_words then
					slice_idx = idx + 1
					break
				end
			end
			local remaining = {}
			for j = slice_idx, #nw_toks do table.insert(remaining, nw_toks[j]) end
			nw_norm = table.concat(remaining, "")
			nw_norm = strip_leading_spacing(nw_norm)
		end

		-- Space handling
		local last_char = utils.utf8_sub(tc_norm, -1)
		local first_char = utils.utf8_sub(nw_norm, 1, 1)
		local needs_space = not (is_spacing_character(last_char) or is_apostrophe_character(last_char)
			or last_char == "-" or first_char:match("[%s.,;)%}%%%]]") or nw_norm == "")
		
		if needs_space then nw_norm = " " .. nw_norm end
		
		-- Size and slice the alignment window in codepoints. Byte slicing can start
		-- inside a multibyte character and fabricate diff operations downstream.
		local full_length = strict_utf8_length(normalized_full)
		local corrected_length = strict_utf8_length(tc_norm)
		if not full_length or not corrected_length then
			Logger.error(LOG, "Prediction parser produced invalid UTF-8 before alignment.")
			return nil
		end
		local window_size = math.min(full_length, math.max(60, corrected_length + 30))
		local orig_context
		if is_rewrite then
			-- The rewrite replaces exactly the span the caller sent. It must be a
			-- suffix of the context, or the erase count would not match the text.
			if tail_text == "" or #tail_text > #normalized_full
				or normalized_full:sub(-#tail_text) ~= tail_text then
				Logger.warn(LOG, "Rewrite refused: the rewritten span is not the end of the context.")
				return nil
			end
			orig_context = tail_text
			window_size = full_length
		else
			orig_context = utils.utf8_sub(
				normalized_full, full_length - window_size + 1)
		end

		-- Snap only at complete Unicode spacing characters, never at one byte that
		-- happens to occur inside NBSP, NNBSP, CJK, or another multibyte character.
		if window_size < full_length then
			local context_chars = get_chars(orig_context)
			if not context_chars then
				Logger.error(LOG, "Prediction parser produced an invalid UTF-8 alignment window.")
				return nil
			end
			if not is_spacing_character(context_chars[1]) then
				for index, char in ipairs(context_chars) do
					if is_spacing_character(char) then
						orig_context = table.concat(context_chars, "", index)
						break
					end
				end
			end
		end
		
		-- 1. Diff strictly against TAIL_CORRECTED to avoid misaligning new words
		if not diff_within_limits(orig_context, tc_norm) then
			Logger.warn(LOG, "Prediction refused: normalized correction exceeds the shared diff resource limits.")
			return nil
		end
		-- A no-break space the model put before its correction corrects nothing
		local correction = is_rewrite and tc_norm or strip_leading_spacing(tc_norm)
		local ops, kept_tokens, ambiguous = token_diff_ops(orig_context, correction, budget, tail_text, is_rewrite)
		if not ops then
			Logger.error(LOG, "Prediction parser refused invalid UTF-8 or excessive work during token alignment.")
			return nil
		end
		if ambiguous then
			Logger.warn(LOG, "Prediction refused: nothing tells which typed words the correction replaces.")
			return nil
		end

		-- 2. The kept tokens are the context the model did not repeat: they stay on
		-- screen and only serve to resolve the anchor.
		-- A rewrite keeps nothing: the span starts where the sentence starts, so a
		-- replaced first word must really be erased.
		if is_rewrite then
			for index = #kept_tokens, 1, -1 do
				table.insert(ops, 1, { type = "del", t1 = table.remove(kept_tokens, index) })
			end
		end
		while #ops > 0 and ops[1].type == "ins" and is_spacing_only(ops[1].t2) do
			table.remove(ops, 1)
		end
		
		-- 3. Append NEXT_WORDS strictly as downstream insertions
		if nw_norm ~= "" then
			local nw_tokens = tokenize(nw_norm)
			if not nw_tokens then
				Logger.error(LOG, "Prediction parser refused invalid UTF-8 in next words.")
				return nil
			end
			for _, t in ipairs(nw_tokens) do
				table.insert(ops, {type="ins", t2=t})
			end
		end

		if #ops == 0 then return nil end

		-- 4. Locate the first actual change in the alignment
		local first_change_idx = -1
		for i, op in ipairs(ops) do
			if op.type ~= "equal" then
				first_change_idx = i
				break
			end
		end

		-- If the LLM matched the context perfectly and only appended words
		if first_change_idx == -1 then
			if is_rewrite then return nil end
			return { deletes = 0, to_type = "", nw = nw_norm, has_corrections = false, chunks = {}, disable_bold = false }
		end

		-- 5. Calculate Physical Injection (strictly optimized)
		local physical_ops = {}
		for i = first_change_idx, #ops do table.insert(physical_ops, ops[i]) end

		local true_deletes = 0
		local true_to_type = ""
		for idx, op in ipairs(physical_ops) do
			-- Optimizes intra-word backspacing so we don't delete shared prefixes
			if idx == 1 and op.type == "sub" then
				local c1 = get_chars(op.t1)
				local c2 = get_chars(op.t2)
				local p_len = 0
				while p_len < #c1 and p_len < #c2 and c1[p_len+1] == c2[p_len+1] do
					p_len = p_len + 1
				end
				true_deletes = true_deletes + (#c1 - p_len)
				true_to_type = true_to_type .. table.concat(c2, "", p_len + 1)
			else
				if op.type == "equal" then
					true_deletes = true_deletes + utils.utf8_len(op.t1)
					true_to_type = true_to_type .. op.t2
				elseif op.type == "del" then
					true_deletes = true_deletes + utils.utf8_len(op.t1)
				elseif op.type == "ins" then
					true_to_type = true_to_type .. op.t2
				elseif op.type == "sub" then
					true_deletes = true_deletes + utils.utf8_len(op.t1)
					true_to_type = true_to_type .. op.t2
				end
			end
		end
		
		-- Safety circuit breaker: Prevent massive unprompted deletions
		-- A rewrite may erase its whole span, which the caller chose; nothing else.
		local max_allowed_dels = is_rewrite and utils.utf8_len(orig_context)
			or math.max(20, utils.utf8_len(tc_norm) + 10)
		if true_deletes > max_allowed_dels then
			Logger.warn(LOG, string.format("Safety trip: Blocked deletion of %d chars.", true_deletes))
			return nil
		end
		
		if strip_prediction_padding(true_to_type) == "" then return nil end

		-- 6. Calculate Visual UI (Anchor context + Chunks + Trailing NW)
		local first_op = ops[first_change_idx]
		local needs_anchor = false
		
		if first_op.type == "del" then
			needs_anchor = true
		elseif first_op.type == "sub" then
			local c1 = get_chars(first_op.t1)
			local c2 = get_chars(first_op.t2)
			-- We need the preceding word as an anchor if the modification starts at the very first letter
			if #c1 > 0 and #c2 > 0 and c1[1] ~= c2[1] then
				needs_anchor = true
			end
		elseif first_op.type == "ins" then
			-- Anchor needed if inserting directly attached word characters
			if first_op.t2:match("^[%w’']") then
				needs_anchor = true
			end
		end

		local visual_ops = {}
		
		-- Recover anchor from outside the TC window if it was stripped
		if needs_anchor and first_change_idx == 1 and #kept_tokens > 0 then
			local anchor_parts = {}
			for i = #kept_tokens, 1, -1 do
				table.insert(anchor_parts, 1, kept_tokens[i])
				if kept_tokens[i]:match("[%w’']") or kept_tokens[i]:byte() >= 128 then
					break
				end
			end
			local anchor_text = table.concat(anchor_parts, "")
			table.insert(visual_ops, {type="equal", t1=anchor_text, t2=anchor_text})
		-- Otherwise, find anchor in the remaining visible ops
		elseif needs_anchor then
			for i = first_change_idx - 1, 1, -1 do
				table.insert(visual_ops, 1, ops[i])
				local is_word = ops[i].t1:match("[%w’']") or ops[i].t1:byte() >= 128
				if is_word then break end
			end
		end

		-- Push physical operations into the visual stack
		for i = first_change_idx, #ops do 
			table.insert(visual_ops, ops[i]) 
		end

		-- Find the boundary where strictly new words (Orange) begin by ignoring trailing DP space matching
		local last_anchor_idx = 0
		for i = #visual_ops, 1, -1 do
			local op = visual_ops[i]
			if op.type ~= "ins" then
				local source_text = op.t1 or ""
				if source_text ~= "" and not is_spacing_only(source_text) then
					last_anchor_idx = i
					break
				end
			end
		end

		local nw_start_idx = #visual_ops + 1
		if last_anchor_idx > 0 then
			local anchor_op = visual_ops[last_anchor_idx]
			local replacement = visual_ops[last_anchor_idx - 1]
			local already_replaced = replacement ~= nil and replacement.type == "ins"
			if anchor_op.type == "del" and not already_replaced then
				-- Replacement scenario: NW starts after the first inserted word (Green)
				local found_word = false
				for j = last_anchor_idx + 1, #visual_ops do
					if visual_ops[j].type == "ins" and visual_ops[j].t2:match("[%w’']") then
						found_word = true
					elseif found_word and not (visual_ops[j].t2 or ""):match("[%w’']") then
						nw_start_idx = j
						break
					end
                end
				if not found_word then nw_start_idx = #visual_ops + 1 end
			else
				-- Equal, Sub, or a word erased after its replacement: NW starts immediately after it.
				-- Skip any trailing space-only equal ops that belong to tc_norm context
				-- rather than to NW (e.g. orig trailing space propagated into visual_ops).
				nw_start_idx = last_anchor_idx + 1
				while nw_start_idx <= #visual_ops do
					local op = visual_ops[nw_start_idx]
					if op.type == "equal" and is_spacing_only(op.t2 or "") then
						nw_start_idx = nw_start_idx + 1
					else
						break
					end
				end
			end
		else
			nw_start_idx = 1
		end
		if is_rewrite then nw_start_idx = #visual_ops + 1 end

		local display_nw = ""
		for k = nw_start_idx, #visual_ops do
			-- An erased space has no text to show
			display_nw = display_nw .. (visual_ops[k].t2 or "")
		end
		
		-- Remove NW operations from visual_ops chunks
		for k = #visual_ops, nw_start_idx, -1 do
			table.remove(visual_ops, k)
		end

		-- Map Visual Ops to UI Chunks
		local raw_chunks = {}
		local has_corr = false
		for _, op in ipairs(visual_ops) do
			if op.type == "equal" then
				table.insert(raw_chunks, {type="equal", text=op.t2})
			elseif op.type == "ins" then
				has_corr = true
				table.insert(raw_chunks, {type="insert", text=op.t2})
			elseif op.type == "sub" then
				has_corr = true
				local w1, w2 = op.t1, op.t2
				local is_word1 = w1:match("[%w’']") or w1:byte() >= 128
				local is_word2 = w2:match("[%w’']") or w2:byte() >= 128
				if is_word1 and is_word2 then
					local sub_chunks = intra_word_diff(w1, w2)
					for _, sc in ipairs(sub_chunks) do table.insert(raw_chunks, sc) end
				else
					table.insert(raw_chunks, {type="insert", text=w2})
				end
			elseif op.type == "del" then
				has_corr = true
			end
		end

		-- Merge contiguous chunks
		local chunks = {}
		for _, c in ipairs(raw_chunks) do
			local last = chunks[#chunks]
			if last and last.type == c.type then
				last.text = last.text .. c.text
			else
				table.insert(chunks, {type=c.type, text=c.text})
			end
		end
		
		-- Clear gray chunks if they are orphaned (no green corrections following them)
		local only_equals = true
		for _, c in ipairs(chunks) do
			if c.type ~= "equal" then
				only_equals = false
				break
			end
		end
		if only_equals and not is_rewrite then
			chunks = {}
			-- Protect against silent deletion if there are no visible corrections.
			-- Allow small deletions (≤ 10 chars) when the model appended valid content —
			-- these are alignment artifacts from TAIL_CORRECTED extending slightly beyond
			-- the original tail (e.g. model adds a word the user hasn't typed yet)
			if true_deletes > 0 then
				local appended_len = utils.utf8_len(true_to_type)
				if true_deletes > 10 or appended_len == 0 then
					Logger.warn(LOG, string.format("Safety trip: Blocked silent deletion of %d chars due to orphaned gray chunks.", true_deletes))
					return nil
				end
				Logger.debug(LOG, string.format("Minor alignment shift (%d del, %d append) — allowed.", true_deletes, appended_len))
			end
		end
		
		-- Precludes double boldness if orange directly follows a green element
		local disable_bold = (#chunks > 0 and chunks[#chunks].type == "insert" and display_nw:match("%S") ~= nil)

		return { 
			deletes = true_deletes, 
			to_type = true_to_type, 
			nw = display_nw, 
			has_corrections = has_corr, 
			chunks = chunks,
			disable_bold = disable_bold,
			rewrite = is_rewrite
		}
		
	else
		-- Basic / Raw Mode Logic remains untouched
		local nw = utils.trim(block)
		nw = nw:match("([^\n\r]+)") or nw
		nw = nw:gsub("^%[?[Nn][Ee][Xx][Tt]%]?%s*:?%s*", "")
		nw = nw:gsub("^[Ss][Uu][Ii][Tt][Ee]%s*:%s*", "")
		nw = nw:gsub("^[Ss]uite%s+[Ff]inale%s*[:%.%-]*%s*", "")
		if not diff_within_limits("", nw) or not diff_within_limits("", full_text) then
			Logger.warn(LOG, "Prediction refused: raw text exceeds the shared parser resource limits.")
			return nil
		end
		nw = strip_bullet_prefix(nw)
		nw = strip_prediction_padding(nw)
		nw = apply_french_typography(nw)

		if nw:find("www%.") or nw:find("http") or nw:find("</") then return nil end
		
		local full_words = {}
		for w in (full_text or ""):gmatch("%S+") do table.insert(full_words, w) end
		
		local nw_words = {}
		for w in nw:gmatch("%S+") do table.insert(nw_words, w) end
		
		local start_idx = math.max(1, #full_words - 20)
		for i = start_idx, #full_words do
			local buf_suffix_count = #full_words - i + 1
			if buf_suffix_count <= #nw_words then
				local match = true
				for j = 1, buf_suffix_count do
					local bw = full_words[i + j - 1]:lower():gsub("[%p%c]", "")
					local pw = nw_words[j]:lower():gsub("[%p%c]", "")
					if bw ~= pw or bw == "" then
						match = false
						break
					end
				end
				if match then
					local remaining = {}
					for j = buf_suffix_count + 1, #nw_words do table.insert(remaining, nw_words[j]) end
					nw = table.concat(remaining, " ")
					break
				end
			end
		end
		
		nw = nw:gsub("%s*%]$", ""):gsub("%s+$", "")
		nw = enforce_word_limits(nw, max_w)
		if nw == "" then return nil end

		local to_type = nw
		local deletes = 0
		
		-- Spaced against the character before the caret, from the full text: the
		-- tail is rebuilt from words and never keeps a trailing space, so a
		-- context ending in one ("bonjour ") got a second one prepended.
		local before_caret = full_text ~= "" and full_text or tail_text
		if to_type ~= "" and before_caret ~= "" then
			local t_last = utils.utf8_sub(before_caret, -1)
			local is_space = is_spacing_character(t_last)
			local is_apos  = is_apostrophe_character(t_last)
			local type_start = utils.utf8_sub(to_type, 1, 1)
			
			if not is_space and not is_apos and not type_start:match("[%s.,;?!]") then
				to_type = " " .. to_type
				nw = " " .. nw
			elseif is_space and type_start:match("^%s") then
				to_type = to_type:gsub("^%s+", "")
				nw = nw:gsub("^%s+", "")
			end
		end

		if strip_prediction_padding(to_type) == "" then return nil end
		local final_count = 0
		for _ in to_type:gmatch("%S+") do final_count = final_count + 1 end
		if final_count < min_w then return nil end
		
		Logger.info(LOG, "Fallback text parsed successfully.")
		return { deletes = deletes, to_type = to_type, nw = nw, has_corrections = false, chunks = {}, disable_bold = false }
	end
end

return M
