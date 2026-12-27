--- _shared/dictionary/engine/words/text.lua

--- ==============================================================================
--- MODULE: Words In Context, Texts And Numbers (Shared)
--- DESCRIPTION:
--- What the word engine needs from Lua to answer exactly as the Java engine
--- (WordEngine.java, the Android engine) and its Swift port do, on
--- Lua 5.4 (macOS) and on LuaJIT (Linux) alike:
--- 1. a text as UTF-8 characters, or as the UTF-16 code units Java counts
---    positions in (an emoji is two of them, as in a Java String);
--- 2. the order of two texts by their bytes, which is that of their code
---    points: the order of Java's String.compareTo for every letter of a word.
---    Lua 5.4 compares strings with strcoll, which depends on the locale;
---    LuaJIT and this module never do;
--- 3. 32-bit floats for where a finger fell (Java float), whole numbers that
---    round and divide as Java's int do.
--- ==============================================================================

local M = {}

local floor = math.floor
local byte = string.byte
local char = string.char




-- =====================================
-- =====================================
-- ======= 1/ Characters ===============
-- =====================================
-- =====================================

local CHAR_PATTERN = "[^\128-\191][\128-\191]*"

--- The characters of a UTF-8 text, one code point each.
--- @param text string
--- @return table
function M.chars(text)
	local out = {}
	local n = 0
	for ch in text:gmatch(CHAR_PATTERN) do
		n = n + 1
		out[n] = ch
	end
	return out
end

--- How many characters a text holds; the words hold no character outside the
--- first 65,536, so this is also Java's length().
--- @param text string
--- @return integer
function M.length(text)
	local n = 0
	for _ in text:gmatch(CHAR_PATTERN) do n = n + 1 end
	return n
end

--- What stands for a byte that starts no character, as Java's decoder reads it.
M.REPLACEMENT = 0xFFFD

--- The code point of one UTF-8 character; M.REPLACEMENT for malformed bytes.
--- @param ch string
--- @return integer
function M.code(ch)
	local a, b, c, d = byte(ch, 1, 4)
	local size = #ch
	if a < 0x80 then return size == 1 and a or M.REPLACEMENT end
	if a >= 0xC2 and a < 0xE0 and size == 2 then return (a - 0xC0) * 64 + (b - 0x80) end
	if a >= 0xE0 and a < 0xF0 and size == 3 then return ((a - 0xE0) * 64 + (b - 0x80)) * 64 + (c - 0x80) end
	if a >= 0xF0 and a < 0xF5 and size == 4 then
		return (((a - 0xF0) * 64 + (b - 0x80)) * 64 + (c - 0x80)) * 64 + (d - 0x80)
	end
	return M.REPLACEMENT
end

--- The UTF-8 text of a code point.
--- @param cp integer
--- @return string
function M.utf8(cp)
	if cp < 0x80 then return char(cp) end
	if cp < 0x800 then return char(0xC0 + floor(cp / 64), 0x80 + cp % 64) end
	if cp < 0x10000 then
		return char(0xE0 + floor(cp / 4096), 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
	end
	return char(0xF0 + floor(cp / 262144), 0x80 + floor(cp / 4096) % 64, 0x80 + floor(cp / 64) % 64,
		0x80 + cp % 64)
end

--- The UTF-16 code units of a text, as Java holds a String.
--- @param text string
--- @return table
function M.units(text)
	local out = {}
	local n = 0
	for ch in text:gmatch(CHAR_PATTERN) do
		local cp = M.code(ch)
		if cp >= 0x10000 then
			cp = cp - 0x10000
			out[n + 1] = 0xD800 + floor(cp / 1024)
			out[n + 2] = 0xDC00 + cp % 1024
			n = n + 2
		else
			n = n + 1
			out[n] = cp
		end
	end
	return out
end

--- The UTF-8 text of the code units from..to (1-based, both included).
--- @param units table
--- @param from integer
--- @param to integer
--- @return string
function M.from_units(units, from, to)
	local out = {}
	local n = 0
	local i = from
	while i <= to do
		local u = units[i]
		local nxt = units[i + 1]
		if u >= 0xD800 and u < 0xDC00 and i < to and nxt >= 0xDC00 and nxt < 0xE000 then
			n = n + 1
			out[n] = M.utf8(0x10000 + (u - 0xD800) * 1024 + (nxt - 0xDC00))
			i = i + 2
		else
			n = n + 1
			out[n] = M.utf8(u)
			i = i + 1
		end
	end
	return table.concat(out)
end




-- =====================================
-- =====================================
-- ======= 2/ Order ====================
-- =====================================
-- =====================================

--- Whether a text comes before another by its bytes.
--- @param a string
--- @param b string
--- @return boolean
function M.less(a, b)
	if a == b then return false end
	local la, lb = #a, #b
	local n = la < lb and la or lb
	for i = 1, n do
		local x, y = byte(a, i), byte(b, i)
		if x ~= y then return x < y end
	end
	return la < lb
end

--- The order of two texts by their bytes: negative, 0 or positive.
--- @param a string
--- @param b string
--- @return integer
function M.compare(a, b)
	if a == b then return 0 end
	return M.less(a, b) and -1 or 1
end




-- =====================================
-- =====================================
-- ======= 3/ Numbers ==================
-- =====================================
-- =====================================

local MAX_FLOAT_EXPONENT = 127
local MIN_FLOAT_EXPONENT = -126
local MANTISSA_BITS = 23
local HUGE = math.huge

--- The nearest 32-bit float, halves to the even one, as Java's float holds a number. Written with arithmetic alone:
--- LuaJIT has no string.pack, and the common code links no native library.
--- @param x number
--- @return number
local function fround(x)
	if x ~= x or x == 0 or x == HUGE or x == -HUGE then return x end
	local sign = 1
	if x < 0 then
		sign = -1
		x = -x
	end
	local e = floor(math.log(x) / math.log(2))
	while 2 ^ e > x do e = e - 1 end
	while 2 ^ (e + 1) <= x do e = e + 1 end
	if e < MIN_FLOAT_EXPONENT then e = MIN_FLOAT_EXPONENT end
	local quantum = 2 ^ (e - MANTISSA_BITS)
	local steps = x / quantum
	local whole = floor(steps)
	local rest = steps - whole
	if rest > 0.5 or (rest == 0.5 and whole % 2 == 1) then whole = whole + 1 end
	local y = whole * quantum
	if y >= 2 ^ (MAX_FLOAT_EXPONENT + 1) then return sign * HUGE end
	return sign * y
end

--- The nearest 32-bit float, as Java's float holds a number.
M.fround = fround

--- Java's Math.round: the nearest whole number, halves upwards.
--- @param x number
--- @return integer
function M.round(x)
	return floor(x + 0.5)
end

--- Java's int division, which drops what follows the point.
--- @param a integer
--- @param b integer
--- @return integer
function M.idiv(a, b)
	local q = a / b
	if q >= 0 then return floor(q) end
	return -floor(-q)
end

--- A sum as Java's int writes it, wrapped to 32 bits.
--- @param x integer
--- @return integer
function M.wrap32(x)
	local w = x % 4294967296
	if w >= 2147483648 then w = w - 4294967296 end
	return floor(w)
end

M.MIN_INT = -2147483648
M.MAX_INT = 2147483647

return M
