--- _shared/diagnostics/engine/reports/sent_secrets.lua

--- ==============================================================================
--- MODULE: Sent Secrets Masking (Shared Lua)
--- DESCRIPTION:
--- The part of the diagnostics redaction (redact.lua, whose mask_sent() this is)
--- that knows the secret itself: a service may repeat the key it refuses, so the
--- secrets a request sent are masked in its answer before the answer is kept in a
--- log, a notification or a page. The AHK port is Redact_MaskSent
--- (windows/diagnostics/engine/reports/redact.ahk); both replay
--- _shared/tests/corpus/diagnostics/sent_secret_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. A secret is found whole or shortened, raw, JSON-escaped or URL-encoded, and
---    the rest of the sentence stays: the refusal is still explained.
--- 2. An ordinary word that the secret also holds stays.
--- ==============================================================================

local M = {}

-- A byte that continues an identifier
local WORD_BYTE = "[A-Za-z0-9_]"

-- What replaces a sent secret: redaction.json's secret_placeholder, which the
-- shared vectors compare it to.
M.PLACEHOLDER = "<secret>"

-- The shortest piece of a sent secret that is masked. Services repeat a key
-- shortened ("sk-abcd1234..."); fewer than 8 characters of a random key help
-- nobody guess it, and shorter pieces would also blank ordinary words.
M.MIN_PIECE = 8

-- A piece this long is masked even when it holds small letters only: no word of
-- a sentence is that long, and a shorter one may be such a word.
M.LONG_PIECE = 16

-- A whole secret shorter than a piece is masked where it stands alone, from this
-- length: a shorter one protects nothing, and would blank articles and numbers.
M.MIN_WHOLE = 4

-- How much of an answer is read: callers show a few hundred bytes of it.
M.MAX_TEXT = 4096





-- ========================================
-- ========================================
-- ======= 1/ What A Secret Is Made Of ====
-- ========================================
-- ========================================

-- The fields of a JSON key file (Google credentials) that are secret. The others
-- (client_email, project_id...) name the account a refusal is about.
local SECRET_FIELD_WORDS = { "secret", "password", "private_key", "token" }

--- Whether a field of a JSON key file holds a secret, not the address of one
--- (token_uri).
--- @param name any
--- @return boolean
local function is_secret_field(name)
	if type(name) ~= "string" or name:match("_ur[il]$") then return false end
	for _, word in ipairs(SECRET_FIELD_WORDS) do
		if name:lower():find(word, 1, true) then return true end
	end
	return false
end

--- The values a stored secret is made of: itself, or the secret fields of a JSON
--- key file, which is a secret whole when it has no such field.
--- @param secret string
--- @return table values
local function secret_values(secret)
	local decoded = secret:match("^%s*{") and require("core.text.engine.json").decode(secret) or nil
	local values = {}
	for name, value in pairs(type(decoded) == "table" and decoded or {}) do
		if type(value) == "string" and value ~= "" and is_secret_field(name) then values[#values + 1] = value end
	end
	return #values > 0 and values or { secret }
end

--- The spellings one value can come back in: raw, JSON-escaped, URL-encoded, and
--- for the lines of a PEM key also joined by a space or by nothing. The armor
--- lines of a PEM key are no secret.
--- @param value string
--- @return table spellings
local function secret_spellings(value)
	local lines = value:gsub("\r\n", "\n"):gsub("%-%-%-%-%-[^\n]-%-%-%-%-%-", "")
	lines = lines:gsub("^%s+", ""):gsub("%s+$", "")
	local spellings = { lines, (lines:gsub("%s+", " ")), (lines:gsub("%s+", "")) }
	spellings[#spellings + 1] = require("core.text.engine.json").quote(lines):sub(2, -2)
	local encoded = require("core.text.engine.utils_core").percent_encode(lines)
	spellings[#spellings + 1] = encoded
	spellings[#spellings + 1] = (encoded:gsub("%%%x%x", string.lower))
	return spellings
end





-- ===========================
-- ===========================
-- ======= 2/ Masking ========
-- ===========================
-- ===========================

--- True when the byte at `index` exists and matches the class.
--- @param text string
--- @param index number
--- @param class string Lua pattern class of one byte.
--- @return boolean
local function byte_is(text, index, class)
	return index >= 1 and text:sub(index, index):match(class) ~= nil
end

--- Whether a piece shared by the text and a secret is only an ordinary word: a
--- key named "synthetic-token" must not blank "synthetic" in a sentence. A
--- random key hardly ever holds that many small letters in a row.
--- @param piece string
--- @return boolean
local function is_plain_word(piece)
	return #piece < M.LONG_PIECE and piece:match("^%a%l+$") ~= nil
end

--- Marks every whole repetition of one spelling: anywhere, or only where it
--- stands alone when it is shorter than a piece.
--- @param text string
--- @param spelling string
--- @param mark function mark(first, last)
local function mark_whole(text, spelling, mark)
	if #spelling < M.MIN_WHOLE then return end
	local first, last = text:find(spelling, 1, true)
	while first do
		if #spelling >= M.MIN_PIECE
			or not (byte_is(text, first - 1, WORD_BYTE) or byte_is(text, last + 1, WORD_BYTE)) then
			mark(first, last)
		end
		first, last = text:find(spelling, first + 1, true)
	end
end

--- Marks the bytes of the text that repeat a secret.
--- @param text string
--- @param secrets table
--- @return table marked byte index -> true
local function mark_secrets(text, secrets)
	local size, pieces, marked = M.MIN_PIECE, {}, {}
	local function mark(first, last) for index = first, last do marked[index] = true end end
	for _, secret in ipairs(secrets) do
		for _, value in ipairs(secret_values(secret)) do
			for _, spelling in ipairs(secret_spellings(value)) do
				for at = 1, #spelling - size + 1 do pieces[spelling:sub(at, at + size - 1)] = true end
				mark_whole(text, spelling, mark)
			end
		end
	end
	local at = 1
	while at <= #text - size + 1 do
		local last = at - 1
		while pieces[text:sub(last + 1, last + size)] do last = last + 1 end
		if last >= at then
			last = last + size - 1
			if not is_plain_word(text:sub(at, last)) then mark(at, last) end
			at = last - size + 2
		end
		at = at + 1
	end
	return marked
end

--- Masks, in a sentence a service answered, every secret the request sent it:
--- each whole or shortened repetition becomes one placeholder, in every spelling
--- of secret_spellings(), and the rest of the sentence stays.
--- @param text string The service's own words, before they are shortened.
--- @param secrets table Array of the strings sent: keys, tokens, assertions, or a JSON
---   key file. An empty string is ignored.
--- @return string masked At most the first MAX_TEXT bytes, masked.
function M.mask(text, secrets)
	if type(text) ~= "string" then error("redact: text must be a string", 2) end
	if type(secrets) ~= "table" then error("redact: secrets must be a list", 2) end
	text = text:sub(1, M.MAX_TEXT)
	local marked = mark_secrets(text, secrets)
	if next(marked) == nil then return text end
	local out, index = {}, 1
	while index <= #text do
		if marked[index] then
			-- A piece can end inside a character: its last bytes go with it
			while marked[index] or byte_is(text, index, "[\128-\191]") do index = index + 1 end
			if out[#out] ~= M.PLACEHOLDER then out[#out + 1] = M.PLACEHOLDER end
		else
			out[#out + 1] = text:sub(index, index)
			index = index + 1
		end
	end
	return table.concat(out)
end

return M
