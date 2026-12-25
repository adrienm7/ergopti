--- _shared/keyboard/engine/wrap_pair.lua

--- ==============================================================================
--- MODULE: Wrap Pair Parameter
--- DESCRIPTION:
--- Resolves the wrap_pair parameter of the wrap_selection action to the left and
--- right symbols it names, for the macOS and Linux drivers. The value is either
--- a symbol of the built-in catalogue (_shared/keyboard/data/wrap_symbols/wrap_symbols.json,
--- opening or closing) or a custom pair written left|right.
---
--- FEATURES & RATIONALE:
--- 1. Pure: the caller passes the catalogue pairs it already loaded, so the
---    module needs neither a JSON decoder nor a path resolver.
--- 2. One rule, pinned by _shared/tests/corpus/action_parameters/wrap_pair_vectors.json,
---    which the Windows suite replays against its own parser too.
--- ==============================================================================

local M = {}

--- The separator of a custom pair.
M.SEPARATOR = "|"

local trim = require("core.text.engine.utils_core").trim
local Utf8 = require("core.lifecycle.engine.compat.utf8")

--- Space characters a layout may emit in place of the catalogue's ASCII space
--- (U+00A0 and U+202F, UTF-8 encoded): the shipped Ergopti layouts type
--- "«" + NBSP and NBSP + "»".
local SPACE_VARIANTS = { "\194\160", "\226\128\175" }

