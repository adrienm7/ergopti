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

--- Runs fn once, when a word download that failed may be asked for again.
local function later(fn)
	local delay_ms = require("core.timing.engine.timings").ms("adapters", "word_files_retry_ms")
	require("core.events.timer_scheduler").after(delay_ms / 1000, fn)
end

--- Starts the word engine shared with the phones: its words, those the user's typing taught, the keys of the layout.
local function start_words(data_dir, daemon)
	local Words = require("dictionary.engine.word_owner")
	local Json = require("core.text.engine.json")
	local FileSystem = require("core.fs.adapters.file_system")
	local Version = require("updater.engine.version")
	local listed = Json.decode(assert(FileSystem.read(data_dir .. "/word_downloads.json"), "word_downloads.json missing"))
	local release = Version.SOURCE == Version.SOURCE_BUILD and Version.VERSION or nil
	Words.init({
		shared_dir = data_dir,
		read = FileSystem.read,
		decode_json = Json.decode,
		defer = daemon.defer,
		-- Without a tray there is no menu to draw again.
		changed = daemon.refresh_menu or function() end,
		now_ms = require("core.logger.engine.monotonic").now_ms,
		files = function(arrived)
			return require("dictionary.engine.word_downloads").files(listed, release, daemon.defer, later, arrived)
		end,
		-- The layout the daemon emulates; the system's own layout is not known here.
		keyboard = function()
			local status = require("layouts.engine.registry.emulation").status()
			return type(status) == "table" and status.active == true and type(status.id) == "string" and status.id or nil
		end,
	})
	return Words
end

--- Starts the layer over the daemon's ports.
local function start_layer(daemon)
	local Layer = require("dictionary.engine.dictionary_layer")
	local data_dir = require("core.fs.engine.paths").shared("dictionary/data")
	local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
	local Conflicts = require("hotstrings.engine.language_conflicts")
	local guard = daemon.focus_guard
	local words = start_words(data_dir, daemon)
	require("dictionary.engine.learned_start").start(data_dir, require("core.fs.adapters.file_system").read, os,
		function(word) words.forget(word) end)
	Layer.init({
		data_dir = data_dir,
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
		dry_run = daemon.dry_run,
		words = words,
	})
	Layer.apply_settings("startup")
end

--- Starts the layer later; a refusal is logged and leaves it off.
--- @param daemon table { engine, defer, overlay, prediction, focus_guard, dry_run, refresh_menu = function() or nil,
---   inject = function(erase, text, destination), record_completion =
---   function(typed, output, erase, category) }.
function M.start(daemon)
	daemon.defer(function()
		local started, failure = pcall(start_layer, daemon)
		if not started then Logger.error(LOG, "The dictionary layer was not started: %s.", tostring(failure)) end
	end)
end

return M
