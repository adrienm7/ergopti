--- hotstrings/engine/expander/state.lua

--- ==============================================================================
--- MODULE: Keymap CoreState factory
--- DESCRIPTION:
--- Owns the shared-state table passed by reference to every keymap submodule
--- (Registry, Expander, LLMBridge, utils). Previously defined inline in
--- keymap/init.lua; extracting it here makes the set of invariants that the
--- submodules rely on explicit and easier to reason about in isolation.
---
--- FEATURES & RATIONALE:
--- 1. Single Source of Truth for initial values: a factory function seeds
---    every field from the canonical DEFAULT_STATE / DELAYS_DEFAULT tables
---    supplied by keymap/init.lua. Submodules never re-declare defaults.
--- 2. Closure-bound methods: suppress_rescan and suppress_rescan_keep_buffer
---    are bound to the new state table at creation time so callers never have
---    to thread the state handle through.
--- 3. Declared Invariants: comments on the index fields document which pairs
---    must stay consistent (e.g. mappings / mappings_by_tail_char) — the
---    Registry is responsible for maintaining these after any structural
---    change, but the invariant lives here with the state definition.
--- ==============================================================================

local TimerScheduler = require("core.events.timer_scheduler")
local M  = {}





--- ===============================================
--- ===============================================
--- ======= 1/ Default Initialisation Seeds =======
--- ===============================================
--- ===============================================

-- Default seconds the rescan window uses when callers do not pass an explicit
-- duration to suppress_rescan(). Picked empirically to bridge the gap between
-- an expansion firing and the next user keystroke without swallowing more
-- than one human-speed key.
local DEFAULT_SUPPRESS_SEC      = 0.5

-- Suppression window applied after a FINAL-RESULT expansion, which must also
-- outlast the replacement landing on screen. Named here, beside the default it
-- doubles, because a bare literal at the call site is a magic number whose
-- relationship to that default is invisible (project convention 5.1).
M.FINAL_RESULT_SUPPRESS_SEC = DEFAULT_SUPPRESS_SEC * 2
local DEFAULT_SUPPRESS_KEEP_SEC = 0.3




-- =====================================
-- =====================================
-- ======= 2/ State Factory ============
-- =====================================
-- =====================================

