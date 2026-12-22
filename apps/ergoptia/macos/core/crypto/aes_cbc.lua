--- core/crypto/aes_cbc.lua

--- ==============================================================================
--- MODULE: AES-256-CBC (Hammerspoon)
--- DESCRIPTION:
--- FIPS 197 AES-256 in CBC mode with PKCS#7 padding, inside the Hammerspoon
--- process, for the at-rest cipher of typed text and the metrics vault. It
--- writes the bytes `openssl enc -aes-256-cbc -K … -iv …` writes, so rows
--- stored by the openssl child stay readable.
---
--- FEATURES & RATIONALE:
--- 1. The key never leaves the process. Hammerspoon's Lua has no FFI and
---    hs.hash holds digests only, and `openssl enc` takes a raw key only through
---    its -K argument, which any process of the user reads in the process table.
--- 2. No child process per value: one spawn costs more than ciphering the few
---    kilobytes of a typing row here.
--- 3. The tables are computed once, at the first use, from the field arithmetic
---    of the standard: no literal table can hide a wrong entry.
--- 4. Table lookups are not constant-time. A process able to time them already
---    runs as the user, whose Hammerspoon memory it can read.
--- 5. Padding is checked whole and reported as a refusal. The vault checks its
---    MAC before calling decrypt(), so the refusal is no padding oracle.
--- ==============================================================================

local M = {}

--- AES-256 runs 14 rounds over 60 key words.
local ROUNDS = 14
local KEY_WORDS = 60

--- What FIPS 197 derives from them: one block of 4-byte words starts the rounds
--- and one follows each, and a key has six words fewer than there are rounds.
local BLOCK_BYTES = 4 * KEY_WORDS // (ROUNDS + 1)
local KEY_HEX_LENGTH = 8 * (ROUNDS - 6)

local BASE64_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- The byte substitution, its inverse and the combined round tables; nil until
-- the first use.
local _tables = nil

-- Key schedules of the last key: every row of a pass shares one key.
local _schedule = nil





-- ===================================
-- ===================================
-- ======= 1/ Tables and keys ========
-- ===================================
-- ===================================

--- Multiplies by x in GF(2^8).
local function xtime(value)
	value = value << 1
	if value & 0x100 ~= 0 then value = value ~ 0x11b end
	return value
end

--- Multiplies two field elements.
local function multiply(a, b)
	local product = 0
	while b > 0 do
		if b & 1 ~= 0 then product = product ~ a end
		a, b = xtime(a), b >> 1
	end
	return product
end

--- Rotates a 32-bit word right by whole bytes.
local function rotate_bytes(word, count)
	local bits = count * 8
	return ((word >> bits) | (word << (32 - bits))) & 0xffffffff
end

--- Builds the substitution boxes and the four encryption and decryption tables.
local function tables()
	if _tables then return _tables end
	local sbox, inverse = {}, {}
	-- p walks the multiplicative group by the generator 3 and q by its inverse,
	-- so q is always the reciprocal of p
	local p, q = 1, 1
	repeat
		p = p ~ xtime(p)
		q = q ~ (q << 1)
		q = q ~ (q << 2)
		q = (q ~ (q << 4)) & 0xff
		if q & 0x80 ~= 0 then q = q ~ 0x09 end
		local spread = q ~ (q << 1) ~ (q << 2) ~ (q << 3) ~ (q << 4)
		sbox[p] = ((spread ~ (spread >> 8)) & 0xff) ~ 0x63
	until p == 1
	sbox[0] = 0x63
	for value = 0, 255 do inverse[sbox[value]] = value end
	local enc, dec = { {}, {}, {}, {} }, { {}, {}, {}, {} }
	for value = 0, 255 do
		local s = sbox[value]
		local word = (multiply(s, 2) << 24) | (s << 16) | (s << 8) | multiply(s, 3)
		local i = inverse[value]
		local back = (multiply(i, 14) << 24) | (multiply(i, 9) << 16) | (multiply(i, 13) << 8) | multiply(i, 11)
		for index = 1, 4 do
			enc[index][value] = rotate_bytes(word, index - 1)
			dec[index][value] = rotate_bytes(back, index - 1)
		end
	end
	_tables = { sbox = sbox, inverse = inverse, enc = enc, dec = dec }
	return _tables
