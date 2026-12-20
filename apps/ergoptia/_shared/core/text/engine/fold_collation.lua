--- _shared/core/text/engine/fold_collation.lua

--- ==============================================================================
--- MODULE: Accent-Folding Collation (Shared)
--- DESCRIPTION:
--- Orders names the way a person reads a list, the order the Windows driver
--- gets from StrCompare(..., "Locale"): case and accents are ignored first, so
--- « bépo » sorts among the b, not after every ASCII letter as a byte
--- comparison puts it.
---
--- FEATURES & RATIONALE:
--- 1. Primary key: each character folded through
---    _shared/core/text/data/text_fold.json (lower case, accents removed, a few
---    ligatures spelled out), ASCII letters lowered here, every other byte kept.
--- 2. Secondary key: ASCII lowered, accents kept, so « bepo » precedes « bépo »
---    as an accent-sensitive locale comparison orders them.
--- 3. The caller breaks a remaining tie (an id), so the order is total.
--- 4. The comparison keys are built once per name and sort.
--- 5. Lua 5.1 syntax (LuaJIT on Linux): UTF-8 is walked by pattern, no utf8
---    library.
---
--- Pinned by _shared/tests/corpus/layouts/emulation_order_vectors.json, which
--- the Windows menu replays too.
--- ==============================================================================

local M = {}

-- One UTF-8 character: a lead byte and its continuation bytes.
local CHARACTER = "[^\128-\191][\128-\191]*"

--- The two comparison keys of a name.
--- @param fold table character -> folded text, as text_fold.json's fold holds it.
--- @param text string UTF-8.
--- @return string primary Folded: no case, no accents.
--- @return string secondary ASCII lowered, accents kept.
local function keys(fold, text)
	local primary, secondary = {}, {}
	for ch in text:gmatch(CHARACTER) do
		local lowered = #ch == 1 and ch:lower() or ch
		secondary[#secondary + 1] = lowered
		primary[#primary + 1] = #ch == 1 and lowered or (fold[ch] or ch)
	end
	return table.concat(primary), table.concat(secondary)
end

local _fold = nil

--- The folding map of text_fold.json, read once per run.
--- @param read function(path) -> string|nil The driver's file reader.
--- @param shared function(relative) -> string The driver's _shared path resolver.
--- @return table fold Character -> folded text.
function M.load(read, shared)
	if _fold == nil then
		local raw = read(shared("core/text/data/text_fold.json"))
		local decoded = type(raw) == "string" and require("core.text.engine.json").decode(raw) or nil
		if type(decoded) ~= "table" or type(decoded.fold) ~= "table" then
			error("text_fold.json is unreadable or holds no folding map.", 2)
		end
		_fold = decoded.fold
	end
	return _fold
end

--- A comparator for table.sort over records holding a name and an id.
--- @param fold table The folding map of text_fold.json.
--- @param name_of function(record) -> string The name compared.
--- @param id_of function(record) -> string The tie breaker.
--- @return function less(a, b) -> boolean
function M.comparator(fold, name_of, id_of)
	if type(fold) ~= "table" then error("The accent-folding collation needs the text_fold.json folding map.", 2) end
	local cache = {}
	local function cached(text)
		local entry = cache[text]
		if entry == nil then
			local primary, secondary = keys(fold, text)
			entry = { primary, secondary }
			cache[text] = entry
		end
		return entry
	end
	return function(a, b)
		local ka, kb = cached(name_of(a)), cached(name_of(b))
		if ka[1] ~= kb[1] then return ka[1] < kb[1] end
		if ka[2] ~= kb[2] then return ka[2] < kb[2] end
		return id_of(a) < id_of(b)
	end
end

return M
