--- _shared/tests/lua/ai/settings/profile_selector_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Profile Selector Behaviour Contract
--- DESCRIPTION:
--- States what the shared profile registry promises the macOS and Linux drivers:
--- which catalogue a user ends up with, which profile answers an id, and the
--- exact system prompt a profile and its variables give.
---
--- FEATURES & RATIONALE:
--- 1. Generated tables: what the engine loads is compared with the JSON files the
---    tables come from, and each load is a copy a caller may change.
--- 2. Literal prompts: every expected prompt is written out by hand.
--- 3. Shipped vectors: other suites replay M.test_vectors(), so the contract
---    pins what each vector supplies, not only that it passes.
--- ==============================================================================

local M = {}
local Selector = require("ai.engine.settings.profile_selector")
local Json = require("core.text.engine.json")
local FileHead = require("core.fs.engine.file_head")

-- Each loader, and the shipped file its table is generated from.
local LOADERS = {
	{ call = "load_built_in_profiles", file = "profiles.json" },
	{ call = "load_legacy_ids", file = "legacy_ids.json" },
}





-- ===============================
-- ===============================
-- ======= 1/ Loading ============
-- ===============================
-- ===============================

--- Registers the loading cases, on the shipped files.
--- @param helpers table Driver assertions and case registration.
local function run_loading(helpers)
	helpers.describe("Profile selector loading", function()
		for _, loader in ipairs(LOADERS) do
			helpers.it(loader.call .. " gives " .. loader.file .. ", a fresh copy each time", function()
				local path = helpers.driver_root() .. "/../_shared/ai/data/" .. loader.file
				local shipped = Json.decode(assert(FileHead.read(path)))
				helpers.assert_true(next(shipped) ~= nil, "the shipped file holds something")
				local first = Selector[loader.call]()
				helpers.assert_eq(first, shipped)
				for key in pairs(first) do first[key] = nil end
				helpers.assert_eq(Selector[loader.call](), shipped, "a caller changes its own copy only")
			end)
		end

		helpers.it("the shipped catalogue and migration table answer the ids the drivers ask for", function()
			local basic = Selector.get_active_profile("basic")
			helpers.assert_eq(basic and basic.id, "basic")
			helpers.assert_contains(basic.system_single, "{context}")
			helpers.assert_eq(Selector.load_legacy_ids().parallel, "basic")
		end)
	end)
end





-- ================================
-- ================================
-- ======= 2/ Resolution ==========
-- ================================
-- ================================

--- Lists profiles as "id=prompt" so order and origin read in one line.
--- @param profiles table Array of profiles.
--- @return string
local function listed(profiles)
	local parts = {}
	for index, profile in ipairs(profiles) do parts[index] = profile.id .. "=" .. profile.system_single end
	return table.concat(parts, " ")
end

--- Registers the merge and the lookup of profiles.
--- @param helpers table Driver assertions and case registration.
local function run_resolution(helpers)
	local built_in = { { id = "raw", system_single = "R" }, { system_single = "no id" }, { id = "basic", system_single = "B" } }
	local user = {
		{ id = "mine", system_single = "M" }, { system_single = "no id" },
		{ id = "raw", system_single = "R2" }, { id = "mine", system_single = "M2" },
	}
	helpers.describe("Profile selector resolution", function()
		local merges = {
			{ "without user profiles the built-in ones stay in order", nil, "raw=R basic=B" },
			{ "a user profile replaces its namesake in place and new ones follow", user, "raw=R2 basic=B mine=M2" },
		}
		for _, case in ipairs(merges) do
			helpers.it(case[1], function()
				helpers.assert_eq(listed(Selector.get_all_profiles(case[2], built_in)), case[3], case[1])
			end)
		end

		helpers.it("a given catalogue is used as is and any other value gives the shipped one", function()
			local shipped = listed(Selector.get_all_profiles({}, Selector.load_built_in_profiles()))
			helpers.assert_eq(listed(Selector.get_all_profiles({}, built_in)), "raw=R basic=B")
			helpers.assert_eq(listed(Selector.get_all_profiles({}, nil)), shipped)
			helpers.assert_eq(listed(Selector.get_all_profiles({}, "catalogue")), shipped)
		end)

		local lookups = {
			{ "a built-in id answers its profile", "raw", nil, built_in, "R" },
			{ "a user profile answers before its built-in namesake", "raw", user, built_in, "R2" },
			{ "an unknown id falls back to basic", "gone", user, built_in, "B" },
			{ "no id falls back to basic", nil, nil, built_in, "B" },
			{ "an unknown id without a basic profile answers nothing", "gone", user, {}, nil },
		}
		for _, case in ipairs(lookups) do
			helpers.it(case[1], function()
				local profile = Selector.get_active_profile(case[2], case[3], case[4])
				helpers.assert_eq(profile and profile.system_single, case[5], case[1])
			end)
		end
	end)