--- Builds a fresh CoreState table seeded from the canonical defaults.
---
--- The returned table carries:
---   - the rolling keystroke buffer,
---   - the mapping database (flat list + O(1) lookup + tail-char buckets),
---   - the terminator/delay configuration pulled from the supplied defaults,
---   - bound closures (suppress_rescan / suppress_rescan_keep_buffer) that
---     mutate the same table rather than any module-level state.
---
--- Invariants the Registry must maintain after any structural change:
---   * mappings_lookup[trigger .. "\0" .. is_word .. "\0" .. auto] points to
---     the same entry that appears in mappings (flat list).
---   * For every entry e in mappings, e.tail_char indexes it inside
---     mappings_by_tail_char; if e.has_magic then e.star_base_tail_char
---     indexes it inside mappings_by_star_tail_char.
---   * mappings stays sorted by (tlen desc, is_word first, group_order asc,
---     seq asc) at all times.
---
--- @param defaults table The DEFAULT_STATE table from keymap/init.lua.
--- @param delays_default table The DELAYS_DEFAULT table from keymap/init.lua.
--- @return table The freshly-seeded CoreState.
function M.new(defaults, delays_default)
	if type(defaults) ~= "table" then
		error("state.new(): defaults must be a table (got " .. type(defaults) .. ").")
	end
	if type(delays_default) ~= "table" then
		error("state.new(): delays_default must be a table (got " .. type(delays_default) .. ").")
	end

	local s = {
		buffer                     = "",
		-- LLM prompt context is intentionally distinct from the cursor-relative
		-- hotstring buffer. Navigation always invalidates hotstring eligibility,
		-- while the user-facing llm_reset_on_nav preference may retain this text.
		llm_buffer                 = "",
		-- The hotstring buffer content up to the last private (personal-information)
		-- expansion: the AI context never shows anything of it. "" when none.
		llm_private_mark           = "",
		-- True when the character immediately to the LEFT of `buffer` is
		-- known to be a word terminator (or there is no character at all
		-- — start of input). Flipped to false whenever the cursor moves
		-- into an unobservable context (Backspace past the buffer's start,
		-- arrow / nav keys, mouse click, Ctrl/Cmd combos other than
		-- select-all, paste, undo, etc.). The expander consults this flag
		-- when an `is_word` mapping matches at byte index 1 of the buffer
		-- — without it we cannot distinguish « fresh document » from
		-- « cursor moved mid-word and buffer was wiped ».
		start_is_word_boundary     = true,
		-- True when the buffer's start is also the start of an empty input line
		-- (a terminal prompt after a bare Return, a field whose whole text Cmd+A
		-- or a browser's Cmd+L selected): a Backspace that finds the buffer empty
		-- there deleted nothing, so the word start stands. Only meaningful with
		-- start_is_word_boundary; every reset that moves the caret clears it.
		start_is_line_start        = false,
		magic_key                  = defaults.trigger_char,
		-- Flat list of mapping entries, sorted longest-first. See the
		-- invariants comment above for how the adjacent indexes must stay
		-- consistent with this list.
		mappings                   = {},
		mappings_lookup            = {},
		mappings_by_tail_char      = {},
		mappings_by_star_tail_char = {},
		-- Ordinary auto mappings that happened to end with a newly selected
		-- magic key are deliberately not reclassified as star mappings. Keep a
		-- narrow index for that rare collision so prospective magic resolution
		-- does not rescan the full (usually thousands-entry) magic tail bucket.
		mappings_by_literal_magic_tail = {},
		groups                     = {},
		seq_counter                = 0,
		-- Monotonic counter assigned on first registration of a group name;
		-- stable across disable/enable cycles so the sort tiebreaker
		-- (group_order asc) cannot flip priority of same-length triggers.
		group_order_counter        = 0,
		interceptors               = {},
		preview_providers          = {},
		shift_side                 = nil,
		processing_paused          = false,
		-- True while an Ergopti field that records a trigger, a key or a shortcut
		-- has the focus (M.set_recording_field): its keys reach it raw.
		recording_field_held       = false,
		last_key_time              = 0,
		last_key_was_complex       = false,
		no_rescan_until            = 0,
		-- Whether that window keeps the replacement in the buffer (a chain step),
		-- where a quick key could still complete a trigger spanning it.
		no_rescan_keeps_buffer     = false,
		lifecycle_generation       = 0,
		-- The pause, in seconds, after which the next key starts a new word
		-- (hotstrings.idle_reset_seconds, 0 = never) and whether a mouse click
		-- starts one (hotstrings.click_resets_word). Neutral here, so a bare
		-- registry fixture keeps the buffer; keymap/init.lua seeds both from the
		-- features manifest right after construction and owns their setters.
		IDLE_RESET_SEC             = 0,
		click_resets_word          = false,
		-- Whether a Backspace right after an expansion undoes it
		-- (hotstrings.backspace_restore_enabled) and for how many milliseconds
		-- after its commit (hotstrings.backspace_restore_window_ms). Off here,
		-- so a bare registry fixture keeps no undo record; keymap/init.lua seeds
		-- both from the features manifest and owns their setters.
		backspace_restore_enabled  = false,
		backspace_restore_window_ms = nil,
		-- Whether a space follows a hotstring the magic key expanded
		-- (hotstrings.magic_key_space_enabled), seeded the same way.
		magic_key_space_enabled    = false,
		-- What « = » does after a sum (hotstrings.typed_sums) and after a question
		-- about units (hotstrings.quick_units) or currencies, seeded the same way, and the answer
		-- the last « = » typed asked for (typed_sums.lua).
		typed_sums                 = "off",
		quick_units                = "off",
		quick_currencies                = "off",
		quick_times                = "off",
		quick_dates                = "off",
		quick_numbers                = "off",
		-- Whether the exchange rates are asked each day (daily_rates.lua).
		quick_rates_daily          = false,
		typed_sum_asked            = nil,
		-- Whether an arrow key (hotstrings.arrow_resets_word) and a Cmd/Ctrl
		-- shortcut (hotstrings.shortcut_resets_word) start a new word. Neutral
		-- (the word continues) until keymap/init.lua seeds them the same way.
		arrow_resets_word          = false,
		shortcut_resets_word       = false,
		-- Whether a tap-hold key's own command, or a shortcut struck while the
		-- navigation layer is on, starts a new word
		-- (hotstrings.tap_hold_resets_word). Karabiner tells that output apart
		-- with tagged F20 sentinels (hotstrings/engine/expander/control_sentinels.lua); the
		-- two fields below are what they said last.
		tap_hold_resets_word       = false,
		tap_hold_command_pending   = false,
		nav_layer_active           = false,
		-- The Cmd, Ctrl and Option flags the hand held when Karabiner's untagged
		-- context-menu marker announced a tap-hold key's Ctrl, Cmd or Option
		-- hold; nil while no such hold is down. A shortcut carrying a flag
		-- beyond these is the hold's.
		tap_hold_modifier_hand     = nil,
		-- The timeout the keyDown tap applies, projected from IDLE_RESET_SEC.
		WORD_TIMEOUT_SEC           = 0,
		-- How many expansions a chain of hotstrings may hold
		-- (hotstrings.cascade_max_arrows, 1 = a single expansion). Neutral here; keymap/init.lua seeds
		-- it from the features manifest and owns its setter. The two fields below
		-- are the current keystroke's pause and complex-key factor, published by the
		-- tap so a further cascade step is gated by the same delay rule.
		CASCADE_MAX_ARROWS         = 1,
		cascade_elapsed            = 0,
		cascade_complex_mult       = 1,
		BASE_DELAY_SEC             = defaults.expansion_delay,
		DELAYS                     = {},
		-- Per-section delay overrides (seconds), keyed first by owning group and
		-- then by section name. Section names are not globally unique across TOML
		-- files, so flattening this table lets one category change another's policy.
		SECTION_DELAYS             = {},
		DELAYS_DEFAULT             = delays_default,
		current_group              = nil,
		group_post_load_hooks      = {},
		ignored_window_titles      = {},
		ignored_window_patterns    = {},
	}

	-- Closure-bound so callers hold a single s reference and never have to
	-- thread the state handle through. suppress_rescan always wipes the
	-- buffer (used after an expansion) while suppress_rescan_keep_buffer
	-- leaves it intact (used for sequential hotstring chains).
	s.prepare_suppress_rescan = function(duration)
		return TimerScheduler.hotstring_time() + (tonumber(duration) or DEFAULT_SUPPRESS_SEC)
	end

	-- Memory-only commit half used after replacement buffer mutation. Keeping the
	-- native clock read in prepare_suppress_rescan() prevents a second clock fault
	-- from rolling Quartz back after the engine already describes new text.
	s.commit_suppress_rescan = function(deadline)
		s.no_rescan_until = deadline
		s.no_rescan_keeps_buffer = false
		s.buffer = ""
		if s.llm_context_text == nil then s.llm_buffer = "" end
		s.llm_private_mark = ""
		-- Post-expansion: the replacement just landed on screen. Treat the
		-- new cursor position as abutting a word boundary so the next typed
		-- char can fire word-boundary-required triggers — that mirrors the
		-- AHK HSEv2 contract (HSE_ApplyExpansion semantics).
		s.start_is_word_boundary = true
		s.start_is_line_start = false
	end

	s.suppress_rescan = function(duration)
		s.commit_suppress_rescan(s.prepare_suppress_rescan(duration))
	end

	--- Resolves the expansion delay (seconds) that applies to one mapping.
	---
	--- Canonical projections already resolve user section > user group > corpus
	--- through the shared cascade. Standalone registries retain their local chain:
	---   user-overridden group delay > TOML per-section delay > group delay > base.
	--- A group delay differing from its hardcoded default counts as a user
	--- override and wins over a per-section TOML value.
	---
	--- Lives on CoreState because TWO consumers need the same answer: the tap,
	--- which decides whether a trigger may still fire, and the preview, which
	--- decides how long to show the row offering it. The preview used to derive
	--- its lifetime from a coarse three-way key instead, so the tooltip could
	--- vanish while the trigger was still live, or linger after it had expired —
	--- promising an expansion the engine would refuse.
	--- @param m table A registry mapping (reads has_magic, group and section).
	--- @return number Delay in seconds; 0 means "always active".
	s.resolve_mapping_delay = function(m)
		if type(m) ~= "table" then return s.BASE_DELAY_SEC end
		local group = m.group and s.groups[m.group]
		local resolved = m.group and s.SECTION_DELAYS[m.group]
		if group and group.delay_resolved and resolved and resolved[m.section] ~= nil then
			return resolved[m.section]
		end
		if m.has_magic then return s.DELAYS.STAR_TRIGGER or s.BASE_DELAY_SEC end
		if m.group and s.DELAYS[m.group] ~= nil
			and s.DELAYS_DEFAULT[m.group] ~= nil
			and s.DELAYS[m.group] ~= s.DELAYS_DEFAULT[m.group] then
			return s.DELAYS[m.group]
		end
		local group_sections = m.group and s.SECTION_DELAYS[m.group] or nil
		if type(group_sections) == "table" and m.section
			and group_sections[m.section] ~= nil then
			return group_sections[m.section]
		end
		if m.group and s.DELAYS[m.group] then return s.DELAYS[m.group] end
		return s.BASE_DELAY_SEC
	end

	--- Returns whether an ordinary auto mapping is live and, when finite, how
	--- many seconds remain. Both the eventtap and prospective tooltip use this
	--- comparison; the caller supplies elapsed time so no consumer reads another
	--- consumer's transient clock state.
	--- @param m table Registry mapping.
	--- The comparison is in whole milliseconds, as on Windows (the configured seconds
	--- rounded to milliseconds against the elapsed milliseconds) and Linux: the exact
	--- deadline instant still fires, one millisecond later does not. A missing elapsed
	--- time fails closed, as there. The tooltip never promises a zero-length window
	--- (see literal_preview_allowed in ../../../ai/engine/bridge.lua).
	--- @param elapsed number|nil Seconds since the preceding physical key.
	--- @param complex_mult number|nil Modifier timing multiplier (defaults to 1).
	--- @return boolean allowed
	--- @return number|nil remaining Nil means the mapping has no deadline.
	s.mapping_delay_remaining = function(m, elapsed, complex_mult)
		local specific_delay = s.resolve_mapping_delay(m)
		local multiplier = tonumber(complex_mult) or 1
		-- Autocorrections are never stretched for complex keystrokes (they fire
		-- on letter combos, not modifier+letter sequences).
		local allowed_delay = m and m.group == "autocorrection"
			and specific_delay or (specific_delay * multiplier)
		local allowed_ms = math.floor(allowed_delay * 1000 + 0.5)
		if allowed_ms <= 0 then return true, nil end
		if type(elapsed) ~= "number" or elapsed ~= elapsed then return false, 0 end
		local elapsed_ms = math.floor(math.max(0, elapsed) * 1000 + 0.5)
		local remaining_ms = allowed_ms - elapsed_ms
		return remaining_ms >= 0, math.max(0, remaining_ms) / 1000
	end

	-- Returns true once committed: the LLM chain arms its fallback only after
	-- this commit (prediction_engine), and a missing value read as a refusal.
	s.suppress_rescan_keep_buffer = function(duration)
		s.no_rescan_until = TimerScheduler.hotstring_time() + (tonumber(duration) or DEFAULT_SUPPRESS_KEEP_SEC)
		s.no_rescan_keeps_buffer = true
		return true
	end

	-- Seed the initial per-group delays from defaults.
	for k, v in pairs(delays_default) do
		s.DELAYS[k] = v
	end

	-- Projects the configured idle reset onto the timeout the tap reads. The
	-- timeout used to be derived from the LARGEST active delay (+0.5 s, or never
	-- once any delay was 0, which every shipped configuration has), so in
	-- practice the buffer was never wiped and a word-start hotstring typed after
	-- a pause read the previous word. It is the user's setting now; delays and
	-- section overrides still call this after every change, which keeps the
	-- registry's snapshot/restore and refusal points unchanged.
	s.recompute_word_timeout = function()
		s.WORD_TIMEOUT_SEC = s.IDLE_RESET_SEC
	end
	s.recompute_word_timeout()

	return s
end

return M