--- The trigger strings under which one delimiter is matched when typed. The
--- catalogue spells French guillemets with their spaces ("« ", " »") so the
--- output keeps its spacing; the key a user types is the bare glyph, or the glyph
--- with a non-breaking space. Trigger matching is kept apart from the output.
--- @param delimiter string One catalogue delimiter, possibly space-padded.
--- @return string[] keys The delimiter itself, its bare glyph and padded variants.
function M.trigger_keys(delimiter)
	local keys, seen = {}, {}
	local function add(key)
		if key ~= "" and not seen[key] then
			seen[key] = true
			keys[#keys + 1] = key
		end
	end
	add(delimiter)
	local lead, core, trail = delimiter:match("^(%s*)(.-)(%s*)$")
	if core == "" then return keys end
	add(core)
	if lead ~= "" or trail ~= "" then
		for _, space in ipairs(SPACE_VARIANTS) do
			add(space:rep(#lead) .. core .. space:rep(#trail))
		end
	end
	return keys
end

--- Registers a pair in a trigger lookup under every trigger key of both ends.
--- A later registration overwrites an earlier one on the same key.
--- @param lookup table Map trigger string -> { left, right }; mutated.
--- @param pair table { left = string, right = string }.
function M.register(lookup, pair)
	local entry = { left = pair.left, right = pair.right }
	for _, delimiter in ipairs({ pair.left, pair.right }) do
		for _, key in ipairs(M.trigger_keys(delimiter)) do lookup[key] = entry end
	end
end

--- Whether a catalogue pair wraps under the user's choices. A choice the user
--- made wins; otherwise the pair's group default decides (a pair built outside
--- the catalogue loaders, with no flag, is on), so a dash or a full stop typed over a selection keeps replacing it
--- until the user checks that symbol.
--- @param pair table Catalogue pair { left, right, enabled_by_default }, the
---   default derived from its group (M.group_default) by the loader.
--- @param states table|nil Map opening symbol -> boolean chosen by the user.
--- @return boolean
function M.is_enabled(pair, states)
	if type(states) == "table" and type(states[pair.left]) == "boolean" then return states[pair.left] end
	return pair.enabled_by_default ~= false
end

--- Records the user's choice for one catalogue pair, as an explicit boolean:
--- « restore » is what returns every pair to the catalogue default.
--- @param states table Map opening symbol -> boolean; mutated.
--- @param pair table Catalogue pair { left, right, enabled_by_default? }.
--- @param enabled boolean The wanted posture.
function M.set_enabled(states, pair, enabled)
	assert(type(states) == "table" and type(enabled) == "boolean", "a wrap choice needs its states and a boolean")
	states[pair.left] = enabled
end

--- The menu label of a catalogue pair: the symbol, or "left … right" for an
--- asymmetric pair, then its code point when the catalogue asks for it. The
--- dashes look alike, and a row titled "-" alone is read as a menu separator.
--- @param pair table Catalogue pair { left, right, show_codepoint? }.
--- @return string
function M.label(pair)
	local text = pair.left == pair.right and pair.left or (pair.left .. " … " .. pair.right)
	if pair.show_codepoint == true then
		text = string.format("%s  U+%04X", text, Utf8.codepoint(pair.left))
	end
	return text
end

--- The most symbols a group title samples: whole pairs, up to this many.
M.GROUP_SAMPLE_SYMBOLS = 8

--- What separates a group's name from its sample symbols.
M.GROUP_SAMPLE_SEPARATOR = "  "

--- The sample symbols of a group, generated from its own pairs so they never
--- drift from the catalogue: whole pairs in catalogue order, each delimiter
--- trimmed, a symmetric pair shown once, up to GROUP_SAMPLE_SYMBOLS symbols.
--- @param pairs_list table The group's pairs.
--- @return string
function M.group_sample(pairs_list)
	local symbols = {}
	for _, pair in ipairs(pairs_list or {}) do
		local left, right = trim(pair.left), trim(pair.right)
		local pair_symbols = left == right and { left } or { left, right }
		if #symbols + #pair_symbols > M.GROUP_SAMPLE_SYMBOLS then break end
		for _, symbol in ipairs(pair_symbols) do symbols[#symbols + 1] = symbol end
	end
	return table.concat(symbols, " ")
end

--- The menu title of a catalogue group: its translated name, then its sample.
--- @param name string The translated group name.
--- @param pairs_list table The group's pairs.
--- @return string
function M.group_label(name, pairs_list)
	local sample = M.group_sample(pairs_list)
	if sample == "" then return name end
	return name .. M.GROUP_SAMPLE_SEPARATOR .. sample
end

--- The catalogue default of a group: only an explicit true switches its pairs
--- on by default (_shared/keyboard/data/wrap_symbols/wrap_symbols.json).
--- @param group table A raw catalogue group.
--- @return boolean
function M.group_default(group)
	return type(group) == "table" and group.default_enabled == true
end

--- Resolves a stored parameter value.
--- @param value any The stored value.
--- @param pairs_list table Ordered catalogue pairs, each { left = ..., right = ... }.
--- @return string|nil left
--- @return string|nil right Both nil when the value names no pair.
function M.parse(value, pairs_list)
	if type(value) ~= "string" or type(pairs_list) ~= "table" then return nil, nil end
	local wanted = trim(value)
	if wanted == "" or wanted:find("[\r\n]") then return nil, nil end
	for _, field in ipairs({ "left", "right" }) do
		for _, pair in ipairs(pairs_list) do
			if type(pair) == "table" and type(pair[field]) == "string"
				and trim(pair[field]) == wanted then
				return pair.left, pair.right
			end
		end
	end
	local at = wanted:find(M.SEPARATOR, 1, true)
	if not at or wanted:find(M.SEPARATOR, at + 1, true) then return nil, nil end
	local left, right = wanted:sub(1, at - 1), wanted:sub(at + 1)
	if trim(left) == "" or trim(right) == "" then return nil, nil end
	return left, right
end

--- The catalogue as one line of "left…right" samples, for the prompt that asks
--- for the value.
--- @param pairs_list table Ordered catalogue pairs.
--- @return string
function M.describe(pairs_list)
	local samples = {}
	for _, pair in ipairs(pairs_list or {}) do
		if type(pair) == "table" and type(pair.left) == "string" and type(pair.right) == "string" then
			samples[#samples + 1] = trim(pair.left) .. "…" .. trim(pair.right)
		end
	end
	return table.concat(samples, "   ")
end

return M
