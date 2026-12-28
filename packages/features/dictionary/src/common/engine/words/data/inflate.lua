--- _shared/dictionary/engine/words/data/inflate.lua

--- ==============================================================================
--- MODULE: Gzip Inflate (Shared)
--- DESCRIPTION:
--- Unpacks the gzip file of a language's words (RFC 1952 around RFC 1951) in
--- the drivers' own Lua, so that no computer needs a program to do it: Linux's
--- minimal images ship no gzip, and the Windows words host has no zlib. The
--- same code runs on Lua 5.4 and LuaJIT, so it uses arithmetic, not the bit
--- operators only one of them has.
---
--- FEATURES & RATIONALE:
--- 1. The caller checked the SHA-256 of the packed bytes, so the output is
---    known; the inflater still refuses a malformed stream, a size other than
---    the one the gzip trailer gives, and an output past a bound.
--- 2. Codes up to 9 bits are found in one table look-up, the longer ones bit by
---    bit: most symbols of a text are short.
--- 3. A step the caller gives is called now and then, so a slow interpreter can
---    let typing go on between two slices.
--- ==============================================================================

local M = {}

local byte, char, concat = string.byte, string.char, table.concat
local floor = math.floor
--- Lua 5.4 and LuaJIT name the function that spreads a list differently.
local unpack_list = table.unpack or unpack

--- 2^n for the bit counts a stream reads, as integers where the interpreter has them.
local POW = { [0] = 1 }
for n = 1, 32 do POW[n] = POW[n - 1] * 2 end

--- How far back a copy may reach, and how many bytes go out at once.
local WINDOW = 32768
local CHUNK = 4096

--- How many bits the first look-up reads.
local FAST = 9
--- How many symbols are decoded between two calls of the step: a few milliseconds of Lua 5.4.
local SLICE = 4096

-- The bases and extra bits of the lengths and distances (RFC 1951, 3.2.5).
local LENGTH_BASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115,
	131, 163, 195, 227, 258 }
local LENGTH_EXTRA = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DISTANCE_BASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
	2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DISTANCE_EXTRA = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
-- The order the lengths of the code length code come in.
local CODE_LENGTH_ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local function fail(why) error("inflate: " .. why, 0) end

--- A reader of the bits of a text, least significant first.
local function reader(text, at)
	local self = { text = text, at = at, buffer = 0, count = 0 }
	return self
end

--- Fills the bit buffer with at least n bits.
local function need(r, n)
	while r.count < n do
		local b = byte(r.text, r.at)
		if not b then fail("the stream is cut short") end
		r.at = r.at + 1
		r.buffer = r.buffer + b * POW[r.count]
		r.count = r.count + 8
	end
end

--- The next n bits, as a number.
local function bits(r, n)
	if n == 0 then return 0 end
	need(r, n)
	local value = r.buffer % POW[n]
	r.buffer = floor(r.buffer / POW[n])
	r.count = r.count - n
	return value
end

--- The symbols by the length of their code, as puff.c reads a longer code bit by bit.
--- @param lengths table The code length of each symbol, all given from 0 to n - 1.
local function by_length(lengths, n)
	local counts, offsets, symbols = {}, {}, {}
	for len = 0, 15 do counts[len] = 0 end
	for s = 0, n - 1 do counts[lengths[s]] = counts[lengths[s]] + 1 end
	counts[0] = 0
	offsets[1] = 0
	for len = 1, 14 do offsets[len + 1] = offsets[len] + counts[len] end
	for s = 0, n - 1 do
		local len = lengths[s]
		if len > 0 then
			symbols[offsets[len]] = s
			offsets[len] = offsets[len] + 1
		end
	end
	return counts, symbols
end

--- The table of the first FAST bits: every value that starts with the code of
--- a short symbol, written backwards as the stream sends it, gives that symbol.
local function fast_table(lengths, n, counts)
	local fast, code, next_code = {}, 0, {}
	for len = 1, 15 do
		code = (code + counts[len - 1]) * 2
		next_code[len] = code
	end
	for s = 0, n - 1 do
		local len = lengths[s]
		if len > 0 then
			local c = next_code[len]
			next_code[len] = c + 1
			if len <= FAST then
				local reversed = 0
				for _ = 1, len do
					reversed = reversed * 2 + c % 2
					c = floor(c / 2)
				end
				for fill = reversed, POW[FAST] - 1, POW[len] do fast[fill] = s * 16 + len end
			end
		end
	end
	return fast
