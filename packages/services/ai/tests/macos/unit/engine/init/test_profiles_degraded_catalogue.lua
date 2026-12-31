--- tests/unit/ai/engine/init/test_profiles_degraded_catalogue.lua

--- ==============================================================================
--- MODULE: Prompt profiles over a damaged or edited catalogue
--- DESCRIPTION:
--- A prediction must always have a usable prompt. These cases load the real
--- profile module over catalogues a broken install or an edited profiles.json
--- gives, and check which prompt is sent, how the word limits reach it, and
--- which profile an id resolves to.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")

--- Loads the real module over a catalogue, the settings and the core defaults.
--- @param options table { catalogue, settings, defaults, locale }
--- @param body function(profiles, world)
local function with_profiles(options, body)
	local settings = options.settings or {}
	local ports = {
		["ai.engine"] = { DEFAULT_STATE = options.defaults or { llm_min_words = 3, llm_max_words = 15 } },
		["core.fs.adapters.storage"] = { get = function(key) return settings[key] end },
	}
	-- The selector stays real; only the file read answers another catalogue
	local selector = dofile(helpers.shared("ai/engine/settings/profile_selector.lua"))
	if options.catalogue then
		selector.load_built_in_profiles = function() return options.catalogue end
	end
	ports["ai.engine.settings.profile_selector"] = selector
	Fixture.with_module("ai.engine.settings.profiles", ports, function(profiles, world)
		if options.no_locale then
			package.loaded["core.i18n.engine.i18n"].get_locale = function() return nil end
		end
		body(profiles, world)
	end)
end





-- =====================================
-- =====================================
-- ======= 1/ Unusable Catalogue =======
-- =====================================
-- =====================================

