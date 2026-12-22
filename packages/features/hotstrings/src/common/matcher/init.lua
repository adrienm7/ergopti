--- _shared/hotstrings/engine/matcher/init.lua

--- ==============================================================================
--- MODULE: Hotstring Engine (shared)
--- DESCRIPTION:
--- Pure-Lua hotstring matching engine with no OS dependencies. Canonical
--- implementation shared by all Lua-based drivers (Hammerspoon, Linux, and any
--- future driver). Maintains a rolling typing buffer and checks for trigger
--- matches on every keypress.
---
--- Implements the matching algorithm defined in:
---   apps/ergoptia/_shared/core/text/data/domain/HotstringMatcher.spec.js
---
--- FEATURES & RATIONALE:
--- 1. Tail-char bucketing: mappings are indexed by the last codepoint of their
---    trigger so only the relevant bucket is scanned per keypress — O(1) lookup
---    regardless of the total number of hotstrings.
--- 2. Priority-first: within a bucket, mappings are sorted by collision
---    priority descending, then trigger length descending, then registration
---    order, so a higher-priority rule wins even against a longer trigger and
---    a longer trigger wins at equal priority (maintainer decision 2026-12-04).
--- 3. Word-boundary enforcement: is_word mappings only fire when preceded by a
---    non-word character (space, tab, punctuation) or start-of-buffer.
--- 4. Case handling in three modes, selected per entry by the TWO schema flags —
---    see load_mappings for the mapping. Note that the TOML flag
---    `is_case_sensitive` is NOT the domain spec's `is_case_sensitive`: the
---    schema flag selects the REGISTRATION shape (literal vs cased family) while
---    the spec's flag is about the COMPARISON. The spec's notion is this
---    engine's "exact" mode, which the schema spells `is_case_sensitive_strict`.
---    Reading the two same-named fields as one thing is what made 592 shared
---    entries behave differently here than on Windows, so the flags are resolved
---    once at load time into an internal `match_mode` and the ambiguous name
---    never reaches the matcher.
--- 5. No global state: the engine is instantiated via M.new() so multiple
---    independent hotstring contexts can coexist in the same process.
--- 6. Logger shim: works without lib.logger present (standalone daemon outside
---    Hammerspoon); falls back to plain print() transparently.
--- ==============================================================================

local M = {}




-- =========================================
-- =========================================
-- ======= 1/ Logger Shim ==================
-- =========================================
-- =========================================

local Logger = require("core.logger.engine.shim")

-- Case folding, the trigger's Title/UPPER variants and the fire-time replacement
-- conformance all live in the shared text utilities, which is also where macOS
-- gets them. Reimplementing any of it here would be a second Unicode case table
-- — the accented and French-punctuation mappings are the whole difficulty.
local text_utils = require("core.text.engine.utils_core")
local TableUtil = require("core.text.engine.table_util")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local AppScope = require("hotstrings.engine.catalogue.app_scope")
local Cascade = require("hotstrings.engine.matcher.cascade")
local InjectionPlan = require("hotstrings.engine.matcher.injection_plan")
local ActionEntry = require("hotstrings.engine.matcher.action_entry")
local SuffixIndex = require("hotstrings.engine.matcher.suffix_index")
-- Lua 5.4 only: LuaJIT has no integer subtype, so the guarded use stays inert there.
local math_type = math.type

local LOG = "shared.hotstring_engine"




-- =========================================
-- =========================================
-- ======= 2/ Constants ====================
-- =========================================
-- =========================================

-- Rolling buffer capacity; keeps memory bounded while covering any realistic
-- trigger length. Triggers longer than this will never match.
local BUFFER_MAX_CHARS = 256

-- Magic key codepoint (★ = U+2605, UTF-8: 0xE2 0x98 0x85).
local MAGIC_KEY_CHAR = "\xe2\x98\x85"  -- luacheck: ignore 211 (used by callers via M.MAGIC_KEY_CHAR)
M.MAGIC_KEY_CHAR = MAGIC_KEY_CHAR

-- The two no-break spaces French typography places before ":" and ";". The
-- layout emits them as part of the keystroke, so they land in the buffer between
-- the trigger and the terminator and the matcher has to look past them.
local NNBSP_CHAR = "\xe2\x80\xaf"  -- U+202F narrow no-break space
local NBSP_CHAR  = "\xc2\xa0"      -- U+00A0 no-break space




-- =========================================
-- =========================================
-- ======= 3/ Internal Helpers =============
-- =========================================
-- =========================================

-- The word-boundary predicate is shared with macOS rather than defined here, so
-- the two drivers cannot answer differently for the same character. They did:
-- this engine's own copy omitted "@", so a trigger typed straight after an email
-- address fired here and not there.
local is_word_char = text_utils.is_hotstring_word_char

