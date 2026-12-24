--- tests/unit/hotstrings/engine/expander/registry/test_trigger_roi_registry.lua

--- The real registry publishes candidate exclusions only after a committed sort.
local helpers = require("tests.helpers")

helpers.describe("trigger ROI admitted registry", function()
	helpers.it("tracks strict triggers and retires the index while a deferred mutation is pending", function()
		local registry = helpers.load_with_stubs("hotstrings.engine.expander.registry")
		helpers.assert_nil(registry.is_known_trigger("other"))
		registry.init({ magic_key = "★", mappings = {}, mappings_lookup = {},
			mappings_by_tail_char = {}, mappings_by_star_tail_char = {}, groups = {},
			seq_counter = 0, current_group = "test", start_is_word_boundary = true })
		helpers.assert_eq(registry.is_known_trigger("other"), false)
		registry.add("UPPER", "expanded", { group = "test", is_case_sensitive_strict = true })
		registry.sort_mappings()
		helpers.assert_true(registry.is_known_trigger("upper"))
		helpers.assert_eq(registry.is_known_trigger("other"), false)
		registry.defer_sort()
		registry.add("NEXT", "expanded", { group = "test", is_case_sensitive_strict = true })
		registry.sort_mappings()
		helpers.assert_nil(registry.is_known_trigger("upper"))
		registry.flush_sort()
		helpers.assert_true(registry.is_known_trigger("next"))
		helpers.assert_true(registry.is_known_trigger("upper"))
	end)

	helpers.it("answers from the matcher's index what an index of every trigger answers (hs-perf-boot-roi)", function()
		local ROI = require("metrics.engine.privacy.trigger_roi")
		local text_utils = require("core.text.engine.utils_core")
		-- Why no trigger is missed: a character and its ROI lowercase always share
		-- the fold the matcher's index is keyed by.
		for upper, lower in pairs(require("metrics.engine.privacy.roi_case").lower) do
			helpers.assert_eq(text_utils.trig_fold(upper), text_utils.trig_fold(lower), upper .. " and " .. lower)
		end

		for _, name in ipairs({ "registry", "registry_groups", "registry_index" }) do
			package.loaded["hotstrings.engine.expander." .. name] = nil
		end
		local registry = require("hotstrings.engine.expander.registry")
		registry.is_section_enabled = function() return true end
		local State = require("hotstrings.engine.expander.state")
		local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
		helpers.assert_true(registry.init(state))
		local folder = helpers.shared("hotstrings/data/catalogue/")
		for _, pack in ipairs({ "autocorrection.toml", "french/autocorrection.toml", "french/magickey.toml" }) do
			helpers.assert_true(registry.load_toml(pack:gsub("%W", "_"), folder .. pack))
		end
		registry.sort_mappings()

		local index, known = ROI.trigger_index(state.mappings), 0
		local function compare(word)
			local expected = ROI.known_trigger(index, word)
			helpers.assert_eq(registry.is_known_trigger(word), expected, "known: " .. word)
			if expected then known = known + 1 end
		end
		for position = 1, #state.mappings, 7 do
			local trigger = state.mappings[position].trigger
			compare(trigger)
			compare(text_utils.trig_upper(trigger)[1])
			compare(trigger .. "s")
			compare("x" .. trigger)
			compare(trigger:sub(2))
		end
		helpers.assert_true(known > #state.mappings / 7, "the words must reach the catalogue's triggers")
		helpers.assert_eq(registry.is_known_trigger(""), false)
		helpers.assert_nil(registry.is_known_trigger("\255"), "a word that is not text has no answer")
		helpers.assert_nil(registry.is_known_trigger(nil))
	end)
end)
