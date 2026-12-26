--- dictionary/engine/daemon_start.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Start (Linux)
--- DESCRIPTION:
--- Gives the dictionary layer its settings, its dictionaries and the daemon's
--- ports, on a later turn of the event loop: the boot never waits for it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "dictionary.start"

--- The languages of every application, one list each.
local function typed_language_lists(typed)
	local lists = { typed.languages }
	for _, list in pairs(typed.apps) do lists[#lists + 1] = list end
	return lists
end

--- The user's own words, read from the statistics while they are on.
local function personal_words()
	local keystats = require("metrics.engine.keystats")
	local Timers = require("core.events.timer_scheduler")
	return require("dictionary.engine.personal_words").new({
		is_on = keystats.is_enabled,
		days = keystats.word_days,
		words_of = keystats.day_words,
		after = Timers.after,
		cancel = Timers.cancel,
		now_ms = require("core.logger.engine.monotonic").now_ms,
		erasures = require("metrics.engine.studio_snapshot").erasures,
		report = function(message) Logger.error(LOG, "%s.", message) end,
	})
end

--- Starts the layer over the daemon's ports.
local function start_layer(daemon)
	local Layer = require("dictionary.engine.dictionary_layer")
	local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
	local Conflicts = require("hotstrings.engine.language_conflicts")
	local guard = daemon.focus_guard
	Layer.init({
		data_dir = require("core.fs.engine.paths").shared("dictionary/data"),
		dictionary = require("dictionary.engine"),
		decode_toml = require("core.text.engine.toml_codec.codec").decode,
		settings = require("dictionary.engine.dictionary_settings"),
		typed_languages = function(app) return (Conflicts.languages_for(LanguageSettings.current(), "linux", app)) end,
		typed_language_lists = function() return typed_language_lists(LanguageSettings.current()) end,
		defer = daemon.defer,
		overlay = daemon.overlay,
		prediction = daemon.prediction,
		translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
		capture_text_owner = function() return guard.capture_text_owner() end,
		blocks_text = function() return guard.blocks_text() == true end,
		inject = daemon.inject,
		record_completion = daemon.record_completion,
		engine = daemon.engine,
		personal_words = personal_words(),
		dry_run = daemon.dry_run,
	})
	Layer.apply_settings("startup")
end

--- Starts the layer later; a refusal is logged and leaves it off.
--- @param daemon table { engine, defer, overlay, prediction, focus_guard, dry_run,
---   inject = function(erase, text, destination), record_completion =
---   function(typed, output, erase, category) }.
function M.start(daemon)
	daemon.defer(function()
		local started, failure = pcall(start_layer, daemon)
		if not started then Logger.error(LOG, "The dictionary layer was not started: %s.", tostring(failure)) end
	end)
end

return M