end

--- A Huffman code from the length of each symbol's code, an absent one being 0.
local function code_of(given, n)
	local lengths = {}
	for s = 0, n - 1 do lengths[s] = given[s] or 0 end
	local counts, symbols = by_length(lengths, n)
	return { counts = counts, symbols = symbols, fast = fast_table(lengths, n, counts) }
end

--- The next symbol of a code.
local function decode(r, h)
	if r.count < FAST then
		-- Near the end, fewer bits may remain than a look-up reads.
		while r.count < FAST and r.at <= #r.text do
			r.buffer = r.buffer + byte(r.text, r.at) * POW[r.count]
			r.at = r.at + 1
			r.count = r.count + 8
		end
	end
	local entry = h.fast[r.buffer % POW[FAST]]
	if entry then
		local len = entry % 16
		if len <= r.count then
			r.buffer = floor(r.buffer / POW[len])
			r.count = r.count - len
			return floor(entry / 16)
		end
	end
	-- A longer code, bit by bit (puff.c).
	local code, first, index = 0, 0, 0
	for len = 1, 15 do
		code = code + bits(r, 1)
		local count = h.counts[len]
		if code - count < first then return h.symbols[index + (code - first)] end
		index = index + count
		first = (first + count) * 2
		code = code * 2
	end
	fail("a code that no symbol has")
end

local FIXED_LITERALS, FIXED_DISTANCES
do
	local lengths = {}
	for s = 0, 143 do lengths[s] = 8 end
	for s = 144, 255 do lengths[s] = 9 end
	for s = 256, 279 do lengths[s] = 7 end
	for s = 280, 287 do lengths[s] = 8 end
	FIXED_LITERALS = code_of(lengths, 288)
	local distances = {}
	for s = 0, 29 do distances[s] = 5 end
	FIXED_DISTANCES = code_of(distances, 30)
end

--- The codes of a dynamic block.
local function dynamic_codes(r)
	local literals = bits(r, 5) + 257
	local distances = bits(r, 5) + 1
	local code_lengths = bits(r, 4) + 4
	if literals > 286 or distances > 30 then fail("too many codes") end
	local lengths = {}
	for i = 1, code_lengths do lengths[CODE_LENGTH_ORDER[i]] = bits(r, 3) end
	local length_code = code_of(lengths, 19)
	local all, at = {}, 0
	while at < literals + distances do
		local symbol = decode(r, length_code)
		if symbol < 16 then
			all[at] = symbol
			at = at + 1
		else
			local value, repeat_count = 0, 0
			if symbol == 16 then
				if at == 0 then fail("a repeat with nothing before it") end
				value, repeat_count = all[at - 1], 3 + bits(r, 2)
			elseif symbol == 17 then
				repeat_count = 3 + bits(r, 3)
			else
				repeat_count = 11 + bits(r, 7)
			end
			if at + repeat_count > literals + distances then fail("too many lengths") end
			for _ = 1, repeat_count do
				all[at] = value
				at = at + 1
			end
		end
	end
	local literal_lengths, distance_lengths = {}, {}
	for s = 0, literals - 1 do literal_lengths[s] = all[s] end
	for s = 0, distances - 1 do distance_lengths[s] = all[literals + s] end
	return code_of(literal_lengths, literals), code_of(distance_lengths, distances)
end

--- The output: the last WINDOW bytes, which a copy reads back, and the parts already written out.
local function output()
	return { ring = {}, n = 0, chunk = {}, filled = 0, parts = {}, sliced = 0 }
end

