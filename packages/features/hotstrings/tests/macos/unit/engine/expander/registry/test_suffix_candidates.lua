--- tests/unit/hotstrings/engine/expander/registry/test_suffix_candidates.lua

--- ==============================================================================
--- MODULE: Suffix candidates of the registry
--- DESCRIPTION:
--- The candidates a key press asks for (a tail bucket narrowed by the typed
--- text) must hold every mapping that fires, in the same order as the whole
--- bucket, and almost nothing else.
---
--- ROOT CAUSE ENCODED:
--- 1. Every key walked the whole tail bucket, up to several hundred triggers for
---    a common letter, and sliced the typed text for each one: 446 KB of garbage
---    per key press on the recommended preset (hs-perf-tail-scan).
--- 2. An index that outlives its bucket would fire a hotstring the user turned
---    off or renamed, so every way the corpus changes is replayed.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["core.logger.engine.logger"] = nil
helpers.load_with_stubs("core.logger.engine.logger")
local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
helpers.load_with_stubs("hotstrings.engine.expander.registry")

local MAGIC = "★"
local PACKS = {
	{ "magickey", "magickey.toml" },
	{ "autocorrection", "autocorrection.toml" },
	{ "french_magickey", "french/magickey.toml" },
	{ "french_autocorrection", "french/autocorrection.toml" },
}
-- A bucket of the shipped catalogue exceeds this; a narrowed one stays below on
-- average, so the filter cannot degrade into the scan it replaces.
local LARGE_BUCKET = 100
local NARROWED_MEAN_MAX = 6
-- The whole-bucket side of the comparison is the slow scan itself.
local SAMPLED_EVERY = 10

--- A fresh registry, its expander bound to it, and their state.
local function fresh()
	for _, name in ipairs({ "core.fs.adapters.storage", "hotstrings.engine.expander.registry",
		"hotstrings.engine.expander.registry_groups", "hotstrings.engine.expander.registry_index",
		"hotstrings.engine.expander.terminators", "hotstrings.engine.expander.terminator_replay",
		"hotstrings.engine.expander.expander" }) do
		package.loaded[name] = nil
	end
	local registry = require("hotstrings.engine.expander.registry")
	registry.is_section_enabled = function() return true end
	local state = State.new({ trigger_char = MAGIC, expansion_delay = 0.4 }, { autocorrection = 0.3 })
	helpers.assert_true(registry.init(state))
	local expander = require("hotstrings.engine.expander.expander")
	helpers.assert_true(expander.init(state, registry, {}))
	return registry, expander, state
end

local function last_character(text)
	return text:sub(utf8.offset(text, -1))
end

