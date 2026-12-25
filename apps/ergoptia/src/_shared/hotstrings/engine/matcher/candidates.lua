--- _shared/hotstrings/engine/matcher/candidates.lua

--- ==============================================================================
--- MODULE: What the Preview Bubble Offers (shared)
--- DESCRIPTION:
--- Lists the hotstrings the engine considers at the caret, and the longer ones that
--- can still take back what a shorter one wrote.
---
--- FEATURES & RATIONALE:
--- 1. The engine's own predicate decides every row, so the bubble cannot promise
---    what the engine would refuse.
--- 2. A longer hotstring is announced once one key is left: its end character, or
---    the magic key. The bubble names that key, so it offers no other.
--- ==============================================================================

local M = {}

local text_utils = require("core.text.engine.utils_core")
local AppGate = require("hotstrings.engine.matcher.app_gate")

--- What the bubble may show of a mapping.
--- @param mapping table
--- @param eff string|nil Its text in the typed case; nil when it is refused here.
--- @param fires boolean Whether it is the live row.
--- @return table
local function row(mapping, eff, fires)
	return {
		trigger     = mapping.trigger,
		replacement = eff or mapping.replacement,
		has_key_tokens = mapping.has_key_tokens,
		group       = mapping.group,
		section     = mapping.section,
		personal_source_id = mapping.personal_source and mapping.personal_source.id or nil,
		fires       = fires,
		-- Distinguished from merely losing: a mapping whose own conditions
		-- refuse it here (word boundary, case, terminator) is struck through,
		-- while one that simply ranked lower is only dimmed. The user asking
		-- "why did nothing happen" needs those to look different.
		blocked     = eff == nil,
		-- Provenance, carried since 2026-08-05 so a display path can decide
		-- what it may SHOW. This record was strictly poorer than `decide`'s,
		-- which has carried is_private all along — and the layer that most
		-- needs to know a value is a secret is the one that puts it on screen.
		-- `field` names the personal_info.toml field a value was built from,
		-- and is nil for everything else; _shared/hotstrings/data/personal_info/
		-- fields.toml says which of those are masked in a preview.
		is_private  = mapping.is_private,
		field       = mapping.field,
	}
end

--- Every mapping the engine would CONSIDER at this position, not just the winner.
---
--- WHY THIS EXISTS SEPARATELY FROM best_match_at:
--- The preview bubble is not a completion list. It shows what the driver is about
--- to do, which is the only way a user can learn a trigger they half-remember and
--- the only way they can tell "nothing happened" from "something else won". So it
--- needs the losers as well as the winner, in the order the engine ranked them,
--- and it needs to know WHY each loser lost.
---
--- best_match_at returns on the first survivor by design — it is the hot path, and
--- collecting the rest there would allocate a table on every keystroke for a
--- result nothing reads when no preview is drawn.
---
--- @param mapping_fires function The engine's own match predicate.
--- @param buckets table Tail-char buckets, longest-trigger-first within each.
--- @param cps table Array of UTF-8 codepoint strings the candidate must end.
--- @param start_is_boundary boolean Whether their start abuts a terminator.
--- @param limit number|nil Stop after this many; the panel shows a handful.
--- @return table Array of { trigger, replacement, group, section, fires, blocked }.
function M.at(mapping_fires, buckets, cps, start_is_boundary, limit)
	local out = {}
	if #cps == 0 then return out end

	local bucket = buckets[text_utils.trig_fold(cps[#cps])]
	if not bucket then return out end

	-- The first survivor of the auto_expand pass is the one that would actually
	-- fire; everything after it, and every non-survivor, is shown dimmed. Tracked
	-- rather than recomputed so the preview and the engine cannot disagree about
	-- which row is the live one.
	local winner_found = false

	for _, mapping in ipairs(bucket) do
		if limit and #out >= limit then break end
		local eff, _, is_noop = mapping_fires(mapping, cps, #cps, start_is_boundary)
		-- A mapping blocked in this application is not offered at all, not even struck through.
		if not eff and not is_noop and AppGate.blocks(mapping) then goto next_candidate end
		local fires = false
		if eff and mapping.auto_expand and not winner_found then
			fires = true
			winner_found = true
		end
		-- An identity rule masks the immediate entries below it.
		if is_noop and mapping.auto_expand then winner_found = true end
		out[#out + 1] = row(mapping, eff, fires)
		::next_candidate::
	end

	return out
end

--- The longer hotstrings one key away from taking back a shorter one's text: they are
--- read on the letters as typed.
--- @param mapping_fires function The engine's own match predicate.
--- @param buckets table Tail-char buckets.
--- @param raw table { cps, boundary, covered }: the letters, and how many of them the
---   shorter one covers.
--- @param magic string|nil The magic key.
--- @param limit number|nil Stop after this many.
--- @return table Array of rows as M.at; `by_magic` on the one the magic key completes.
function M.over(mapping_fires, buckets, raw, magic, limit)
	local out = {}
	local function add(cps, covered, by_magic)
		for _, mapping in ipairs(buckets[text_utils.trig_fold(cps[#cps])] or {}) do
			if mapping.tlen < covered or #out == limit then return end
			-- An immediate one typed whole had its key already.
			if (not not mapping.auto_expand) == by_magic then
				local eff, _, is_noop = mapping_fires(mapping, cps, #cps, raw.boundary)
				-- A word to protect only gives its letters back: it has no row.
				if is_noop then return end
				if eff then
					local offer = row(mapping, eff, true)
					offer.by_magic = by_magic
					out[#out + 1] = offer
					return
				end
			end
		end
	end
	if magic then
		local cps = { (table.unpack or unpack)(raw.cps) }
		cps[#cps + 1] = magic
		add(cps, raw.covered + 1, true)
	end
	add(raw.cps, raw.covered, false)
	return out
end

return M
