--- tests/unit/ai/engine/init/test_shared_defaults_loading.lua

--- ==============================================================================
--- MODULE: Shared AI defaults at load
--- DESCRIPTION:
--- The core has no built-in copy of the shared values: a broken install must
--- fail at load and name what is wrong, and a complete file must reach
--- DEFAULT_STATE value by value. Each case loads the real core over a
--- defaults.json written for it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")
local Json = require("core.text.engine.json")

local DEFAULTS_REL = "ai/data/defaults.json"

-- Distinct values, false included, so no value can stand in for another
local COMPLETE = {
	llm_enabled = false, llm_active_profile = "advanced", llm_temperature = 0.25,
	llm_num_predictions = 2, llm_context_length = 321, llm_min_words = 4, llm_max_words = 9,
	llm_pred_indent = -7, llm_show_info_bar = false, llm_streaming = false,
	llm_streaming_multi = false, llm_instant_on_word_end = false, llm_after_hotstring = false,
	llm_reset_on_nav = false, llm_auto_raise_temp = false, llm_ollama_port = 1111,
	llm_ollama_owned_port = 2222, llm_disable_password_fields = false, llm_disable_url_bars = true,
}
local CONVERTED = {
	llm_val_modifiers = { "alt" }, llm_nav_modifiers = { "ctrl", "shift" },
	llm_debounce_ms = 750, llm_min_request_interval_ms = 1250,
}

--- @param changes table|nil Key -> replacement; the string "absent" removes it.
--- @return string json
local function defaults_json(changes)
	local values = {}
	for _, group in ipairs({ COMPLETE, CONVERTED }) do
		for key, value in pairs(group) do values[key] = value end
	end
	for key, value in pairs(changes or {}) do
		if value == "absent" then values[key] = nil else values[key] = value end
	end
	return Json.encode(values)
end

--- Loads the core over one defaults file.
--- @param options table { raw = file text, path = fixed resolver answer, manifest = { path = value } }
--- @param body function|nil (core, world)
--- @return table result { ok, message, errors }
local function load_core(options, body)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	assert(file:write(options.raw or defaults_json()))
	assert(file:close())
	local shared = helpers.shared
	helpers.shared = function(rel)
		if rel ~= DEFAULTS_REL then return shared(rel) end
		if options.no_path then return nil end
		return options.path or path
	end
	local seen
	local ok, message = pcall(Fixture.with_core, {
		prepare = function(world, loaded)
			seen = world
			loaded["menu.engine.manifest_reader"] = { default_for = function(key)
				local answers = options.manifest
					or { ["llm.profiles.auto_profile_for_model"] = false, ["llm.trigger.inline_autotype"] = true }
				return answers[key]
			end }
		end,
	}, body or function() end)
	helpers.shared = shared
	os.remove(path)
	local tags = {}
	for _, line in ipairs(seen.logs) do tags[line.tag] = true end
	return { ok = ok, message = tostring(message), errors = Fixture.logged(seen, "error"),
		done = Fixture.logged(seen, "done"), tags = tags, path = path }
end





-- ================================
-- ================================
-- ======= 1/ Complete File =======
-- ================================
-- ================================

