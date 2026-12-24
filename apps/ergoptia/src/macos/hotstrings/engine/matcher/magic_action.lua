--- hotstrings/engine/matcher/magic_action.lua

--- ==============================================================================
--- MODULE: What the Magic Key Fires (macOS)
--- DESCRIPTION:
--- Resolves the hotstring the magic key would fire on a buffer, for the preview
--- and for the key itself, so the tooltip cannot promise another one.
---
--- FEATURES & RATIONALE:
--- 1. Pure: it reads the expander's state and registry and changes neither.
--- 2. Each action says how many codepoints it covers, the magic key included: a
---    longer hotstring takes a shorter one's text back only when it covers it.
--- ==============================================================================

local M = {}

local HotstringCore = require("hotstrings.engine.matcher.engine")
local Terminators = require("hotstrings.engine.expander.terminators")
local text_utils = require("core.text.engine.utils")

local NNBSP = "\xE2\x80\xAF"  -- U+202F, 3 UTF-8 bytes
local NBSP  = "\xC2\xA0"      -- U+00A0, 2 UTF-8 bytes

--- The uppercase form of a letter magic key, which completes an uppercase
--- trigger (HSE-004), or nil for a key without one (★, punctuation).
--- @param magic string The configured magic key.
--- @return string|nil upper
function M.cased_magic(magic)
	if type(magic) ~= "string" or text_utils.utf8_len(magic) ~= 1 then return nil end
	local upper = text_utils.trig_upper(magic)[1]
	if upper == nil or upper == magic then return nil end
	return upper
end

local NO_BUCKET = {}

--- The last codepoint of a text, or nil.
local function last_char(text)
	local ok, offset = pcall(utf8.offset, text, -1)
	return ok and offset and text:sub(offset) or nil
end

--- Sorts actions by the rank of the registry's one comparator.
local function by_rank(actions)
	table.sort(actions, function(a, b)
		return (a.mapping.registry_rank or math.huge) < (b.mapping.registry_rank or math.huge)
	end)
	return actions
end

--- Adds the action of an immediate mapping that the magic key completes.
local function add_auto(actions, engine, mapping, auto_buffer, kind, remaining_delay)
	local eff_plain, typed, eff_repl, is_noop = engine.would_fire(mapping, auto_buffer)
	if not eff_plain and not is_noop then return end
	actions[#actions + 1] = {
		mapping = mapping, kind = kind, covers = mapping.tlen, remaining_delay = remaining_delay,
		eff_plain = eff_plain, typed = typed, eff_repl = eff_repl, is_noop = is_noop == true,
	}
end

--- The immediate mappings the key completes: the true star ones, then the literal
--- ones whose suffix merely equals the configured key. update_trigger_char leaves
--- the latter untouched: they fire through the ordinary auto path, its timing gate
--- included. Both come from narrow indexes, the bare key's bucket apart, so the
--- actions are merged by registry rank. The preview asks at each keystroke and most
--- find no bucket: the buffer with the key is built only for one that has.
--- @param spelled string The key as the trigger spells it: its uppercase completes
---   an uppercase trigger (HSE-004).
--- @return table actions
local function auto_actions(engine, buffer, spelled, ordinary_auto_allowed)
	local registry, tail = engine.registry, last_char(buffer)
	local star_bucket = tail and registry.mappings_for_star_tail(tail, buffer) or nil
	local bare_star_bucket = registry.mappings_for_star_tail("")
	local literal_of = registry.mappings_for_literal_magic_tail
	if type(literal_of) ~= "function" then literal_of = function() return nil end end
	local literal_bucket = tail and literal_of(tail, buffer) or nil
	local bare_literal_bucket = literal_of("")
	local actions = {}
	local wanted = star_bucket or bare_star_bucket or literal_bucket or bare_literal_bucket
	if not wanted then return actions end
	local auto_buffer = buffer .. spelled
	local function star(bucket)
		for _, mapping in ipairs(bucket or NO_BUCKET) do
			if mapping.auto and mapping.has_magic and engine.group_active(mapping) then
				add_auto(actions, engine, mapping, auto_buffer, "star")
			end
		end
	end
	local function literal(bucket)
		for _, mapping in ipairs(bucket or NO_BUCKET) do
			if mapping.auto and not mapping.has_magic and engine.group_active(mapping) then
				local allowed, remaining = true, nil
				if ordinary_auto_allowed ~= nil then allowed, remaining = ordinary_auto_allowed(mapping) end
				if allowed then add_auto(actions, engine, mapping, auto_buffer, "literal_auto", remaining) end
			end
		end
	end
	star(star_bucket)
	star(bare_star_bucket)
	literal(literal_bucket)
	literal(bare_literal_bucket)
	return by_rank(actions)
end

