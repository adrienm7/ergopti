var LayoutExportAssetData={"sources":{"core.lifecycle.engine.compat.utf8":`--- _shared/core/lifecycle/engine/compat/utf8.lua


--- ==============================================================================

-- LuaJIT is 5.1-based: \`unpack\` is a global there and \`table.unpack\` is absent
-- unless the build enabled 5.2 compatibility, which the one CI and the Linux
-- daemon run does not. Resolved once here rather than at each call site, and
-- table-first so a 5.4 interpreter keeps using the modern spelling.
local table_unpack = table.unpack or unpack
--- MODULE: UTF-8 Compatibility Shim (for LuaJIT)
--- DESCRIPTION:
--- Pure-Lua reimplementation of Lua 5.3's built-in \`utf8\` library for runtimes
--- that do not bundle it (notably LuaJIT 2.x). Exposes the same surface:
--- len, offset, codes, char, codepoint — matching the Lua 5.3 semantics.
---
--- Install once from the daemon entry point BEFORE any shared module require:
---   require("core.lifecycle.engine.compat.utf8").install()
---   -- now utf8.len / utf8.offset / utf8.codes / utf8.char work everywhere
---
--- FEATURES & RATIONALE:
--- 1. Pure Lua: no C extensions, no FFI — works on any Lua 5.1+ runtime.
--- 2. Correctness over speed: every function validates UTF-8 boundaries and
---    returns nil+error-pos on malformed sequences (matching Lua 5.3).
--- 3. Global install: \`install()\` sets \`utf8\` as a global so existing pcall-
---    guarded shared code (terminators, text_utils, toml_codec) needs zero changes.
--- ==============================================================================

local M = {}

-- UTF-8 codepoint byte pattern: leading byte followed by 0–3 continuation bytes.
local UTF8_CHAR = "[%z\\\\1-\\\\127\\\\194-\\\\244][\\\\128-\\\\191]*"

--- Decodes one Unicode scalar value at a byte boundary.
--- The lead/second-byte ranges reject overlong encodings, UTF-16 surrogates,
--- and values above U+10FFFF rather than merely checking continuation shape.
--- @param s string
--- @param i number
--- @return number|nil byte_count
--- @return number|nil codepoint
--- @return number|nil error_position
local function decode_at(s, i)
	local b1 = s:byte(i)
	if not b1 then return nil, nil, i end
	if b1 <= 0x7F then return 1, b1 end

	local byte_count
	local codepoint
	local b2 = s:byte(i + 1)
	if b1 >= 0xC2 and b1 <= 0xDF then
		byte_count = 2
		if not b2 or b2 < 0x80 or b2 > 0xBF then return nil, nil, i + 1 end
		codepoint = (b1 - 0xC0) * 0x40 + b2 - 0x80
	elseif b1 >= 0xE0 and b1 <= 0xEF then
		byte_count = 3
		local b2_min = (b1 == 0xE0) and 0xA0 or 0x80
		local b2_max = (b1 == 0xED) and 0x9F or 0xBF
		if not b2 or b2 < b2_min or b2 > b2_max then return nil, nil, i + 1 end
		local b3 = s:byte(i + 2)
		if not b3 or b3 < 0x80 or b3 > 0xBF then return nil, nil, i + 2 end
		codepoint = (b1 - 0xE0) * 0x1000 + (b2 - 0x80) * 0x40 + b3 - 0x80
	elseif b1 >= 0xF0 and b1 <= 0xF4 then
		byte_count = 4
		local b2_min = (b1 == 0xF0) and 0x90 or 0x80
		local b2_max = (b1 == 0xF4) and 0x8F or 0xBF
		if not b2 or b2 < b2_min or b2 > b2_max then return nil, nil, i + 1 end
		local b3 = s:byte(i + 2)
		if not b3 or b3 < 0x80 or b3 > 0xBF then return nil, nil, i + 2 end
		local b4 = s:byte(i + 3)
		if not b4 or b4 < 0x80 or b4 > 0xBF then return nil, nil, i + 3 end
		codepoint = (b1 - 0xF0) * 0x40000 + (b2 - 0x80) * 0x1000
			+ (b3 - 0x80) * 0x40 + b4 - 0x80
	else
		return nil, nil, i
	end

	return byte_count, codepoint
end

--- Returns the number of UTF-8 codepoints in s.
--- Returns nil, byte_position on malformed input (Lua 5.3 contract).
--- @param s string
--- @return number|nil
local function utf8_len(s)
	if type(s) ~= "string" then return nil, 0 end
	local n = 0
	local i = 1
	while i <= #s do
		local byte_count, _, error_position = decode_at(s, i)
		if not byte_count then return nil, error_position end
		i = i + byte_count
		n = n + 1
	end
	return n
end

--- Returns the byte position of the n-th codepoint in s (1-indexed).
--- Negative n counts from the end. Returns nil on out-of-range or malformed input.
--- @param s string
--- @param n number 1-based codepoint index (negative = from end).
--- @return number|nil
local function utf8_offset(s, n)
	if type(s) ~= "string" then return nil end
	if type(n) ~= "number" then return nil end
	if n == 0 then return nil end

	if n > 0 then
		local count = 0
		local i = 1
		while i <= #s do
			local byte_count = decode_at(s, i)
			if not byte_count then return nil end
			count = count + 1
			if count == n then return i end
			i = i + byte_count
		end
		return nil  -- n beyond end
	else
		-- Negative offset: count from the end
		local total = utf8_len(s)
		if not total then return nil end
		local target = total + n + 1
		if target <= 0 then return nil end
		return utf8_offset(s, target)
	end
end

--- Iterator: for p, c in utf8_codes(s) do … end
--- Yields (byte_position, codepoint_value) for each codepoint in s.
--- @param s string
--- @return function iterator
local function utf8_codes(s)
	if type(s) ~= "string" then return function() end end
	local i = 1
	return function()
		if i > #s then return nil end
		local byte_count, codepoint = decode_at(s, i)
		if not byte_count then return nil end
		local pos = i
		i = i + byte_count
		return pos, codepoint
	end
end

--- Encodes one or more codepoint integers into a UTF-8 string.
--- @param ... number Codepoint values.
--- @return string
local function utf8_char(...)
	local args = {...}
	local buf = {}
	for _, cp in ipairs(args) do
		if type(cp) ~= "number" or cp < 0 then
			error("bad argument #1 to 'char' (number expected, got " .. type(cp) .. ")")
		end
		-- LuaJIT has no native \`//\` floor-division operator (that's Lua 5.3+),
		-- so integer division is spelled out via math.floor() for portability.
		if cp < 0x80 then
			buf[#buf + 1] = string.char(cp)
		elseif cp < 0x800 then
			buf[#buf + 1] = string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
		elseif cp < 0x10000 then
			buf[#buf + 1] = string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
		elseif cp < 0x110000 then
			buf[#buf + 1] = string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
				0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
		else
			error("bad argument #1 to 'char' (value out of range)")
		end
	end
	return table.concat(buf)
end

--- Returns the codepoint values of the characters at positions i..j in s.
--- @param s string
--- @param i number Start position (default 1).
--- @param j number End position (default i).
--- @return ... number Codepoint values.
local function utf8_codepoint(s, i, j)
	if type(s) ~= "string" then return end
	i = i or 1
	j = j or i
	local results = {}
	local pos = 1
	local cp_idx = 0
	local iter = utf8_codes(s)
	while true do
		local p, cp = iter()
		if not p then break end
		cp_idx = cp_idx + 1
		if cp_idx >= i and cp_idx <= j then
			results[#results + 1] = cp
		end
		if cp_idx >= j then break end
	end
	return table_unpack(results)
end

--- Installs the shim as the global \`utf8\` table. Safe to call multiple times
--- (subsequent calls are no-ops). Must be called BEFORE any shared module that
--- uses utf8 is required.
function M.install()
	if utf8 and utf8.codes and utf8.char and utf8.offset and utf8.len then
		-- Native utf8 already present (Lua 5.3+) — don't overwrite.
		return false
	end
	_G.utf8 = {
		len       = utf8_len,
		offset    = utf8_offset,
		codes     = utf8_codes,
		char      = utf8_char,
		codepoint = utf8_codepoint,
	}
	return true
end

-- Export the functions so they can be used without installing globally
-- (useful in test contexts).
M.len       = utf8_len
M.offset    = utf8_offset
M.codes     = utf8_codes
M.char      = utf8_char
M.codepoint = utf8_codepoint

return M
`,"core.text.engine.json":`--- _shared/core/text/engine/json.lua
---
--- Minimal pure-Lua JSON encoder/decoder shared across all Lua drivers.
--- No external dependencies — runs on Lua 5.1+, LuaJIT 2.x, and Lua 5.4.
---
--- Used by: Linux E2E harness (corpus vectors), Linux locale module
--- (fallback decoder), macOS locale module (fallback decoder), and any
--- future driver that needs to read _shared JSON data without an OS JSON lib.

-- Resolved here rather than assumed to be a global. LuaJIT has no utf8 table, and
-- a shared module cannot depend on its caller having installed the compat shim —
-- it does not know its callers. The decoder used to guard with \`utf8 and … or
-- string.char(code)\`, which looks safe and is not: string.char refuses anything
-- above 255 and truncates 128-255 to one byte, so every \\uXXXX escape outside
-- ASCII decoded to the wrong character on the one interpreter this driver runs.
local utf8_lib = (type(utf8) == "table" and utf8.char) and utf8 or require("core.lifecycle.engine.compat.utf8")
local strict_utf8 = require("core.lifecycle.engine.compat.utf8")

local M = {}

-- Explicit lossless values stay distinguishable without changing legacy tables.
local ARRAY_VALUES = setmetatable({}, { __mode = "k" })
local LOSSLESS_NULL = setmetatable({}, {
	__newindex = function() error("JSON null is immutable", 2) end,
	__metatable = false,
})

local function array_length(value)
	if type(value) ~= "table" or value == LOSSLESS_NULL then return nil end
	local count = 0
	for index in pairs(value) do
		if type(index) ~= "number" or index < 1 or index % 1 ~= 0 then return nil end
		count = count + 1
	end
	for index = 1, count do if rawget(value, index) == nil then return nil end end
	return count
end

--- Reports whether a value retains an explicit JSON array identity.
--- @param value any
--- @return boolean
function M.is_array(value) return type(value) == "table" and ARRAY_VALUES[value] == true end

--- Reports whether a value is the explicit lossless JSON null token.
--- @param value any
--- @return boolean
function M.is_null(value) return value == LOSSLESS_NULL end

--- Copies dense values into an explicit JSON array, including an empty array.
--- @param values table Dense values to copy.
--- @return table array Detached outer array; child values retain their identities.
function M.array(values)
	local count = assert(array_length(values), "JSON arrays require dense numeric values")
	local array = {}
	for index = 1, count do array[index] = values[index] end
	ARRAY_VALUES[array] = true
	return array
end

-- What a lone UTF-16 surrogate decodes to: it names no character, and emitting
-- it as-is would produce bytes no UTF-8 reader accepts.
local REPLACEMENT_CHARACTER = 0xFFFD

-- The short escapes JSON defines; every other control character is \\u00XX.
local CONTROL_ESCAPES = { ["\\b"] = "\\\\b", ["\\f"] = "\\\\f", ["\\n"] = "\\\\n", ["\\r"] = "\\\\r", ["\\t"] = "\\\\t" }

--- Quotes a string as JSON, escaping every character JSON forbids raw.
--- @param value string
--- @return string
function M.quote(value)
	local escaped = value:gsub("\\\\", "\\\\\\\\"):gsub('"', '\\\\"'):gsub("[%z\\1-\\31\\127]", function(ch)
		return CONTROL_ESCAPES[ch] or string.format("\\\\u%04x", ch:byte())
	end)
	return '"' .. escaped .. '"'
end

-- ============================================================================
-- 1. JSON decoder (recursive descent)
-- ============================================================================

--- Decodes a JSON string into a Lua value.
--- Handles objects, arrays, strings, numbers, booleans, and null.
--- @param raw string JSON string.
--- @return any|nil Decoded Lua value, or nil on parse failure.
local function decode(raw, lossless, source_members)
	if type(raw) ~= "string" or raw == "" then return nil end
	local pos = 1
	local length = #raw

	-- Whitespace and string bodies are skipped with string.find, which runs in C:
	-- the byte-at-a-time loops they replace dominated decoding the locale
	-- catalogues (about 230 KB each) on both drivers.
	local function skip_ws()
		if pos > length then return nil end
		local at = raw:find("[^ \\t\\r\\n]", pos)
		if not at then
			pos = length + 1
			return nil
		end
		pos = at
		return raw:sub(at, at)
	end

	local NULL = lossless and LOSSLESS_NULL or {}

	local parse_value  -- forward decl

	local function parse_string()
		if raw:sub(pos, pos) ~= '"' then return nil end
		pos = pos + 1
		local res = {}
		while pos <= length do
			-- Copy the plain run up to the next quote or backslash in one piece.
			local stop = raw:find('["\\\\]', pos)
			if not stop then
				pos = length + 1
				return nil
			end
			if stop > pos then
				local run = raw:sub(pos, stop - 1)
				-- Lossless mode refuses raw control characters inside a string.
				if lossless and (run:find("[\\1-\\31]") or run:find("\\0", 1, true)
					or (run:find("[\\128-\\255]") and not strict_utf8.len(run))) then return nil end
				res[#res + 1] = run
			end
			local ch = raw:sub(stop, stop)
			pos = stop + 1
			if ch == '"' then return table.concat(res) end
			if ch == "\\\\" then
				local esc = raw:sub(pos, pos)
				pos = pos + 1
				if     esc == '"'  then res[#res + 1] = '"'
				elseif esc == "\\\\" then res[#res + 1] = "\\\\"
				elseif esc == "/"  then res[#res + 1] = "/"
				elseif esc == "b"  then res[#res + 1] = "\\b"
				elseif esc == "f"  then res[#res + 1] = "\\f"
				elseif esc == "n"  then res[#res + 1] = "\\n"
				elseif esc == "r"  then res[#res + 1] = "\\r"
				elseif esc == "t"  then res[#res + 1] = "\\t"
				elseif esc == "u" then
					local hex = raw:sub(pos, pos + 3)
					if lossless and not hex:match("^%x%x%x%x$") then return nil end
					local code = tonumber(hex, 16)
					if not code then return nil end
					pos = pos + 4
					-- A character above the Basic Multilingual Plane arrives as a
					-- surrogate pair; each half alone is not a character.
					if code >= 0xD800 and code <= 0xDBFF then
						local low = raw:sub(pos, pos + 1) == "\\\\u" and tonumber(raw:sub(pos + 2, pos + 5), 16)
						if low and low >= 0xDC00 and low <= 0xDFFF then
							pos = pos + 6
							code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
						else
							if lossless then return nil end
							code = REPLACEMENT_CHARACTER
						end
					elseif code >= 0xDC00 and code <= 0xDFFF then
						if lossless then return nil end
						code = REPLACEMENT_CHARACTER
					end
					res[#res + 1] = utf8_lib.char(code)
				else
					if lossless then return nil end
					res[#res + 1] = esc
				end
			end
		end
		return nil
	end

	parse_value = function(is_root)
		local c = skip_ws()
		if not c then return nil end

		if c == "{" then
			local recording = source_members and is_root
			if recording then source_members.open = pos end
			pos = pos + 1
			local obj = {}
			local member_first = pos
			if skip_ws() == "}" then
				if recording then source_members.close = pos end
				pos = pos + 1
				return obj
			end
			while true do
				if skip_ws() ~= '"' then return nil end
				local key = parse_string()
				if type(key) ~= "string" then return nil end
				if skip_ws() ~= ":" then return nil end
				pos = pos + 1
				if recording then skip_ws() end
				local value_first = recording and pos
				local val = parse_value()
				local value_last = recording and pos - 1
				if val == nil then return nil end
				if lossless and obj[key] ~= nil then return nil end
				-- A null member is absent (lossless keeps its token). The old
				-- \`(val == NULL) and nil or val\` always gave val: every null
				-- decoded to one shared empty table.
				if lossless or val ~= NULL then obj[key] = val end
				local sep = skip_ws()
				if recording then
					source_members[#source_members + 1] = {
						key = key, first = member_first, last = pos - 1,
						value_first = value_first, value_last = value_last,
					}
				end
				if sep == "}" then
					if recording then source_members.close = pos end
					pos = pos + 1
					return obj
				end
				if sep ~= "," then return nil end
				pos = pos + 1
				member_first = pos
			end
		end

		if c == "[" then
			pos = pos + 1
			local arr = {}
			if lossless then ARRAY_VALUES[arr] = true end
			if skip_ws() == "]" then pos = pos + 1; return arr end
			-- Positions are kept: a null element leaves a hole (lossless keeps its
			-- token), so the elements after it keep their indexes.
			local count = 0
			while true do
				local val = parse_value()
				if val == nil then return nil end
				count = count + 1
				if lossless or val ~= NULL then arr[count] = val end
				local sep = skip_ws()
				if sep == "]" then pos = pos + 1; return arr end
				if sep ~= "," then return nil end
				pos = pos + 1
			end
		end

		if c == '"' then return parse_string() end

		if c == "t" and raw:sub(pos, pos + 3) == "true"  then pos = pos + 4; return true end
		if c == "f" and raw:sub(pos, pos + 4) == "false" then pos = pos + 5; return false end
		if c == "n" and raw:sub(pos, pos + 3) == "null"  then pos = pos + 4; return NULL end

		local s, e = raw:find("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
		if s == pos then
			pos = e + 1
			local token = raw:sub(s, e)
			local number = tonumber(token)
			if lossless then
				local mantissa, exponent = token:match("^(.-)[eE](.*)$")
				if exponent and not exponent:match("^[+-]?%d+$") then return nil end
				mantissa = mantissa or token
				if not (mantissa:match("^%-?0$") or mantissa:match("^%-?[1-9]%d*$")
					or mantissa:match("^%-?0%.%d+$") or mantissa:match("^%-?[1-9]%d*%.%d+$")) then return nil end
				if not number or number == math.huge or number == -math.huge then return nil end
			end
			return number
		end

		return nil
	end

	local ok, result = pcall(parse_value, true)
	if not ok then return nil end
	if result == nil or skip_ws() ~= nil then return nil end
	-- A null root decodes to nil, as a failure does; lossless keeps its token.
	if result == NULL and not lossless then return nil end
	return result
end

--- Decodes JSON into plain tables. A null object member is absent, a null
--- array element leaves a hole at its position (# is then unreliable: read such
--- arrays by index or with decode_lossless), and a null root gives nil, as a
--- failure does. A rule that depends on a null being present (an explicit
--- "error": null) reads decode_lossless instead; AutoHotkey's JsonParse keeps
--- its JSON_NULL sentinel there, so the three readers agree on presence.
--- @param raw string
--- @return any|nil Decoded value, or nil on failure.
function M.decode(raw) return decode(raw, false) end

--- Decodes explicit JSON identities without altering the default decoder.
--- Rejects malformed or ambiguous values instead of normalizing their content.
--- @param raw string
--- @return any|nil Tagged arrays/null and ordinary objects, or nil on failure.
function M.decode_lossless(raw) return decode(raw, true) end

-- Document key -> { raw = text, root = its M.decode root }
local shared_roots = {}

--- Decodes a document several owners read once while its text is unchanged: the
--- root is shared while the text a caller just read is exactly the text it was
--- decoded from, and an edited text is decoded again (AutoHotkey's
--- JsonParseShared). The Linux driver decoded the 29 KB API catalogue three
--- times at boot for two owners. The root is read-only for every caller.
--- @param key string Identity of the document, its path.
--- @param raw string The document's text, as the caller read it.
--- @return any|nil Decoded value, as M.decode returns it.
function M.decode_shared(key, raw)
	local known = shared_roots[key]
	if known and known.raw == raw then return known.root end
	local root = M.decode(raw)
	shared_roots[key] = { raw = raw, root = root }
	return root
end

-- ============================================================================
-- 2. JSON encoder
-- ============================================================================

--- Encodes a Lua value to a minimal JSON string.
--- Handles nil, boolean, number, string, and table.
--- @param val any Lua value.
--- @return string|nil JSON string, or nil on unsupported type.
function M.encode(val)
	if val == nil or val == LOSSLESS_NULL then return "null" end
	local t = type(val)
	if t == "boolean" then return val and "true" or "false" end
	if t == "number" then
		if val ~= val then return "null" end
		if val == math.huge or val == -math.huge then return "null" end
		-- Integral values keep their integer text; every other value is the
		-- shortest round-trip text (%.17g wrote 0.35 as 0.34999999999999998).
		if val == 0 then return 1 / val < 0 and "-0" or "0" end
		if val == math.floor(val) and math.abs(val) < 1e15 then return string.format("%d", val) end
		return (require("core.text.engine.number_policy").shortest(val))
	end
	if t == "string" then return M.quote(val) end
	if t == "table" then
		if ARRAY_VALUES[val] then
			local count = array_length(val)
			if not count then return nil end
			local parts = {}
			for index = 1, count do
				local encoded = M.encode(val[index])
				if encoded == nil then return nil end
				parts[index] = encoded
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local is_array = true
		local max_idx = 0
		for k in pairs(val) do
			if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then is_array = false; break end
			if k > max_idx then max_idx = k end
		end
		if is_array and max_idx > 0 then
			local parts = {}
			for i = 1, max_idx do
				parts[i] = M.encode(val[i])
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local parts = {}
		for k, v in pairs(val) do
			if type(k) == "string" then
				parts[#parts + 1] = M.encode(k) .. ":" .. M.encode(v)
			end
		end
		table.sort(parts)
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return nil
end

-- ============================================================================
-- 3. Source-bound root object edits
-- ============================================================================

-- Source authority stays private to this codec instance. Returned decoded values
-- never alias these spans; modifying a model cannot authorize a different source.
local ROOT_SOURCES = setmetatable({}, { __mode = "k" })
local SOURCE_RECEIPT_META = {
	__newindex = function() error("JSON source receipts are immutable", 2) end,
	__metatable = false,
}

--- Decodes a strict root object and retains its exact member spans privately.
--- Uses the same lossless parser, including decoded-key duplicate rejection.
--- The opaque receipt proves this source parsed; it is NOT a file-liveness,
--- ownership, generation, backup, or publication receipt. Callers must admit the
--- actual current file and native owner independently before publishing edits.
--- @param raw string Exact JSON source.
--- @return table|nil model Lossless decoded object; numbers keep legacy Lua types.
--- @return table|string receipt Opaque source receipt, or a bounded diagnostic.
local function decode_root_object_source(raw)
	local members = {}
	local model = decode(raw, true, members)
	if model == nil or not members.open or not members.close then
		return nil, "JSON source requires a strict root object"
	end
	local receipt = setmetatable({}, SOURCE_RECEIPT_META)
	ROOT_SOURCES[receipt] = { raw = raw, members = members }
	return model, receipt
end

function M.decode_root_object_source(raw) return decode_root_object_source(raw) end

-- Strict edit values use existing JSON identities without changing the legacy
-- encoder's permissive behavior. Reject values it otherwise drops/normalizes.
local function edit_kind(value)
	if rawequal(value, LOSSLESS_NULL) then return "null" end
	local kind = type(value)
	if kind ~= "table" then return kind end
	if getmetatable(value) ~= nil then return nil end
	local count = array_length(value)
	if ARRAY_VALUES[value] then return count and "array" or nil end
	if count and count > 0 then return "array" end
	for key in pairs(value) do if type(key) ~= "string" then return nil end end
	return "object"
end

local function valid_edit_value(value, visiting)
	local kind = edit_kind(value)
	if kind == "null" or kind == "string" or kind == "boolean" then return true end
	if kind == "number" then return value == value and value ~= math.huge and value ~= -math.huge end
	if kind ~= "array" and kind ~= "object" then return false end
	if visiting[value] then return false end
	visiting[value] = true
	for _, child in pairs(value) do
		if not valid_edit_value(child, visiting) then visiting[value] = nil; return false end
	end
	visiting[value] = nil
	return true
end

local function same_edit_value(left, right)
	local kind = edit_kind(left)
	if kind ~= edit_kind(right) then return false end
	if kind ~= "array" and kind ~= "object" then
		if kind == "number" and left == 0 and right == 0 then return 1 / left == 1 / right end
		return left == right
	end
	for key, value in pairs(left) do
		local other = rawget(right, key)
		if other == nil or not same_edit_value(value, other) then return false end
	end
	for key in pairs(right) do if rawget(left, key) == nil then return false end end
	return true
end

local function prepare_edit_cells(updates)
	if type(updates) ~= "table" or getmetatable(updates) ~= nil or ARRAY_VALUES[updates] then return nil end
	local prepared = {}
	for key, cell in pairs(updates) do
		if type(key) ~= "string" or type(cell) ~= "table" or getmetatable(cell) ~= nil
			or ARRAY_VALUES[cell] or type(rawget(cell, "present")) ~= "boolean" then return nil end
		for field in pairs(cell) do if field ~= "present" and field ~= "value" then return nil end end
		local value = rawget(cell, "value")
		if not cell.present then
			if value ~= nil then return nil end
			prepared[key] = { present = false }
		else
			if not valid_edit_value(value, {}) then return nil end
			local ok, encoded = pcall(M.encode, value)
			if not ok or type(encoded) ~= "string" then return nil end
			local reparsed = decode(encoded, true)
			if reparsed == nil or not same_edit_value(value, reparsed) then return nil end
			-- Keep the independent reparsed copy, never caller-owned mutable values.
			prepared[key] = { present = true, value = reparsed, encoded = encoded }
		end
	end
	return prepared
end

--- Splices explicitly owned root members while retaining every unowned byte.
--- Updates are a string-keyed map of {present=true,value=...} or {present=false}.
--- Use the lossless null token for JSON null; nil is never an implicit deletion.
--- Existing member keys/trivia/order survive replacement; new keys append in
--- decoded-key order. Deletion removes that member's trivia and one delimiter.
--- The candidate is strictly reparsed and checked against all requested cells.
--- Receipts are codec-instance-local and reusable; no native IO occurs here.
--- @param receipt table Authentic receipt from decode_root_object_source.
--- @param updates table Explicit owned root-member edits.
--- @return string|nil source Candidate JSON source, or nil on refusal.
--- @return table|string model Reparsed model, or a bounded diagnostic.
--- @return table|nil receipt Fresh candidate source receipt on success.
function M.splice_root_object_source(receipt, updates)
	local source = type(receipt) == "table" and ROOT_SOURCES[receipt]
	if not source or next(receipt) ~= nil then return nil, "Invalid JSON source receipt" end
	local admitted, edits = pcall(prepare_edit_cells, updates)
	if not admitted or not edits then return nil, "Invalid JSON source update cells" end
	local raw, members = source.raw, source.members
	local parts, seen = {}, {}
	for _, member in ipairs(members) do
		local cell = edits[member.key]
		seen[member.key] = true
		if cell == nil then
			parts[#parts + 1] = raw:sub(member.first, member.last)
		elseif cell.present then
			parts[#parts + 1] = raw:sub(member.first, member.value_first - 1)
				.. cell.encoded .. raw:sub(member.value_last + 1, member.last)
		end
	end
	local appended = {}
	for key, cell in pairs(edits) do if not seen[key] and cell.present then appended[#appended + 1] = key end end
	table.sort(appended)
	for _, key in ipairs(appended) do
		local quoted, key_source = pcall(M.quote, key)
		if not quoted or type(key_source) ~= "string" then return nil, "JSON source key encoding failed" end
		parts[#parts + 1] = key_source .. ":" .. edits[key].encoded
	end
	local inner = table.concat(parts, ",")
	if #members == 0 then inner = raw:sub(members.open + 1, members.close - 1) .. inner end
	local candidate = raw:sub(1, members.open) .. inner .. raw:sub(members.close)
	local model, candidate_receipt = decode_root_object_source(candidate)
	if not model then return nil, "JSON source candidate failed strict reparse" end
	local original = decode(raw, true)
	for key, value in pairs(original) do
		local cell = edits[key]
		if cell == nil and not same_edit_value(value, rawget(model, key)) then
			return nil, "JSON source candidate changed an unowned member"
		end
	end
	for key, cell in pairs(edits) do
		local value = rawget(model, key)
		if (cell.present and (value == nil or not same_edit_value(cell.value, value)))
			or (not cell.present and value ~= nil) then return nil, "JSON source candidate disagrees with update cells" end
	end
	for key in pairs(model) do
		if rawget(original, key) == nil and not (edits[key] and edits[key].present) then
			return nil, "JSON source candidate introduced an unowned member"
		end
	end
	return candidate, model, candidate_receipt
end

return M
`,"core.text.engine.table_util":`--- _shared/core/text/engine/table_util.lua

--- ==============================================================================
--- MODULE: Table Utilities
--- DESCRIPTION:
--- The one owner of the generic table helpers the Lua drivers used to define
--- inline: shallow and deep copies, sorted key lists, entry counts and
--- structural comparisons.
---
--- FEATURES & RATIONALE:
--- 1. Same results as the inline copies they replace: a copy walks pairs(),
---    drops the metatable and keeps every key as it was unless the caller asks
---    for the keys to be copied too.
--- 2. Fail fast: a helper given something other than a table raises at the
---    caller, as the inline loops did when pairs() met a nil. A cyclic table
---    is refused by name instead of overflowing the stack.
--- 3. Pure: no driver, file system or host dependency, so every boot stage
---    can load it once the shared Lua root is on package.path.
--- 4. tools/test/test-shared-lua-helpers-single-use.cjs fails when a driver
---    or shared module defines one of these helpers inline again.
--- ==============================================================================

local M = {}

--- Raises at the caller of a helper when its argument is not a table.
--- @param value any Candidate argument.
--- @param helper string Helper name, for the message.
local function require_table(value, helper)
	if type(value) ~= "table" then
		error(string.format("table_util.%s expects a table, got %s", helper, type(value)), 3)
	end
end

--- Copies one level: the copy holds the same keys and values.
--- @param source table Table to copy.
--- @return table copy New table without the source's metatable.
function M.shallow_copy(source)
	require_table(source, "shallow_copy")
	local copy = {}
	for key, value in pairs(source) do copy[key] = value end
	return copy
end

--- Copies a value recursively.
--- @param value any Value to copy.
--- @param copy_keys boolean Whether table keys are copied as well as values.
--- @param visiting table Tables on the current path, to refuse a cycle.
--- @return any copy
local function deep_copy(value, copy_keys, visiting)
	if type(value) ~= "table" then return value end
	if visiting[value] then error("table_util: deep copy of a cyclic table", 0) end
	visiting[value] = true
	local copy = {}
	for key, child in pairs(value) do
		if copy_keys then key = deep_copy(key, copy_keys, visiting) end
		copy[key] = deep_copy(child, copy_keys, visiting)
	end
	visiting[value] = nil
	return copy
end

--- Copies every nested table value; keys stay the same objects, so a table
--- used as a key keeps its identity. A table reached twice without a cycle
--- is copied twice. Any other value is returned unchanged.
--- @param value any Value to copy.
--- @return any copy
function M.deep_copy(value)
	if type(value) ~= "table" then return value end
	return deep_copy(value, false, {})
end

--- Copies every nested table, keys included. Any other value is returned
--- unchanged.
--- @param value any Value to copy.
--- @return any copy
function M.deep_copy_with_keys(value)
	if type(value) ~= "table" then return value end
	return deep_copy(value, true, {})
end

--- Orders two keys by their tostring() text, so a table mixing number and
--- string keys sorts without raising. Pass it to sorted_keys.
--- @param left any
--- @param right any
--- @return boolean
function M.by_text(left, right) return tostring(left) < tostring(right) end

--- Lists a table's keys in order: Lua's own < order, as table.sort(keys)
--- gives (numbers numerically, strings bytewise, mixed types raise), unless
--- the caller passes a comparison such as M.by_text.
--- @param source table Table whose keys are listed.
--- @param compare function|nil table.sort comparison of two keys.
--- @return table keys Array of the keys, sorted.
function M.sorted_keys(source, compare)
	require_table(source, "sorted_keys")
	if compare ~= nil and type(compare) ~= "function" then
		error("table_util.sorted_keys expects a comparison function, got " .. type(compare), 2)
	end
	local keys = {}
	for key in pairs(source) do keys[#keys + 1] = key end
	table.sort(keys, compare)
	return keys
end

--- Counts every entry, array and hash parts alike.
--- @param source table Table to count.
--- @return integer count
function M.count(source)
	require_table(source, "count")
	local count = 0
	for _ in pairs(source) do count = count + 1 end
	return count
end

--- Counts the values a predicate accepts, array and hash parts alike.
--- @param source table Table to count in.
--- @param accepts function accepts(value, key) -> truthy for a counted entry.
--- @return integer count
function M.count_where(source, accepts)
	require_table(source, "count_where")
	if type(accepts) ~= "function" then
		error("table_util.count_where expects a predicate function, got " .. type(accepts), 2)
	end
	local count = 0
	for key, value in pairs(source) do if accepts(value, key) then count = count + 1 end end
	return count
end

--- Compares two values structurally: equal scalars, or tables holding equal
--- values under the same keys at every depth. Metatables are not compared.
--- @param left any
--- @param right any
--- @return boolean
function M.deep_equal(left, right)
	if type(left) ~= type(right) then return false end
	if type(left) ~= "table" then return left == right end
	for key, value in pairs(left) do if not M.deep_equal(value, right[key]) then return false end end
	for key in pairs(right) do if left[key] == nil then return false end end
	return true
end

--- Compares two tables one level deep: the same keys holding the same values.
--- Anything other than two tables is unequal.
--- @param left any
--- @param right any
--- @return boolean
function M.shallow_equal(left, right)
	if type(left) ~= "table" or type(right) ~= "table" then return false end
	for key, value in pairs(left) do if right[key] ~= value then return false end end
	for key, value in pairs(right) do if left[key] ~= value then return false end end
	return true
end

return M
`,"layouts.engine.composer.keylayout":`--- _shared/layouts/engine/composer/keylayout.lua

--- ==============================================================================
--- MODULE: Keylayout Parser (Shared)
--- DESCRIPTION:
--- Reads the text of a macOS .keylayout into the CANONICAL parsed form every
--- driver and tool agrees on, so the XKB converter, the macOS and Linux managers
--- and the web composer stop owning one reader each.
---
--- The canonical form (schema 1) is plain data, ordered wherever the file's
--- order matters, and carries only what a conversion reads. Absent fields are
--- omitted, never null:
---
---   {
---     schema = 1,
---     name = "keyboard name",
---     map_set = "id of the default keyMapSet",
---     default_index = 0,                    -- keyMap used when no select matches
---     selects = {                           -- the default layout's modifierMap
---       { index = 1, modifiers = {          -- first match wins
---           { required = {"shift"}, optional = {"caps"} } } },   -- sorted tokens
---     },
---     key_map_sets = {
---       { id = "set", key_maps = {
---           { index = 0, base = { set = "set", index = 0 },     -- baseMapSet chain
---             keys = { { code = 0, output = "a" },              -- first <key> of a code wins
---                      { code = 1, action = "a_acute" } } } } },
---     },
---     actions = { { id = "a_acute", whens = {
---         { state = "none", output = "a", next = "s1" } } } },  -- state defaults to "none"
---     terminators = { { state = "s1", output = "^" } },
---   }
---
--- Modifier tokens are folded onto shift, option, control, command and caps
--- (left/right/any variants are not told apart). Duplicate elements keep the
--- first one, except a repeated baseIndex and a repeated modifierMap id, which
--- the later definition replaces, as the reader this schema was derived from
--- (keylayout_to_xkb.py) behaves. packages/layout/generator/src/linux/xkb_generation reads this
--- same form (Keylayout.from_canonical) and the AutoHotkey parser and the web
--- composer replay the corpus in _shared/tests/corpus/keylayout.
---
--- FEATURES & RATIONALE:
--- 1. PURE Lua: no driver imports, no io. The caller reads the file.
--- 2. Fail fast: a missing default layout, an undefined keyMapSet or modifierMap,
---    or an unknown modifier token is an error, never a silent default.
--- 3. Works on LuaJIT and Lua 5.4: entity decoding writes UTF-8 itself.
--- ==============================================================================

local M = {}

M.SCHEMA = 1

-- modifierMap tokens (Apple TN2056) folded onto the five modifiers a conversion
-- distinguishes.
local MODIFIER_TOKENS = {
	shift = "shift", rightShift = "shift", anyShift = "shift",
	option = "option", rightOption = "option", anyOption = "option",
	control = "control", rightControl = "control", anyControl = "control",
	command = "command",
	caps = "caps",
}

local NAMED_ENTITIES = { lt = "<", gt = ">", amp = "&", quot = '"', apos = "'" }





-- ====================================
-- ====================================
-- ======= 1/ Text Helpers ============
-- ====================================
-- ====================================

--- Keeps hexadecimal integer text from wrapping through Lua 5.4's signed domain.
--- Decimal and floating-point syntax retain the reader's existing number grammar.
local function exact_number(value)
	if type(value) == "string" then
		local sign, digits = value:match("^%s*([+-]?)0[xX]([%da-fA-F]+)%s*$")
		if digits then
			digits = digits:gsub("^0+", ""):upper()
			if digits == "" then digits = "0" end
			local limit = sign == "-" and "8000000000000000" or "7FFFFFFFFFFFFFFF"
			if #digits > #limit or (#digits == #limit and digits > limit) then return nil end
		end
	end
	return tonumber(value)
end

--- Validates before conversion so an oversized hexadecimal entity cannot alias.
local function entity_scalar(digits, base)
	local significant = digits:gsub("^0+", ""):upper()
	if significant == "" then significant = "0" end
	local limit = base == 16 and "10FFFF" or "1114111"
	if #significant > #limit or (#significant == #limit and significant > limit) then
		error("numeric character reference is outside the supported Unicode scalar domain", 0)
	end
	local cp = tonumber(significant, base)
	if cp >= 0xD800 and cp <= 0xDFFF then
		error("numeric character reference is outside the supported Unicode scalar domain", 0)
	end
	return cp
end

--- Encodes one code point as UTF-8.
--- @param cp number
--- @return string
local function utf8_char(cp)
	if cp < 0x80 then return string.char(cp) end
	if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
	if cp < 0x10000 then
		return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
	end
	return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
		0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

--- Decodes the XML character references a .keylayout attribute can hold.
--- @param value string
--- @return string
local function decode_entities(value)
	return (value:gsub("&(#?x?[%w]+);", function(token)
		if token:sub(1, 2) == "#x" and token:sub(3):match("^%x+$") then return utf8_char(entity_scalar(token:sub(3), 16)) end
		if token:sub(1, 1) == "#" and token:sub(2):match("^%d+$") then return utf8_char(entity_scalar(token:sub(2), 10)) end
		return NAMED_ENTITIES[token]
	end))
end

--- Removes every \`<!-- ... -->\` comment; an unterminated one stays.
--- @param text string
--- @return string
local function strip_comments(text)
	local out, pos = {}, 1
	while true do
		local open = text:find("<!--", pos, true)
		if not open then break end
		local close = text:find("-->", open + 4, true)
		if not close then break end
		out[#out + 1] = text:sub(pos, open - 1)
		pos = close + 3
	end
	out[#out + 1] = text:sub(pos)
	return table.concat(out)
end

--- Matches one element tag at \`at\` (the position of a "<"), the way
--- \`</?Name (attr="v" | attr='v')* /?>\` reads; nil when the text there is not such a tag.
--- @param text string
--- @param at number
--- @return table|nil tag { closing, name, attrs, self_closing, next }
local function match_tag(text, at)
	local pos = at + 1
	local closing = false
	if text:sub(pos, pos) == "/" then closing = true; pos = pos + 1 end
	local name = text:match("^[A-Za-z][A-Za-z0-9]*", pos)
	if not name then return nil end
	pos = pos + #name
	local attrs = {}
	while true do
		local space = text:match("^%s+", pos)
		if not space then break end
		local after_space = pos + #space
		local attr = text:match("^[A-Za-z_:][%w_:.%-]*", after_space)
		if not attr then break end
		local cursor = after_space + #attr
		-- XML lets an attribute value sit in double or single quotes.
		local equals = text:match("^%s*=%s*[\\"']", cursor)
		if not equals then break end
		local quote = equals:sub(-1)
		local value_start = cursor + #equals
		local value_end = text:find(quote, value_start, true)
		if not value_end then break end
		attrs[#attrs + 1] = { attr, decode_entities(text:sub(value_start, value_end - 1)) }
		pos = value_end + 1
	end
	pos = pos + #(text:match("^%s*", pos))
	local self_closing = false
	if text:sub(pos, pos) == "/" then self_closing = true; pos = pos + 1 end
	if text:sub(pos, pos) ~= ">" then return nil end
	local map, duplicate = {}, nil
	for _, pair in ipairs(attrs) do
		if map[pair[1]] ~= nil then duplicate = pair[1] end
		map[pair[1]] = pair[2]
	end
	return { closing = closing, name = name, attrs = map, duplicate_attribute = duplicate, self_closing = self_closing, next = pos + 1 }
end

-- The elements a conversion reads. A tag of one of them that match_tag cannot
-- read is refused: skipping it silently dropped keys or whole keyMaps. Twin of
-- _KNOWN_ELEMENTS in keylayout_to_xkb.py.
local KNOWN_ELEMENTS = {
	keyboard = true, layouts = true, layout = true, modifierMap = true, keyMapSelect = true, modifier = true,
	keyMapSet = true, keyMap = true, key = true, actions = true, action = true, when = true, terminators = true,
}

--- Whether the text at \`at\` (a "<") opens a tag of a known element.
--- @param text string
--- @param at number
--- @return boolean
local function known_tag_start(text, at)
	local name = text:match("^</?([A-Za-z][A-Za-z0-9]*)[%s/>]", at)
	return name ~= nil and KNOWN_ELEMENTS[name] == true
end

-- The text helpers a .keylayout editor shares with this reader
-- (layouts/engine/composer/keylayout_rows.lua), so both read a tag the same way.
M.strip_comments = strip_comments
M.match_tag = match_tag

-- The preservation exporter keeps everything, but the conversion form above
-- intentionally projects part of Apple's format. A native source export must
-- refuse constructs that disappear before the target converter can report them.
local CONVERSION_ATTRIBUTES = {
	keyboard = { group = true, id = true, name = true, maxout = true }, layouts = {},
	layout = { first = true, last = true, mapSet = true, modifiers = true },
	modifierMap = { id = true, defaultIndex = true }, keyMapSelect = { mapIndex = true }, modifier = { keys = true },
	keyMapSet = { id = true }, keyMap = { index = true, baseMapSet = true, baseIndex = true },
	key = { code = true, output = true, action = true }, actions = {}, action = { id = true },
	when = { state = true, output = true, next = true }, terminators = {},
}
local CONVERSION_PARENT = {
	keyboard = "", layouts = "keyboard", layout = "layouts", modifierMap = "keyboard", keyMapSelect = "modifierMap",
	modifier = "keyMapSelect", keyMapSet = "keyboard", keyMap = "keyMapSet", key = "keyMap",
	actions = "keyboard", action = "actions", when = { action = true, terminators = true }, terminators = "keyboard",
}
local CONVERSION_MODIFIERS = { anyShift = true, anyOption = true, anyControl = true, command = true, caps = true }
local CONVERSION_NUMBERS = { first = true, last = true, defaultIndex = true, mapIndex = true, index = true, baseIndex = true, code = true }

--- Refuses XML structure that the canonical conversion form cannot retain.
--- This is a deliberately narrow conversion subset, not a native DTD validator.
--- @param text string Original XML, before the lossy conversion projection.
--- @return boolean admitted
--- @return string|nil reason Stable path of the unsupported construct.
function M.admit_conversion_source(text)
	if type(text) ~= "string" then return false, "keylayout_text" end
	local body, stack, position, root_count = strip_comments(text), {}, 1, 0
	local counts = { layouts = 0, layout = 0, modifierMap = 0, actions = 0, terminators = 0 }
	while position <= #body do
		local open = body:find("<", position, true)
		local between = body:sub(position, open and open - 1 or #body):gsub("^\\239\\187\\191", "")
		if between:find("%S") then return false, "xml_text_outside_attributes" end
		if not open then break end
		local declaration = body:match("^<%?xml%s.-%?>", open) or body:match("^<!DOCTYPE%s+keyboard%s+SYSTEM%s+[^>]+>", open)
		if declaration then
			if #stack > 0 or root_count > 0 then return false, "xml_declaration_position" end
			position = open + #declaration
		else
			local tag = match_tag(body, open)
			if not tag then return false, "xml_malformed_tag" end
			local allowed = CONVERSION_ATTRIBUTES[tag.name]
			if not allowed then return false, "element:" .. tag.name end
			if tag.duplicate_attribute then return false, "duplicate_attribute:" .. tag.name .. "." .. tag.duplicate_attribute end
			for attr in pairs(tag.attrs) do
				if not allowed[attr] or tag.closing then return false, "attribute:" .. tag.name .. "." .. attr end
				if CONVERSION_NUMBERS[attr] and (not tag.attrs[attr]:match("^%d+$") or tonumber(tag.attrs[attr]) > 2147483647) then return false, "numeric_attribute:" .. tag.name .. "." .. attr end
			end
			if tag.closing then
				if tag.self_closing then return false, "xml_self_closing_end_tag" end
				if not stack[#stack] or stack[#stack].name ~= tag.name then return false, "xml_unbalanced:" .. tag.name end
				table.remove(stack)
			else
				local parent = stack[#stack]
				local parent_name = parent and parent.name or ""
				local wanted = CONVERSION_PARENT[tag.name]
				if not (wanted == parent_name or type(wanted) == "table" and wanted[parent_name]) then return false, "parent:" .. tag.name end
				if tag.name == "keyboard" then root_count = root_count + 1; if root_count ~= 1 then return false, "multiple_keyboards" end end
				if counts[tag.name] ~= nil then counts[tag.name] = counts[tag.name] + 1; if counts[tag.name] > 1 then return false, "multiple_" .. tag.name end end
				local identity = tag.attrs.id or tag.attrs.index or tag.attrs.code or tag.attrs.state
				if tag.attrs.index or tag.attrs.code then identity = identity:gsub("^0+", ""); if identity == "" then identity = "0" end end
				if identity and parent then
					local token = tag.name .. ":" .. identity
					if parent.seen[token] then return false, "duplicate:" .. token end
					parent.seen[token] = true
				end
				if tag.name == "modifier" then
					for token in (tag.attrs.keys or ""):gmatch("%S+") do
						if not CONVERSION_MODIFIERS[token:gsub("%?$", "")] then return false, "modifier:" .. token end
					end
				elseif tag.name == "key" then
					if (tag.attrs.output ~= nil) == (tag.attrs.action ~= nil) then return false, "key_output_kind" end
				elseif tag.name == "keyMap" then
					if tag.attrs.baseMapSet and not tag.attrs.baseIndex then return false, "base_without_index" end
				elseif tag.name == "when" then
					if tag.attrs.state == nil then return false, "when_without_state" end
					if parent_name == "terminators" and tag.attrs.next then return false, "terminator_next" end
					if parent_name == "action" and (tag.attrs.output == "" or not tag.attrs.output and not tag.attrs.next or tag.attrs.next == "") then return false, "empty_action_transition" end
					if tag.attrs.next and tag.attrs.next ~= "" and tag.attrs.output and tag.attrs.output ~= "" then return false, "simultaneous_output_and_next" end
				end
				if not tag.self_closing then stack[#stack + 1] = { name = tag.name, seen = {} } end
			end
			position = tag.next
		end
	end
	if #stack ~= 0 or root_count ~= 1 then return false, "xml_incomplete" end
	return true
end

--- Parses a modifier \`keys\` attribute into sorted required and optional tokens.
--- @param keys string
--- @return table|nil entry { required, optional }
--- @return string|nil err
local function parse_modifier_keys(keys)
	local required, optional = {}, {}
	for token in keys:gmatch("%S+") do
		local is_optional = token:sub(-1) == "?"
		local name = is_optional and token:sub(1, -2) or token
		local folded = MODIFIER_TOKENS[name]
		if not folded then return nil, "unknown modifier token '" .. token .. "'" end
		if is_optional then optional[folded] = true else required[folded] = true end
	end
	local function sorted(set, minus)
		local out = {}
		for token in pairs(set) do
			if not (minus and minus[token]) then out[#out + 1] = token end
		end
		table.sort(out)
		return out
	end
	return { required = sorted(required), optional = sorted(optional, required) }
end





-- ====================================
-- ====================================
-- ======= 2/ Parser ==================
-- ====================================
-- ====================================

--- Parses the text of a .keylayout into the canonical form.
--- @param text string The file's text (UTF-8).
--- @return table|nil canonical
--- @return string|nil err The reason it cannot be read.
function M.parse(text)
	if type(text) ~= "string" then return nil, "keylayout text must be a string" end
	local body = strip_comments(text)
	local name = ""
	local layouts = {}
	local modifier_maps = {} -- id -> { default_index, selects }
	local sets, set_order = {}, {} -- id -> { order = {index...}, maps = { [index] = { keys, key_order, base } } }
	local actions, action_order = {}, {}
	local terminators, terminator_order = {}, {}

	local current_modifier_map, current_select, current_set, current_map, current_action
	local in_terminators = false

	local pos = 1
	while true do
		local open = body:find("<", pos, true)
		if not open then break end
		local tag = match_tag(body, open)
		if not tag then
			if known_tag_start(body, open) then
				local _, newlines = body:sub(1, open):gsub("\\n", "")
				return nil, "malformed tag on line " .. (newlines + 1) .. " of the comment-free text"
			end
			pos = open + 1
		else
			pos = tag.next
			local attrs, kind = tag.attrs, tag.name
			if tag.closing then
				if kind == "modifierMap" then current_modifier_map = nil
				elseif kind == "keyMapSelect" then current_select = nil
				elseif kind == "keyMapSet" then current_set = nil
				elseif kind == "keyMap" then current_map = nil
				elseif kind == "action" then current_action = nil
				elseif kind == "terminators" then in_terminators = false
				end
			elseif kind == "keyboard" then
				name = attrs.name or ""
			elseif kind == "layout" then
				layouts[#layouts + 1] = attrs
			elseif kind == "modifierMap" then
				if not attrs.id then return nil, "modifierMap without id" end
				current_modifier_map = attrs.id
				local default_index = exact_number(attrs.defaultIndex or "0")
				if not default_index then return nil, "modifierMap without a valid defaultIndex" end
				modifier_maps[current_modifier_map] = { default_index = default_index, selects = {} }
			elseif kind == "keyMapSelect" and current_modifier_map ~= nil then
				if not exact_number(attrs.mapIndex) then return nil, "keyMapSelect without mapIndex" end
				current_select = { index = exact_number(attrs.mapIndex), modifiers = {} }
				local selects = modifier_maps[current_modifier_map].selects
				selects[#selects + 1] = current_select
			elseif kind == "modifier" and current_select ~= nil then
				local entry, err = parse_modifier_keys(attrs.keys or "")
				if not entry then return nil, err end
				current_select.modifiers[#current_select.modifiers + 1] = entry
			elseif kind == "keyMapSet" then
				if not attrs.id then return nil, "keyMapSet without id" end
				current_set = attrs.id
				if not sets[current_set] then
					sets[current_set] = { maps = {}, order = {} }
					set_order[#set_order + 1] = current_set
				end
			elseif kind == "keyMap" and current_set ~= nil then
				local index = exact_number(attrs.index)
				if not index then return nil, "keyMap without index" end
				local set = sets[current_set]
				if not set.maps[index] then
					set.maps[index] = { keys = {}, order = {} }
					set.order[#set.order + 1] = index
				end
				current_map = set.maps[index]
				if attrs.baseIndex ~= nil then
					local base_index = exact_number(attrs.baseIndex)
					if not base_index then return nil, "keyMap with a non-numeric baseIndex" end
					current_map.base = { set = attrs.baseMapSet or current_set, index = base_index }
				end
				if tag.self_closing then current_map = nil end
			elseif kind == "key" and current_set ~= nil and current_map ~= nil then
				local code = exact_number(attrs.code)
				if not code then return nil, "key without code" end
				if current_map.keys[code] == nil then
					if attrs.output ~= nil then
						current_map.keys[code] = { code = code, output = attrs.output }
						current_map.order[#current_map.order + 1] = code
					elseif attrs.action ~= nil then
						current_map.keys[code] = { code = code, action = attrs.action }
						current_map.order[#current_map.order + 1] = code
					end
				end
			elseif kind == "action" then
				if not attrs.id then return nil, "action without id" end
				if actions[attrs.id] then
					current_action = { whens = {}, order = {}, discarded = true }
				else
					current_action = { id = attrs.id, whens = {}, order = {} }
					actions[attrs.id] = current_action
					action_order[#action_order + 1] = attrs.id
				end
				if tag.self_closing then current_action = nil end
			elseif kind == "when" and current_action ~= nil then
				local state = attrs.state or "none"
				if current_action.whens[state] == nil then
					local output = attrs.output
					current_action.whens[state] = { state = state, output = (output ~= nil and output ~= "") and output or nil, next = attrs.next }
					current_action.order[#current_action.order + 1] = state
				end
			elseif kind == "when" and in_terminators then
				if attrs.state ~= nil and terminators[attrs.state] == nil then
					terminators[attrs.state] = attrs.output or ""
					terminator_order[#terminator_order + 1] = attrs.state
				end
			elseif kind == "terminators" then
				in_terminators = true
			end
		end
	end

	local default_layout
	for _, item in ipairs(layouts) do
		if item.first == "0" then default_layout = item; break end
	end
	if not default_layout then return nil, 'no <layout first="0"> element' end
	local map_set = default_layout.mapSet or ""
	local modifiers_id = default_layout.modifiers or ""
	if not sets[map_set] then return nil, "keyMapSet '" .. map_set .. "' is not defined" end
	if not modifier_maps[modifiers_id] then return nil, "modifierMap '" .. modifiers_id .. "' is not defined" end

	local out = {
		schema = M.SCHEMA,
		name = name,
		map_set = map_set,
		default_index = modifier_maps[modifiers_id].default_index,
		selects = modifier_maps[modifiers_id].selects,
		key_map_sets = {},
		actions = {},
		terminators = {},
	}
	for _, id in ipairs(set_order) do
		local set = sets[id]
		local key_maps = {}
		for _, index in ipairs(set.order) do
			local map = set.maps[index]
			local keys = {}
			for _, code in ipairs(map.order) do keys[#keys + 1] = map.keys[code] end
			key_maps[#key_maps + 1] = { index = index, base = map.base, keys = keys }
		end
		out.key_map_sets[#out.key_map_sets + 1] = { id = id, key_maps = key_maps }
	end
	for _, id in ipairs(action_order) do
		local whens = {}
		for _, state in ipairs(actions[id].order) do whens[#whens + 1] = actions[id].whens[state] end
		out.actions[#out.actions + 1] = { id = id, whens = whens }
	end
	for _, state in ipairs(terminator_order) do
		out.terminators[#out.terminators + 1] = { state = state, output = terminators[state] }
	end
	return out
end


--- Reads the admitted native-conversion subset and rejects unresolved references.
--- The preservation reader remains permissive; converters must not turn missing
--- maps or actions into apparently intentional empty character cells.
--- @param text string Original XML.
--- @return table|nil canonical
--- @return string|nil reason Stable conversion refusal.
function M.parse_conversion(text)
	local admitted, refusal = M.admit_conversion_source(text)
	if not admitted then return nil, "unsupported_keylayout:" .. refusal end
	local canonical, reason = M.parse(text)
	if not canonical then return nil, "keylayout_parse:" .. tostring(reason) end
	return M.admit_canonical(canonical)
end

--- Rejects unresolved references in a canonical form, read from a file
--- (M.parse_conversion) or compiled straight from a layout source
--- (layout_composer/source_compiler.js compileCanonical).
--- @param canonical table Schema-1 form.
--- @return table|nil canonical
--- @return string|nil reason Stable conversion refusal.
function M.admit_canonical(canonical)
	if type(canonical) ~= "table" or canonical.schema ~= M.SCHEMA then return nil, "canonical_schema" end
	for _, field in ipairs({ "selects", "key_map_sets", "actions", "terminators" }) do
		if type(canonical[field]) ~= "table" then return nil, "canonical_field:" .. field end
	end
	local sets, actions = {}, {}
	for _, set in ipairs(canonical.key_map_sets) do
		sets[set.id] = {}
		for _, map in ipairs(set.key_maps) do sets[set.id][map.index] = map end
	end
	for _, action in ipairs(canonical.actions) do actions[action.id] = true end
	local root = sets[canonical.map_set]
	if not root then return nil, "undefined_keymap_set" end
	if not root[canonical.default_index] then return nil, "undefined_default_keymap" end
	for _, select in ipairs(canonical.selects) do
		if not root[select.index] then return nil, "undefined_selected_keymap:" .. select.index end
	end
	for _, maps in pairs(sets) do
		for _, map in pairs(maps) do
			if map.base and (not sets[map.base.set] or not sets[map.base.set][map.base.index]) then return nil, "undefined_base_keymap" end
			for _, key in ipairs(map.keys) do
				if key.action and not actions[key.action] then return nil, "undefined_key_action:" .. key.action end
			end
		end
	end
	for _, maps in pairs(sets) do
		for _, map in pairs(maps) do
			local seen, current = {}, map
			while current do
				if seen[current] then return nil, "cyclic_base_keymap" end
				seen[current] = true
				current = current.base and sets[current.base.set][current.base.index] or nil
			end
		end
	end
	return canonical
end





-- ====================================
-- ====================================
-- ======= 3/ Element Positions =======
-- ====================================
-- ====================================

--- Where the elements of a comment-free .keylayout text are, for an editor that
--- rewrites cells in place (layouts/engine/composer/keylayout_rows.lua): the editor reads values
--- through M.parse and positions through this, so tags are read in this module
--- only. Positions are byte offsets into \`body\`; \`open_stop\` is the first byte
--- after an opening tag, \`close_start\` the "<" of its closing tag and \`stop\` the
--- first byte after the whole element.
--- @param body string Comment-free text (M.strip_comments).
--- @return table|nil positions { default_modifiers, modifier_maps = { [id] = { open_stop,
---   self_closing } }, key_map_sets = { [id] = { open_stop, close_start, maps = { [index] =
---   { start, open_stop, close_start, stop, self_closing } } } } }
--- @return string|nil err
function M.positions(body)
	local out = { modifier_maps = {}, key_map_sets = {} }
	local pos, set, map = 1, nil, nil
	while true do
		local open = body:find("<", pos, true)
		if not open then break end
		local tag = match_tag(body, open)
		if not tag then
			pos = open + 1
		else
			pos = tag.next
			local attrs, kind = tag.attrs, tag.name
			if tag.closing then
				if kind == "keyMapSet" and set ~= nil then
					set.close_start, set = open, nil
				elseif kind == "keyMap" and map ~= nil then
					map.close_start, map.stop, map = open, tag.next, nil
				end
			elseif kind == "layout" and attrs.first == "0" and out.default_modifiers == nil then
				out.default_modifiers = attrs.modifiers
			elseif kind == "modifierMap" and attrs.id ~= nil then
				out.modifier_maps[attrs.id] = { open_stop = tag.next, self_closing = tag.self_closing }
			elseif kind == "keyMapSet" and attrs.id ~= nil then
				if out.key_map_sets[attrs.id] then return nil, "keyMapSet '" .. attrs.id .. "' is defined twice" end
				set = { open_stop = tag.next, maps = {} }
				out.key_map_sets[attrs.id] = set
				if tag.self_closing then set.close_start, set = tag.next, nil end
			elseif kind == "keyMap" and set ~= nil and exact_number(attrs.index) ~= nil then
				local index = exact_number(attrs.index)
				if set.maps[index] then return nil, "keyMap " .. index .. " is defined twice" end
				map = { start = open, open_stop = tag.next, self_closing = tag.self_closing }
				set.maps[index] = map
				if tag.self_closing then map.stop, map = tag.next, nil end
			end
		end
	end
	return out, nil
end

--- The <key> elements of a keyMap's content, in order.
--- @param content string The text between a keyMap's opening and closing tags.
--- @return table keys Array of { code, start, stop, self_closing }.
function M.key_positions(content)
	local keys, pos = {}, 1
	while true do
		local open = content:find("<", pos, true)
		if not open then break end
		local tag = match_tag(content, open)
		if not tag then
			pos = open + 1
		else
			pos = tag.next
			if tag.name == "key" and not tag.closing and exact_number(tag.attrs.code) ~= nil then
				keys[#keys + 1] = { code = exact_number(tag.attrs.code), start = open, stop = tag.next,
					self_closing = tag.self_closing }
			end
		end
	end
	return keys
end

return M
`,"layouts.engine.composer.dead_key_chains":`--- _shared/layouts/engine/composer/dead_key_chains.lua

--- ==============================================================================
--- MODULE: Dead-Key Chains
--- DESCRIPTION:
--- Says how long the Compose sequences of a layout may grow. A dead key pressed
--- inside a dead key enters another state; in most layouts that ends, but in
--- one whose dead keys loop it never does. Pure: xkb_converter.lua gives the
--- actions, and its Python twin holds the same rule (keylayout_to_xkb.py).
--- ==============================================================================

local M = {}

-- The dead keys a sequence may chain in a layout whose dead keys loop; bépo, the
-- longest chains of the registry, has no loop and keeps all of its own.
local LOOPING_CHAIN_KEYS = 2

--- Dead-key state -> the states a key enters from it typing nothing.
--- @param ids table Sorted action ids.
--- @param actions table Action id -> { list = { { state, next, output }... } }.
--- @param typed function (action id) -> whether a key sends the action.
--- @param is_printable function (text) -> whether it types something visible.
--- @return table chains
local function silent_chains(ids, actions, typed, is_printable)
	local chains = {}
	for _, action_id in ipairs(ids) do
		if typed(action_id) then
			for _, when in ipairs(actions[action_id].list) do
				if when.state ~= "none" and (when.next or "") ~= "" and not is_printable(when.output or "") then
					chains[when.state] = chains[when.state] or {}
					table.insert(chains[when.state], when.next)
				end
			end
		end
	end
	return chains
end

--- How many keys a sequence entering each state may hold, nil for any. A layout
--- whose dead keys lead back to one another (Optimot: acute, grave, acute...)
--- has endless sequences. Every sequence of LOOPING_CHAIN_KEYS keys is then
--- kept, and the shortest ones of a state none of those enters.
--- @param direct table Sorted states a key enters from rest.
--- @param ids table Sorted action ids.
--- @param actions table Action id -> { list = { { state, next, output }... } }.
--- @param typed function (action id) -> whether a key sends the action.
--- @param is_printable function (text) -> whether it types something visible.
--- @return table|nil longest State -> its most keys, nil when no dead key loops.
function M.longest_sequences(direct, ids, actions, typed, is_printable)
	local chains = silent_chains(ids, actions, typed, is_printable)
	local shortest, reached, waiting = {}, {}, {}
	for _, state in ipairs(direct) do
		shortest[state] = 1
		reached[#reached + 1] = state
	end
	local at = 1
	while reached[at] ~= nil do
		local state = reached[at]
		for _, entered in ipairs(chains[state] or {}) do
			waiting[entered] = (waiting[entered] or 0) + 1
			if shortest[entered] == nil then
				shortest[entered] = shortest[state] + 1
				reached[#reached + 1] = entered
			end
		end
		at = at + 1
	end
	-- What is left once the states nothing left enters are removed is a loop.
	local free = {}
	for _, state in ipairs(reached) do
		if waiting[state] == nil then free[#free + 1] = state end
	end
	at = 1
	while free[at] ~= nil do
		for _, entered in ipairs(chains[free[at]] or {}) do
			waiting[entered] = waiting[entered] - 1
			if waiting[entered] == 0 then free[#free + 1] = entered end
		end
		at = at + 1
	end
	if #free == #reached then return nil end
	local longest = {}
	for state, keys in pairs(shortest) do longest[state] = math.max(LOOPING_CHAIN_KEYS, keys) end
	return longest
end

return M
`,"layouts.engine.composer.xkb_converter":`--- _shared/layouts/engine/composer/xkb_converter.lua

--- ==============================================================================
--- MODULE: Keylayout to XKB Converter (Shared)
--- DESCRIPTION:
--- Turns the canonical parsed form of a macOS .keylayout (layouts/engine/composer/keylayout.lua)
--- into the two files the Linux layout manager installs: an XKB symbols file and
--- an XCompose file. It is the rules of packages/layout/generator/src/linux/xkb_generation/
--- keylayout_to_xkb.py, which stays as the repository's regeneration tool and the
--- parity oracle: tools/test/test-keylayout-canonical-parity.cjs compares both
--- converters byte for byte on every registry and archived layout.
---
--- Nothing here is specific to one layout:
--- - the characters of each XKB level are read from the keyMap the layout's own
---   modifierMap selects for that modifier combination;
--- - physical keys come from the shared macOS keycode table, read through the
---   layout's keycode convention;
--- - dead keys come from the layout's actions and terminators, chained dead keys
---   included; their XKB trigger is the standard dead keysym when one exists;
--- - outputs longer than one character go through XCompose.
---
--- FEATURES & RATIONALE:
--- 1. PURE Lua: no io, no logger. The keysym table, the symbols template and the
---    keycode table are injected, so the driver owns where they are read from.
--- 2. Fail fast: an undefined keyMapSet, an undefined action or a template that
---    lacks a key line is an error, never a silent default.
--- 3. Order is part of the output (XCompose lists borrowed keysyms and sequences in
---    the order they are chosen), so every table that Python iterates in insertion
---    order is kept as an ordered list here.
--- ==============================================================================

local TableUtil = require("core.text.engine.table_util")
local DeadKeyChains = require("layouts.engine.composer.dead_key_chains")

local M = {}

-- Key type every generated key uses; defined by xkb_types.txt.
local TYPE_NAME = "ERGOPTI_SEVEN_LEVEL"

-- The seven levels of that type, each described by the macOS modifiers that
-- produce the same characters. The order is the order of the XKB levels.
local XKB_LEVELS = {
	{},
	{ "caps" },
	{ "shift" },
	{ "shift", "caps" },
	{ "command" },
	{ "option" },
	{ "shift", "option" },
}

-- A source compiled straight to XKB (layout_composer/target_compiler.js) may
-- hold one more modifier on XKB's fifth level: its canonical selectors name it
-- "level5", and its keys type ISO_Level5_Shift or ISO_Level5_Lock. The type
-- then grows these four levels after the seven (Caps Lock leaves them as they
-- are, as it leaves AltGr's); it is written from the shipped seven-level type,
-- so the two stay one definition.
local LEVEL5_TOKEN = "level5"
local LEVEL5_TYPE_NAME = "ERGOPTI_ELEVEN_LEVEL"
local LEVEL5_LEVELS = {
	{ { LEVEL5_TOKEN }, "LevelFive", "Level5" },
	{ { "shift", LEVEL5_TOKEN }, "Shift + LevelFive", "Shift + Level5" },
	{ { "option", LEVEL5_TOKEN }, "LevelThree + LevelFive", "AltGr + Level5" },
	{ { "shift", "option", LEVEL5_TOKEN }, "Shift + LevelThree + LevelFive", "Shift + AltGr + Level5" },
}
local LEVEL5_KEYSYMS = { ISO_Level5_Shift = true, ISO_Level5_Lock = true }

-- The number-row options (layout.direct_access_digits, layout.number_row_reorder_edges):
-- the XKB names of the ten digit keys (1 to 0) and of the three edge keys, and which
-- level takes which when a key trades its unshifted and Shift cells (levels 1 to 4 of
-- XKB_LEVELS: base, Caps, Shift, Shift+Caps). Levels 5 to 7 (Ctrl/Alt/Win, AltGr) never move.
local ROW_DIGIT_KEYS = { "AE01", "AE02", "AE03", "AE04", "AE05", "AE06", "AE07", "AE08", "AE09", "AE10" }
local ROW_EDGE_KEYS = { "TLDE", "AE11", "AE12" }
local ROW_LEVEL_PARTNER = { 3, 4, 1, 1 }

local function set_of(list)
	local out = {}
	for _, item in ipairs(list) do out[item] = true end
	return out
end

-- XKB dead keysyms, used as the trigger of a dead key whose state is named after
-- one of them (Kalamine names its states "acute", "greek", ...).
local KNOWN_DEAD_KEYSYMS = set_of({
	"dead_grave", "dead_acute", "dead_circumflex", "dead_tilde", "dead_perispomeni",
	"dead_macron", "dead_breve", "dead_abovedot", "dead_diaeresis", "dead_abovering",
	"dead_doubleacute", "dead_caron", "dead_cedilla", "dead_ogonek", "dead_iota",
	"dead_belowdot", "dead_hook", "dead_horn", "dead_stroke", "dead_abovecomma",
	"dead_abovereversedcomma", "dead_doublegrave", "dead_belowring", "dead_belowmacron",
	"dead_belowcircumflex", "dead_belowtilde", "dead_belowbreve", "dead_belowdiaeresis",
	"dead_invertedbreve", "dead_belowcomma", "dead_currency", "dead_lowline",
	"dead_aboveverticalline", "dead_belowverticalline", "dead_longsolidusoverlay",
	"dead_greek", "dead_hamza",
})

-- XKB dead keysyms by the character a dead key types on its own, for layouts whose
-- state names say nothing (Ergopti's "s1_circumflex" types "^").
local DEAD_KEYSYMS_BY_TERMINATOR = {
	["\`"] = "dead_grave", ["\\xC2\\xB4"] = "dead_acute", ["^"] = "dead_circumflex",
	["~"] = "dead_tilde", ["\\xC2\\xAF"] = "dead_macron", ["\\xCB\\x89"] = "dead_macron",
	["\\xCB\\x98"] = "dead_breve", ["\\xCB\\x99"] = "dead_abovedot", ["\\xC2\\xA8"] = "dead_diaeresis",
	["\\xCB\\x9A"] = "dead_abovering", ["\\xCB\\x9D"] = "dead_doubleacute", ["\\xCB\\x87"] = "dead_caron",
	["\\xC2\\xB8"] = "dead_cedilla", ["\\xCB\\x9B"] = "dead_ogonek", ["\\xC2\\xA4"] = "dead_currency",
	["\\xC2\\xB5"] = "dead_greek",
}

-- Keysyms no layout is expected to type, borrowed to carry an output longer than
-- one character or a dead key without a keysym of its own; XCompose turns each back
-- into its text. Taken in this (sorted) order; a keysym the layout already types is
-- skipped.
local BORROWED_KEYSYMS = {
	"fiveeighths", "fivesixths", "fourfifths", "oneeighth", "onefifth", "onesixth",
	"onethird", "seveneighths", "threeeighths", "threefifths", "twofifths", "twothirds",
}
-- Once those are used up, Unicode private-use keysyms take over.
local PRIVATE_USE_FIRST = 0xF0000

local NO_SYMBOL = "NoSymbol"





-- ====================================
-- ====================================
-- ======= 1/ Text Helpers ============
-- ====================================
-- ====================================

--- Number of code points of a UTF-8 string.
local function ulen(s)
	local count = 0
	for i = 1, #s do
		local b = s:byte(i)
		if b < 0x80 or b >= 0xC0 then count = count + 1 end
	end
	return count
end

--- First code point of a non-empty UTF-8 string.
local function first_codepoint(s)
	local b = s:byte(1)
	if b < 0x80 then return b end
	local len = b >= 0xF0 and 4 or b >= 0xE0 and 3 or 2
	local cp = b % (2 ^ (7 - len))
	for i = 2, len do cp = cp * 64 + (s:byte(i) % 64) end
	return cp
end

local function unicode_keysym(char)
	return string.format("U%04X", first_codepoint(char))
end

--- Whether \`text\` types something visible (no C0/C1 control character).
local function is_printable(text)
	if text == "" then return false end
	local i, n = 1, #text
	while i <= n do
		local b = text:byte(i)
		if b < 0x20 or b == 0x7F then return false end
		if b == 0xC2 then
			local nb = text:byte(i + 1)
			if nb and nb >= 0x80 and nb <= 0x9F then return false end
		end
		i = i + 1
	end
	return true
end

--- Renders \`text\` as a Compose string literal (backslash and quote escaped).
local function compose_string(text)
	return '"' .. text:gsub("\\\\", "\\\\\\\\"):gsub('"', '\\\\"') .. '"'
end

--- The keysyms a written Compose line types, or nil for a blank line.
--- @param line string
--- @return table|nil
local function compose_keys(line)
	local keys, position = {}, 1
	while true do
		local _, last, name = line:find("^<([^>]+)>%s*", position)
		if not last then break end
		keys[#keys + 1] = name
		position = last + 1
	end
	if #keys == 0 or line:sub(position, position) ~= ":" then return nil end
	return keys
end

--- Moves each written sequence before every written sequence it starts.
--- A dead state's own line (\`<dead_abovedot> : "˙"\`) can be written after a
--- chained state whose sequences it starts. libxkbcommon 1.6 (Ubuntu 24.04)
--- keeps the longer sequences whatever the order; 1.13 (Ubuntu 26.04) lets a
--- shorter line written later replace them, so that one line cut every
--- sequence the dead key starts. Written first, the shorter line is extended by
--- the longer ones on both. Lines already in that order keep their place; the
--- Python converter (keylayout_to_xkb.prefixes_before_extensions) orders the
--- same way.
--- @param lines table
--- @return table
local function prefixes_before_extensions(lines)
	local keys_of, first_extension = {}, {}
	for index, line in ipairs(lines) do
		local keys = compose_keys(line)
		keys_of[index] = keys or false
		for size = 1, (keys and #keys or 1) - 1 do
			local prefix = table.concat(keys, " ", 1, size)
			if first_extension[prefix] == nil then first_extension[prefix] = index end
		end
	end
	local order = {}
	for index in ipairs(lines) do
		local keys = keys_of[index]
		local target = index
		if keys then target = math.min(index, first_extension[table.concat(keys, " ")] or index) end
		-- A moved line goes just before the first line it starts, a shorter
		-- prefix before a longer one.
		order[index] = { target, target < index and 0 or 1, keys and #keys or 0, index }
	end
	table.sort(order, function(a, b)
		for field = 1, 4 do
			if a[field] ~= b[field] then return a[field] < b[field] end
		end
		return false
	end)
	local ordered_lines = {}
	for position, entry in ipairs(order) do ordered_lines[position] = lines[entry[4]] end
	return ordered_lines
end

--- An insertion-ordered string-keyed map.
local function ordered()
	local keys, values = {}, {}
	local map = { keys = keys, values = values }
	function map.set(key, value)
		if values[key] == nil then keys[#keys + 1] = key end
		values[key] = value
	end
	function map.has(key) return values[key] ~= nil end
	function map.get(key) return values[key] end
	return map
end

local function fail(message) error({ keylayout_error = message }, 0) end

--- Stable sort of tuples { a, b }: by a, then by b (byte order, which is code point
--- order for UTF-8).
local function sort_pairs(list)
	table.sort(list, function(x, y)
		if x[1] ~= y[1] then return x[1] < y[1] end
		return x[2] < y[2]
	end)
end





-- ====================================
-- ====================================
-- ======= 2/ Layout Lookup ===========
-- ====================================
-- ====================================

--- Indexes the canonical form for lookups.
local function index_layout(canonical)
	local sets = {}
	for _, set in ipairs(canonical.key_map_sets) do
		local maps = {}
		for _, key_map in ipairs(set.key_maps) do
			local keys = {}
			for _, key in ipairs(key_map.keys) do
				keys[key.code] = key.output ~= nil and { "output", key.output } or { "action", key.action }
			end
			maps[key_map.index] = { keys = keys, base = key_map.base }
		end
		sets[set.id] = maps
	end
	local actions, action_ids = {}, {}
	for _, action in ipairs(canonical.actions) do
		local whens = {}
		for _, when in ipairs(action.whens) do whens[when.state] = when end
		actions[action.id] = { id = action.id, list = action.whens, whens = whens }
		action_ids[#action_ids + 1] = action.id
	end
	local terminators = {}
	for _, item in ipairs(canonical.terminators) do terminators[item.state] = item.output end
	return { canonical = canonical, sets = sets, actions = actions, action_ids = action_ids, terminators = terminators }
end

--- keyMap index the layout selects when exactly \`pressed\` (a set) are down.
local function key_map_index(layout, pressed)
	for _, select in ipairs(layout.canonical.selects) do
		for _, modifier in ipairs(select.modifiers) do
			local allowed = set_of(modifier.required)
			local fits = true
			for _, token in ipairs(modifier.required) do
				if not pressed[token] then fits = false end
			end
			for _, token in ipairs(modifier.optional) do allowed[token] = true end
			for token in pairs(pressed) do
				if not allowed[token] then fits = false end
			end
			if fits then return select.index end
		end
	end
	return layout.canonical.default_index
end

--- The <key> of \`code\` in keyMap \`index\`, following baseMapSet.
local function key_entry(layout, set_id, index, code, depth)
	if depth > 8 then fail("keyMap base chain is too deep (cycle?)") end
	local maps = layout.sets[set_id]
	if maps == nil then fail("keyMapSet '" .. set_id .. "' is not defined") end
	local map = maps[index]
	if map ~= nil and map.keys[code] ~= nil then return map.keys[code] end
	if map ~= nil and map.base ~= nil then
		return key_entry(layout, map.base.set, map.base.index, code, depth + 1)
	end
	return nil
end

--- What \`code\` types in keyMap \`index\` from the neutral state.
local function resolve(layout, index, code)
	local entry = key_entry(layout, layout.canonical.map_set, index, code, 0)
	if entry == nil then return { kind = "none", text = "", state = "", action = "" } end
	local kind, value = entry[1], entry[2]
	if kind == "output" then
		if is_printable(value) then return { kind = "text", text = value, state = "", action = "" } end
		return { kind = "none", text = "", state = "", action = "" }
	end
	local action = layout.actions[value]
	if action == nil then fail("key " .. code .. " uses undefined action '" .. value .. "'") end
	local when = action.whens.none
	local output, next_state = when and when.output, when and when.next
	if next_state ~= nil and next_state ~= "" then
		local terminator = layout.terminators[next_state] or ""
		return { kind = "dead", text = terminator ~= "" and terminator or action.id, state = next_state, action = action.id }
	end
	if output ~= nil and output ~= "" and is_printable(output) then
		return { kind = "text", text = output, state = "", action = action.id }
	end
	return { kind = "none", text = "", state = "", action = "" }
end





-- ====================================
-- ====================================
-- ======= 3/ Conversion ==============
-- ====================================
-- ====================================

--- Reads the shared keycode table for one keycode convention: its character
--- keys, then its \`extra_keys\` (the JIS and ABNT keys), marked optional: the
--- symbols file writes an optional key only when the layout types on it.
--- @param table_data table Decoded mac_keycodes.json.
--- @param convention string "iso" or "ansi".
--- @return table|nil pairs Array of { xkb_name, mac_code, optional }.
--- @return string|nil err
function M.keycodes(table_data, convention)
	local known = false
	for _, name in ipairs(table_data.conventions or {}) do
		if name == convention then known = true end
	end
	if not known then return nil, "unknown keycode convention '" .. tostring(convention) .. "'" end
	local pairs_out = {}
	for _, key in ipairs(table_data.keys) do
		local mac = key.mac
		pairs_out[#pairs_out + 1] = { key.xkb, type(mac) == "table" and mac[convention] or mac }
	end
	for _, key in ipairs(table_data.extra_keys or {}) do
		pairs_out[#pairs_out + 1] = { key.xkb, key.mac, true }
	end
	return pairs_out
end

local Converter = {}
Converter.__index = Converter

--- The levels and key type a conversion writes: the seven-level type, or the
--- eleven-level one when the source holds a modifier on XKB's fifth level.
--- @param level5 table|nil { keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" }... } }
--- @return table { name, levels }
function M.level_plan(level5)
	if level5 == nil then return { name = TYPE_NAME, levels = XKB_LEVELS } end
	if type(level5.keys) ~= "table" or #level5.keys == 0 then fail("the fifth level has no key") end
	for _, key in ipairs(level5.keys) do
		if type(key.xkb) ~= "string" or not key.xkb:match("^%u[%u%d]*$") then fail("a fifth-level key needs an XKB key name") end
		if not LEVEL5_KEYSYMS[key.keysym] then fail("a fifth-level key types ISO_Level5_Shift or ISO_Level5_Lock") end
	end
	local levels = {}
	for index, tokens in ipairs(XKB_LEVELS) do levels[index] = tokens end
	for _, level in ipairs(LEVEL5_LEVELS) do levels[#levels + 1] = level[1] end
	return { name = LEVEL5_TYPE_NAME, levels = levels }
end

--- The types file a conversion ships: the shipped one, with the eleven-level
--- type written from its seven-level type when the fifth level is used.
--- @param types string Shipped xkb_types.txt.
--- @param level5 table|nil As M.level_plan.
--- @return string types
function M.types_text(types, level5)
	if level5 == nil then return types end
	local start = types:find('type%s+"' .. TYPE_NAME .. '"%s*{')
	if not start then fail("the types file has no " .. TYPE_NAME .. " type") end
	local stop = select(2, types:find("\\n%s*};", start))
	if not stop then fail("the " .. TYPE_NAME .. " type is not closed") end
	local block = types:sub(start, stop)
	block = block:gsub('"' .. TYPE_NAME .. '"', '"' .. LEVEL5_TYPE_NAME .. '"', 1)
	local modifiers_found
	block, modifiers_found = block:gsub("(modifiers%s*=%s*[^;]-LevelThree)", "%1 + LevelFive", 1)
	if modifiers_found ~= 1 then fail("the " .. TYPE_NAME .. " type has no LevelThree modifiers line") end
	-- Integer levels: xkbcomp names only Level1 to Level8.
	local maps, names = {}, {}
	for offset, level in ipairs(LEVEL5_LEVELS) do
		local number = #XKB_LEVELS + offset
		maps[#maps + 1] = string.format("        map[%s] = %d;", level[2], number)
		maps[#maps + 1] = string.format("        map[Lock + %s] = %d;", level[2], number)
		names[#names + 1] = string.format('        level_name[%d] = "%s";', number, level[3])
	end
	local last_map = 0
	for position in block:gmatch("()map%[[^\\n]*\\n") do last_map = position end
	local map_end = block:find("\\n", last_map, true)
	block = block:sub(1, map_end) .. table.concat(maps, "\\n") .. "\\n" .. block:sub(map_end + 1)
	local last_name = 0
	for position in block:gmatch("()level_name%[[^\\n]*\\n") do last_name = position end
	if last_name == 0 then fail("the " .. TYPE_NAME .. " type has no level names") end
	local name_end = block:find("\\n", last_name, true)
	block = block:sub(1, name_end) .. table.concat(names, "\\n") .. "\\n" .. block:sub(name_end + 1)
	return types:sub(1, stop) .. "\\n\\n    " .. block .. types:sub(stop + 1)
end

local function new_converter(layout, keycodes, hints, keysyms, private_states, plan)
	local self = setmetatable({}, Converter)
	self.layout = layout
	self.type_name = plan.name
	self.levels = plan.levels
	-- Dead states whose trigger is borrowed instead of standard, see M.convert.
	self.private_states = private_states
	self.keycodes = keycodes
	self.keysyms = keysyms
	self.base_level_only = set_of(hints.base_level_only or {})
	self.level_indices = {}
	for level, modifiers in ipairs(plan.levels) do
		self.level_indices[level] = key_map_index(layout, set_of(modifiers))
	end
	-- Insertion order matters: XCompose lists these in this order.
	self.borrowed = ordered()
	for _, pair in ipairs(hints.keysym_overrides or {}) do self.borrowed.set(pair[1], pair[2]) end
	self.grid = {}
	for _, key in ipairs(keycodes) do
		local cells = {}
		for level, index in ipairs(self.level_indices) do cells[level] = resolve(layout, index, key[2]) end
		self.grid[key[1]] = cells
	end
	for _, cells in pairs(self.grid) do
		for level = 2, #cells do
			local cell = cells[level]
			if cell.kind == "text" and self.base_level_only[cell.text] and ulen(cell.action) == 1 then
				cell.text = cell.action
			end
		end
	end
	self.taken = {}
	for _, cells in pairs(self.grid) do
		for _, cell in ipairs(cells) do
			if cell.kind == "text" and ulen(cell.text) == 1 and not self.borrowed.has(cell.text) then
				self.taken[self.keysyms[cell.text] or unicode_keysym(cell.text)] = true
			end
		end
	end
	for _, keysym in pairs(self.borrowed.values) do self.taken[keysym] = true end
	self.dead_triggers = {}
	self.dead_trigger_values = {}
	self.dead_trigger_states = {}
	self.swapped = {}
	return self
end

function Converter:borrow()
	for _, keysym in ipairs(BORROWED_KEYSYMS) do
		if not self.taken[keysym] then
			self.taken[keysym] = true
			return keysym
		end
	end
	local code = PRIVATE_USE_FIRST
	while self.taken[string.format("U%X", code)] do code = code + 1 end
	local keysym = string.format("U%X", code)
	self.taken[keysym] = true
	return keysym
end

--- Keysym typing \`text\`; borrows one for multi-character outputs.
function Converter:text_keysym(text)
	if self.borrowed.has(text) then return self.borrowed.get(text) end
	if ulen(text) >= 2 then
		local keysym = self:borrow()
		self.borrowed.set(text, keysym)
		return keysym
	end
	return self.keysyms[text] or unicode_keysym(text)
end

--- Keysym naming the character an action types from the neutral state; used for the
--- key pressed inside a dead-key state.
function Converter:base_keysym(action_id)
	local action = self.layout.actions[action_id]
	local text = action_id
	if action ~= nil and ulen(action_id) ~= 1 then
		local when = action.whens.none
		local output, next_state = when and when.output, when and when.next
		if next_state ~= nil and next_state ~= "" then
			local terminator = self.layout.terminators[next_state] or ""
			text = terminator ~= "" and terminator or action_id
		elseif output ~= nil and output ~= "" then
			text = output
		end
	end
	if self.borrowed.has(text) then return self.borrowed.get(text) end
	if ulen(text) == 1 then return self.keysyms[text] or unicode_keysym(text) end
	return self.keysyms[text] or text
end

--- Keysyms ending a Compose sequence for \`action_id\` in a dead-key state.
--- A key pressed inside a dead-key state sends what it sends from the neutral state: a
--- dead key sends its own dead keysym, and an action whose one-character id is not
--- what it types sends its output. Naming only base_keysym left those untypable and
--- made a plain action and a dead-key action with the same base keysym collide. The
--- base keysym stays first when a key sends it; a dead key also using the action adds
--- its trigger; an action no key uses keeps its base keysym, unless a key sends it: the action is
--- then the keypad's, whose results are not the main key's (Optimot). A base_level_only key
--- (Ergopti+'s magic key) also adds the keysym its base level sends: inside a dead
--- state macOS types the action's output for it. Twin of state_keysyms in
--- keylayout_to_xkb.py.
function Converter:state_keysyms(action_id)
	local typed = self:keysyms_typing_action(action_id)
	local base = self:base_keysym(action_id)
	if #typed == 0 then return self.sent_keysyms[base] and {} or { base } end
	local has_base = false
	for _, keysym in ipairs(typed) do if keysym == base then has_base = true end end
	if not has_base then return typed end
	local result = { base }
	for _, keysym in ipairs(typed) do
		if keysym ~= base and (self.dead_trigger_values[keysym] or self:is_base_level_only_keysym(keysym)) then
			result[#result + 1] = keysym
		end
	end
	return result
end

--- True when \`keysym\` is what a base_level_only text (the magic key) types.
function Converter:is_base_level_only_keysym(keysym)
	for text in pairs(self.base_level_only) do
		if ulen(text) == 1 and self:text_keysym(text) == keysym then return true end
	end
	return false
end

--- Keysym a dead key entering \`state\` produces.
function Converter:dead_trigger(state)
	if self.dead_triggers[state] ~= nil then return self.dead_triggers[state] end
	local terminator = self.layout.terminators[state] or ""
	local keysym = nil
	if self.private_states[state] then
		keysym = nil
	elseif self.borrowed.has(terminator) then
		keysym = self.borrowed.get(terminator)
	elseif KNOWN_DEAD_KEYSYMS["dead_" .. state] then
		keysym = "dead_" .. state
	elseif DEAD_KEYSYMS_BY_TERMINATOR[terminator] then
		keysym = DEAD_KEYSYMS_BY_TERMINATOR[terminator]
	elseif ulen(terminator) == 1 and self.keysyms[terminator] then
		local named = self.keysyms[terminator]
		if not self.taken[named] then keysym = named end
	end
	if keysym == nil or self.dead_trigger_values[keysym] then keysym = self:borrow() end
	self.taken[keysym] = true
	self.dead_triggers[state] = keysym
	self.dead_trigger_values[keysym] = true
	self.dead_trigger_states[#self.dead_trigger_states + 1] = state
	return keysym
end

function Converter:cell_keysym(cell)
	if cell.kind == "dead" then return self:dead_trigger(cell.state) end
	if cell.kind == "text" then return self:text_keysym(cell.text) end
	return nil
end

--- Keysyms of every key/level whose <key> uses \`action_id\`.
function Converter:keysyms_typing_action(action_id)
	if self.action_keysyms == nil then
		local by_action, seen, sent = {}, {}, {}
		for _, key in ipairs(self.keycodes) do
			for level in ipairs(self.level_indices) do
				-- A key that traded levels holds at grid level L what its keyMap selects for the partner.
				local source = self.swapped[key[1]] and ROW_LEVEL_PARTNER[level] or level
				local entry = key_entry(self.layout, self.layout.canonical.map_set, self.level_indices[source], key[2], 0)
				if entry ~= nil and entry[1] == "action" then
					local keysym = self:cell_keysym(self.grid[key[1]][level])
					by_action[entry[2]] = by_action[entry[2]] or {}
					seen[entry[2]] = seen[entry[2]] or {}
					if keysym and not seen[entry[2]][keysym] then
						seen[entry[2]][keysym], sent[keysym] = true, true
						table.insert(by_action[entry[2]], keysym)
					end
				end
			end
		end
		self.action_keysyms, self.sent_keysyms = by_action, sent
	end
	return self.action_keysyms[action_id] or {}
end

--- Keysym sequences entering each dead-key state, chains included. Fills \`unheld_states\`: the
--- states a key types in without leaving the dead key (Optimot's superscript), which Compose
--- cannot hold: a sequence ends with what it types, so on Linux such a mode works once.
function Converter:dead_sequences()
	local sequences, seen = {}, {}
	local unheld = {}
	local function add(state, sequence)
		local key = table.concat(sequence, "\\0")
		sequences[state] = sequences[state] or {}
		seen[state] = seen[state] or {}
		if seen[state][key] then return false end
		seen[state][key] = true
		table.insert(sequences[state], sequence)
		return true
	end
	for _, key in ipairs(self.keycodes) do
		for _, cell in ipairs(self.grid[key[1]]) do
			if cell.kind == "dead" then add(cell.state, { self:dead_trigger(cell.state) }) end
		end
	end
	-- A chained dead key is an action that, inside state P, moves to state S.
	-- Iterate to a fixed point so chains of any length are found. An action that also types
	-- is no chain: a longer sequence would hide its text, or chain without end by staying in P.
	local changed, rounds = true, 0
	local ids = {}
	for _, id in ipairs(self.layout.action_ids) do ids[#ids + 1] = id end
	table.sort(ids)
	local longest = DeadKeyChains.longest_sequences(TableUtil.sorted_keys(sequences), ids, self.layout.actions,
		function(id) return #self:keysyms_typing_action(id) > 0 end, is_printable)
	while changed do
		rounds = rounds + 1
		if rounds > 16 then fail("dead-key chains do not terminate") end
		changed = false
		for _, action_id in ipairs(ids) do
			local action = self.layout.actions[action_id]
			for _, when in ipairs(action.list) do
				local state, next_state = when.state, when.next
				local chains = state ~= "none" and next_state ~= nil and next_state ~= "" and sequences[state] ~= nil
				if chains and is_printable(when.output or "") then
					unheld[state] = true
				elseif chains then
					local prefixes = {}
					local most = longest and longest[next_state] or math.huge
					for _, prefix in ipairs(sequences[state]) do if #prefix < most then prefixes[#prefixes + 1] = prefix end end
					for _, prefix in ipairs(prefixes) do
						for _, keysym in ipairs(self:keysyms_typing_action(action_id)) do
							local candidate = {}
							for i, item in ipairs(prefix) do candidate[i] = item end
							candidate[#candidate + 1] = keysym
							if add(next_state, candidate) then changed = true end
						end
					end
				end
			end
		end
	end
	self.unheld_states = TableUtil.sorted_keys(unheld)
	return sequences
end

--- The XKB symbols file.
--- @param level5_keys table|nil { { xkb, keysym }... }: the keys holding the fifth level.
function Converter:symbols(template, layout_id, display_name, level5_keys)
	local text = template:gsub('xkb_symbols%s+"[^"]+"', function() return 'xkb_symbols "' .. layout_id .. '"' end)
	text = text:gsub('name%[Group1%]%s*=%s*"[^"]+";', function() return 'name[Group1] = "' .. display_name .. '";' end)
	-- Optional keys the template has no line for, written after its level3 include.
	local added = {}
	for _, key in ipairs(self.keycodes) do
		local xkb = key[1]
		local names, comments = {}, {}
		local types_something = false
		for _, cell in ipairs(self.grid[xkb]) do
			if cell.kind ~= "none" then types_something = true end
		end
		for _, cell in ipairs(self.grid[xkb]) do
			names[#names + 1] = self:cell_keysym(cell) or NO_SYMBOL
			local shown = cell.kind ~= "none" and cell.text or ""
			comments[#comments + 1] = ulen(shown) >= 2 and ('"' .. shown .. '"') or shown
		end
		local line = string.format('key <%s> { type[group1] = "%s", [%s] }; // %s',
			xkb, self.type_name, table.concat(names, ", "), table.concat(comments, " "))
		-- Exactly one \`key <XXXX>[^\\n]*;\` match: from the key to the last ";" of its line.
		local needle = "key <" .. xkb .. ">"
		local matches, from = {}, 1
		while true do
			local s, e = text:find(needle, from, true)
			if not s then break end
			local eol = text:find("\\n", e + 1, true) or (#text + 1)
			local last_semicolon = nil
			for position = e + 1, eol - 1 do
				if text:byte(position) == 59 then last_semicolon = position end
			end
			if last_semicolon then
				matches[#matches + 1] = { s, last_semicolon }
				from = last_semicolon + 1
			else
				from = e + 1
			end
		end
		if key[3] and #matches == 0 then
			-- A JIS or ABNT key: written only when the layout types on it.
			if types_something then added[#added + 1] = "\\n\\t" .. line end
		else
			if #matches ~= 1 then fail("the symbols template has no single line for <" .. xkb .. ">") end
			text = text:sub(1, matches[1][1] - 1) .. line .. text:sub(matches[1][2] + 1)
		end
	end
	if #added > 0 or level5_keys ~= nil then
		-- After the template's level3 include, so a later include cannot take them back.
		local close = nil
		for position in text:gmatch("()\\n};") do close = position end
		if close == nil then fail("the symbols template has no closing };") end
		local lines = {}
		for _, line in ipairs(added) do lines[#lines + 1] = line end
		for _, key in ipairs(level5_keys or {}) do
			if self.grid[key.xkb] ~= nil then fail("<" .. key.xkb .. "> types characters and cannot hold the fifth level") end
			-- No explicit type: XKB gives a one-keysym key ONE_LEVEL, and the installer
			-- checks every type the symbols name against the shipped types file.
			lines[#lines + 1] = string.format("\\n\\tkey <%s> { [ %s ] };", key.xkb, key.keysym)
		end
		text = text:sub(1, close - 1) .. "\\n" .. table.concat(lines) .. text:sub(close)
	end
	return text
end

--- The XCompose file.
function Converter:compose()
	local sequences = self:dead_sequences()
	local dead_texts = {}
	for _, state in ipairs(self.dead_trigger_states) do dead_texts[self.layout.terminators[state] or ""] = true end
	local lines = {}
	for _, text in ipairs(self.borrowed.keys) do
		local keysym = self.borrowed.get(text)
		if not (dead_texts[text] and self.dead_trigger_values[keysym]) then
			lines[#lines + 1] = "<" .. keysym .. "> : " .. compose_string(text)
		end
	end
	lines[#lines + 1] = ""

	local outputs = {}
	for _, action_id in ipairs(self.layout.action_ids) do
		for _, when in ipairs(self.layout.actions[action_id].list) do
			if when.state ~= "none" and when.output ~= nil and when.output ~= "" then
				outputs[when.state] = outputs[when.state] or {}
				table.insert(outputs[when.state], { action_id, when.output })
			end
		end
	end

	local explicit = self:explicit_state_keysyms()
	local chain_heads = {}
	for _, seqs in pairs(sequences) do
		for _, seq in ipairs(seqs) do chain_heads[table.concat(seq, " ")] = true end
	end
	local first = true
	local emitted = {}
	local conflicts = {}
	for _, state in ipairs(TableUtil.sorted_keys(outputs)) do
		if sequences[state] ~= nil then
			sort_pairs(outputs[state])
			local terminator = self.layout.terminators[state] or ""
			for _, prefix in ipairs(sequences[state]) do
				if not first then lines[#lines + 1] = "" end
				first = false
				local head_parts = {}
				for i, keysym in ipairs(prefix) do head_parts[i] = "<" .. keysym .. ">" end
				local head = table.concat(head_parts, " ")
				lines[#lines + 1] = head .. "\\t: " .. compose_string(self.layout.terminators[state] or "")
				for _, item in ipairs(outputs[state]) do
					for _, keysym in ipairs(self:state_keysyms(item[1])) do
						local sequence = head .. " <" .. keysym .. ">"
						if emitted[sequence] ~= nil then
							if emitted[sequence] ~= item[2] then
								conflicts[#conflicts + 1] = { sequence, emitted[sequence], item[2] }
							end
						else
							emitted[sequence] = item[2]
							lines[#lines + 1] = sequence .. "\\t: " .. compose_string(item[2])
						end
					end
				end
				if is_printable(terminator) then
					local explicit_here = explicit[state] or {}
					local prefix_key = table.concat(prefix, " ")
					for _, pair in ipairs(self:typed_texts()) do
						local keysym, text = pair[1], pair[2]
						local sequence = head .. " <" .. keysym .. ">"
						if emitted[sequence] == nil and not explicit_here[keysym]
							and not chain_heads[prefix_key .. " " .. keysym] then
							emitted[sequence] = terminator .. text
							lines[#lines + 1] = sequence .. "\\t: " .. compose_string(terminator .. text)
						end
					end
				end
			end
		end
	end
	self.conflicts = conflicts
	self.emitted = emitted
	return 'include "%L"\\n\\n' .. table.concat(prefixes_before_extensions(lines), "\\n") .. "\\n"
end

--- Dead states starting a written sequence the locale Compose table extends.
--- @param extended table Set of space-joined keysym sequences.
--- @return table states Array of state names, sorted.
function Converter:shadowed_states(extended)
	local by_trigger = {}
	for state, keysym in pairs(self.dead_triggers) do by_trigger[keysym] = state end
	local found = {}
	for sequence in pairs(self.emitted) do
		local keysyms = {}
		for keysym in sequence:gmatch("<([^>]+)>") do keysyms[#keysyms + 1] = keysym end
		local state = by_trigger[keysyms[1]]
		if extended[table.concat(keysyms, " ")] and state ~= nil and not self.private_states[state] then
			found[#found + 1] = state
		end
	end
	table.sort(found)
	return found
end

--- { keysym, text } of every key/level typing text, in keyboard order. Inside a dead
--- state macOS types the dead key's terminator then what a key with no composition
--- there types; compose() writes that fallback explicitly, since native Compose would
--- cancel the sequence instead. Twin of _typed_texts in keylayout_to_xkb.py.
function Converter:typed_texts()
	local found, seen = {}, {}
	for _, key in ipairs(self.keycodes) do
		for _, cell in ipairs(self.grid[key[1]]) do
			if cell.kind == "text" then
				local keysym = self:text_keysym(cell.text)
				if not seen[keysym] then
					seen[keysym] = true
					found[#found + 1] = { keysym, cell.text }
				end
			end
		end
	end
	return found
end

--- State -> set of keysyms whose action the .keylayout defines in that state: an
--- explicit <when>, even one typing nothing or chaining, never gets the terminator
--- fallback. Twin of _explicit_state_keysyms in keylayout_to_xkb.py.
function Converter:explicit_state_keysyms()
	local explicit = {}
	for _, action_id in ipairs(self.layout.action_ids) do
		for _, when in ipairs(self.layout.actions[action_id].list) do
			if when.state ~= "none" then
				explicit[when.state] = explicit[when.state] or {}
				for _, keysym in ipairs(self:state_keysyms(action_id)) do explicit[when.state][keysym] = true end
			end
		end
	end
	return explicit
end

--- The policy descriptor of a grid cell, as layouts/engine/layout/number_row_policy.lua reads it.
function Converter:row_descriptor(cell)
	if cell.kind == "text" then return { Kind = "text", Text = cell.text } end
	if cell.kind == "dead" then
		local terminator = self.layout.terminators[cell.state]
		return { Kind = "dead", Action = cell.action ~= "" and cell.action or cell.state, State = cell.state,
			Text = (terminator ~= nil and terminator ~= "") and terminator or cell.state }
	end
	return nil
end

--- Applies the number-row options: the unshifted and Shift cells of the digit keys
--- (and of the edge keys when asked and possible) trade places, with the Caps pair,
--- by the rule Windows applies (layouts/engine/layout/number_row_policy.lua, one rule for the
--- drivers). A choice the layout cannot take changes nothing and says why.
--- @param rows table { order = "native"|"digits"|"symbols", edges = boolean }
--- @return table { order, reason, edges = { stored, applies, reason } }
function Converter:apply_rows(rows)
	local Policy = require("layouts.engine.layout.number_row_policy")
	local stored = Policy.mode(rows.order) or "native"
	local edges_stored = rows.edges == true
	local function levels_of(names)
		local list = {}
		for index, name in ipairs(names) do
			local cells = self.grid[name]
			if cells == nil then fail("the key table has no <" .. name .. "> for the number-row options") end
			list[index] = { plain = self:row_descriptor(cells[1]), shift = self:row_descriptor(cells[3]) }
		end
		return list
	end
	local effective = Policy.effective(stored, Policy.availability(levels_of(ROW_DIGIT_KEYS)))
	local edges_reason = edges_stored and Policy.edges_availability(levels_of(ROW_EDGE_KEYS), effective.mode) or ""
	local edges_apply = edges_stored and edges_reason == ""
	local function swap(name)
		local cells = self.grid[name]
		-- Shift takes the unshifted cell and the other way round. Caps takes what the key
		-- typed with Shift and Caps (the digit of a symbols-first row stays under Caps), and
		-- Shift+Caps follows Shift, as the composer's Shift keyMap does (anyShift caps?).
		cells[1], cells[3] = cells[3], cells[1]
		cells[2] = cells[4]
		cells[4] = cells[3]
		self.swapped[name] = true
	end
	if effective.mode ~= "native" then
		for _, name in ipairs(ROW_DIGIT_KEYS) do swap(name) end
		if edges_apply then for _, name in ipairs(ROW_EDGE_KEYS) do swap(name) end end
	end
	return { order = effective.mode, reason = effective.reason,
		edges = { stored = edges_stored, applies = edges_apply, reason = edges_stored and edges_reason or "" } }
end

-- macOS codes of the numeric keypad, which XKB keeps (KEYPAD_CODES in the Python twin).
local KEYPAD_FIRST, KEYPAD_LAST = 65, 92

--- Codes of keys the layout defines (a typing output or an action) that the
--- keycode table names no XKB key for, keypad excepted, ascending. Twin of
--- unplaced_codes in keylayout_to_xkb.py.
--- @param canonical table
--- @param keycodes table Array of { xkb_name, mac_code }.
--- @return table codes
local function unplaced_codes(canonical, keycodes)
	local placed, found, codes = {}, {}, {}
	for _, key in ipairs(keycodes) do placed[key[2]] = true end
	for _, set in ipairs(canonical.key_map_sets or {}) do
		for _, map in ipairs(set.key_maps or {}) do
			for _, key in ipairs(map.keys or {}) do
				local code = key.code
				if not placed[code] and not (code >= KEYPAD_FIRST and code <= KEYPAD_LAST) and not found[code]
					and (key.action ~= nil or (type(key.output) == "string" and is_printable(key.output))) then
					found[code] = true
					codes[#codes + 1] = code
				end
			end
		end
	end
	table.sort(codes)
	return codes
end

--- One conversion pass with the given private dead states (see M.convert).
local function convert_once(canonical, options, private_states)
	local converter
	local ok, result = pcall(function()
		local layout = index_layout(canonical)
		local plan = M.level_plan(options.level5)
		converter = new_converter(layout, options.keycodes, options.hints or {}, options.keysyms, private_states, plan)
		local rows_report = options.rows ~= nil and converter:apply_rows(options.rows) or nil
		-- Dead triggers first, in state order, so borrowed keysyms do not depend on the
		-- order keys happen to be listed in.
		local states, seen = {}, {}
		for _, key in ipairs(options.keycodes) do
			for _, cell in ipairs(converter.grid[key[1]]) do
				if cell.kind == "dead" and not seen[cell.state] then
					seen[cell.state] = true
					states[#states + 1] = cell.state
				end
			end
		end
		table.sort(states)
		for _, state in ipairs(states) do converter:dead_trigger(state) end
		local symbols_text = converter:symbols(options.template, options.layout_id, options.display_name,
			options.level5 and options.level5.keys)
		local compose_text = converter:compose()
		return {
			symbols_text = symbols_text,
			compose_text = compose_text,
			conflicts = converter.conflicts,
			unheld_states = converter.unheld_states,
			unplaced = unplaced_codes(canonical, options.keycodes),
			rows = rows_report,
		}
	end)
	if ok then return result, nil, converter end
	if type(result) == "table" and result.keylayout_error then return nil, result.keylayout_error end
	error(result, 0)
end

--- Converts a canonical keylayout to XKB symbols and XCompose text.
--- @param canonical table The schema-1 form (layouts/engine/composer/keylayout.lua).
--- @param options table {
---   keycodes = array of { xkb_name, mac_code } (M.keycodes),
---   keysyms = table character -> keysym name (key_sym.json "keysyms"),
---   template = string (xkb_symbols.txt),
---   layout_id = string (letters, digits, "_"), display_name = string,
---   locale_extended_prefixes = array of space-joined keysym sequences the locale
---     Compose table extends (key_sym.json "locale_extended_prefixes"),
---   hints = { keysym_overrides = { {text, keysym}... }, base_level_only = { text... } } | nil,
---   level5 = { keys = { { xkb, keysym }... } } | nil: the fifth level, see M.level_plan }
--- @return table|nil result { symbols_text, compose_text, conflicts, unheld_states, unplaced }
--- @return string|nil err
function M.convert(canonical, options)
	if type(canonical) ~= "table" or canonical.schema ~= 1 then return nil, "canonical keylayout must be schema 1" end
	if not tostring(options.layout_id):match("^[A-Za-z0-9_]+$") then
		return nil, "layout id '" .. tostring(options.layout_id) .. "' must be letters, digits and _"
	end
	if type(options.locale_extended_prefixes) ~= "table" then
		return nil, "the locale-extended Compose prefixes (key_sym.json) are required"
	end
	local extended = set_of(options.locale_extended_prefixes)
	-- The table starts with include "%L": a locale sequence longer than one of ours
	-- makes Compose skip ours (Bépo's monnaie then cedilla waits for the locale's cedi
	-- sign instead of typing ₢). The dead key starting such a sequence gets a borrowed
	-- trigger, which the locale does not extend, and the conversion runs again until no
	-- written sequence is shadowed.
	local private_states = {}
	while true do
		local result, err, converter = convert_once(canonical, options, private_states)
		if result == nil then return nil, err end
		local shadowed = converter:shadowed_states(extended)
		if #shadowed == 0 then return result end
		for _, state in ipairs(shadowed) do private_states[state] = true end
	end
end

--- Reports how the shipped XKB type projects every source modifier combination.
--- Raw key entries are compared, including action identity, so state-dependent
--- differences are reported even when the neutral text happens to be equal.
--- @param canonical table Schema-1 layout.
--- @param keycodes table Array of { xkb_name, mac_code }.
--- @param types string The types file the conversion ships (M.types_text), the owner of native level selection.
--- @param level5 table|nil As M.level_plan: the fifth level joins the compared modifiers.
--- @return table report { source_levels, modifier_differences }
function M.projection_report(canonical, keycodes, types, level5)
	local layout, native = index_layout(canonical), {}
	local plan = M.level_plan(level5)
	local function signature(tokens)
		table.sort(tokens)
		return table.concat(tokens, "+")
	end
	local start = types:find('type%s+"' .. plan.name .. '"%s*{')
	assert(start, "the types file has no " .. plan.name .. " type")
	local block = types:sub(start, (select(2, types:find("\\n%s*};", start))))
	for keys, spelled in block:gmatch("map%[([^%]]+)%]%s*=%s*(%w+)") do
		local tokens = {}
		for token in keys:gmatch("%a[%w_]*") do if token ~= "None" then tokens[#tokens + 1] = token end end
		-- A level is LevelN (xkbcomp names one to eight) or its number.
		local level = tonumber(spelled:match("^Level(%d+)$") or spelled:match("^(%d+)$"))
		assert(plan.levels[level], "unknown XKB projection level")
		native[signature(tokens)] = level
	end
	assert(native[""] == 1, "XKB type has no base mapping")
	local modifiers = { { "shift", "Shift" }, { "caps", "Lock" }, { "option", "LevelThree" }, { "control", "Control" }, { "command", "Mod4" } }
	if level5 ~= nil then modifiers[#modifiers + 1] = { LEVEL5_TOKEN, "LevelFive" } end
	local differences = {}
	for mask = 0, 2 ^ #modifiers - 1 do
		local source, target = {}, {}
		for bit, pair in ipairs(modifiers) do
			if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then source[#source + 1] = pair[1]; target[#target + 1] = pair[2] end
		end
		-- XKB's default level is one for combinations absent from the type map.
		local level = native[signature(target)] or 1
		local original = key_map_index(layout, set_of(source))
		local projected = key_map_index(layout, set_of(plan.levels[level]))
		local changed = {}
		for _, key in ipairs(keycodes) do
			local before = key_entry(layout, canonical.map_set, original, key[2], 0)
			local after = key_entry(layout, canonical.map_set, projected, key[2], 0)
			if (before == nil) ~= (after == nil) or before and after and (before[1] ~= after[1] or before[2] ~= after[2]) then changed[#changed + 1] = key[2] end
		end
		if #changed > 0 then differences[#differences + 1] = { modifiers = source, level = level, key_codes = changed } end
	end
	local empty, bound = {}, {}
	for level, modifiers_at_level in ipairs(plan.levels) do
		local index = key_map_index(layout, set_of(modifiers_at_level))
		local codes = {}
		for _, key in ipairs(keycodes) do
			local entry = key_entry(layout, canonical.map_set, index, key[2], 0)
			if entry and entry[1] == "action" then bound[entry[2]] = true end
			if resolve(layout, index, key[2]).kind == "none" then codes[#codes + 1] = key[2] end
		end
		if #codes > 0 then empty[#empty + 1] = { level = level, key_codes = codes } end
	end
	local unbound = {}
	for _, action in ipairs(canonical.actions) do
		for _, when in ipairs(action.whens) do
			if when.state ~= "none" and not bound[action.id] then unbound[#unbound + 1] = action.id; break end
		end
	end
	return { source_levels = TableUtil.deep_copy(plan.levels), modifier_differences = differences, empty_cells = empty, unbound_actions = unbound }
end

return M
`,"layouts.engine.composer.source_export":`--- _shared/layouts/engine/composer/source_export.lua

--- ==============================================================================
--- MODULE: Layout Source Export Adapter (Shared)
--- DESCRIPTION:
--- The one admission and conversion step behind the Linux XKB and Windows KLC
--- exports of a layout source: the canonical reading of its .keylayout and the
--- XKB conversion with every check that refuses a construct before any file is
--- written. The repository tool (tools/lib/layout_source_export.lua, Lua 5.4)
--- and the layout editor page (layout_editor/lua_runner.js, fengari) call it
--- with the same explicit input, so both produce the same bytes.
---
--- FEATURES & RATIONALE:
--- 1. Pure: input is a table (the .keylayout text and the converter assets), the
---    result a table the caller encodes; no file, process or host access.
--- 2. Portable: runs unchanged under LuaJIT, Lua 5.4 and fengari (Lua 5.3);
---    UTF-8 lengths go through compat.utf8, which LuaJIT also has.
--- 3. Refusals return { ok = false, reason = ... } with stable reason codes the
---    tool and the page report as they are.
--- ==============================================================================

local Json      = require("core.text.engine.json")
local Utf8      = require("core.lifecycle.engine.compat.utf8")
local TableUtil = require("core.text.engine.table_util")
local Keylayout = require("layouts.engine.composer.keylayout")
local Converter = require("layouts.engine.composer.xkb_converter")

local M = {}

--- Reads a .keylayout through the shared conversion admission.
--- @param input table { xml = string }
--- @return table { ok = true, canonical = table } or { ok = false, reason = string }
function M.read(input)
	local canonical, reason = Keylayout.parse_conversion(input.xml)
	if not canonical then return { ok = false, reason = reason } end
	return { ok = true, canonical = canonical }
end

--- Converts a .keylayout, or the canonical form a structured source compiles
--- to (layout_composer/source_compiler.js compileCanonical), into XKB symbols
--- and XCompose text with its projection report.
--- @param input table { xml | canonical, convention, layout_id, display_name, keycodes, keysyms,
---   locale_extended_prefixes, template, types, level5? } (level5: see xkb_converter.level_plan)
--- @return table { ok = true, symbols, compose, types, projection, system_key_codes } or { ok = false, reason, ... }
function M.xkb(input)
	local canonical, reason
	if input.canonical ~= nil then
		canonical, reason = Keylayout.admit_canonical(input.canonical)
	else
		canonical, reason = Keylayout.parse_conversion(input.xml)
	end
	if not canonical then return { ok = false, reason = reason } end
	local level5 = input.level5
	local planned, plan_error = pcall(Converter.level_plan, level5)
	if not planned then return { ok = false, reason = "xkb_level5_plan", detail = tostring(type(plan_error) == "table" and plan_error.keylayout_error or plan_error) } end
	local types_ok, types = pcall(Converter.types_text, input.types, level5)
	if not types_ok then return { ok = false, reason = "xkb_types", detail = tostring(type(types) == "table" and types.keylayout_error or types) } end
	local codes, code_error = Converter.keycodes(input.keycodes, input.convention)
	if not codes then return { ok = false, reason = code_error } end
	local placed, untouched = {}, {}
	for _, row in ipairs(codes) do placed[row[2]] = true end
	local function control(text)
		return text and (text:find("[%z\\1-\\31\\127]") or text:find("\\194[\\128-\\159]"))
	end
	for _, set in ipairs(canonical.key_map_sets) do
		for _, map in ipairs(set.key_maps) do
			for _, key in ipairs(map.keys) do
				if not placed[key.code] then untouched[key.code] = true
				elseif control(key.output) then return { ok = false, reason = "control_output_on_character_key", code = key.code } end
			end
		end
	end
	for _, action in ipairs(canonical.actions) do
		if control(action.id) then return { ok = false, reason = "control_action_identifier" } end
		local neutral = false
		for _, when in ipairs(action.whens) do
			if when.state == "none" then neutral = true end
			if control(when.state) or control(when.next) then return { ok = false, reason = "control_state_identifier" } end
			if control(when.output) then return { ok = false, reason = "control_output_in_action", action = action.id } end
		end
		if not neutral then return { ok = false, reason = "action_without_neutral_transition", action = action.id } end
	end
	for _, terminator in ipairs(canonical.terminators) do
		if control(terminator.state) then return { ok = false, reason = "control_state_identifier" } end
		if control(terminator.output) then return { ok = false, reason = "control_terminator", state = terminator.state } end
	end
	local projection = Converter.projection_report(canonical, codes, types, level5)
	-- A one-scalar action ID has a defined Unicode keysym fallback. An arbitrary
	-- identifier would be emitted as a raw, possibly nonexistent keysym; since no
	-- projected key types it and no keysym names it, nothing can enter its
	-- transitions on XKB (Neo's dead key held only on Mod3+Mod4), so it is left
	-- out and listed instead.
	local unreachable = {}
	for _, action in ipairs(projection.unbound_actions) do
		if Utf8.len(action) ~= 1 then unreachable[action] = true end
	end
	projection.unreachable_actions = TableUtil.sorted_keys(unreachable)
	if #projection.unreachable_actions > 0 then
		local kept = {}
		for key, value in pairs(canonical) do kept[key] = value end
		kept.actions = {}
		for _, action in ipairs(canonical.actions) do
			if not unreachable[action.id] then kept.actions[#kept.actions + 1] = action end
		end
		canonical = kept
	end
	local result, conversion_error = Converter.convert(canonical, {
		keycodes = codes, keysyms = input.keysyms, locale_extended_prefixes = input.locale_extended_prefixes,
		template = input.template, layout_id = input.layout_id, display_name = input.display_name,
		level5 = level5,
	})
	if not result then return { ok = false, reason = "xkb_conversion_failed", detail = tostring(conversion_error) } end
	if #result.conflicts > 0 then return { ok = false, reason = "compose_conflicts", conflicts = result.conflicts } end
	if #result.unplaced > 0 then return { ok = false, reason = "unplaced_character_keys", codes = result.unplaced } end
	local passthrough = TableUtil.sorted_keys(untouched)
	for index, level in ipairs(projection.source_levels) do projection.source_levels[index] = Json.array(level) end
	for _, difference in ipairs(projection.modifier_differences) do
		difference.modifiers = Json.array(difference.modifiers)
		difference.key_codes = Json.array(difference.key_codes)
	end
	for _, cells in ipairs(projection.empty_cells) do cells.key_codes = Json.array(cells.key_codes) end
	projection.source_levels = Json.array(projection.source_levels)
	projection.modifier_differences = Json.array(projection.modifier_differences)
	projection.empty_cells = Json.array(projection.empty_cells)
	projection.unbound_actions = Json.array(projection.unbound_actions)
	projection.unreachable_actions = Json.array(projection.unreachable_actions)
	return { ok = true, symbols = result.symbols_text, compose = result.compose_text, types = types,
		projection = projection, system_key_codes = Json.array(passthrough) }
end

return M
`},"keysyms":{"_comment":`Character -> XKB keysym name, extracted from /usr/include/X11/keysymdef.h. A character absent from this table is written as its Unicode keysym (U+XXXX).`,"keysyms":{"0":`0`,"1":`1`,"2":`2`,"3":`3`,"4":`4`,"5":`5`,"6":`6`,"7":`7`,"8":`8`,"9":`9`," ":`space`,"!":`exclam`,'"':`quotedbl`,"#":`numbersign`,"$":`dollar`,"%":`percent`,"&":`ampersand`,"'":`apostrophe`,"(":`parenleft`,")":`parenright`,"*":`asterisk`,"+":`plus`,",":`comma`,"-":`minus`,".":`period`,"/":`slash`,":":`colon`,";":`semicolon`,"<":`less`,"=":`equal`,">":`greater`,"?":`question`,"@":`at`,"A":`A`,"B":`B`,"C":`C`,"D":`D`,"E":`E`,"F":`F`,"G":`G`,"H":`H`,"I":`I`,"J":`J`,"K":`K`,"L":`L`,"M":`M`,"N":`N`,"O":`O`,"P":`P`,"Q":`Q`,"R":`R`,"S":`S`,"T":`T`,"U":`U`,"V":`V`,"W":`W`,"X":`X`,"Y":`Y`,"Z":`Z`,"[":`bracketleft`,"\\":`backslash`,"]":`bracketright`,"^":`asciicircum`,"_":`underscore`,"`":`grave`,"a":`a`,"b":`b`,"c":`c`,"d":`d`,"e":`e`,"f":`f`,"g":`g`,"h":`h`,"i":`i`,"j":`j`,"k":`k`,"l":`l`,"m":`m`,"n":`n`,"o":`o`,"p":`p`,"q":`q`,"r":`r`,"s":`s`,"t":`t`,"u":`u`,"v":`v`,"w":`w`,"x":`x`,"y":`y`,"z":`z`,"{":`braceleft`,"|":`bar`,"}":`braceright`,"~":`asciitilde`,"\xA0":`nobreakspace`,"¡":`exclamdown`,"¢":`cent`,"£":`sterling`,"¤":`currency`,"¥":`yen`,"¦":`brokenbar`,"§":`section`,"¨":`diaeresis`,"©":`copyright`,"ª":`ordfeminine`,"«":`guillemotleft`,"¬":`notsign`,"­":`hyphen`,"®":`registered`,"¯":`macron`,"°":`degree`,"±":`plusminus`,"²":`twosuperior`,"³":`threesuperior`,"´":`acute`,"µ":`mu`,"¶":`paragraph`,"·":`periodcentered`,"¸":`cedilla`,"¹":`onesuperior`,"º":`masculine`,"»":`guillemotright`,"¼":`onequarter`,"½":`onehalf`,"¾":`threequarters`,"¿":`questiondown`,"À":`Agrave`,"Á":`Aacute`,"Â":`Acircumflex`,"Ã":`Atilde`,"Ä":`Adiaeresis`,"Å":`Aring`,"Æ":`AE`,"Ç":`Ccedilla`,"È":`Egrave`,"É":`Eacute`,"Ê":`Ecircumflex`,"Ë":`Ediaeresis`,"Ì":`Igrave`,"Í":`Iacute`,"Î":`Icircumflex`,"Ï":`Idiaeresis`,"Ð":`Eth`,"Ñ":`Ntilde`,"Ò":`Ograve`,"Ó":`Oacute`,"Ô":`Ocircumflex`,"Õ":`Otilde`,"Ö":`Odiaeresis`,"×":`multiply`,"Ø":`Oslash`,"Ù":`Ugrave`,"Ú":`Uacute`,"Û":`Ucircumflex`,"Ü":`Udiaeresis`,"Ý":`Yacute`,"Þ":`Thorn`,"ß":`ssharp`,"à":`agrave`,"á":`aacute`,"â":`acircumflex`,"ã":`atilde`,"ä":`adiaeresis`,"å":`aring`,"æ":`ae`,"ç":`ccedilla`,"è":`egrave`,"é":`eacute`,"ê":`ecircumflex`,"ë":`ediaeresis`,"ì":`igrave`,"í":`iacute`,"î":`icircumflex`,"ï":`idiaeresis`,"ð":`eth`,"ñ":`ntilde`,"ò":`ograve`,"ó":`oacute`,"ô":`ocircumflex`,"õ":`otilde`,"ö":`odiaeresis`,"÷":`division`,"ø":`oslash`,"ù":`ugrave`,"ú":`uacute`,"û":`ucircumflex`,"ü":`udiaeresis`,"ý":`yacute`,"þ":`thorn`,"ÿ":`ydiaeresis`,"Ă":`Abreve`,"ă":`abreve`,"Ą":`Aogonek`,"ą":`aogonek`,"Ć":`Cacute`,"ć":`cacute`,"Č":`Ccaron`,"č":`ccaron`,"Ď":`Dcaron`,"ď":`dcaron`,"Đ":`Dstroke`,"đ":`dstroke`,"Ę":`Eogonek`,"ę":`eogonek`,"Ě":`Ecaron`,"ě":`ecaron`,"Ĺ":`Lacute`,"ĺ":`lacute`,"Ľ":`Lcaron`,"ľ":`lcaron`,"Ł":`Lstroke`,"ł":`lstroke`,"Ń":`Nacute`,"ń":`nacute`,"Ň":`Ncaron`,"ň":`ncaron`,"Ő":`Odoubleacute`,"ő":`odoubleacute`,"Ŕ":`Racute`,"ŕ":`racute`,"Ř":`Rcaron`,"ř":`rcaron`,"Ś":`Sacute`,"ś":`sacute`,"Ş":`Scedilla`,"ş":`scedilla`,"Š":`Scaron`,"š":`scaron`,"Ţ":`Tcedilla`,"ţ":`tcedilla`,"Ť":`Tcaron`,"ť":`tcaron`,"Ů":`Uring`,"ů":`uring`,"Ű":`Udoubleacute`,"ű":`udoubleacute`,"Ź":`Zacute`,"ź":`zacute`,"Ż":`Zabovedot`,"ż":`zabovedot`,"Ž":`Zcaron`,"ž":`zcaron`,"ˇ":`caron`,"˘":`breve`,"˙":`abovedot`,"˛":`ogonek`,"˝":`doubleacute`,"Ĉ":`Ccircumflex`,"ĉ":`ccircumflex`,"Ċ":`Cabovedot`,"ċ":`cabovedot`,"Ĝ":`Gcircumflex`,"ĝ":`gcircumflex`,"Ğ":`Gbreve`,"ğ":`gbreve`,"Ġ":`Gabovedot`,"ġ":`gabovedot`,"Ĥ":`Hcircumflex`,"ĥ":`hcircumflex`,"Ħ":`Hstroke`,"ħ":`hstroke`,"İ":`Iabovedot`,"ı":`idotless`,"Ĵ":`Jcircumflex`,"ĵ":`jcircumflex`,"Ŝ":`Scircumflex`,"ŝ":`scircumflex`,"Ŭ":`Ubreve`,"ŭ":`ubreve`,"Ā":`Amacron`,"ā":`amacron`,"Ē":`Emacron`,"ē":`emacron`,"Ė":`Eabovedot`,"ė":`eabovedot`,"Ģ":`Gcedilla`,"ģ":`gcedilla`,"Ĩ":`Itilde`,"ĩ":`itilde`,"Ī":`Imacron`,"ī":`imacron`,"Į":`Iogonek`,"į":`iogonek`,"Ķ":`Kcedilla`,"ķ":`kcedilla`,"ĸ":`kra`,"Ļ":`Lcedilla`,"ļ":`lcedilla`,"Ņ":`Ncedilla`,"ņ":`ncedilla`,"Ŋ":`ENG`,"ŋ":`eng`,"Ō":`Omacron`,"ō":`omacron`,"Ŗ":`Rcedilla`,"ŗ":`rcedilla`,"Ŧ":`Tslash`,"ŧ":`tslash`,"Ũ":`Utilde`,"ũ":`utilde`,"Ū":`Umacron`,"ū":`umacron`,"Ų":`Uogonek`,"ų":`uogonek`,"Ŵ":`Wcircumflex`,"ŵ":`wcircumflex`,"Ŷ":`Ycircumflex`,"ŷ":`ycircumflex`,"Ḃ":`Babovedot`,"ḃ":`babovedot`,"Ḋ":`Dabovedot`,"ḋ":`dabovedot`,"Ḟ":`Fabovedot`,"ḟ":`fabovedot`,"Ṁ":`Mabovedot`,"ṁ":`mabovedot`,"Ṗ":`Pabovedot`,"ṗ":`pabovedot`,"Ṡ":`Sabovedot`,"ṡ":`sabovedot`,"Ṫ":`Tabovedot`,"ṫ":`tabovedot`,"Ẁ":`Wgrave`,"ẁ":`wgrave`,"Ẃ":`Wacute`,"ẃ":`wacute`,"Ẅ":`Wdiaeresis`,"ẅ":`wdiaeresis`,"Ỳ":`Ygrave`,"ỳ":`ygrave`,"Œ":`OE`,"œ":`oe`,"Ÿ":`Ydiaeresis`,"€":`EuroSign`,"ƒ":`function`,"←":`leftarrow`,"↑":`uparrow`,"→":`rightarrow`,"↓":`downarrow`,"⇔":`ifonlyif`,"∂":`partialderivative`,"∇":`nabla`,"√":`radical`,"∝":`variation`,"∞":`infinity`,"∧":`logicaland`,"∨":`logicalor`,"∩":`intersection`,"∪":`union`,"∫":`integral`,"∴":`therefore`,"∼":`approximate`,"≃":`similarequal`,"≠":`notequal`,"≡":`identical`,"≤":`lessthanequal`,"≥":`greaterthanequal`,"⊂":`includedin`,"⊃":`includes`,"⌠":`topintegral`,"⌡":`botintegral`,"⎛":`topleftparens`,"⎝":`botleftparens`,"⎞":`toprightparens`,"⎠":`botrightparens`,"⎡":`topleftsqbracket`,"⎣":`botleftsqbracket`,"⎤":`toprightsqbracket`,"⎦":`botrightsqbracket`,"⎨":`leftmiddlecurlybrace`,"⎬":`rightmiddlecurlybrace`,"⎷":`leftradical`,"─":`horizconnector`,"│":`vertconnector`,"┌":`topleftradical`," ":`enspace`," ":`emspace`," ":`em3space`," ":`em4space`," ":`digitspace`," ":`punctspace`," ":`thinspace`," ":`hairspace`,"‒":`figdash`,"–":`endash`,"—":`emdash`,"‘":`leftsinglequotemark`,"’":`rightsinglequotemark`,"‚":`singlelowquotemark`,"“":`leftdoublequotemark`,"”":`rightdoublequotemark`,"„":`doublelowquotemark`,"†":`dagger`,"‡":`doubledagger`,"•":`enfilledcircbullet`,"‥":`doubbaselinedot`,"…":`ellipsis`,"′":`minutes`,"″":`seconds`,"‸":`caret`,"℅":`careof`,"℗":`phonographcopyright`,"℞":`prescription`,"™":`trademark`,"⅓":`onethird`,"⅔":`twothirds`,"⅕":`onefifth`,"⅖":`twofifths`,"⅗":`threefifths`,"⅘":`fourfifths`,"⅙":`onesixth`,"⅚":`fivesixths`,"⅛":`oneeighth`,"⅜":`threeeighths`,"⅝":`fiveeighths`,"⅞":`seveneighths`,"⌕":`telephonerecorder`,"␣":`signifblank`,"▪":`enfilledsqbullet`,"▫":`enopensquarebullet`,"▬":`filledrectbullet`,"▭":`openrectbullet`,"▮":`emfilledrect`,"▯":`emopenrectangle`,"▲":`filledtribulletup`,"△":`opentribulletup`,"▶":`filledrighttribullet`,"▷":`rightopentriangle`,"▼":`filledtribulletdown`,"▽":`opentribulletdown`,"◀":`filledlefttribullet`,"◁":`leftopentriangle`,"○":`emopencircle`,"●":`emfilledcircle`,"◦":`enopencircbullet`,"☆":`openstar`,"☎":`telephone`,"☓":`signaturemark`,"☜":`leftpointer`,"☞":`rightpointer`,"♀":`femalesymbol`,"♂":`malesymbol`,"♣":`club`,"♥":`heart`,"♦":`diamond`,"♭":`musicalflat`,"♯":`musicalsharp`,"✓":`checkmark`,"✗":`ballotcross`,"✝":`latincross`,"✠":`maltesecross`},"_locale_comment":`Keysym sequences (two or more, from a dead keysym) that the locale Compose table extends, extracted from libX11 1.8.7 /usr/share/X11/locale/en_US.UTF-8/Compose, which every UTF-8 locale includes. XCompose keeps the longer inherited sequence and skips a shorter rule written after it, so a converter that would end a dead-key composition on one of these gives that dead key a private trigger instead.`,"locale_extended_prefixes":[`dead_abovedot Multi_key`,`dead_abovedot Multi_key acute`,`dead_abovedot Multi_key apostrophe`,`dead_abovedot Multi_key c`,`dead_abovedot Multi_key exclam`,`dead_abovedot Multi_key f`,`dead_abovedot dead_acute`,`dead_abovedot dead_belowdot`,`dead_abovedot dead_caron`,`dead_abovedot dead_stroke`,`dead_acute Multi_key`,`dead_acute Multi_key KP_Divide`,`dead_acute Multi_key U`,`dead_acute Multi_key asciicircum`,`dead_acute Multi_key asciitilde`,`dead_acute Multi_key b`,`dead_acute Multi_key cedilla`,`dead_acute Multi_key comma`,`dead_acute Multi_key macron`,`dead_acute Multi_key o`,`dead_acute Multi_key parenleft`,`dead_acute Multi_key parenright`,`dead_acute Multi_key plus`,`dead_acute Multi_key quotedbl`,`dead_acute Multi_key slash`,`dead_acute Multi_key underscore`,`dead_acute dead_abovering`,`dead_acute dead_breve`,`dead_acute dead_cedilla`,`dead_acute dead_circumflex`,`dead_acute dead_dasia`,`dead_acute dead_diaeresis`,`dead_acute dead_horn`,`dead_acute dead_macron`,`dead_acute dead_psili`,`dead_acute dead_stroke`,`dead_acute dead_tilde`,`dead_belowdiaeresis dead_diaeresis`,`dead_belowdot Multi_key`,`dead_belowdot Multi_key plus`,`dead_belowdot dead_horn`,`dead_breve Multi_key`,`dead_breve Multi_key cedilla`,`dead_breve Multi_key comma`,`dead_breve Multi_key exclam`,`dead_breve dead_belowdot`,`dead_breve dead_cedilla`,`dead_caron Multi_key`,`dead_caron Multi_key quotedbl`,`dead_caron dead_diaeresis`,`dead_circumflex Multi_key`,`dead_circumflex Multi_key S`,`dead_circumflex Multi_key T`,`dead_circumflex Multi_key exclam`,`dead_circumflex Multi_key s`,`dead_circumflex Multi_key t`,`dead_circumflex Multi_key underscore`,`dead_circumflex dead_acute`,`dead_circumflex dead_belowdot`,`dead_circumflex dead_grave`,`dead_circumflex dead_hook`,`dead_currency dead_cedilla`,`dead_diaeresis Multi_key`,`dead_diaeresis Multi_key asciitilde`,`dead_diaeresis Multi_key macron`,`dead_diaeresis Multi_key underscore`,`dead_diaeresis dead_acute`,`dead_diaeresis dead_belowdiaeresis`,`dead_diaeresis dead_macron`,`dead_diaeresis dead_tilde`,`dead_grave Multi_key`,`dead_grave Multi_key U`,`dead_grave Multi_key asciicircum`,`dead_grave Multi_key b`,`dead_grave Multi_key macron`,`dead_grave Multi_key parenleft`,`dead_grave Multi_key parenright`,`dead_grave Multi_key plus`,`dead_grave Multi_key quotedbl`,`dead_grave Multi_key underscore`,`dead_grave dead_breve`,`dead_grave dead_circumflex`,`dead_grave dead_dasia`,`dead_grave dead_diaeresis`,`dead_grave dead_horn`,`dead_grave dead_macron`,`dead_grave dead_psili`,`dead_grave dead_tilde`,`dead_greek dead_hook`,`dead_greek dead_macron`,`dead_greek dead_stroke`,`dead_hook Multi_key`,`dead_hook Multi_key U`,`dead_hook Multi_key asciicircum`,`dead_hook Multi_key b`,`dead_hook Multi_key plus`,`dead_hook dead_breve`,`dead_hook dead_circumflex`,`dead_hook dead_greek`,`dead_hook dead_horn`,`dead_horn dead_belowdot`,`dead_iota Multi_key`,`dead_iota Multi_key apostrophe`,`dead_iota Multi_key apostrophe dead_dasia`,`dead_iota Multi_key apostrophe dead_psili`,`dead_iota Multi_key apostrophe parenleft`,`dead_iota Multi_key apostrophe parenright`,`dead_iota Multi_key asciitilde`,`dead_iota Multi_key asciitilde dead_dasia`,`dead_iota Multi_key asciitilde dead_psili`,`dead_iota Multi_key asciitilde parenleft`,`dead_iota Multi_key asciitilde parenright`,`dead_iota Multi_key grave`,`dead_iota Multi_key grave dead_dasia`,`dead_iota Multi_key grave dead_psili`,`dead_iota Multi_key grave parenleft`,`dead_iota Multi_key grave parenright`,`dead_iota Multi_key parenleft`,`dead_iota Multi_key parenright`,`dead_iota dead_acute`,`dead_iota dead_acute Multi_key`,`dead_iota dead_acute Multi_key parenleft`,`dead_iota dead_acute Multi_key parenright`,`dead_iota dead_acute dead_dasia`,`dead_iota dead_acute dead_psili`,`dead_iota dead_dasia`,`dead_iota dead_grave`,`dead_iota dead_grave Multi_key`,`dead_iota dead_grave Multi_key parenleft`,`dead_iota dead_grave Multi_key parenright`,`dead_iota dead_grave dead_dasia`,`dead_iota dead_grave dead_psili`,`dead_iota dead_psili`,`dead_iota dead_tilde`,`dead_iota dead_tilde Multi_key`,`dead_iota dead_tilde Multi_key parenleft`,`dead_iota dead_tilde Multi_key parenright`,`dead_iota dead_tilde dead_dasia`,`dead_iota dead_tilde dead_psili`,`dead_macron Multi_key`,`dead_macron Multi_key asciitilde`,`dead_macron Multi_key exclam`,`dead_macron Multi_key period`,`dead_macron Multi_key quotedbl`,`dead_macron Multi_key semicolon`,`dead_macron dead_abovedot`,`dead_macron dead_belowdot`,`dead_macron dead_diaeresis`,`dead_macron dead_greek`,`dead_macron dead_ogonek`,`dead_macron dead_tilde`,`dead_stroke dead_abovedot`,`dead_stroke dead_acute`,`dead_stroke dead_greek`,`dead_tilde Multi_key`,`dead_tilde Multi_key U`,`dead_tilde Multi_key asciicircum`,`dead_tilde Multi_key b`,`dead_tilde Multi_key parenleft`,`dead_tilde Multi_key parenright`,`dead_tilde Multi_key plus`,`dead_tilde Multi_key quotedbl`,`dead_tilde dead_breve`,`dead_tilde dead_circumflex`,`dead_tilde dead_dasia`,`dead_tilde dead_diaeresis`,`dead_tilde dead_horn`,`dead_tilde dead_psili`]},"template":`partial alphanumeric_keys
xkb_symbols "ergopti" {

	name[Group1]= "Français — Ergopti";

	include "latin"

        // Space bar
        key <SPCE> { [] };

        // Digits
        key <TLDE> { [] };
        key <AE01> { [] };
        key <AE02> { [] };
        key <AE03> { [] };
        key <AE04> { [] };
        key <AE05> { [] };
        key <AE06> { [] };
        key <AE07> { [] };
        key <AE08> { [] };
        key <AE09> { [] };
        key <AE10> { [] };
        key <AE11> { [] };
        key <AE12> { [] };

        // Letters — Row 1/3
        key <AD01> { [] };
        key <AD02> { [] };
        key <AD03> { [] };
        key <AD04> { [] };
        key <AD05> { [] };
        key <AD06> { [] };
        key <AD07> { [] };
        key <AD08> { [] };
        key <AD09> { [] };
        key <AD10> { [] };
        key <AD11> { [] };
        key <AD12> { [] };

        // Letters — Row 2/3
        key <AC01> { [] };
        key <AC02> { [] };
        key <AC03> { [] };
        key <AC04> { [] };
        key <AC05> { [] };
        key <AC06> { [] };
        key <AC07> { [] };
        key <AC08> { [] };
        key <AC09> { [] };
        key <AC10> { [] };
        key <AC11> { [] };
        key <BKSL> { [] };

        // Letters — Row 3/3
        key <LSGT> { [] };
        key <AB01> { [] };
        key <AB02> { [] };
        key <AB03> { [] };
        key <AB04> { [] };
        key <AB05> { [] };
        key <AB06> { [] };
        key <AB07> { [] };
        key <AB08> { [] };
        key <AB09> { [] };
        key <AB10> { [] };

	include "level3(ralt_switch)"
};`,"types":`xkb_types         { 
    include "complete"

    type "ERGOPTI_SEVEN_LEVEL" {
        modifiers = Shift + Lock + LevelThree + Control + Alt + Mod4;

        // ==============================
        // ======= Level mappings =======
        // ==============================

        map[None]                               = Level1;

        // Level 2: CapsLock only
        map[Lock]                               = Level2;

        // Level 3: Shift only
        map[Shift]                              = Level3;

        // Level 4: CapsLock + Shift
        map[Lock + Shift]                       = Level4;

        // Level 5: Other modifiers (Control, Alt, Super)
        map[Alt]                                = Level5;
        map[Control]                            = Level5;
        map[Mod4]                               = Level5;
        map[Control + Alt]                      = Level5;
        map[Control + Mod4]                     = Level5;
        map[Alt + Mod4]                         = Level5;
        map[Control + Alt + Mod4]               = Level5;
        map[Shift + Alt]                        = Level5;
        map[Shift + Control]                    = Level5;
        map[Shift + Mod4]                       = Level5;
        map[Shift + Control + Alt]              = Level5;
        map[Shift + Control + Mod4]             = Level5;
        map[Shift + Alt + Mod4]                 = Level5;
        map[Shift + Control + Alt + Mod4]       = Level5;

        // Level 6: AltGr (LevelThree)
        map[LevelThree]                         = Level6;
        map[Lock + LevelThree]                  = Level6;

        // Level 7: Shift + AltGr
        map[Shift + LevelThree]                 = Level7;
        map[Lock + Shift + LevelThree]          = Level7;

        // =====================================
        // ======= Modifier preservation =======
        // =====================================

        // Keep these modifiers active in the final key event
        preserve[Alt]                           = Alt;
        preserve[Control]                       = Control;
        preserve[Mod4]                          = Mod4;
        preserve[Control + Alt]                 = Control + Alt;
        preserve[Control + Mod4]                = Control + Mod4;
        preserve[Alt + Mod4]                    = Alt + Mod4;
        preserve[Control + Alt + Mod4]          = Control + Alt + Mod4;
        preserve[Shift + Alt]                   = Shift + Alt;
        preserve[Shift + Control]               = Shift + Control;
        preserve[Shift + Mod4]                  = Shift + Mod4;
        preserve[Shift + Control + Alt]         = Shift + Control + Alt;
        preserve[Shift + Control + Mod4]        = Shift + Control + Mod4;
        preserve[Shift + Alt + Mod4]            = Shift + Alt + Mod4;
        preserve[Shift + Control + Alt + Mod4]  = Shift + Control + Alt + Mod4;

        // ===========================
        // ======= Level names =======
        // ===========================
        
        level_name[Level1]                      = "Base";
        level_name[Level2]                      = "CapsLock";
        level_name[Level3]                      = "Shift";
        level_name[Level4]                      = "CapsLock + Shift";
        level_name[Level5]                      = "Other modifiers: Control, Alt, Super";
        level_name[Level6]                      = "AltGr";
        level_name[Level7]                      = "Shift + AltGr";
    };

};`};