end





-- =============================
-- =============================
-- ======= 3/ Prompts ==========
-- =============================
-- =============================

-- Shows every variable a prompt can carry.
local PROBE = "{context}|{tail}|{min_words}|{max_words}|{n}|{language}"

--- Registers the prompt each profile and set of variables gives.
--- @param helpers table Driver assertions and case registration.
local function run_prompts(helpers)
	local footer = { batch = true, system_single = "Base {n}", system_multi_template = "Give {n}, {n} of {context}" }
	--- Copies the batch profile with some fields replaced; false removes one.
	--- @param changes table
	--- @return table
	local function batch_with(changes)
		local profile = {}
		for key, value in pairs(footer) do profile[key] = value end
		for key, value in pairs(changes) do profile[key] = value or nil end
		return profile
	end
	local cases = {
		{ "no profile has no prompt", nil, { n = 3 }, nil, false },
		{ "a profile without a prompt has none", {}, nil, nil, false },
		{ "a prompt that is not text is no prompt", { system_single = 12 }, nil, nil, false },
		{ "missing variables take their defaults", { system_single = PROBE }, nil, "||1|5|1|fr", false },
		{
			"given variables replace the defaults", { system_single = PROBE },
			{ context = "a b", tail = "b", min_words = 2, max_words = 9, n = 4, language = "en" }, "a b|b|2|9|4|en", false,
		},
		{ "a zero bound is a value, not a missing one", { system_single = PROBE }, { min_words = 0, max_words = 0 }, "||0|0|1|fr", false },
		{ "an unknown placeholder stays as written", { system_single = "{other} {tail}" }, { tail = "t" }, "{other} t", false },
		{ "a raw prompt is sent verbatim", { raw_prompt = "Raw {n}", system_single = "S" }, { n = 3 }, "Raw {n}", false },
		{ "a raw prompt never batches", batch_with({ raw_prompt = "Raw" }), { n = 3 }, "Raw", false },
		{ "an empty raw prompt is ignored", { raw_prompt = "", system_single = "S" }, nil, "S", false },
		{ "a raw prompt that is not text is ignored", { raw_prompt = 5, system_single = "S" }, nil, "S", false },
		{ "a batch joins its footer after a blank line", footer, { n = 3, context = "c" }, "Base 3\n\nGive 3, 3 of c", true },
		{ "two candidates are already a batch", footer, { n = 2, context = "c" }, "Base 2\n\nGive 2, 2 of c", true },
		{ "one candidate is no batch", footer, { n = 1 }, "Base 1", false },
		{ "an unstated count is one candidate", footer, {}, "Base 1", false },
		{ "a profile that does not batch keeps its single prompt", batch_with({ batch = false }), { n = 3 }, "Base 3", false },
		{ "only true turns batching on", batch_with({ batch = "yes" }), { n = 3 }, "Base 3", false },
		{ "a batch without a footer keeps its single prompt", batch_with({ system_multi_template = false }), { n = 3 }, "Base 3", false },
		{ "a batch with an empty footer keeps its single prompt", batch_with({ system_multi_template = "" }), { n = 3 }, "Base 3", false },
		{ "a footer that is not text is ignored", batch_with({ system_multi_template = 7 }), { n = 3 }, "Base 3", false },
	}
	helpers.describe("Profile selector prompts", function()
		for _, case in ipairs(cases) do
			helpers.it(case[1], function()
				helpers.assert_eq(Selector.resolve_system_prompt(case[2], case[3]), { system = case[4], is_batch = case[5] }, case[1])
			end)
		end
	end)