--- The mappings of a list that match `typed`, in order.
local function firing(expander, list, typed)
	local found = {}
	for _, mapping in ipairs(list or {}) do
		local replacement, _, _, masks = expander.would_fire(mapping, typed)
		if replacement or masks then found[#found + 1] = mapping end
	end
	return found
end

local function assert_same_mappings(whole, narrowed, label)
	helpers.assert_eq(#narrowed, #whole, label .. ": another number of matches")
	for index, mapping in ipairs(whole) do
		helpers.assert_true(rawequal(narrowed[index], mapping), label .. ": another order at " .. index)
	end
end

--- Texts that reach one trigger in SAMPLED_EVERY, its case forms and near misses.
local function typed_texts(mappings)
	local texts = {}
	for index = 1, #mappings, SAMPLED_EVERY do
		local trigger = mappings[index].trigger
		texts[#texts + 1] = trigger
		texts[#texts + 1] = (index % 2 == 0 and "le mot " or "xyz") .. trigger
		if index % 7 == 0 then texts[#texts + 1] = "« " .. trigger:upper() end
		if index % 11 == 0 then texts[#texts + 1] = trigger:sub(2) end
		if index % 13 == 0 then texts[#texts + 1] = "\195" .. trigger end
	end
	return texts
end

helpers.describe("registry: suffix candidates (hs-perf-tail-scan)", function()
	helpers.it("keep every match of the shipped catalogue, in order, and little else", function()
		local registry, expander, state = fresh()
		registry.defer_sort()
		local folder = helpers.shared("hotstrings/data/catalogue/")
		for _, pack in ipairs(PACKS) do helpers.assert_true(registry.load_toml(pack[1], folder .. pack[2])) end
		registry.flush_sort()

		local asked, returned, largest, matched = 0, 0, 0, 0
		for _, typed in ipairs(typed_texts(state.mappings)) do
			local tail = last_character(typed)
			local whole = registry.mappings_for_tail(tail) or {}
			local narrowed = registry.mappings_for_tail(tail, typed) or {}
			local expected = firing(expander, whole, typed)
			assert_same_mappings(expected, firing(expander, narrowed, typed), typed)
			asked, returned, matched = asked + 1, returned + #narrowed, matched + #expected
			largest = math.max(largest, #whole)
		end
		helpers.assert_true(matched > #state.mappings / SAMPLED_EVERY, "the texts must reach the catalogue's triggers")
		helpers.assert_true(largest > LARGE_BUCKET, "the catalogue must hold a bucket worth narrowing")
		helpers.assert_true(returned / asked <= NARROWED_MEAN_MAX,
			string.format("a key must meet few candidates, not %.1f", returned / asked))
	end)

	helpers.it("keep the star matches the preview resolves before the magic key", function()
		local registry, expander, state = fresh()
		local folder = helpers.shared("hotstrings/data/catalogue/")
		helpers.assert_true(registry.load_toml("magickey", folder .. "magickey.toml"))
		local reached = 0
		for _, mapping in ipairs(state.mappings) do
			if mapping.has_magic and mapping.star_base ~= "" then
				local typed = "mot " .. mapping.star_base
				local tail = last_character(typed)
				local expected = firing(expander, registry.mappings_for_star_tail(tail), typed .. MAGIC)
				assert_same_mappings(expected,
					firing(expander, registry.mappings_for_star_tail(tail, typed), typed .. MAGIC), typed)
				reached = reached + #expected
			end
		end
		helpers.assert_true(reached > 0, "a star trigger must match")
	end)
end)

helpers.describe("registry: suffix candidates of a corpus that changes (hs-perf-tail-scan)", function()
	helpers.it("follow every change of the corpus", function()
		local registry, expander, state = fresh()
		--- The triggers matching one text, in order.
		local function answer(typed)
			local triggers = {}
			for _, mapping in ipairs(firing(expander, registry.mappings_for_tail(last_character(typed), typed), typed)) do
				triggers[#triggers + 1] = mapping.trigger .. "=" .. mapping.repl
			end
			return table.concat(triggers, " ")
		end
		registry.register_lua_group("first", "", {})
		registry.set_group_context("first")
		for index = 1, LARGE_BUCKET do registry.add("w" .. index .. "e", "W" .. index, { auto_expand = true }) end
		registry.add("abc" .. MAGIC, "one", { auto_expand = true, is_magic_trigger = true })
		registry.set_group_context(nil)
		registry.sort_mappings()
		helpers.assert_eq(answer("w7e"), "w7e=W7")
		helpers.assert_eq(answer("abc" .. MAGIC), "abc" .. MAGIC .. "=one")

		registry.register_lua_group("second", "", {})
		registry.set_group_context("second")
		registry.add("7e", "seven", { auto_expand = true, priority = 90 })
		registry.set_group_context(nil)
		registry.sort_mappings()
		helpers.assert_eq(answer("w7e"), "w7e=W7 7e=seven", "an added shorter rule comes after the longer one")

		helpers.assert_true(registry.update_trigger_char("§"))
		helpers.assert_eq(answer("abc" .. MAGIC), "", "the old magic key completes nothing")
		helpers.assert_eq(answer("abc§"), "abc§=one", "the new one does")

		helpers.assert_eq(registry.registry_transaction("refused", function()
			registry.set_group_context("second")
			registry.add("w7e", "temporary", { auto_expand = true, priority = 95 })
			registry.set_group_context(nil)
			registry.sort_mappings()
			helpers.assert_eq(answer("w7e"), "w7e=temporary 7e=seven w7e=W7")
			return false
		end), false)
		helpers.assert_eq(answer("w7e"), "w7e=W7 7e=seven", "an added shorter rule comes after the longer one")

		registry.set_post_load_hook("first", function() end)
		helpers.assert_true(registry.disable_group("first"))
		helpers.assert_eq(answer("w7e"), "7e=seven", "a disabled group matches nothing")
		helpers.assert_eq(#state.mappings, 1)
	end)
end)
