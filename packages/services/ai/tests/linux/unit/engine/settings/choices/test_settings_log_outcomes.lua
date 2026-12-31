--- tests/unit/ai/engine/settings/choices/test_settings_log_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Generation Settings, What A Write Says (Linux)
--- DESCRIPTION:
--- Every kept and every refused generation setting names itself and its cause
--- under the module's tag, and a schema that promises more context than the
--- buffer holds stops the module instead of being served.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.settings_outcome_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")
local Keys = require("settings._generated.keys").KEY

local NAME = "ai.engine.settings.settings"
local BUFFER = "ai.engine.policy.context_buffer"
local TEMP, MIN, MAX = Keys.LLM_GENERATION_TEMPERATURE, Keys.LLM_GENERATION_MIN_WORDS, Keys.LLM_GENERATION_MAX_WORDS

local function line(level, text) return { level = level, tag = NAME, text = text } end

--- Registers one write whose answer, reason and only log line are given.
local function says(name, options, write, expected)
	World.cases(NAME, World.preferences)(name, options, function(_, port)
		local settings, lines = Tagged.reload(NAME)
		if options.prepare then options.prepare(port) end
		local accepted, reason = write(settings)
		helpers.assert_eq(accepted, expected.reason == nil)
		helpers.assert_eq(reason, expected.reason)
		helpers.assert_eq(lines, { expected.line })
	end)
end

helpers.describe("generation settings log", function()
	says("names a kept value", {}, function(settings) return settings.set_with_reason("temperature", 0.5) end,
		{ line = line("info", "temperature: 0.5.") })

	says("names a value out of range with its range", {},
		function(settings) return settings.set_with_reason("context_length", 5) end,
		{ reason = "invalid", line = line("error", "set(): context_length = 5 is invalid (expected 80..4000) — refused.") })

	says("names a value the storage did not keep", { prepare = function(port) port.accept = false end },
		function(settings) return settings.set_with_reason("temperature", 0.5) end,
		{ reason = "persistence",
			line = line("error", "Could not persist 'temperature' — the active value was not changed.") })

	says("names the value a missing storage could not keep", { no_storage = true },
		function(settings) return settings.set_with_reason("temperature", 0.5) end,
		{ reason = "persistence", line = line("error", "No storage — 'temperature' was not changed.") })

	says("says the word bounds could not be read", { prepare = function(port)
		port.get_many = function() error("unreadable") end
	end }, function(settings) return settings.set_with_reason("min_words", 2) end,
		{ reason = "persistence", line = line("error", "Generation bounds could not be read; setting refused.") })

	says("says the word bounds moved under an editor", {}, function(settings)
		return settings.set_with_reason("min_words", 2, { status = "ok", content = "older" }, function() return true end)
	end, { reason = "persistence",
		line = line("error", "Generation bounds changed since the edit began; setting refused.") })

	says("says a minimum passes the maximum", { stored = { [MIN] = 1, [MAX] = 5 } },
		function(settings) return settings.set_with_reason("min_words", 6) end,
		{ reason = "invalid", line = line("error", "set(): min_words cannot exceed max_words — refused.") })
end)

helpers.describe("generation settings without a usable schema", function()
	World.cases(NAME, World.preferences)("names the setting that has no shipped answer, then refuses it", {
		manifest = { default_for = function(path) if path == TEMP then error("no default") end return true end },
	}, function()
		local settings, lines = Tagged.reload(NAME)
		helpers.assert_nil(settings.get("temperature"))
		helpers.assert_eq(lines, { line("error", "No manifest default for '" .. TEMP .. "' — that setting is unavailable.") })
		helpers.assert_eq(settings.set("temperature", 0.5), false)
		helpers.assert_eq(lines[2],
			line("error", "set(): 'temperature' has no shipped default — refusing to store it."))
		helpers.assert_eq(#lines, 2)
	end)

	helpers.it("does not load when the declared context is longer than the buffer", function()
		local restore = helpers.keep_loaded({ BUFFER })
		package.loaded[BUFFER] = { MAX_CONTEXT_LENGTH = require(BUFFER).MAX_CONTEXT_LENGTH - 1 }
		local loaded, reason = pcall(helpers.fresh_module, NAME)
		restore()
		helpers.assert_eq(loaded, false)
		helpers.assert_contains(tostring(reason), "maximum must be the context buffer's limit")
	end)
end)