end

--- Substitutes the four bytes of a word.
local function substitute(box, word)
	return (box[word >> 24] << 24) | (box[(word >> 16) & 0xff] << 16) | (box[(word >> 8) & 0xff] << 8) | box[word & 0xff]
end

--- The encryption and decryption key schedules of a key.
--- @param key_hex string 64 hex characters.
--- @return table { enc = words, dec = words }, both indexed from 0.
local function schedule(key_hex)
	if _schedule and _schedule.key_hex == key_hex then return _schedule end
	local t = tables()
	local sbox = t.sbox
	local enc = {}
	for index = 0, 7 do enc[index] = tonumber(key_hex:sub(index * 8 + 1, index * 8 + 8), 16) end
	local rcon = 1
	for index = 8, KEY_WORDS - 1 do
		local word = enc[index - 1]
		if index % 8 == 0 then
			word = substitute(sbox, rotate_bytes(word, 3)) ~ (rcon << 24)
			rcon = xtime(rcon)
		elseif index % 8 == 4 then
			word = substitute(sbox, word)
		end
		enc[index] = enc[index - 8] ~ word
	end
	-- The equivalent inverse cipher: rounds reversed, inner ones through
	-- InvMixColumns, which the decryption tables apply to a substituted byte
	local dec = {}
	local d1, d2, d3, d4 = t.dec[1], t.dec[2], t.dec[3], t.dec[4]
	for round = 0, ROUNDS do
		for column = 0, 3 do
			local word = enc[(ROUNDS - round) * 4 + column]
			if round > 0 and round < ROUNDS then
				word = d1[sbox[word >> 24]] ~ d2[sbox[(word >> 16) & 0xff]] ~ d3[sbox[(word >> 8) & 0xff]] ~ d4[sbox[word & 0xff]]
			end
			dec[round * 4 + column] = word
		end
	end
	_schedule = { key_hex = key_hex, enc = enc, dec = dec }
	return _schedule
end





-- =================================
-- =================================
-- ======= 2/ Block chaining =======
-- =================================
-- =================================

