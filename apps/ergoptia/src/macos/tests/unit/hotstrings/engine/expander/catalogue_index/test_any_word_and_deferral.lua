--- tests/unit/hotstrings/engine/expander/catalogue_index/test_any_word_and_deferral.lua

--- ==============================================================================
--- MODULE: Registry, Any Word And Nested Batches
--- DESCRIPTION:
--- Every word is indexed by its own last character, the one the mutation tool
--- writes included.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local STAR = World.STAR
--- A word like any other; an index keyed on a special name would treat it apart.
local WORD = "mutated"

local function triggers(mappings)
	local out = {}
	for index, mapping in ipairs(mappings or {}) do out[index] = mapping.trigger end
	return out
end

helpers.describe("registry: a word indexed by its last character", function()
	helpers.it("is found by the preview of its magic key, before and after a key change", function()
		World.with(nil, function(w)
			w.registry.add(WORD .. STAR, "xyz", { is_case_sensitive = true })
			w.registry.sort_mappings()
			helpers.assert_eq(triggers(w.registry.mappings_for_star_tail("d")), { WORD .. STAR })
			helpers.assert_eq(w.registry.update_trigger_char("!"), true)
			helpers.assert_eq(triggers(w.registry.mappings_for_star_tail("d")), { WORD .. "!" })
		end)
	end)

	helpers.it("is found when its last letter becomes the magic key", function()
		World.with(nil, function(w)
			w.registry.add(WORD .. "Z", "xyz", { is_case_sensitive = true, auto_expand = true })
			helpers.assert_eq(w.registry.update_trigger_char("Z"), true)
			w.registry.sort_mappings()
			helpers.assert_eq(triggers(w.registry.mappings_for_literal_magic_tail("d")), { WORD .. "Z" })
		end)
	end)

	helpers.it("is classified as the trigger it is", function()
		World.with(nil, function(w)
			w.registry.add(WORD, "xyz", { is_case_sensitive = true })
			w.registry.sort_mappings()
			helpers.assert_eq((w.registry.classify_trigger(WORD)), true)
		end)
	end)
end)
