--- _shared/metrics/engine/utils.lua
---
--- Pure, driver-agnostic keystats utility functions extracted from the macOS
--- aggregator (metrics/engine/aggregator/core.lua) so they can be shared
--- by macOS, AHK (hand-port), and Linux without duplicating the logic.
---
--- This module has ZERO driver dependencies — no hs, no Logger, no Paths,
--- no Timings, no io. It can be require()d by any Lua runtime (LuaJIT, etc.).


-- Resolved here rather than assumed to be a global. LuaJIT has no utf8 table,
-- and a shared module cannot depend on its caller having installed the compat
-- shim — it does not know its callers. terminators.lua crashed from the E2E
-- runner for exactly that reason while working from the daemon and the unit
-- runner, both of which install one.
local utf8_lib = (type(utf8) == "table" and utf8.offset and utf8.len) and utf8 or require("core.lifecycle.engine.compat.utf8")

local M = {}

-- ============================================================================
-- 1. Table helpers
-- ============================================================================

--- Get-or-create a sub-table at `tbl[k]`. Returns the existing or freshly
--- inserted sub-table. The optional `default` table is shallow-copied as the
--- initial value when the key is absent.
---
--- This is the most-used helper in the aggregator — every walk function calls
--- it to lazily initialise per-key accumulator rows in the batch.
---
--- @param tbl     table   Parent table.
--- @param k       any     Key to look up.
--- @param default table|nil  Default value if absent (reference, not deep-copied).
--- @return table  The existing or freshly-inserted sub-table.
function M.gc(tbl, k, default)
	local v = tbl[k]
	if not v then
		v = default or {}
		tbl[k] = v
	end
	return v
end

-- ============================================================================
-- 2. UTF-8 character utilities
-- ============================================================================

--- The letters among U+0080 to U+00BF (lead byte 0xC2), whose other characters
--- are signs: ª (U+00AA), µ (U+00B5) and º (U+00BA).
local LATIN1_LETTERS = { ["\194\170"] = true, ["\194\181"] = true, ["\194\186"] = true }

--- The signs that sit among the accented letters of U+00C0 to U+00FF: × and ÷.
local LATIN1_SIGNS = { ["\195\151"] = true, ["\195\183"] = true }

--- UTF-8-aware character classifier. Categorises a single (possibly multi-byte)
--- character into one of five buckets used by the typing-metrics pipeline.
---
--- @param c string  A single character (may be 1-4 bytes in UTF-8).
--- @return string   One of "space", "digit", "letter", "punct", "other".
function M.char_class(c)
	if not c or #c == 0 then return "other" end
	if c == " " or c == "\t" or c == "\n" or c == "\194\160" or c == "\226\128\175" then
		return "space"
	end
	local b = c:byte(1)
	if b >= 48 and b <= 57 then return "digit" end
	if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) then return "letter" end
	-- From U+00C0 to U+05FF: accented Latin, Greek, Cyrillic, Armenian, Hebrew
	if LATIN1_LETTERS[c] or (b >= 0xC3 and b <= 0xD7 and not LATIN1_SIGNS[c]) then return "letter" end
	if c:sub(1, 1) == "[" and c:sub(-1) == "]" then return "other" end
	if c:match("^[%p<>=+*/\\\\|%-]$") then return "punct" end
	return "other"
end

--- Pop the last UTF-8 codepoint off a string. Used by the backspace handler to
--- truncate the in-progress word buffer one logical character at a time.
---
--- Relies on `utf8_lib.offset` (Lua 5.3+ built-in, or the compat shim on LuaJIT).
--- Falls back to raw byte truncation (`s:sub(1, -2)`) on malformed input so a
--- corrupt string never crashes the aggregator.
---
--- @param s string  Input string.
--- @return string   String with the last codepoint removed.
function M.pop_utf8(s)
	if not s or #s == 0 then return s or "" end
	local ok, off = pcall(utf8_lib.offset, s, -1)
	if not ok or not off then return s:sub(1, -2) end
	return s:sub(1, off - 1)
end

-- ============================================================================
-- 3. Synthetic source taxonomy
-- ============================================================================

--- Returns whether a source label belongs to the additional synthetic bucket.
--- Hotstrings and LLM output have dedicated buckets; none denotes manual input.
--- Only string object keys are labels, so numeric JSON array keys are excluded.
--- @param label any Source-map key.
--- @return boolean Whether the source belongs to the other bucket.
function M.is_other_synthetic_source(label)
	return type(label) == "string" and label ~= "hotstring" and label ~= "llm" and label ~= "none"
end

return M