--- Splits a UTF-8 string into a sequence of codepoint byte-strings.
--- Returns a table of single-codepoint strings and the total codepoint count.
--- @param s string UTF-8 string.
--- @return table, number
local function utf8_codepoints(s)
	local cps = {}
	local i = 1
	while i <= #s do
		local b = s:byte(i)
		local len
		if     b < 0x80 then len = 1
		elseif b < 0xC0 then len = 1  -- Bare continuation byte — treat as single byte.
		elseif b < 0xE0 then len = 2
		elseif b < 0xF0 then len = 3
		else                  len = 4
		end
		len = math.min(len, #s - i + 1)
		cps[#cps + 1] = s:sub(i, i + len - 1)
		i = i + len
	end
	return cps, #cps
end

--- Whether utf8_codepoints would return the string itself: the byte count its
--- first byte announces is the whole string.
--- @param s string Not empty.
--- @return boolean
local function is_single_codepoint(s)
	local size = #s
	if size == 1 then return true end
	if size > 4 then return false end
	local first = s:byte(1)
	if first < 0xC0 then return false end
	return size <= (first < 0xE0 and 2 or first < 0xF0 and 3 or 4)
end

-- The options of a caller that passes none; read, never written.
local NO_OPTIONS = {}

-- ===============================================
-- ===============================================
-- ======= 4/ The Matcher, as a pure function ====
-- ===============================================
-- ===============================================

--- Decides whether ONE mapping fires, from the only two facts about the buffer
--- that the decision actually depends on.
---
--- WHY THIS TAKES STRINGS AND NOT A BUFFER — this is what unblocked the macOS
--- adoption after two other blockers had already been removed.
--- The matcher looked stuck behind a representation choice: macOS holds its
--- buffer as a BYTE STRING and slices it with `buffer:sub(-trigger_bytes)`, this
--- core holds an ARRAY OF CODEPOINTS and slices it with `table.concat`. Feeding
--- either to the other read as a per-keystroke conversion — on the exact path
--- where overrunning the deadline makes macOS disable the event tap and stop the
--- driver, not merely drop a key. The choice on offer was "macOS converts its
--- buffer" or "the core carries a second representation", and both are bad.
---
--- The buffer was never an input to the decision. Read side by side, both
--- predicates consume exactly (1) the buffer tail of the trigger's own length and
--- (2) the single codepoint in front of it. SLICING is representation-specific
--- and each driver already does it in O(1) in its own representation; DECIDING is
--- not. So the slice stays with the driver and the decision comes here, and the
--- second representation is not chosen — it stops being needed.
---
--- The order of the checks is macOS's, deliberately: a mapping that is both
--- word-boundary-blocked and a no-op must report BLOCKED, because `is_noop`
--- drives a cleanup path (suppress the rescan, hide the tooltip) that a blocked
--- match must not enter.
---
--- @param mapping table Match rules: match_mode, trigger, trigger_folded, is_word.
--- @param plain string The plain replacement under consideration. Passed rather
---   than read off `mapping` because the two registries genuinely differ, and not
---   by accident: macOS carries a raw replacement that may hold {Token} directives
---   AND a plain one, and only the plain one takes part in the decision.
--- @param typed string The buffer tail, exactly as long as the trigger.
--- @param prev_char string|nil The codepoint immediately in front of `typed`, or
---   nil when `typed` starts the buffer. An EMPTY string means "something is there
---   but could not be decoded", which is a different thing and must NOT consult
---   `start_is_boundary` — malformed UTF-8 has always been tolerated here.
--- @param start_is_boundary boolean Whether the buffer's own start abuts a known
---   word terminator. Consulted only when `prev_char` is nil.
--- @return string|nil eff The effective replacement, or nil when it does not fire.
--- @return boolean is_noop True when it matched but would replace text with itself.
function M.decide(mapping, plain, typed, prev_char, start_is_boundary)
	if type(mapping) ~= "table" or type(typed) ~= "string" or type(plain) ~= "string" then
		return nil, false
	end

	-- The effective replacement, which is the mapping's own EXCEPT in conform
	-- mode where it takes the casing that was typed. nil means this mapping does
	-- not fire: conform_replacement rejects a casing that is neither lower, Title
	-- nor UPPER, because no variant would have been registered for it.
	local eff
	local mode = mapping.match_mode
	if mode == "exact" then
		if typed == mapping.trigger then eff = plain end
	elseif mode == "fold" then
		if text_utils.trig_fold(typed) == mapping.trigger_folded then eff = plain end
	elseif mode == "conform" then
		if text_utils.trig_lower(typed) == mapping.trigger then
			eff = text_utils.conform_replacement(plain, typed, mapping.trigger)
		end
	else
		-- Fail fast rather than defaulting. "conform" used to be the catch-all
		-- branch, so a mapping that reached here with no match_mode silently became
		-- case-insensitive — and for a lowercase trigger it then produced the right
		-- answer for the wrong reason, which is the shape of thing that survives a
		-- test suite. Both registries set the field on every entry; anything that
		-- does not is a construction bug and should look like one.
		Logger.error(LOG, "decide(): mapping '%s' has no match_mode — refusing to guess.",
			tostring(mapping.trigger))
		return nil, false
	end
	if not eff then return nil, false end

	-- Word-boundary check, and the three drivers had three different answers to it
	-- with only ever two agreeing at once — which is the whole reason it is now
	-- written down once. macOS exempted any trigger whose first BYTE was one of a
	-- separator set, AutoHotkey exempted nothing, and this core skipped the check
	-- entirely when the trigger filled the buffer instead of consulting the
	-- start-of-buffer flag that the other two both consult.
	if mapping.is_word then
		if prev_char == nil then
			if not start_is_boundary then return nil, false end
		elseif is_word_char(prev_char) then
			return nil, false
		end
	end

	-- No-op guard. A mapping whose effective replacement equals what was typed
	-- has nothing to inject, and reporting it as a match is not harmless: the
	-- caller consumes the triggering keystroke to make room for an expansion that
	-- then writes the same characters back. macOS shipped without this guard once
	-- and the character vanished from the screen — the dropped-char bug its own
	-- try_auto_expand comment names. This core had none at all; the divergence was
	-- invisible because no corpus vector covered a no-op until 2026-08-04.
	if eff == typed then return nil, true end

	return eff, false
end

-- « Je tape aussi en » (_shared/hotstrings/engine/language_conflicts.lua): the
-- set of languages in force for the application in front, nil while none is
-- typed. Module state, set by the one engine owner (the Linux daemon follows the
-- focus); macOS decides through its own would_fire and never sets it.
local _blocked_languages = nil

--- Sets the languages in force; nil or an empty set blocks nothing.
--- @param set table|nil language code -> true
function M.set_blocked_languages(set)
	_blocked_languages = (type(set) == "table" and next(set) ~= nil) and set or nil
end

--- Whether a mapping's `conflicts` tag meets the languages in force. Every
--- candidate of firing, cascade and preview passes through mapping_fires, so a
--- blocked mapping is absent there and a lower one can still win; an untagged
--- mapping or no typed language answers on the first test.
--- @param mapping table
--- @return boolean
local function language_blocked(mapping)
	local conflicts = mapping.conflicts
	if conflicts == nil or _blocked_languages == nil then return false end
	for i = 1, #conflicts do
		if _blocked_languages[conflicts[i]] then return true end
	end
	return false
end

-- hotstrings.personal_only_apps (hotstrings/engine/catalogue/app_scope.lua): whether only the
-- user's own mappings run in the application in front. Set with the languages above.
local _personal_only = false

--- Lets only the user's own mappings run, or every mapping again.
--- @param on boolean
function M.set_personal_only(on)
	_personal_only = on == true
end

--- Whether a mapping is out in the application in front: its languages are typed
--- there, or it is not the user's own where only those run.
--- @param mapping table A mapping, or an entry of engine:opportunity_entries.
--- @return boolean
function M.blocked_here(mapping)
	if _personal_only and not AppScope.is_personal(mapping) then return true end
	return language_blocked(mapping)
end

--- Answers M.decide for a codepoint-array buffer: does `mapping` fire ending at
--- `body_len`?
---
--- The codepoint half of the split described above. It does the slicing this
--- representation makes cheap, and nothing else — every rule lives in M.decide,
--- so macOS calling that directly from a byte string cannot drift from this.
---
--- @param mapping table A loaded mapping (match_mode, trigger, tlen, …).
--- @param buf_cps table Array of UTF-8 codepoint strings.
--- @param body_len number Index the candidate trigger must end at.
--- @param start_is_boundary boolean Whether the buffer's start abuts a terminator.
--- @return string|nil eff Effective replacement, or nil when it does not fire.
--- @return string|nil typed The buffer tail that matched, for the caller's arithmetic.
--- @return boolean|nil is_noop True when it matched but would replace text with itself.
function M.mapping_fires(mapping, buf_cps, body_len, start_is_boundary)
	if type(mapping) ~= "table" or type(buf_cps) ~= "table" then return nil end
	if M.blocked_here(mapping) then return nil end
	local tlen = mapping.tlen
	if type(tlen) ~= "number" or type(body_len) ~= "number" or body_len < tlen then return nil end

	-- Sliced against the body rather than the whole buffer, so the terminator is
	-- excluded on the end-char path.
	local typed     = table.concat(buf_cps, "", body_len - tlen + 1, body_len)
	local prev_char = body_len > tlen and buf_cps[body_len - tlen] or nil

	local eff, is_noop = M.decide(mapping, mapping.replacement, typed, prev_char, start_is_boundary)
	if not eff then return nil, nil, is_noop end
	return eff, typed
end

-- The suffix index of each bucket, built the first time a key asks for it and
-- gone with its bucket: a catalogue load publishes new buckets and edits none.
local _suffix_indexes = setmetatable({}, { __mode = "k" })

--- The mappings of one tail bucket whose trigger can still end at `body_len`, in
--- the bucket's order. A common last letter holds hundreds of triggers.
--- @param buf_cps table Array of UTF-8 codepoint strings.
--- @param buckets table Tail-char buckets.
--- @param body_len number
--- @return table|nil mappings
local function candidates_ending_at(buf_cps, buckets, body_len)
	local bucket = buckets[text_utils.trig_fold(buf_cps[body_len])]
	if not bucket then return nil end
	local index = _suffix_indexes[bucket]
	if not index then
		index = SuffixIndex.new(bucket)
		_suffix_indexes[bucket] = index
	end
	return SuffixIndex.candidates_before(index, buf_cps, body_len)
end

--- Finds the best mapping ending at `body_len`, among those selected by
--- `want_auto`.
---
--- The first mapping in bucket order whose trigger matches wins, including one
--- whose replacement equals what was typed: an identity rule (`prochaine` >
--- `prochaine`) is a MASK. It wins with no edit and blocks every lower rule
--- (maintainer decision 2026-12-04, as Windows `HSE_FindMatchAtEnd`), so the
--- caller receives it with `is_noop` set and never fires anything for it.
---
--- WHY THIS IS MODULE-LEVEL AND NOT A CLOSURE.
--- It lived inside `on_char`, capturing the engine instance's own codepoint
--- buffer. That made the matcher inseparable from buffer OWNERSHIP, which is the
--- single reason macOS could not adopt this core: its buffer belongs to the
--- keymap core state and is read by the keystats, the LLM preview, the tooltip
--- and script control.
---
--- @param buf_cps table Array of UTF-8 codepoint strings (the rolling buffer).
--- @param buckets table Tail-char buckets, longest-trigger-first within each.
--- @param body_len number Index in `buf_cps` the candidate trigger must end at.
--- @param want_auto boolean Select auto_expand mappings (true) or the rest.
--- @param start_is_boundary boolean Whether the buffer's start abuts a terminator.
--- @return table|nil mapping The winner, a mask included.
--- @return number|nil tlen Its trigger length.
--- @return string|nil replacement Its effective replacement, nil for a mask.
--- @return boolean|nil is_noop True when the winner is a mask (identity rule).
function M.best_match_at(buf_cps, buckets, body_len, want_auto, start_is_boundary)
	if type(buf_cps) ~= "table" or type(buckets) ~= "table" then return nil end
	if type(body_len) ~= "number" or body_len < 1 then return nil end

	local bucket = candidates_ending_at(buf_cps, buckets, body_len)
	if not bucket then return nil end

	-- The bucket is sorted priority-first, then longest-first, so the first
	-- survivor is the winner for this path. The per-mapping decision itself is
	-- M.decide, which macOS calls directly from its own buffer — this loop is
	-- only the "which one" half.
	for _, mapping in ipairs(bucket) do
		if mapping.auto_expand == want_auto then
			local eff, _, is_noop = M.mapping_fires(mapping, buf_cps, body_len, start_is_boundary)
			if eff then return mapping, mapping.tlen, eff, false end
			-- An entry that changes nothing still wins: nothing below it fires.
			if is_noop then return mapping, mapping.tlen, nil, true end
		end
	end
	return nil
end

--- Whether a final end-character entry holds an immediate candidate back.
---
--- The immediate entry would fire on the last letter, before the end character
--- that the final entry of strictly higher priority is waiting for, so priority
--- alone could never reach it. Priority comes before length, so the final entry
--- holds it back whatever its trigger length. Windows `_HSE_FinalEndOutranks`
--- and macOS `final_end_outranks` apply the same rule.
--- @param buf_cps table Array of UTF-8 codepoint strings (the rolling buffer).
--- @param buckets table Tail-char buckets.
--- @param body_len number Index the candidates must end at.
--- @param start_is_boundary boolean Whether the buffer's start abuts a terminator.
--- @param auto_map table The immediate candidate.
--- @return boolean
function M.final_end_outranks(buf_cps, buckets, body_len, start_is_boundary, auto_map)
	local bucket = candidates_ending_at(buf_cps, buckets, body_len)
	if not bucket then return false end
	for _, mapping in ipairs(bucket) do
		if not mapping.auto_expand and mapping.final_result
			and mapping.priority > auto_map.priority then
			local eff, _, is_noop = M.mapping_fires(mapping, buf_cps, body_len, start_is_boundary)
			if eff or is_noop then return true end
		end
	end
	return false
end




--- Whether an end-character winner beats the immediate winner of the same
--- keystroke: a strictly higher priority, or an equal priority and a strictly
--- longer trigger. The immediate entry keeps a full tie. Windows
--- `_HSE_EndCharBeats` and the macOS `end_beats_auto` apply the same rule.
--- @param end_map table The end-character winner.
--- @param auto_map table The immediate winner.
--- @return boolean
function M.end_beats_auto(end_map, auto_map)
	if end_map.priority ~= auto_map.priority then return end_map.priority > auto_map.priority end
	return end_map.tlen > auto_map.tlen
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
--- @param buf_cps table Array of UTF-8 codepoint strings (the rolling buffer).
--- @param buckets table Tail-char buckets, longest-trigger-first within each.
--- @param body_len number Index in `buf_cps` the candidate trigger must end at.
--- @param start_is_boundary boolean Whether the buffer's start abuts a terminator.
--- @param limit number|nil Stop after this many; the panel shows a handful.
--- @return table Array of { trigger, replacement, group, section, fires, blocked }.
function M.candidates_at(buf_cps, buckets, body_len, start_is_boundary, limit)
	local out = {}
	if type(buf_cps) ~= "table" or type(buckets) ~= "table" then return out end
	if type(body_len) ~= "number" or body_len < 1 then return out end

	local bucket = buckets[text_utils.trig_fold(buf_cps[body_len])]
	if not bucket then return out end

	-- The first survivor of the auto_expand pass is the one that would actually
	-- fire; everything after it, and every non-survivor, is shown dimmed. Tracked
	-- rather than recomputed so the preview and the engine cannot disagree about
	-- which row is the live one.
	local winner_found = false

	for _, mapping in ipairs(bucket) do
		if limit and #out >= limit then break end
		-- A mapping blocked in this application is not offered at all, not even struck through.
		if M.blocked_here(mapping) then goto next_candidate end
		local eff, _, is_noop = M.mapping_fires(mapping, buf_cps, body_len, start_is_boundary)
		local fires = false
		if eff and mapping.auto_expand and not winner_found then
			fires = true
			winner_found = true
		end
		-- An identity rule masks the immediate entries below it.
		if is_noop and mapping.auto_expand then winner_found = true end
		out[#out + 1] = {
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
		::next_candidate::
	end

	return out
end

--- Whether a timed match stayed within its configured expansion delay: the time
--- between the LAST LETTER OF THE INPUT and the EXPANDER, to decide whether to
--- give the output (the expander is the magic key when the trigger ends with it,
--- otherwise the end character that completes the trigger).
--- A zero delay disables expiry. A positive delay fails closed when the caller
--- did not provide monotonic timestamps for the letter and its expander.
---
--- A gap is the difference of two clock readings, which overstates the real
--- pause by up to the clock's resolution: on a whole-second clock two keys
--- typed a millisecond apart read 1000 ms apart when the second turns over
--- between them, and a 0.75 s delay then dropped the trigger. So only a pause
--- that exceeds the delay by more than the resolution expires the match.
--- @param result table Match returned by engine:on_char().
--- @param delay_sec number Maximum last-letter-to-expander pause in seconds; zero disables it.
--- @param resolution_ms number Resolution of the clock that stamped the keys; zero when exact.
--- @return boolean
function M.within_expansion_delay(result, delay_sec, resolution_ms, multiplier)
	if type(resolution_ms) ~= "number" or resolution_ms < 0 then
		error("within_expansion_delay(): the clock resolution must be a non-negative number, got "
			.. tostring(resolution_ms), 2)
	end
	local limit = tonumber(delay_sec)
	if not limit or limit <= 0 then return true end
	if multiplier ~= nil and (type(multiplier) ~= "number" or multiplier < 1) then
		error("within_expansion_delay(): the complex-key multiplier must be a number of at least 1, got "
			.. tostring(multiplier), 2)
	end
	if type(result) ~= "table" then return false end
	local gap_ms = tonumber(result.expander_gap_ms)
	-- Whole milliseconds, as Windows (Round(seconds * 1000)) and macOS: 1.005 s is
	-- 1005 ms, not 1004.9999999999999, so the exact deadline instant fires. The
	-- multiplier widens the allowed delay (never the measured gap).
	return gap_ms ~= nil and gap_ms - resolution_ms <= math.floor(limit * (multiplier or 1) * 1000 + 0.5)
end

--- The factor that widens the expansion delay for a complex keystroke (PAR-7).
---
--- A Shift, Alt or AltGr/Option keystroke is slower than a bare letter, so the
--- allowed delay is multiplied when the EXPANDER keystroke is complex, or when
--- the REFERENCE keystroke (the last letter of the input) was complex and the
--- gap to the expander is at most `carry_ms` (the lag between releasing Shift
--- and pressing the next key). The factor and the carry are the shared timing
--- registry's `[hotstrings] complex_key_delay_multiplier` / `complex_key_carry_ms`,
--- passed in by each driver; this function owns the rule, never the values.
--- Autocorrections are not widened: they fire on letter combinations.
--- @param expander_complex boolean Shift/Alt/AltGr was held on the expander keystroke.
--- @param reference_complex boolean Shift/Alt/AltGr was held on the reference keystroke.
--- @param gap_ms number|nil Reference-to-expander gap in milliseconds; nil when unknown.
--- @param multiplier number The registry's complex_key_delay_multiplier (at least 1).
--- @param carry_ms number The registry's complex_key_carry_ms (not negative).
--- @param widenable boolean|nil False for a category that is never widened (autocorrection).
--- @return number factor `multiplier` or 1.
function M.complex_delay_multiplier(expander_complex, reference_complex, gap_ms, multiplier, carry_ms, widenable)
	if type(multiplier) ~= "number" or multiplier < 1 then
		error("complex_delay_multiplier(): the multiplier must be a number of at least 1, got "
			.. tostring(multiplier), 2)
	end
	if type(carry_ms) ~= "number" or carry_ms < 0 then
		error("complex_delay_multiplier(): the carry must be a non-negative number of milliseconds, got "
			.. tostring(carry_ms), 2)
	end
	if widenable == false then return 1 end
	if expander_complex == true then return multiplier end
	if reference_complex == true and type(gap_ms) == "number" and gap_ms <= carry_ms then return multiplier end
	return 1
end

--- Whether a value is a valid `hotstrings.idle_reset_seconds`: a finite
--- non-negative number of seconds, 0 meaning the reset is disabled.
--- @param value any Candidate read from config.toml or a menu prompt.
--- @return boolean
function M.valid_idle_reset_seconds(value)
	return type(value) == "number" and value == value and value >= 0 and value ~= math.huge
end

--- Fewest and most arrows `hotstrings.cascade_max_arrows` accepts. One arrow is
--- a single expansion (no cascading). The manifest presets and the config schema
--- state the same bounds; tools/test pins the three together.
M.CASCADE_MIN_ARROWS = 1
M.CASCADE_MAX_ARROWS = 10

--- Whether a value is a valid `hotstrings.cascade_max_arrows`: a whole number
--- from CASCADE_MIN_ARROWS to CASCADE_MAX_ARROWS, counting the ARROWS of a chain
--- (1 = `a` -> `b` only, 2 = `a` -> `b` -> `c`). Every driver validates the
--- setting with this rule (the Windows mirror is HSE_ValidCascadeMaxArrows).
--- @param value any Candidate read from config.toml or a menu.
--- @return boolean
function M.valid_cascade_max_arrows(value)
	return type(value) == "number" and value % 1 == 0
		and value >= M.CASCADE_MIN_ARROWS and value <= M.CASCADE_MAX_ARROWS
end

--- Whether the pause before the current keystroke starts a new word.
---
--- Without it the buffer kept the last word for as long as the user stayed
--- away, so the first key typed after a pause was read as the middle of that
--- word and every word-start hotstring stayed silent until a delimiter. The
--- caller resets its buffer at a known word boundary when this is true. The
--- Windows engine applies the same rule in HSE_IdleResetsWord.
--- @param last_ms number|nil Monotonic time of the previous keystroke, nil before any.
--- @param now_ms number Monotonic time of the current keystroke.
--- As in within_expansion_delay, a gap read on a coarse clock overstates the
--- real pause by up to its resolution, so only a gap that still reaches the
--- delay once the resolution is taken off starts a new word: two keys typed
--- together across a whole-second turnover must not split a word.
--- @param idle_seconds number `hotstrings.idle_reset_seconds`; 0 disables the reset.
--- @param resolution_ms number Resolution of the clock that stamped the keys; zero when exact.
--- @return boolean
function M.idle_resets_word(last_ms, now_ms, idle_seconds, resolution_ms)
	if not M.valid_idle_reset_seconds(idle_seconds) then
		error("idle_resets_word(): the idle delay must be a non-negative number of seconds, got "
			.. tostring(idle_seconds), 2)
	end
	if type(resolution_ms) ~= "number" or resolution_ms < 0 then
		error("idle_resets_word(): the clock resolution must be a non-negative number, got "
			.. tostring(resolution_ms), 2)
	end
	if idle_seconds == 0 or last_ms == nil then return false end
	-- Preserve exact reachable integer deadlines. Beyond this Int64 quotient,
	-- floating scaling prevents Lua 5.4 integer wrap without capping the setting.
	local exact_integer = math_type and math_type(idle_seconds) == "integer"
	local milliseconds = exact_integer and idle_seconds <= 9223372036854775 and idle_seconds * 1000 or idle_seconds * 1000.0
	return now_ms - last_ms - resolution_ms >= milliseconds
end




-- =========================================
-- =========================================
-- ======= 5/ Engine Instance ==============
-- =========================================
-- =========================================

--- Creates a new hotstring engine instance.
--- Each instance is fully independent — multiple engines can coexist without
--- shared state, which is useful for sandboxed testing and multi-context daemons.
--- @return table Engine object with methods :load_mappings(), :on_char(), :reset(), :backspace().
function M.new()
	-- Tail-char buckets: key = lower-cased last codepoint of trigger.
	local _buckets = {}
	local _trigger_index = nil
	local _mapping_state = { generation = 0, mappings = 0, entries = 0, buckets = 0 }
	-- Rolling buffer stored as an array of UTF-8 codepoint byte-strings.
	local _buf_cps = {}
	-- Monotonic timestamps aligned one-for-one with _buf_cps. False marks callers
	-- that do not supply timing data, keeping the arrays aligned for shared users
	-- that only need matching.
	local _buf_times = {}
	-- Whether the buffer's own start abuts a known word terminator, which decides
	-- an is_word trigger that fills the whole buffer. macOS and AutoHotkey both
	-- carry this flag; this engine did not, and skipped the check instead — so a
	-- trigger occupying the entire buffer fired here and was refused there.
	-- True after a reset because a reset happens at a boundary (focus change,
	-- Escape, a final_result expansion); false once the rolling window has evicted
	-- a codepoint, because the buffer then starts in the middle of the user's text
	-- and nothing here knows what preceded it.
	local _start_is_boundary = true
	-- Whether the previous key completed a final entry that changes nothing. Its
	-- text stays in the buffer but is claimed: the end character that follows
	-- must not hand it to a lower entry (a personal `sru` > `sru` against a
	-- bundled `sru` > `sur`). It lasts one key, so typing on judges afresh.
	local _final_noop_pending = false
	-- Whether the buffer's start is also the start of an empty input line, so a
	-- Backspace that finds the buffer empty deleted nothing and the word start
	-- stands. Only a reset that names it sets it (a bare Enter in a terminal
	-- submits the line, and the prompt after it is empty); it holds only with a
	-- known boundary, and every other reset and the rolling-window eviction
	-- clear it.
	local _start_is_line_start = false
	-- How many of the buffer's last codepoints the user typed one by one since the
	-- last expansion, undo or caret move: the only text the missed-hotstring
	-- reminder (matcher/reminder.lua) may call hand-typed.
	local _hand_typed = 0

	local engine = {}

	--- The expansion delay's interval: the time between the LAST LETTER OF THE
	--- INPUT and the EXPANDER, which decides whether to give the output. The
	--- expander is the last consumed codepoint (the magic key when the trigger
	--- ends with it, otherwise the end character that completes the trigger), and
	--- the last input letter is the codepoint typed immediately before it.
	--- @param offset number Distance from the expander back to the last input letter
	---        (1, or 2 when a no-break space sat between the letter and the end character).
	--- @param count number Number of codepoints consumed by the match.
	--- @return number|nil Milliseconds, or nil when timing was not supplied.
	local function expander_gap_ms(offset, count, times)
		times = times or _buf_times
		-- A match that is nothing but its expander has no letter to measure from.
		if count <= offset then return 0 end
		local current = times[#times]
		local reference = times[#times - offset]
		if type(reference) ~= "number" or type(current) ~= "number" or current < reference then
			return nil
		end
		return current - reference
	end

	--- Loads a flat list of mapping tables into the engine, replacing any
	--- previously loaded mappings. Each mapping must have at minimum:
	---   trigger           string  — the hotstring the user types
	---   replacement       string  — the text to inject
	--- Optional fields:
	---   is_word                  boolean — require a word boundary before the trigger
	---   is_case_sensitive        boolean — register the trigger LITERALLY, i.e. do
	---                                      not generate the cased family
	---   is_case_sensitive_strict boolean — compare exactly, no case folding
	---   auto_expand              boolean — fire on the trigger's own last char
	---   final_result             boolean — nothing may chain off the replacement
	---   group                    string  — logical group name for enable/disable
	---
	--- The two case flags are ORTHOGONAL and resolve to three match modes, the
	--- same three the AutoHotkey loader produces (hotstring_builder.ahk):
	---
	---   strict                     → "exact"   — only the casing written fires.
	---   is_case_sensitive, ¬strict → "fold"    — any casing fires, the
	---                                            replacement is emitted verbatim.
	---   neither                    → "conform" — any casing fires and the
	---                                            replacement takes the casing that
	---                                            was typed.
	---
	--- "fold" is what 592 shared entries need and what this engine used to get
	--- wrong: `"adn" = { output = "ADN", is_case_sensitive = true }` exists so that
	--- typing adn in ANY casing yields "ADN" — the literal registration is there to
	--- stop the family generating "Adn" → "Adn". Treating the flag as "compare
	--- exactly" meant typing "Adn" simply did nothing.
	--- Builds the replacement before publication, preserving the active catalogue on error.
	--- @param mappings table Array of mapping tables.
	--- @return boolean True after publication; false when the input is not a table.
	function engine:load_mappings(mappings)
		Logger.start(LOG, "Loading mappings…")
		local candidate_buckets = {}
		if type(mappings) ~= "table" then
			Logger.error(LOG, "load_mappings(): expected table, got %s.", type(mappings))
			return false
		end

		local registered = 0

		--- Files one ready-resolved entry into the bucket of its tail codepoint.
		--- @param trigger string The trigger exactly as the matcher will compare it.
		--- @param replacement string The text this trigger injects.
		--- @param mode string One of "exact", "fold", "conform".
		--- @param source table The originating mapping, for the flags shared by every
		---   entry derived from it.
		local function register_one(trigger, replacement, mode, source)
			local cps, n = utf8_codepoints(trigger)
			if n == 0 then return end
			-- Bucket key: the tail codepoint, Unicode-folded. trig_fold rather than
			-- string.lower because the latter is ASCII-only, so an accented tail typed
			-- as "Ê" probed a bucket registered under "ê" and never matched.
			local key    = text_utils.trig_fold(cps[n])
			local bucket = candidate_buckets[key]
			if not bucket then bucket = {} ; candidate_buckets[key] = bucket end
			bucket[#bucket + 1] = {
				trigger      = trigger,
				-- Canonical side of a "fold" compare, precomputed so the hot path folds
				-- only what the user typed. The trigger itself stays AS WRITTEN, because
				-- it is what every consumer of a match result sees.
				trigger_folded = mode == "fold" and text_utils.trig_fold(trigger) or nil,
				replacement  = replacement,
				tlen         = n,
				match_mode   = mode,
				is_word      = source.is_word == true,
				-- Absent means NOT auto, matching the AutoHotkey loader: it emits the
				-- "*" flag only when the TOML says auto_expand = true. An entry that
				-- does not opt in waits for a terminator, which is the whole point of
				-- the field — "ya" must not fire in the middle of "yaourt".
				auto_expand  = source.auto_expand == true,
				final_result = source.final_result == true,
				-- The languages in which a word fires it (language_blocked above).
				conflicts    = source.conflicts,
				-- Collision priority, already through the cascade by the time it gets
				-- here (the loader owns the source tier, because only it knows which
				-- file an entry came from). Absent means "the caller has no opinion",
				-- and every such entry scores the same, so relative order is unchanged.
				priority     = tonumber(source.priority) or 0,
				group        = source.group or "",
				-- The section inside that group, carried since 2026-08-05. It was
				-- dropped here, so every consumer asking the delay/colour cascade
				-- about a match could only ever name the CATEGORY — the per-section
				-- rung was unreachable from the engine no matter what the settings
				-- window stored. That silently affected two things at once: the
				-- expansion-delay gate on the keystroke path, and the preview's
				-- per-section "hide the bubble" override.
				section      = source.section,
				-- The trigger as the catalogue writes it, which names a fired entry for
				-- « Ne plus jamais corriger » (the result's source_trigger).
				source_trigger = source.source_trigger,
				personal_source = source.personal_source and PersonalFiles.copy(source.personal_source) or nil,
				-- Provenance, carried since 2026-08-05. This record is a WHITELIST —
				-- anything the loader does not copy is gone by the time a consumer
				-- sees a match — and both of these were being dropped here, one layer
				-- below the place they were needed. `is_private` says the payload may
				-- not be persisted or logged; `field` names the personal_info.toml
				-- field it came from, which is what lets a preview ask
				-- _shared/hotstrings/data/personal_info/fields.toml whether it may be SHOWN.
				-- The two answer different questions and neither implies the other:
				-- the phone number is private and unmasked.
				is_private   = source.is_private == true,
				field        = source.field,
				-- The replacement presses a key: it is not plain text for a preview or
				-- a cascade, and the caret is no longer behind it after it fired.
				has_key_tokens = source.has_key_tokens == true,
				-- An action entry (action_entry.lua): what runs after the edit, and
				-- whether the trigger is erased first. Absent on a text entry.
				action        = source.action,
				workflow      = source.workflow,
				erase_trigger = ActionEntry.erase_of(source),
				-- The compiled output template of a `template = true` entry
				-- (hotstrings/engine/template): its `replacement` is the output as
				-- written, never typed; the driver renders and executes the template.
				template      = source.template,
				-- Registration order, the FINAL tiebreak. Lua's table.sort is not
				-- stable, so two entries equal on every other key came out in an order
				-- that depended on the sort's internals — a collision could elect a
				-- different winner between two runs of the same corpus.
				seq          = registered + 1,
			}
			registered = registered + 1
		end

		--- Files an entry and, for a trigger with an inner space, its no-break
		--- and narrow no-break space variants: a no-break space typed inside a
		--- trigger counts as a space on every OS (maintainer decision HSE-003,
		--- 2026-11-12; the macOS registry's add_with_space_variants). A trigger
		--- starting with a space is a word-boundary guard and keeps its own.
		--- @param trigger string
		--- @param replacement string
		--- @param mode string
		--- @param source table
		local function register(trigger, replacement, mode, source)
			register_one(trigger, replacement, mode, source)
			local starts_with_space = trigger:sub(1, 1) == " " or trigger:sub(1, 2) == "\194\160"
				or trigger:sub(1, 3) == "\226\128\175"
			if not starts_with_space and trigger:find(" ", 1, true) then
				register_one((trigger:gsub(" ", "\194\160")), replacement, mode, source)
				register_one((trigger:gsub(" ", "\226\128\175")), replacement, mode, source)
			end
		end

		--- Registers a mapping that has opted into case conformance.
		---
		--- One entry suffices whenever the trigger's Title and UPPER forms are each
		--- unique and the same length as the lowercase form, because conforming at
		--- fire time then reproduces exactly what registering the three variants
		--- would have. That is the overwhelming majority and it is also what macOS
		--- does, for the same reason.
		---
		--- It does NOT suffice when a character's shifted form is a different
		--- character or a different NUMBER of characters — on this layout the comma
		--- shifts to no-break-space + ";" — because the variant then has its own
		--- length and its own tail codepoint, so it belongs in its own bucket. Those
		--- are registered explicitly, exactly as macOS registers them.
		--- @param m table The source mapping.
		local function register_case_family(m)
			local lower      = text_utils.trig_lower(m.trigger)
			local _, lower_n = utf8_codepoints(lower)
			local titles     = text_utils.trig_title(lower)
			local uppers     = text_utils.trig_upper(lower)

			local function same_shape(variants)
				if #variants ~= 1 then return false end
				local _, n = utf8_codepoints(variants[1])
				return n == lower_n
			end

			if same_shape(titles) and same_shape(uppers) then
				register(lower, m.replacement, "conform", m)
				return
			end

			register(lower, m.replacement, "exact", m)
			for _, t in ipairs(titles) do
				if t ~= lower then register(t, text_utils.repl_title(m.replacement), "exact", m) end
			end
			for _, u in ipairs(uppers) do
				-- A single-character body has Title == UPPER. Registering both would put
				-- two entries with the same trigger and the same replacement in one
				-- bucket, which the tooltip would then offer twice.
				local is_title = false
				for _, t in ipairs(titles) do
					if u == t then is_title = true ; break end
				end
				if u ~= lower and not is_title then
					register(u, text_utils.repl_upper(m.replacement), "exact", m)
				end
			end
		end

		local loaded = 0
		for _, m in ipairs(mappings) do
			if m.personal_source ~= nil and not PersonalFiles.is_descriptor(m.personal_source) then
				Logger.error(LOG, "load_mappings(): invalid personal-file descriptor — retaining the catalogue.")
				return false
			end
			if type(m.trigger) == "string" and m.trigger ~= "" and type(m.replacement) == "string" then
				if m.is_case_sensitive_strict == true then
					register(m.trigger, m.replacement, "exact", m)
				elseif m.is_case_sensitive == true then
					register(m.trigger, m.replacement, "fold", m)
				else
					register_case_family(m)
				end
				loaded = loaded + 1
			end
		end

		-- Sort each bucket by collision priority, then longest-first, then by
		-- registration order. Same key order as the macOS registry and the
		-- AutoHotkey engine (maintainer decision 2026-12-04): PRIORITY is
		-- primary, so a higher-priority shorter trigger beats a longer one, and
		-- length arbitrates an equal priority. Registration order follows the
		-- loader's group order, the two last keys of the other drivers.
		for _, bucket in pairs(candidate_buckets) do
			table.sort(bucket, function(a, b)
				if a.priority ~= b.priority then return a.priority > b.priority end
				if a.tlen ~= b.tlen then return a.tlen > b.tlen end
				return a.seq < b.seq
			end)
		end
		local bucket_count = TableUtil.count(candidate_buckets)
		Logger.success(LOG, "Mappings loaded (%d mapping(s) → %d entry(ies), %d bucket(s)).",
			loaded, registered, bucket_count)
		-- Project only the compiled catalogue that is about to become live. A
		-- refused reload retains the previous set just like the matching buckets.
		local compiled = {}
		for _, bucket in pairs(candidate_buckets) do
			for _, entry in ipairs(bucket) do compiled[#compiled + 1] = entry end
		end
		local index = require("metrics.engine.privacy.trigger_roi").trigger_index(compiled)
		_buckets = candidate_buckets
		_trigger_index = index
		_mapping_state = {
			generation = _mapping_state.generation + 1,
			mappings = loaded,
			entries = registered,
			buckets = bucket_count,
		}
		return true
	end

	--- Whether a word normalized by the qualified ROI case profile is already a live trigger, irrespective of case mode.
	--- @param word string Physical word normalized by the qualified ROI case profile.
	--- @return boolean|nil Nil until a catalogue has been admitted.
	function engine:is_known_trigger(word)
		return require("metrics.engine.privacy.trigger_roi").known_trigger(_trigger_index, word)
	end

	--- The live entries, as the missed-hotstring index takes them
	--- (matcher/opportunity.lua M.build).
	--- @return table Array of detached records.
	function engine:opportunity_entries()
		local entries = {}
		for _, bucket in pairs(_buckets) do
			for _, mapping in ipairs(bucket) do
				entries[#entries + 1] = {
					trigger = mapping.trigger, output = mapping.replacement, mode = mapping.match_mode,
					priority = mapping.priority, seq = mapping.seq, conflicts = mapping.conflicts,
					is_private = mapping.is_private, group = mapping.group, personal_source = mapping.personal_source,
					opaque = mapping.has_key_tokens or mapping.action ~= nil or mapping.template ~= nil,
				}
			end
		end
		return entries
	end

	--- How many of the buffer's last codepoints were typed by hand.
	--- @return number
	function engine:hand_typed()
		return _hand_typed
	end

	--- Ends the hand-typed run without touching the buffer: the caret moved or
	--- the text changed in a way the word-reset options leave in the buffer.
	function engine:forget_hand_typed()
		_hand_typed = 0
	end

	--- Returns detached metadata for the last successfully published catalogue.
	--- @return table Generation and mapping, compiled entry, and bucket counts.
	function engine:mapping_state()
		return {
			generation = _mapping_state.generation,
			mappings = _mapping_state.mappings,
			entries = _mapping_state.entries,
			buckets = _mapping_state.buckets,
		}
	end

	--- Picks the mapping that fires for the last codepoint of `cps`, across the
	--- two paths. Shared by the typed character and the cascade, which asks the
	--- same question of the text an expansion just produced, so that a cascaded
	--- step can never decide differently from a typed one.
	---
	--- Delegates to the module-level matcher rather than carrying its own copy.
	--- This body used to be a closure over `_buf_cps`, which is precisely what
	--- made the matcher inseparable from buffer ownership and blocked the macOS
	--- adoption. Two copies of one search is also how a sibling gets forgotten,
	--- which this repository has paid for more than once.
	--- @param cps table Array of codepoints; the last one completes the trigger.
	--- @param is_terminator boolean Whether that last codepoint is an end character.
	--- @return table|nil mapping
	--- @return number|nil tlen Trigger length in codepoints.
	--- @return string|nil replacement Effective replacement.
	--- @return boolean|nil via_end_char Whether the end-char path won.
	--- @return boolean|nil nbsp_stripped Whether a no-break space preceded the terminator.
	--- @return boolean|nil final_noop Whether a final immediate entry that changes
	---   nothing won, which claims its text against the next end character.
	local function select_match(cps, is_terminator, text_is_claimed)
		local buf_len = #cps
		-- Path A — auto_expand: fires on the trigger's own last character.
		local auto_map, auto_len, auto_repl, auto_noop =
			M.best_match_at(cps, _buckets, buf_len, true, _start_is_boundary)
		if auto_map and M.final_end_outranks(cps, _buckets, buf_len, _start_is_boundary, auto_map) then
			auto_map, auto_len, auto_repl, auto_noop = nil, nil, nil, false
		end

		-- Path B — end-char: a non-auto trigger fires only when a terminator
		-- follows it, so the body excludes the character just typed.
		--
		-- French typography complicates exactly two terminators. The layout emits
		-- ":" and ";" as NNBSP+":" / NNBSP+";", so the no-break space lands in the
		-- buffer BETWEEN the trigger and the terminator and the body must exclude
		-- it too. Windows (hotstring_match.ahk) and macOS (expander.lua) both do
		-- this; Linux did not, so a trigger followed by a typographic colon simply
		-- never matched there.
		--
		-- The space is tolerated, not required: a bare ":" or ";" ends a trigger
		-- too, on the three OS (maintainer decision HCD-2, 2026-11-21: the user is
		-- responsible for the hotstrings they create, and no shipped catalogue
		-- rule misfires, test-hotstring-bare-colon-catalogue.cjs). A trigger whose
		-- own last codepoint is ":" still fires on the auto path untouched.
		local end_map, end_len, end_repl, nbsp_stripped, end_noop = nil, nil, nil, false, false
		if is_terminator and not text_is_claimed then
			local typed = cps[buf_len]
			local body_len = buf_len - 1
			if typed == ":" or typed == ";" then
				local preceding = body_len >= 1 and cps[body_len] or nil
				if preceding == NNBSP_CHAR or preceding == NBSP_CHAR then
					body_len = body_len - 1
					nbsp_stripped = true
				end
			end
			end_map, end_len, end_repl, end_noop =
				M.best_match_at(cps, _buckets, body_len, false, _start_is_boundary)
			if not end_map then nbsp_stripped = false end
		end

		-- Resolve across the two paths by PRIORITY, then LENGTH, as Windows does
		-- (_HSE_EndCharBeats): the immediate entry keeps a full tie. A winner that
		-- changes nothing is a mask: no edit, and nothing below it fires. Only an
		-- immediate final mask claims its text against the next end character.
		if end_map and (not auto_map or M.end_beats_auto(end_map, auto_map)) then
			if end_noop then return nil end
			return end_map, end_len, end_repl, true, nbsp_stripped
		end
		if auto_map then
			if auto_noop then return nil, nil, nil, nil, nil, auto_map.final_result == true end
			return auto_map, auto_len, auto_repl, false, false
		end
		return nil
	end

	--- The identity of a rule for the same-spec guard: two registrations of the
	--- same trigger and the same completion kind are one spec, whichever source
	--- or casing family they came from.
	--- @param mapping table A loaded mapping.
	--- @return string
	local function spec_key(mapping)
		return text_utils.trig_lower(mapping.trigger or "") .. "\0" .. (mapping.auto_expand and "auto" or "end")
	end

	--- Lets the text an expansion produced complete one more hotstring, until the
	--- chain holds `max_arrows` expansions (arrows), and returns ONE net edit for
	--- the whole chain.
	---
	--- The chain is resolved on a virtual copy of the buffer BEFORE anything is
	--- injected, so the application receives a single burst (the atomicity the
	--- drivers rely on: no intermediate text on screen, no keystroke that can land
	--- between two bursts, and an Undo that restores what the user typed rather
	--- than a half-way text). Each step asks `select_match` the very question a
	--- typed character would, of the virtual buffer the previous step produced.
	---
	--- Stops at the first of: the arrow bound, a step that is `final_result`
	--- (nothing may chain off it), no match, the same spec again (the guard that
	--- makes `ab` -> `cab` terminate), or a refusal from `options.cascade_gate`
	--- (the per-step expansion delay, which only the driver can resolve).
	--- The end character that completed the first step is carried through the
	--- whole chain, whatever its delimiter's "consumed" choice, so that a chain
	--- gives the same text for a consumed and an unconsumed delimiter. A
	--- following end step takes it as its own terminator; a step that would
	--- swallow it (an auto step whose trigger reaches it) ends the chain instead,
	--- so the end character the user typed always lands after the final text.
	--- What is still there at the end is replayed by the caller, unless its
	--- delimiter is consumed, in which case it is swallowed once, exactly as a
	--- typed key's would be.
	--- @param first table The first step's result, as built by on_char.
	--- @param first_mapping table The mapping that produced `first`.
	--- @param max_arrows number Most expansions the chain may hold, the first one included (>= 2).
	--- @param options table on_char options (terminator_consumed, cascade_gate).
	--- @return table result The first result when nothing cascaded, else the net edit.
	local function cascade(first, first_mapping, max_arrows, options)
		if not M.valid_cascade_max_arrows(max_arrows) then
			Logger.error(LOG, "cascade(): max_arrows must be a whole number from %d to %d, got %s.",
				M.CASCADE_MIN_ARROWS, M.CASCADE_MAX_ARROWS, tostring(max_arrows))
			return first
		end
		if first.final_result or first.is_private or first.has_key_tokens or first.action or first.template then return first end

		local gate = options.cascade_gate
		local consumed = options.terminator_consumed == true
		local original_len = #_buf_cps
		-- Carried even when its delimiter is consumed: the consumption is applied
		-- once, at the end (see the tail of this function).
		local terminator = first.end_char and first.terminator or nil

		-- The registry question of one step; the loop itself is the shared Cascade.
		local function pick(vcps, vtimes, carried, _)
			local mapping, tlen, replacement, via_end_char, nbsp_stripped =
				select_match(vcps, carried ~= nil)
			if not mapping then return nil end
			if carried ~= nil and not via_end_char then
				Logger.debug(LOG, "Cascade stopped: an auto step would swallow the end character.")
				return nil
			end
			-- A private mapping (personal information) is never composed into another
			-- hotstring's output: its text must stay under its own redaction.
			if mapping.is_private then
				Logger.debug(LOG, "Cascade stopped: a private mapping takes no part.")
				return nil
			end
			-- Only plain text is a link: what a pressed key leaves behind the caret
			-- is not known, and a template types what its providers return.
			if mapping.has_key_tokens or mapping.template then
				Logger.debug(LOG, "Cascade stopped: a mapping that presses a key takes no part.")
				return nil
			end
			-- A terminator the chain still carries is the end character of an end
			-- step and the last codepoint of an auto step's trigger.
			local step_bc = InjectionPlan.erase_count({
				path = via_end_char and InjectionPlan.PATH_TERMINATOR or InjectionPlan.PATH_AUTO,
				trigger_len = tlen, event_len = 1, event_on_screen = true,
				nbsp_stripped = nbsp_stripped == true,
			})
			local step = {
				key             = spec_key(mapping),
				backspace_count = step_bc,
				replacement     = replacement,
				final_result    = mapping.final_result,
				trigger_length  = tlen,
			}
			if gate ~= nil then
				step.admit = function()
					return gate({
						trigger         = mapping.trigger,
						replacement     = replacement,
						group           = mapping.group,
						section         = mapping.section,
						is_private      = mapping.is_private,
						end_char        = via_end_char,
						expander_gap_ms = expander_gap_ms(via_end_char and (step_bc - tlen) or 1,
							step_bc, vtimes),
					})
				end
			end
			return step
		end

		local net = Cascade.resolve({
			buffer     = _buf_cps,
			times      = _buf_times,
			stamp      = _buf_times[original_len],
			first      = {
				key             = spec_key(first_mapping),
				backspace_count = first.backspace_count,
				replacement     = first.replacement,
				terminator      = terminator,
				final_result    = first.final_result,
			},
			max_arrows = max_arrows,
			pick       = pick,
		})
		if not net then return first end

		local stable = net.stable
		local net_replacement = net.replacement
		local net_bc = net.backspace_count
		local net_trigger = first.trigger
		if net_bc ~= first.backspace_count then
			-- The chain reached further left than the first trigger: Undo must
			-- restore the text that was really erased.
			local typed_end = original_len - (first.end_char and 1 or 0)
			net_trigger = table.concat(_buf_cps, "", stable + 1, typed_end)
			first.typed_trigger = net_trigger
		end
		first.trigger = net_trigger
		first.replacement = net_replacement
		first.backspace_count = net_bc
		-- A consumed terminator stays what on_char reported; a replayed one is
		-- whatever the chain left at its tail.
		if not consumed then
			first.terminator = terminator
			first.end_char = terminator ~= nil
		end
		first.final_result = net.final_result
		first.cascade_steps = net.steps
		return first
	end

	--- Appends a character to the rolling buffer and checks for a trigger match.
	--- Call this on every keypress (excluding modifier-only events).
	---
	--- @param ch     string  The typed character (UTF-8, one or more codepoints).
	--- @param opts   table   Optional terminator detection and consume policy.
	--- @return table|nil  On match: { trigger, replacement, backspace_count,
	---                               consume_terminator, group }.
	---                    Nil when no trigger matched.
	function engine:on_char(ch, opts)
		if type(ch) ~= "string" or ch == "" then return nil end
		local options            = type(opts) == "table" and opts or NO_OPTIONS
		local terminator_consumed = options.terminator_consumed == true
		local typed_at_ms         = tonumber(options.typed_at_ms) or false

		-- Append every codepoint of ch to the rolling buffer.
		-- One character is the ordinary key: it is appended as it is, without the
		-- array a longer text is split into.
		if is_single_codepoint(ch) then
			_buf_cps[#_buf_cps + 1] = ch
			_buf_times[#_buf_times + 1] = typed_at_ms
		else
			local cps, count = utf8_codepoints(ch)
			for index = 1, count do
				_buf_cps[#_buf_cps + 1] = cps[index]
				_buf_times[#_buf_times + 1] = typed_at_ms
			end
		end
		_hand_typed = math.min(_hand_typed + #cps, BUFFER_MAX_CHARS)
		-- Enforce the rolling window.
		while #_buf_cps > BUFFER_MAX_CHARS do
			table.remove(_buf_cps, 1)
			table.remove(_buf_times, 1)
			-- The start is no longer the start of anything the user typed.
			_start_is_boundary = false
			_start_is_line_start = false
		end

		-- The character is typed text and is never logged; the buffer length is
		-- enough to follow the matcher.
		Logger.debug(LOG, "on_char: buffer %d codepoint(s).", #_buf_cps)

		local text_is_claimed = _final_noop_pending
		_final_noop_pending = false
		local mapping, tlen, replacement, via_end_char, nbsp_stripped, final_noop =
			select_match(_buf_cps, options.is_terminator == true, text_is_claimed)
		_final_noop_pending = final_noop == true
		if not mapping then return nil end

		-- An end-char match always ERASES the terminator because it sits between
		-- the trigger and the caret. Whether it stays erased is a separate policy:
		-- consume=false replays the exact carrier after the replacement.
		-- On the auto path there is no terminator beyond the trigger — the
		-- consumed flag rides on the trigger's own last character — so only
		-- an end-char match extends the erase past the trigger. macOS states
		-- the same rule ("no terminator to consume on the auto path") and
		-- Windows counts Spec.Length plus the endchar only when one fired.
		local erase_terminator = via_end_char
		-- +1 for the terminator, +1 more for a stripped no-break space: both sit
		-- between the trigger and the caret, so both are replaced. Mirrors
		-- hotstring_dispatch.ahk (Spec.Length + endchar + HSE_TypoNbspStripped).
		local bc = InjectionPlan.erase_count({
			path = erase_terminator and InjectionPlan.PATH_TERMINATOR or InjectionPlan.PATH_AUTO,
			trigger_len = tlen, event_len = 1, event_on_screen = true,
			nbsp_stripped = nbsp_stripped == true,
		})
		-- Length, never the trigger: it is text the user typed, and the shared
		-- logger's default level makes a debug line an always-on one.
		Logger.debug(LOG, "Match: trigger of %d char(s), backspaces=%d end_char=%s.",
			tlen, bc, tostring(via_end_char))
		-- The trigger as it stands in the buffer: the first `tlen` codepoints of
		-- what the edit erases. A conform rule stores `adn` and fires on `Adn`;
		-- an Undo types this text back, as Windows (the buffer) and macOS (the
		-- matched text) do, never the stored spelling.
		local erase_start = #_buf_cps - bc + 1
		local typed_trigger = table.concat(_buf_cps, "", erase_start, erase_start + tlen - 1)
		local result = {
			trigger            = mapping.trigger,
			typed_trigger      = typed_trigger,
			-- The EFFECTIVE replacement, which in conform mode carries the casing the
			-- user typed rather than the casing stored at registration. Returning the
			-- stored one would make every conform entry emit lowercase.
			replacement        = replacement,
			backspace_count    = bc,
			consume_terminator = terminator_consumed,
			terminator         = via_end_char and ch or nil,
			end_char           = via_end_char,
			final_result       = mapping.final_result,
			group              = mapping.group,
			-- Carried alongside the group since 2026-08-05. The Linux daemon's
			-- expansion-delay gate already asked the cascade for
			-- `resolve(result.group, result.section)`, and this key was not here — so
			-- it always resolved at the CATEGORY level and a per-section delay, the
			-- third rung of five, could never take effect.
			section            = mapping.section,
			personal_source_id = mapping.personal_source and mapping.personal_source.id or nil,
			-- The trigger as the catalogue writes it: « Ne plus jamais corriger » names
			-- the entry by it (hotstrings/engine/language_conflicts.lua fired_entry).
			source_trigger     = mapping.source_trigger,
			-- The mapping's payload is PII and must not be persisted or logged in
			-- clear. This travels with the RESULT rather than being looked up again
			-- by the caller because the caller no longer holds the mapping: by the
			-- time it decides what to record, all it has is this table. macOS learnt
			-- the same thing — see expander.lua, which threads the flag through every
			-- sink rather than re-deriving it.
			is_private         = mapping.is_private,
			has_key_tokens     = mapping.has_key_tokens,
			action             = mapping.action,
			workflow           = mapping.workflow,
			erase_trigger      = mapping.erase_trigger,
			template           = mapping.template,
			-- The expansion delay's interval: last input letter to expander. An
			-- earlier pause in the trigger does not count (the delay measures how
			-- long the user waited before giving the expander); other shared-engine
			-- users may omit time.
			expander_gap_ms = expander_gap_ms(via_end_char and (bc - tlen) or 1, bc),
		}
		local max_arrows = options.cascade_max_arrows
		-- One arrow is the first expansion alone: nothing to chain.
		if max_arrows ~= nil and max_arrows ~= M.CASCADE_MIN_ARROWS then
			result = cascade(result, mapping, max_arrows, options)
		end
		-- The terminator typed back after the replacement: the injection plan's
		-- rule, applied to the final (possibly cascaded) result.
		result.replay_terminator = InjectionPlan.tail(
			result.end_char and InjectionPlan.PATH_TERMINATOR or InjectionPlan.PATH_AUTO,
			result.consume_terminator, result.terminator)
		if mapping.action then
			-- The edit before the action: this engine always sees the event on screen.
			local plan = ActionEntry.plan({
				path = via_end_char and InjectionPlan.PATH_TERMINATOR or InjectionPlan.PATH_AUTO,
				trigger_len = tlen, event_len = 1, event_on_screen = true, event_text = ch,
				terminator = result.terminator, consume_terminator = terminator_consumed,
				nbsp_stripped = nbsp_stripped == true, output = replacement or "", erase_trigger = mapping.erase_trigger,
			})
			result.backspace_count, result.replacement, result.replay_terminator = plan.erase, plan.text, plan.tail
		end
		return result
	end

	--- Clears the rolling typing buffer (e.g., on focus change or Escape key).
	--- @param at_boundary boolean|nil false when the caret moved somewhere this
	---        engine never saw (an arrow, Home, a click): the next text does not
	---        necessarily start a word. Omitted means a genuine boundary.
	--- @param at_line_start boolean|nil true when the caret is also at the start
	---        of an empty input line (a terminal prompt after a bare Enter, a
	---        field whose whole text is selected): a Backspace there deletes
	---        nothing. Ignored without a boundary.
	function engine:reset(at_boundary, at_line_start)
		_buf_cps = {}
		_buf_times = {}
		_hand_typed = 0
		-- A plain reset happens at a boundary — focus change, Escape, a
		-- final_result expansion — so what follows genuinely starts a word.
		_start_is_boundary = at_boundary ~= false
		_start_is_line_start = _start_is_boundary and at_line_start == true
		_final_noop_pending = false
		Logger.debug(LOG, "Buffer reset.")
	end

	--- Applies a pause long enough to start a new word (idle_resets_word): the
	--- buffer is forgotten at a word start. A buffer that is already empty at a
	--- word start has nothing to forget and keeps its line-start promise, since
	--- a pause changes nothing on screen.
	--- @return boolean reset Whether anything was forgotten.
	function engine:reset_after_pause()
		if #_buf_cps == 0 and _start_is_boundary then return false end
		engine.reset(engine, true)
		return true
	end

	--- Mirrors a Backspace: drops the last codepoint, as the application did.
	---
	--- A Backspace used to reset the whole buffer on Linux, so a corrected typo
	--- ("adx", Backspace, "n") never completed its trigger, and — worse — the
	--- reset declared a word boundary: "xy", Backspace, "adn " fired a word-only
	--- trigger in the middle of "xadn". macOS removes one character, and on an
	--- empty buffer notes that the text now continues something it never saw.
	---
	--- The Backspace that erases the last codepoint typed since the buffer
	--- started puts the caret back where that typing began, so the next
	--- character starts a word: "ab", Backspace, Backspace, "c★" expands even
	--- after an unknown start. A correction that leaves codepoints keeps the
	--- word open. On an empty buffer at the start of an empty line nothing was
	--- deleted and the word start stands. Windows (HSE_FeedBackspace) and macOS
	--- (keymap) apply the same rules.
	function engine:backspace()
		_final_noop_pending = false
		_hand_typed = math.max(0, _hand_typed - 1)
		if #_buf_cps == 0 then
			if _start_is_line_start and _start_is_boundary then return end
			_start_is_boundary = false
			_start_is_line_start = false
			return
		end
		table.remove(_buf_cps)
		table.remove(_buf_times)
		if #_buf_cps == 0 then _start_is_boundary = true end
	end

	--- Rewrites the buffer to reflect an expansion the driver has just injected:
	--- drops the codepoints the replacement consumed and appends the replacement
	--- itself. Call this INSTEAD of reset() when the mapping is not
	--- `final_result`, so the expanded text stays visible to the matcher and a
	--- later keystroke can complete a further trigger — which is what Windows and
	--- macOS both do. A driver that resets unconditionally can never chain.
	---
	--- Deliberately does NOT re-run matching. Chaining happens on the next real
	--- keystroke, exactly as it does on macOS, and that is what makes an
	--- expansion whose replacement contains its own trigger impossible to loop on.
	--- @param result table The table returned by on_char.
	function engine:apply_expansion(result)
		if type(result) ~= "table" then return end
		_hand_typed = 0
		local replacement_time = _buf_times[#_buf_times] or false
		local consumed = tonumber(result.backspace_count) or 0
		for _ = 1, consumed do
			if #_buf_cps == 0 then break end
			table.remove(_buf_cps)
			table.remove(_buf_times)
		end
		local cps = utf8_codepoints(result.replacement or "")
		for _, cp in ipairs(cps) do
			_buf_cps[#_buf_cps + 1] = cp
			_buf_times[#_buf_times + 1] = replacement_time
		end
		if result.end_char and not result.consume_terminator then
			local terminator_cps = utf8_codepoints(result.terminator or "")
			for _, cp in ipairs(terminator_cps) do
				_buf_cps[#_buf_cps + 1] = cp
				_buf_times[#_buf_times + 1] = replacement_time
			end
		end
		while #_buf_cps > BUFFER_MAX_CHARS do
			table.remove(_buf_cps, 1)
			table.remove(_buf_times, 1)
			_start_is_boundary = false
			_start_is_line_start = false
		end
		Logger.debug(LOG, "Expansion applied: buffer %d codepoint(s).", #_buf_cps)
	end

	--- Rewrites the buffer to the text a Backspace undo typed back in place of an
	--- expansion: what preceded the trigger, then the restored trigger and its
	--- terminator. The buffer then reads what the line reads, so the trigger key
	--- typed again expands at once (« adn★ », Backspace, « ★ » gives « ADN »
	--- again), and a word-only rule still sees the letters before the trigger.
	--- Windows (HSE_UndoExpansion) and macOS (undo_on_backspace) do the same.
	--- @param text string What the buffer holds from its start to the caret.
	--- @param at_boundary boolean Whether the buffer's start abuts a word boundary,
	---        as it did before the expansion.
	--- @param typed_at_ms number|false The restore's monotonic time, the stamp of
	---        every restored codepoint; false when the caller keeps no timing.
	function engine:restore(text, at_boundary, typed_at_ms)
		if type(text) ~= "string" then error("engine:restore(): the text must be a string", 2) end
		if type(at_boundary) ~= "boolean" then error("engine:restore(): the boundary must be a boolean", 2) end
		if typed_at_ms ~= false and type(typed_at_ms) ~= "number" then
			error("engine:restore(): the time must be a number or false", 2)
		end
		_buf_cps = {}
		_buf_times = {}
		_hand_typed = 0
		for _, cp in ipairs((utf8_codepoints(text))) do
			_buf_cps[#_buf_cps + 1] = cp
			_buf_times[#_buf_times + 1] = typed_at_ms
		end
		_start_is_boundary = at_boundary
		_start_is_line_start = false
		_final_noop_pending = false
		while #_buf_cps > BUFFER_MAX_CHARS do
			table.remove(_buf_cps, 1)
			table.remove(_buf_times, 1)
			_start_is_boundary = false
		end
		Logger.debug(LOG, "Buffer restored: %d codepoint(s).", #_buf_cps)
	end

	--- Returns the current rolling typing buffer as a UTF-8 string. The LLM
	--- prediction engine detects its own trigger sequences in the same typing
	--- context the hotstring matcher sees, so both work off this one buffer rather
	--- than each keeping a separate copy.
	--- @return string The concatenated codepoints currently in the buffer.
	function engine:current_buffer()
		return table.concat(_buf_cps)
	end

	--- Returns this exact input owner's rolling-buffer start boundary.
	--- @return boolean known_boundary
	function engine:buffer_starts_at_word_boundary()
		return _start_is_boundary == true
	end

	--- Captures timing for an exact tail from this engine's physical input owner;
	--- the tail's last codepoint is its expander.
	--- @param count number Positive integer of retained codepoints.
	--- @return table|nil Detached timing summary, or nil for an invalid tail.
	function engine:tail_timing_receipt(count)
		if type(count) ~= "number" or count < 1 or count % 1 ~= 0 or count > #_buf_cps then
			return nil
		end
		return { expander_gap_ms = expander_gap_ms(1, count) }
	end

	--- The mappings the engine is currently considering, for the preview bubble.
	---
	--- Reads the instance's own buffer and boundary state so a caller does not
	--- have to reconstruct either — reconstructing `_start_is_boundary` outside is
	--- exactly how a preview ends up disagreeing with the engine about whether a
	--- trigger can fire.
	--- @param limit number|nil Stop after this many candidates.
	--- @return table Array of { trigger, replacement, group, section, fires, blocked }.
	function engine:candidates(limit)
		return M.candidates_at(_buf_cps, _buckets, #_buf_cps, _start_is_boundary, limit)
	end

	return engine
end

return M