--- Writes the bytes waiting into a part of the output.
local function flush(out)
	if out.filled > 0 then
		out.parts[#out.parts + 1] = char(unpack_list(out.chunk, 1, out.filled))
		out.filled = 0
	end
end

--- Adds one byte to the output.
local function put(out, b)
	local n = out.n + 1
	out.n = n
	out.ring[n % WINDOW] = b
	local filled = out.filled + 1
	out.chunk[filled] = b
	out.filled = filled
	if filled == CHUNK then flush(out) end
end

--- The symbols of one compressed block, up to its end.
local function emit_block(r, out, literal_code, distance_code, most, step)
	local ring = out.ring
	while true do
		local symbol = decode(r, literal_code)
		if symbol < 256 then
			put(out, symbol)
		elseif symbol == 256 then
			break
		else
			symbol = symbol - 256
			if symbol > 29 then fail("a length that is no length") end
			local length = LENGTH_BASE[symbol] + bits(r, LENGTH_EXTRA[symbol])
			local d = decode(r, distance_code) + 1
			if d > 30 then fail("a distance that is no distance") end
			local distance = DISTANCE_BASE[d] + bits(r, DISTANCE_EXTRA[d])
			if distance > out.n then fail("a distance before the start") end
			for _ = 1, length do put(out, ring[(out.n + 1 - distance) % WINDOW]) end
		end
		if out.n > most then fail("the output is larger than " .. most .. " bytes") end
		out.sliced = out.sliced + 1
		if step and out.sliced >= SLICE then
			out.sliced = 0
			step()
		end
	end
end

--- Gives back the whole bytes the bit buffer read ahead, and drops the rest of the current byte.
local function to_byte(r)
	r.at = r.at - floor(r.count / 8)
	r.buffer, r.count = 0, 0
end

--- A stored block: its bytes as they are.
local function stored_block(r, out, most)
	to_byte(r)
	local text, at = r.text, r.at
	local b1, b2, b3, b4 = byte(text, at, at + 3)
	if not b4 then fail("a stored block is cut short") end
	local length = b1 + b2 * 256
	if length + b3 + b4 * 256 ~= 65535 then fail("a stored block whose length is not its own complement") end
	at = at + 4
	if at + length - 1 > #text then fail("a stored block is cut short") end
	if out.n + length > most then fail("the output is larger than " .. most .. " bytes") end
	for i = 0, length - 1 do put(out, byte(text, at + i)) end
	r.at = at + length
end

--- The deflate stream that starts at a position of a text.
--- @return string output, integer the position after the stream
local function inflate_at(text, at, most, step)
	local r = reader(text, at)
	local out = output()
	repeat
		local last = bits(r, 1)
		local kind = bits(r, 2)
		if kind == 0 then
			stored_block(r, out, most)
		elseif kind == 1 then
			emit_block(r, out, FIXED_LITERALS, FIXED_DISTANCES, most, step)
		elseif kind == 2 then
			local literals, distances = dynamic_codes(r)
			emit_block(r, out, literals, distances, most, step)
		else
			fail("a block of an unknown kind")
		end
	until last == 1
	flush(out)
	to_byte(r)
	return concat(out.parts), r.at
end

--- The text a gzip file holds (one member).
--- @param packed string The bytes of the file.
--- @param most integer The largest output allowed.
--- @param step function|nil Called now and then, to let typing go on.
--- @return string
function M.gunzip(packed, most, step)
	local id1, id2, method, flags = byte(packed, 1, 4)
	if id1 ~= 0x1f or id2 ~= 0x8b then fail("not a gzip file") end
	if method ~= 8 then fail("a gzip file of another method") end
	local at = 11
	-- FEXTRA, FNAME, FCOMMENT and FHCRC (RFC 1952, 2.3.1).
	if floor(flags / 4) % 2 == 1 then
		local lo, hi = byte(packed, at, at + 1)
		at = at + 2 + lo + hi * 256
	end
	for _, flag in ipairs({ 8, 16 }) do
		if floor(flags / flag) % 2 == 1 then
			local ends = packed:find("\0", at, true)
			if not ends then fail("a gzip header cut short") end
			at = ends + 1
		end
	end
	if floor(flags / 2) % 2 == 1 then at = at + 2 end
	local output, after = inflate_at(packed, at, most, step)
	local s1, s2, s3, s4 = byte(packed, after + 4, after + 7)
	if not s4 then fail("the gzip trailer is cut short") end
	if s1 + s2 * 256 + s3 * 65536 + s4 * 16777216 ~= #output % POW[32] then
		fail("the output is not the size the gzip trailer gives")
	end
	return output
end

return M
