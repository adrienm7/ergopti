--- tests/unit/hotstrings/engine/expander/registry/test_french_magickey_text_expansion.lua

--- ==============================================================================
--- MODULE: French Magic Key Text Expansion Section (macOS)
--- DESCRIPTION:
--- hotstrings.french_magickey.text_expansion had no macOS test; the catalogue
--- split moved its everyday rules to abbreviations_everyday. Load the shipped
--- french/magickey.toml through the real registry and pin the toggle: the
--- section ships disabled, so none of its rules is live, and enabling it
--- publishes them with their shipped outputs.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.state",
	"hotstrings.engine.expander.utils",
	"core.timing.engine.timings",
	"hotstrings.engine.catalogue.config",
}

local function with_registry(callback)
	return helpers.with_fresh_modules(OWNED_MODULES, function()
		package.loaded["hotstrings.engine.catalogue.config"] = { get_user_override = function() return nil end }
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		package.loaded["core.timing.engine.timings"] = { sec = function() return 0.01 end, count = function() return 1 end }
		local Registry = require("hotstrings.engine.expander.registry")
		local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, { french_magickey = 0.4 })
		helpers.assert_eq(Registry.init(state), true)
		return callback(state, Registry)
	end)
end

local function outputs(state)
	local found = {}
	for _, mapping in ipairs(state.mappings) do
		if mapping.group == "french_magickey" then found[mapping.trigger] = assert(mapping.repl, "a live mapping carries its replacement") end
	end
	return found
end

helpers.describe("french_magickey text_expansion through the macOS registry (macos-text-expansion)", function()
	helpers.it("ships disabled and publishes its rules once enabled", function()
		with_registry(function(state, Registry)
			local path = assert(helpers.shared("hotstrings/data/catalogue/french/magickey.toml"))
			helpers.assert_eq(Registry.load_toml("french_magickey", path), true)
			helpers.assert_eq(Registry.is_section_enabled("french_magickey", "abbreviations_everyday"), false)
			helpers.assert_nil(outputs(state)["+m★"], "a disabled section publishes nothing")

			helpers.assert_true(Registry.enable_section("french_magickey", "abbreviations_everyday"))
			local live = outputs(state)
			helpers.assert_eq(live["+m★"], "meilleur")
			helpers.assert_eq(live["//★"], "rapport")

			helpers.assert_true(Registry.disable_section("french_magickey", "abbreviations_everyday"))
			helpers.assert_nil(outputs(state)["+m★"], "disabling it again retires its rules")
		end)
	end)
end)