--- Encrypts whole blocks in CBC mode.
local function encrypt_blocks(key_hex, a, b, c, d, data)
	local t, k = tables(), schedule(key_hex).enc
	local t1, t2, t3, t4, sbox = t.enc[1], t.enc[2], t.enc[3], t.enc[4], t.sbox
	local pack, unpack, out = string.pack, string.unpack, {}
	for offset = 1, #data, BLOCK_BYTES do
		local w1, w2, w3, w4 = unpack(">I4I4I4I4", data, offset)
		a, b, c, d = a ~ w1 ~ k[0], b ~ w2 ~ k[1], c ~ w3 ~ k[2], d ~ w4 ~ k[3]
		for i = 4, ROUNDS * 4 - 4, 4 do
			a, b, c, d =
				t1[a >> 24] ~ t2[(b >> 16) & 0xff] ~ t3[(c >> 8) & 0xff] ~ t4[d & 0xff] ~ k[i],
				t1[b >> 24] ~ t2[(c >> 16) & 0xff] ~ t3[(d >> 8) & 0xff] ~ t4[a & 0xff] ~ k[i + 1],
				t1[c >> 24] ~ t2[(d >> 16) & 0xff] ~ t3[(a >> 8) & 0xff] ~ t4[b & 0xff] ~ k[i + 2],
				t1[d >> 24] ~ t2[(a >> 16) & 0xff] ~ t3[(b >> 8) & 0xff] ~ t4[c & 0xff] ~ k[i + 3]
		end
		a, b, c, d =
			((sbox[a >> 24] << 24) | (sbox[(b >> 16) & 0xff] << 16) | (sbox[(c >> 8) & 0xff] << 8) | sbox[d & 0xff]) ~ k[56],
			((sbox[b >> 24] << 24) | (sbox[(c >> 16) & 0xff] << 16) | (sbox[(d >> 8) & 0xff] << 8) | sbox[a & 0xff]) ~ k[57],
			((sbox[c >> 24] << 24) | (sbox[(d >> 16) & 0xff] << 16) | (sbox[(a >> 8) & 0xff] << 8) | sbox[b & 0xff]) ~ k[58],
			((sbox[d >> 24] << 24) | (sbox[(a >> 16) & 0xff] << 16) | (sbox[(b >> 8) & 0xff] << 8) | sbox[c & 0xff]) ~ k[59]
		out[#out + 1] = pack(">I4I4I4I4", a, b, c, d)
	end
	return table.concat(out)
end

--- Decrypts whole blocks in CBC mode.
local function decrypt_blocks(key_hex, p1, p2, p3, p4, data)
	local t, k = tables(), schedule(key_hex).dec
	local t1, t2, t3, t4, box = t.dec[1], t.dec[2], t.dec[3], t.dec[4], t.inverse
	local pack, unpack, out = string.pack, string.unpack, {}
	for offset = 1, #data, BLOCK_BYTES do
		local w1, w2, w3, w4 = unpack(">I4I4I4I4", data, offset)
		local a, b, c, d = w1 ~ k[0], w2 ~ k[1], w3 ~ k[2], w4 ~ k[3]
		for i = 4, ROUNDS * 4 - 4, 4 do
			a, b, c, d =
				t1[a >> 24] ~ t2[(d >> 16) & 0xff] ~ t3[(c >> 8) & 0xff] ~ t4[b & 0xff] ~ k[i],
				t1[b >> 24] ~ t2[(a >> 16) & 0xff] ~ t3[(d >> 8) & 0xff] ~ t4[c & 0xff] ~ k[i + 1],
				t1[c >> 24] ~ t2[(b >> 16) & 0xff] ~ t3[(a >> 8) & 0xff] ~ t4[d & 0xff] ~ k[i + 2],
				t1[d >> 24] ~ t2[(c >> 16) & 0xff] ~ t3[(b >> 8) & 0xff] ~ t4[a & 0xff] ~ k[i + 3]
		end
		out[#out + 1] = pack(">I4I4I4I4",
			((box[a >> 24] << 24) | (box[(d >> 16) & 0xff] << 16) | (box[(c >> 8) & 0xff] << 8) | box[b & 0xff]) ~ k[56] ~ p1,
			((box[b >> 24] << 24) | (box[(a >> 16) & 0xff] << 16) | (box[(d >> 8) & 0xff] << 8) | box[c & 0xff]) ~ k[57] ~ p2,
			((box[c >> 24] << 24) | (box[(b >> 16) & 0xff] << 16) | (box[(a >> 8) & 0xff] << 8) | box[d & 0xff]) ~ k[58] ~ p3,
			((box[d >> 24] << 24) | (box[(c >> 16) & 0xff] << 16) | (box[(b >> 8) & 0xff] << 8) | box[a & 0xff]) ~ k[59] ~ p4)
		p1, p2, p3, p4 = w1, w2, w3, w4
	end
	return table.concat(out)
end





-- =========================
-- =========================
-- ======= 3/ Base64 =======
-- =========================
-- =========================

--- Standard padded base64 of raw bytes.
--- @param raw string
--- @return string
function M.encode_base64(raw)
	local out = {}
	for offset = 1, #raw, 3 do
		local a, b, c = raw:byte(offset, offset + 2)
		local word = (a << 16) | ((b or 0) << 8) | (c or 0)
		local i, j, k, l = (word >> 18) + 1, ((word >> 12) & 63) + 1, ((word >> 6) & 63) + 1, (word & 63) + 1
		out[#out + 1] = BASE64_ALPHABET:sub(i, i) .. BASE64_ALPHABET:sub(j, j)
			.. (b and BASE64_ALPHABET:sub(k, k) or "=") .. (c and BASE64_ALPHABET:sub(l, l) or "=")
	end
	return table.concat(out)
end

local _sextets = nil

--- Raw bytes of standard padded base64, or nil when the text is not one.
--- @param text string
--- @return string|nil
function M.decode_base64(text)
	if type(text) ~= "string" or #text % 4 ~= 0 or not text:find("^[%w+/]*=?=?$") then return nil end
	if not _sextets then
		_sextets = { [61] = 0 }
		for index = 1, #BASE64_ALPHABET do _sextets[BASE64_ALPHABET:byte(index)] = index - 1 end
	end
	local out = {}
	for offset = 1, #text, 4 do
		local a, b, c, d = text:byte(offset, offset + 3)
		local word = (_sextets[a] << 18) | (_sextets[b] << 12) | (_sextets[c] << 6) | _sextets[d]
		out[#out + 1] = string.char(word >> 16, (word >> 8) & 0xff, word & 0xff)
	end
	local padding = #text:match("=*$")
	return (table.concat(out):sub(1, -1 - padding))
end





-- =============================
-- =============================
-- ======= 4/ Public API =======
-- =============================
-- =============================

--- Whether a value is exactly `length` hex characters.
local function is_hex(value, length)
	return type(value) == "string" and #value == length and value:find("^%x+$") ~= nil
end

--- The four IV words, or nil and the reason the key or the IV is refused.
local function admit(key_hex, iv_hex)
	if not is_hex(key_hex, KEY_HEX_LENGTH) then return nil, "key must be 64 hex characters" end
	if not is_hex(iv_hex, BLOCK_BYTES * 2) then return nil, "iv must be 32 hex characters" end
	local words = {}
	for index = 0, 3 do words[index + 1] = tonumber(iv_hex:sub(index * 8 + 1, index * 8 + 8), 16) end
	return words
end

--- Encrypts one value.
--- @param key_hex string 64 hex characters.
--- @param iv_hex string 32 hex characters.
--- @param plaintext string Exact bytes, NUL included.
--- @return string|nil payload Base64 ciphertext, string|nil reason
function M.encrypt(key_hex, iv_hex, plaintext)
	local iv, reason = admit(key_hex, iv_hex)
	if not iv then return nil, reason end
	if type(plaintext) ~= "string" then return nil, "plaintext must be a string" end
	local padding = BLOCK_BYTES - #plaintext % BLOCK_BYTES
	local padded = plaintext .. string.char(padding):rep(padding)
	return M.encode_base64(encrypt_blocks(key_hex, iv[1], iv[2], iv[3], iv[4], padded))
end

--- Decrypts one base64 payload.
--- @param key_hex string 64 hex characters.
--- @param iv_hex string 32 hex characters.
--- @param payload string Base64 ciphertext.
--- @return string|nil plaintext, string|nil reason
function M.decrypt(key_hex, iv_hex, payload)
	local iv, reason = admit(key_hex, iv_hex)
	if not iv then return nil, reason end
	local data = M.decode_base64(payload)
	if not data or #data == 0 or #data % BLOCK_BYTES ~= 0 then return nil, "payload is not whole base64 blocks" end
	local padded = decrypt_blocks(key_hex, iv[1], iv[2], iv[3], iv[4], data)
	local padding = padded:byte(-1)
	if padding < 1 or padding > BLOCK_BYTES or padded:sub(-padding) ~= string.char(padding):rep(padding) then
		return nil, "wrong key or damaged payload"
	end
	return (padded:sub(1, -1 - padding))
end

return M