--- The mappings ending before a typographic space typed ahead of the key, but for
--- those that end with that space, which the caller lists already.
local function mappings_before_space(registry, buffer, tail, listed_bucket)
	local before_space = buffer:sub(1, #buffer - #tail)
	local preceding = last_char(before_space)
	local listed, spaced = {}, {}
	for _, mapping in ipairs(listed_bucket or NO_BUCKET) do listed[mapping] = true end
	for _, mapping in ipairs(preceding and registry.mappings_for_tail(preceding, before_space) or NO_BUCKET) do
		if not listed[mapping] then spaced[#spaced + 1] = mapping end
	end
	return spaced
end

--- The mappings that wait for an end character, the magic key being one.
--- @return table actions
local function end_actions(engine, buffer, magic, physical_magic)
	local registry, actions = engine.registry, {}
	if buffer == "" or not registry.is_terminator(magic) then return actions end
	local tail, end_buffer = last_char(buffer), buffer .. physical_magic
	local function add(bucket)
		for _, mapping in ipairs(bucket or NO_BUCKET) do
			local match = not mapping.auto and engine.group_active(mapping)
				and engine.terminator_match(mapping, end_buffer, physical_magic, true)
			if match then
				actions[#actions + 1] = {
					mapping = mapping, kind = "autocorrect", covers = match.covers,
					eff_plain = match.eff_plain, typed = match.typed_trigger, eff_repl = match.eff_repl,
					is_noop = match.is_noop,
				}
			end
		end
	end
	local bucket = tail and registry.mappings_for_tail(tail, buffer)
	add(bucket)
	-- A separately typed typographic space can precede the magic colon or semicolon.
	if physical_magic == magic and (magic == ":" or magic == ";") and (tail == NBSP or tail == NNBSP) then
		add(mappings_before_space(registry, buffer, tail, bucket))
		by_rank(actions)
	end
	return actions
end

--- The order the engine tries the actions in: the end-character ones that beat the
--- immediate winner, the immediate ones, then every end-character one again, for a
--- last chance when the immediate path declines at commit. A mask blocks what
--- follows it: it is kept, and nothing beyond it.
--- @return table attempts
local function in_order(ends, autos)
	local all, attempts = {}, {}
	for _, action in ipairs(ends) do
		if not autos[1] or HotstringCore.end_beats_auto(action.mapping, autos[1].mapping) then all[#all + 1] = action end
	end
	for _, list in ipairs({ autos, ends }) do
		for _, action in ipairs(list) do all[#all + 1] = action end
	end
	for _, action in ipairs(all) do
		attempts[#attempts + 1], action.reachable = action, true
		if action.is_noop then break end
	end
	return attempts
end

--- The magic key as a trigger spells it: its uppercase completes an uppercase one
--- (HSE-004). nil when the typed characters are not that key.
local function as_trigger_spells(magic, event_chars)
	if event_chars == nil then return magic end
	if event_chars == M.cased_magic(magic) then return event_chars end
	return Terminators.matches_magic_event(event_chars, magic) and magic or nil
end

--- What the bubble may show: the actions the engine reaches that write something.
local function displayable(ends, autos)
	local candidates = {}
	for _, list in ipairs({ ends, autos }) do
		for _, action in ipairs(list) do
			if action.reachable and action.eff_plain then candidates[#candidates + 1] = action end
		end
	end
	return candidates
end

--- Resolves every static action reachable by pressing the magic key now.
---
--- This is the shared arbitration boundary for the keyboard engine and tooltip.
--- It returns the exact first action the engine will attempt plus the remaining
--- eligible rows. An end-character mapping beats an auto mapping by a strictly
--- longer trigger, or at equal length by a strictly higher priority; a full
--- tie stays with the auto mapping (HotstringCore.end_beats_auto). An entry
--- that changes nothing is a mask that blocks every attempt after it. Group
--- state, terminator state, auto-expand eligibility and case/word matching are all resolved here. The
--- optional predicate is the eventtap's ordinary-auto timing gate; explicit
--- magic mappings bypass it, while literal mappings that merely happen to end
--- with a newly selected magic key retain their historical timing semantics.
---
--- `attempts` preserves the engine's fallback order. `candidates` contains each
--- displayable candidate once, in the UI's end-char then star order.
--- @param engine table { state, registry, would_fire, group_active, terminator_match }, the
---        expander's own.
--- @param buffer string Buffer before the magic key is pressed.
--- @param ordinary_auto_allowed function|nil Runtime eligibility for literal autos.
--- @param event_chars string|nil Real physical payload at commit time. Preview
---        callers omit it and resolve the configured logical action.
--- @return table|nil resolution
function M.resolve(engine, buffer, ordinary_auto_allowed, event_chars)
	if type(buffer) ~= "string" then return nil end
	if ordinary_auto_allowed ~= nil and type(ordinary_auto_allowed) ~= "function" then return nil end
	local magic = engine.state.magic_key
	if type(magic) ~= "string" or magic == "" then return nil end
	local spelled = as_trigger_spells(magic, event_chars)
	if not spelled then return nil end

	local autos = auto_actions(engine, buffer, spelled, ordinary_auto_allowed)
	local ends = end_actions(engine, buffer, magic, event_chars or magic)
	local attempts = in_order(ends, autos)
	if #attempts == 0 then return nil end

	local winner = nil
	for _, action in ipairs(attempts) do
		if action.eff_plain then winner = action; break end
	end
	return { winner = winner, attempts = attempts, candidates = displayable(ends, autos) }
end

return M