helpers.describe("Shared AI defaults from a complete file", function()
	helpers.it("reach the default state unchanged, delays in seconds, with the macOS values beside them", function()
		local result = load_core({}, function(core)
			local expected = {
				llm_backend = "ollama", llm_model_ollama = "gemma-4-E2B-it", llm_model_mlx = "Qwen3.5-2B",
				llm_sequential_mode = false, llm_arrow_nav_enabled = false,
				llm_val_modifiers = { "alt" }, llm_nav_modifiers = { "ctrl", "shift" },
				llm_debounce = 0.75, llm_min_request_interval = 1.25,
				llm_auto_profile_for_model = false, llm_inline_autotype = true,
			}
			for key, value in pairs(COMPLETE) do expected[key] = value end
			helpers.assert_eq(core.DEFAULT_STATE, expected)
			helpers.assert_eq(core.get_backend(), "ollama")
			helpers.assert_eq(core.get_active_profile().id, "advanced")
			helpers.assert_eq(core.get_runtime_llm_enabled(), false)
			helpers.assert_eq(core.streaming_snapshot().streaming, false)
		end)
		helpers.assert_true(result.ok, result.message)
		helpers.assert_eq(result.errors, "")
		helpers.assert_contains(result.done, result.path)
	end)

	helpers.it("are read from a file closed at once", function()
		local original, opened = io.open, {}
		io.open = function(name, mode)
			local handle, detail = original(name, mode)
			if handle then opened[#opened + 1] = { name = name, handle = handle } end
			return handle, detail
		end
		local ok, result = pcall(load_core, {})
		io.open = original
		helpers.assert_true(ok, tostring(result))
		local reads = 0
		for _, file in ipairs(opened) do
			if file.name == result.path then
				reads = reads + 1
				helpers.assert_eq(io.type(file.handle), "closed file")
			end
		end
		helpers.assert_true(reads > 1, "the case wrote the file, then the core read it")
	end)

	helpers.it("leave a fresh core off, on its first revision, with only the saved entries to load", function()
		Fixture.with_core(nil, function(core, world)
			helpers.assert_eq(core.streaming_snapshot(), { owner = core, generation = 0, backend = "ollama",
				enabled = false, streaming = core.DEFAULT_STATE.llm_streaming, blocked = true })
			helpers.assert_eq(#world.timers, 1, "the saved entries are loaded after the start, not during it")
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(#Fixture.calls(world, "remote.set_entries"), 0)
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(#Fixture.calls(world, "remote.set_entries"), 1)
			helpers.assert_eq(core.streaming_snapshot().blocked, false, "nothing else is pending")
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(#world.timers, 2, "the first request schedules the server probes")
		end)
	end)

	helpers.it("give the core the profiles and the remote backend it publishes", function()
		Fixture.with_core(nil, function(core)
			helpers.assert_true(core.BUILTIN_PROFILES == package.loaded["ai.engine.settings.profiles"].BUILTIN_PROFILES)
			helpers.assert_true(#core.BUILTIN_PROFILES > 0)
			helpers.assert_true(core.api_remote == package.loaded["ai.engine.api.remote"])
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Broken Install =======
-- =================================
-- =================================

helpers.describe("Shared AI defaults from a broken install", function()
	--- Asserts one refused load: raised text, and an error in the log.
	local function assert_refused(options, raised, logged)
		local result = load_core(options)
		helpers.assert_eq(result.ok, false)
		helpers.assert_contains(result.message, raised)
		helpers.assert_contains(result.errors, logged)
		helpers.assert_eq(result.tags["llm.core"], true, "a line names the core as its module")
		return result
	end

	helpers.it("refuse an unresolved, absent or empty file as not found", function()
		for _, options in ipairs({ { no_path = true }, { path = "" },
			{ path = "/nonexistent/defaults.json" }, { raw = "" } }) do
			assert_refused(options, "is required but was not found", "not found on any candidate path")
		end
	end)

	helpers.it("refuse text that is not a JSON object and name the file", function()
		for _, raw in ipairs({ "{ broken", "3" }) do
			local result = assert_refused({ raw = raw }, "failed to parse", "could not be parsed")
			helpers.assert_contains(result.errors, result.path)
		end
	end)

	helpers.it("name any single shared key that is missing", function()
		for _, group in ipairs({ COMPLETE, CONVERTED }) do
			for key in pairs(group) do
				local raw = defaults_json({ [key] = "absent" })
				local result = assert_refused({ raw = raw }, "missing required key(s): " .. key, "key(s): " .. key .. " ")
				helpers.assert_true(result.message:find(", ", 1, true) == nil, "only " .. key .. " is missing")
			end
		end
	end)

	helpers.it("refuse modifiers that are no list and delays that are no number", function()
		for key, value in pairs({ llm_val_modifiers = "alt", llm_nav_modifiers = 1,
			llm_debounce_ms = "500", llm_min_request_interval_ms = "300" }) do
			assert_refused({ raw = defaults_json({ [key] = value }) }, "missing required key(s): " .. key, key)
		end
	end)

	helpers.it("list every missing key at once", function()
		assert_refused({ raw = defaults_json({ llm_enabled = "absent", llm_debounce_ms = "absent" }) },
			"key(s): llm_enabled, llm_debounce_ms", "llm_enabled, llm_debounce_ms")
	end)

	helpers.it("refuse a manifest without its two yes-or-no defaults", function()
		local profile, autotype = "llm.profiles.auto_profile_for_model", "llm.trigger.inline_autotype"
		for _, value in ipairs({ "true", 1 }) do
			local first = load_core({ manifest = { [profile] = value, [autotype] = true } })
			helpers.assert_eq(first.ok, false)
			helpers.assert_contains(first.message, "no boolean default for " .. profile)
			local second = load_core({ manifest = { [profile] = true, [autotype] = value } })
			helpers.assert_eq(second.ok, false)
			helpers.assert_contains(second.message, "no boolean default for " .. autotype)
		end
	end)
end)