helpers.describe("Prompt profiles without a readable catalogue", function()
	helpers.it("warn once and still answer a raw profile that asks one completion", function()
		with_profiles({ catalogue = {} }, function(profiles, world)
			helpers.assert_eq(#profiles.BUILTIN_PROFILES, 0)
			helpers.assert_contains(Fixture.logged(world, "warn"), "0 profiles")
			helpers.assert_eq(world.logs[1].tag, "llm.profiles", "the line names its module")
			local active = profiles.get_active_profile("advanced", {})
			helpers.assert_eq(active, { id = "raw", batch = false, system_single = "{context}" })
			helpers.assert_contains(Fixture.logged(world, "warn"), "Profile 'advanced' not found")
		end)
	end)

	helpers.it("send the emergency prompt with the word limits and the language", function()
		with_profiles({ catalogue = {} }, function(profiles, world)
			local prompt = profiles.resolve_system_prompt({ id = "empty" }, 1)
			helpers.assert_contains(prompt, "keyboard completion engine")
			helpers.assert_contains(prompt, "AT LEAST 3 words and AT MOST 15 words")
			helpers.assert_contains(prompt, "default to fr.")
			helpers.assert_true(prompt:find("{", 1, true) == nil, "no placeholder may reach the model: " .. prompt)
			helpers.assert_contains(Fixture.logged(world, "warn"), "degraded prompt fallback")
			helpers.assert_eq(Fixture.logged(world, "error"), "")
		end)
	end)

	helpers.it("report an error and an empty prompt when even the fallback resolves to nothing", function()
		-- An edited "basic" prompt holding only the context leaves no system text
		with_profiles({ catalogue = { { id = "basic", system_single = "{context}" } } }, function(profiles, world)
			helpers.assert_eq(profiles.resolve_system_prompt(nil, 1), "")
			helpers.assert_contains(Fixture.logged(world, "error"), "Degraded prompt fallback resolution failed")
		end)
	end)

	helpers.it("warn about nothing when the catalogue is readable", function()
		with_profiles({}, function(profiles, world)
			helpers.assert_true(#profiles.BUILTIN_PROFILES > 0)
			helpers.assert_eq(Fixture.logged(world, "warn"), "")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Fallback Prompt =======
-- ==================================
-- ==================================

helpers.describe("Fallback prompt source", function()
	--- @param catalogue table
	--- @return string prompt The prompt a profile without a template gets.
	local function fallback_prompt(catalogue)
		local prompt
		with_profiles({ catalogue = catalogue }, function(profiles)
			prompt = profiles.resolve_system_prompt({ id = "no-template" }, 1)
		end)
		return prompt
	end

	helpers.it("is the catalogue's first basic profile, never another profile", function()
		helpers.assert_eq(fallback_prompt({
			{ id = "advanced", system_single = "advanced prompt" },
			{ id = "basic", system_single = "basic prompt" },
			{ id = "basic", system_single = "duplicate prompt" },
		}), "basic prompt")
	end)

	helpers.it("is the emergency prompt when the basic entry holds no text", function()
		for label, system_single in pairs({ empty = "", number = 12, flag = false }) do
			helpers.assert_contains(fallback_prompt({ { id = "basic", system_single = system_single } }),
				"keyboard completion engine", label)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Prompt Resolution =======
-- ====================================
-- ====================================

helpers.describe("System prompt resolution", function()
	local TEMPLATE = { id = "mine", system_single = "{min_words}|{max_words}|{language}|{n}|{context}" }

	--- @param options table with_profiles options.
	--- @param count number|nil Predictions asked.
	--- @return string prompt
	local function resolve(options, count)
		local prompt
		with_profiles(options, function(profiles) prompt = profiles.resolve_system_prompt(TEMPLATE, count or 1) end)
		return prompt
	end

	helpers.it("fills every placeholder and leaves the context to the user turn", function()
		helpers.assert_eq(resolve({}, 4), "3|15|fr|4|")
	end)

	helpers.it("lets the user's stored limits replace the defaults, one by one", function()
		helpers.assert_eq(resolve({ settings = { llm_min_words = "5" } }), "5|15|fr|1|")
		helpers.assert_eq(resolve({ settings = { llm_max_words = 7 } }), "3|7|fr|1|")
	end)

	helpers.it("names an unlimited maximum and keeps a maximum of one word", function()
		helpers.assert_eq(resolve({ settings = { llm_max_words = 0 } }), "3|illimité|fr|1|")
		helpers.assert_eq(resolve({ settings = { llm_min_words = 1, llm_max_words = 1 } }), "1|1|fr|1|")
	end)

	helpers.it("sends no invented limit when the core has no defaults", function()
		helpers.assert_eq(resolve({ defaults = {} }), "|illimité|fr|1|")
	end)

	helpers.it("names the system fallback language when no interface locale is set", function()
		local fallback = require("core.text._generated.identifiers").locales.system_fallback
		helpers.assert_eq(resolve({ no_locale = true }), "3|15|" .. fallback .. "|1|")
	end)

	helpers.it("accepts an empty result only from a template that holds text", function()
		with_profiles({ catalogue = { { id = "basic", system_single = "basic prompt" } } }, function(profiles, world)
			helpers.assert_eq(profiles.resolve_system_prompt({ id = "raw", system_single = "{context}" }, 1), "")
			helpers.assert_eq(Fixture.logged(world, "warn"), "", "a raw profile is not degraded")
			helpers.assert_eq(profiles.resolve_system_prompt({ id = "blank", system_single = "" }, 1), "basic prompt")
			helpers.assert_contains(Fixture.logged(world, "warn"), "no usable system prompt")
		end)
	end)
end)

helpers.describe("Word bounds", function()
	--- @param defaults table|nil
	--- @param settings table
	--- @return table result { min, max, errors }
	local function bounds(defaults, settings)
		local result
		with_profiles({}, function(profiles, world)
			local min, max = profiles._resolve_word_bounds(defaults, function(key) return settings[key] end)
			result = { min = min, max = max, errors = Fixture.logged(world, "error") }
		end)
		return result
	end
	local DEFAULTS = { llm_min_words = 3, llm_max_words = 15 }

	helpers.it("raise a maximum below the minimum to it, except the unlimited zero", function()
		helpers.assert_eq(bounds(DEFAULTS, { llm_max_words = 1 }), { min = 3, max = 3, errors = "" })
		helpers.assert_eq(bounds(DEFAULTS, { llm_max_words = 3 }), { min = 3, max = 3, errors = "" })
		helpers.assert_eq(bounds(DEFAULTS, { llm_max_words = 4 }), { min = 3, max = 4, errors = "" })
		helpers.assert_eq(bounds(DEFAULTS, { llm_max_words = 0 }), { min = 3, max = 0, errors = "" })
	end)

	helpers.it("report either missing default, and every one when there are none", function()
		local only_min = bounds({ llm_min_words = 3 }, {})
		helpers.assert_eq(only_min.min, 3)
		helpers.assert_nil(only_min.max)
		helpers.assert_contains(only_min.errors, "missing llm_min_words/llm_max_words")
		local only_max = bounds({ llm_max_words = 15 }, {})
		helpers.assert_nil(only_max.min)
		helpers.assert_eq(only_max.max, 15)
		helpers.assert_contains(only_max.errors, "missing llm_min_words/llm_max_words")
		helpers.assert_contains(bounds(nil, {}).errors, "missing llm_min_words/llm_max_words")
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Profile Lookup =======
-- =================================
-- =================================

helpers.describe("Profile lookup", function()
	helpers.it("migrates a renamed id and says which one replaced it", function()
		with_profiles({}, function(profiles, world)
			helpers.assert_eq(profiles.get_active_profile("parallel", {}).id, "basic")
			helpers.assert_contains(Fixture.logged(world, "debug"), "'parallel' -> 'basic'")
			helpers.assert_eq(profiles.get_active_profile("base_completion", {}).id, "raw")
		end)
	end)

	helpers.it("finds a user profile whose id is digits from a numeric setting", function()
		with_profiles({}, function(profiles)
			helpers.assert_eq(profiles.get_active_profile(7, { { id = "7", system_single = "seven" } }).system_single,
				"seven")
		end)
	end)

	helpers.it("labels profiles from their text id and leaves another id alone", function()
		with_profiles({}, function(profiles)
			local by_id = {}
			for _, profile in ipairs(profiles.get_all_profiles({ { id = "mine" }, { id = 5, label = "Five" } })) do
				by_id[profile.id] = profile
			end
			helpers.assert_eq(by_id.mine.label, "llm.profile.mine.label")
			helpers.assert_eq(by_id[5].label, "Five")
		end)
	end)

	helpers.it("answers an exact id only, the user's record before the built-in", function()
		with_profiles({}, function(profiles)
			local mine = { id = "basic", system_single = "my own" }
			local users = { mine, { id = "", system_single = "nameless" }, { id = 5, system_single = "five" } }
			helpers.assert_true(profiles.find_profile("basic", users) == mine)
			helpers.assert_eq(profiles.find_profile("advanced", users).id, "advanced")
			helpers.assert_nil(profiles.find_profile("", users))
			helpers.assert_nil(profiles.find_profile(5, users))
			helpers.assert_nil(profiles.find_profile("parallel", users), "a renamed id is not migrated here")
		end)
	end)
end)