end





-- ====================================
-- ====================================
-- ======= 4/ Shipped Vectors =========
-- ====================================
-- ====================================

-- Per vector: the variables it supplies (through PROBE) and its full prompt.
local VECTORS = {
	inject_basic_context = { "bonjour||2|5|1|fr", "Context: bonjour -- 2-5 words." },
	inject_language_placeholder = { "||1|5|1|en", "Default language: en." },
	batch_mode_uses_footer_pattern = { "test||1|5|3|fr", "Single: test\n\nBatch n=3: test", true },
	batch_footer_contains_base_and_footer = { "ctx||1|5|5|fr", "BASE\n\nFOOTER n=5", true },
	typed_placeholder_not_expanded = { "{n} 100%||1|5|3|fr", "ctx={n} 100% n=3" },
	raw_prompt_short_circuit = { "hello||1|5|1|fr", "JUST {context} VERBATIM" },
	null_profile_returns_null_system = { "||1|5|1|fr", nil },
}

--- Checks one result against the expectation its vector ships.
--- @param helpers table Driver assertions and case registration.
--- @param vector table One shipped vector.
--- @param result table The profile or prompt result it gives.
local function check_expectation(helpers, vector, result)
	local expected, actual = vector.assert, result[vector.assert.field]
	helpers.assert_true(#expected.field > 0, vector.id .. " names the field it checks")
	local text = expected.contains or expected.starts_with
	if text then
		helpers.assert_true(#text > 0, vector.id .. " expects some text")
		local at = actual:find(text, 1, true)
		helpers.assert_true(at and (expected.contains or at == 1), vector.id .. " holds the expected text")
	else
		helpers.assert_eq(actual, expected.value, vector.id)
	end
	if expected.not_null ~= nil then helpers.assert_eq(actual ~= nil, expected.not_null, vector.id .. " not_null") end
end

--- Registers what the vectors replayed by the other suites supply.
--- @param helpers table Driver assertions and case registration.
local function run_vectors(helpers)
	local by_id, count = {}, 0
	for _, vector in ipairs(Selector.test_vectors() or {}) do by_id[vector.id], count = vector, count + 1 end
	helpers.describe("Profile selector shipped vectors", function()
		helpers.it("there are eight vectors, each under its own id with a description", function()
			helpers.assert_eq(count, 8)
			for id, vector in pairs(by_id) do helpers.assert_true(#vector.description > 0, id .. " says what it checks") end
		end)

		for id, expected in pairs(VECTORS) do
			helpers.it("vector '" .. id .. "' supplies its variables and gives its prompt", function()
				local vector = assert(by_id[id], "missing vector")
				helpers.assert_eq(vector.call, "resolve_system_prompt")
				helpers.assert_eq(Selector.resolve_system_prompt({ system_single = PROBE }, vector.vars).system, expected[1], "variables")
				local result = Selector.resolve_system_prompt(vector.profile, vector.vars)
				helpers.assert_eq(result, { system = expected[2], is_batch = expected[3] or false }, "prompt")
				check_expectation(helpers, vector, result)
				if vector.profile then
					helpers.assert_true(#vector.profile.id > 0, "the profile is identified")
					helpers.assert_eq(vector.profile.batch, expected[3] or false, "the profile states whether it batches")
				end
			end)
		end

		helpers.it("vector 'user_profile_overrides_builtin' puts the user's prompt before the shipped one", function()
			local vector = assert(by_id.user_profile_overrides_builtin, "missing vector")
			helpers.assert_eq(vector.call, "get_active_profile")
			helpers.assert_eq(vector.profile_id, "basic")
			local profile = Selector.get_active_profile(vector.profile_id, vector.user_profiles)
			helpers.assert_eq(profile, { id = "basic", system_single = "CUSTOM PROMPT {context}", batch = false })
			check_expectation(helpers, vector, profile)
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	run_loading(helpers)
	run_resolution(helpers)
	run_prompts(helpers)
	run_vectors(helpers)
end

return M
