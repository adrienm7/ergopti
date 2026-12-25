--- _shared/tests/lua/ai/settings/profile_selector_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Profile Selector Behaviour Contract
--- DESCRIPTION:
--- States what the shared profile registry promises the macOS and Linux drivers:
--- which catalogue a user ends up with, which profile answers an id, and the
--- exact system prompt a profile and its variables give.
---
--- FEATURES & RATIONALE:
--- 1. In-memory files: loading is checked against a small file table behind
---    io.open, so a missing, vanished or corrupt catalogue is reproducible.
--- 2. Literal prompts: every expected prompt is written out by hand.
--- 3. Shipped vectors: other suites replay M.test_vectors(), so the contract
---    pins what each vector supplies, not only that it passes.
--- ==============================================================================

local M = {}
local Selector = require("ai.engine.settings.profile_selector")

local MODULE = "ai.engine.settings.profile_selector"
local JSON_MODULE = "core.text.engine.json"
local PROFILES = "/virtual/ai/data/profiles.json"
local LEGACY = "/virtual/ai/data/legacy_ids.json"
local SOURCE = "@/virtual/ai/engine/settings/profile_selector.lua"





-- ====================================
-- ====================================
-- ======= 1/ In-Memory Files =========
-- ====================================
-- ====================================

--- Resolves the ".." components of an absolute path.
--- @param path string Absolute path.
--- @return string
local function normalized(path)
	local parts = {}
	for part in path:gmatch("[^/]+") do
		if part == ".." then table.remove(parts) else parts[#parts + 1] = part end
	end
	return "/" .. table.concat(parts, "/")
end

--- Opens one in-memory file for reading.
--- @param disk table { files, opened, open_handles }.
--- @param path string Requested path.
--- @param mode string Requested mode.
--- @return table|nil handle
local function open_virtual(disk, path, mode)
	assert(mode == "r" or mode == "rb", "the catalogue is only ever read")
	local name = normalized(path)
	disk.opened = disk.opened + 1
	local content = disk.files[name]
	if not content or disk.opened > (disk.vanish_after or math.huge) then return nil end
	disk.open_handles = disk.open_handles + 1
	return {
		read = function(_, format)
			assert(format == "*a" or format == "a", "the whole file is read")
			return content
		end,
		close = function() disk.open_handles = disk.open_handles - 1 end,
	}
end

--- Loads a private copy of the module, whose path cache is still empty.
--- @return table selector
local function private_copy()
	local cached = package.loaded[MODULE]
	package.loaded[MODULE] = nil
	local ok, result = pcall(require, MODULE)
	package.loaded[MODULE] = cached
	if not ok then error(result, 0) end
	return result
end

--- Runs a callback with a private module copy that sees only in-memory files.
--- @param disk table { files, vanish_after?, source? }; gains opened and open_handles.
--- @param callback function Receives the private module copy.
local function with_disk(disk, callback)
	local selector = private_copy()
	require(JSON_MODULE)
	disk.opened, disk.open_handles = 0, 0
	local real_open, real_getinfo = io.open, debug.getinfo
	io.open = function(path, mode) return open_virtual(disk, path, mode) end
	debug.getinfo = function() return { source = disk.source or SOURCE } end
	local ok, err = pcall(callback, selector)
	io.open, debug.getinfo = real_open, real_getinfo
	if not ok then error(err, 0) end
end

--- Runs a callback while requiring the JSON decoder gives a chosen outcome.
--- @param loader function Replacement loader of the JSON module.
--- @param callback function
local function with_json_loader(loader, callback)
	local loaded, preload = package.loaded[JSON_MODULE], package.preload[JSON_MODULE]
	package.loaded[JSON_MODULE], package.preload[JSON_MODULE] = nil, loader
	local ok, err = pcall(callback)
	package.loaded[JSON_MODULE], package.preload[JSON_MODULE] = loaded, preload
	if not ok then error(err, 0) end
end





-- ===============================
-- ===============================
-- ======= 2/ Loading ============
-- ===============================
-- ===============================

-- Both loaders promise the same thing of their own file.
local LOADERS = {
	{
		call = "load_built_in_profiles", path = PROFILES,
		text = '[{"id":"basic","system_single":"Go on: {context}"}]',
		value = { { id = "basic", system_single = "Go on: {context}" } },
	},
	{ call = "load_legacy_ids", path = LEGACY, text = '{"parallel":"basic"}', value = { parallel = "basic" } },
}

--- Registers what one loader returns when its file is there, or is not usable.
--- @param helpers table Driver assertions and case registration.
--- @param loader table One LOADERS row.
local function run_loader(helpers, loader)
	local good = { [loader.path] = loader.text }
	helpers.it(loader.call .. " decodes its file, closes it and resolves its path once", function()
		local disk = { files = good }
		with_disk(disk, function(selector)
			helpers.assert_eq(selector[loader.call](), loader.value, "first load")
			local first = disk.opened
			helpers.assert_eq(selector[loader.call](), loader.value, "second load")
			helpers.assert_eq(disk.opened - first, 1, "a known path is not probed again")
			helpers.assert_eq(disk.open_handles, 0, "every handle is closed")
		end)
	end)

	local unusable = {
		{ "the file is missing", { files = {} } },
		{ "the file vanishes once it was found", { files = good, vanish_after = 1 } },
		{ "the file is not JSON", { files = { [loader.path] = "{broken" } } },
		{ "the file holds a JSON number", { files = { [loader.path] = "12" } } },
		{ "the module was not loaded from a file", { files = good, source = "=" .. SOURCE:sub(2) } },
		{ "the module path names no folder", { files = good, source = "@profile_selector.lua" } },
		{
			"the module sits at the file system root",
			{ files = { [loader.path:gsub("^/virtual/ai", "")] = loader.text }, source = "@/profile_selector.lua" },
		},
	}
	for _, case in ipairs(unusable) do
		helpers.it(loader.call .. " gives an empty table when " .. case[1], function()
			with_disk(case[2], function(selector)
				helpers.assert_eq(selector[loader.call](), {}, case[1])
			end)
		end)
	end

	helpers.it(loader.call .. " gives an empty table when no JSON decoder is available", function()
		with_disk({ files = good }, function(selector)
			with_json_loader(function() error("no decoder here") end, function()
				helpers.assert_eq(selector[loader.call](), {}, "the decoder cannot be loaded")
			end)
			with_json_loader(function() return false end, function()
				helpers.assert_eq(selector[loader.call](), {}, "the decoder module is empty")
			end)
		end)
	end)
end

--- Registers the loading cases, in memory and on the shipped files.
--- @param helpers table Driver assertions and case registration.
local function run_loading(helpers)
	helpers.describe("Profile selector loading", function()
		for _, loader in ipairs(LOADERS) do run_loader(helpers, loader) end

		helpers.it("the shipped catalogue and migration table are found from the module's own path", function()
			local selector = private_copy()
			local basic = selector.get_active_profile("basic")
			helpers.assert_eq(basic and basic.id, "basic")
			helpers.assert_contains(basic.system_single, "{context}")
			helpers.assert_eq(selector.load_legacy_ids().parallel, "basic")
		end)
	end)
end





-- ================================
-- ================================
-- ======= 3/ Resolution ==========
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

		helpers.it("a given catalogue is used as is and any other value loads the file", function()
			local disk = { files = { [PROFILES] = '[{"id":"disk","system_single":"D"}]' } }
			with_disk(disk, function(selector)
				helpers.assert_eq(listed(selector.get_all_profiles({}, built_in)), "raw=R basic=B")
				helpers.assert_eq(disk.opened, 0, "a given catalogue reads no file")
				helpers.assert_eq(listed(selector.get_all_profiles({}, nil)), "disk=D")
				helpers.assert_eq(listed(selector.get_all_profiles({}, "catalogue")), "disk=D")
			end)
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
-- ======= 4/ Prompts ==========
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
-- ======= 5/ Shipped Vectors =========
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
