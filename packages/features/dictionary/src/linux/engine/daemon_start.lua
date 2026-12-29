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

--- What each key of the system's layout types, by its W3C code: the letters one hits by mistake are its neighbors.
local function system_key_text(Json, FileSystem)
	local keys = Json.decode(assert(FileSystem.read(
		require("core.fs.engine.paths").shared("layouts/data/keycodes/physical_keys.json")), "physical_keys.json missing")).keys
	local KeyboardLayout = require("layouts.adapters.keyboard_layout")
	return function(code)
		local typed = KeyboardLayout.base_symbol(keys[code].evdev)
		return typed and not typed.dead and typed.text or nil
	end
end

--- Starts the word engine shared with the phones: its words, those the user's typing taught, the keys of the layout.
local function start_words(data_dir, defer)
	local Words = require("dictionary.engine.word_owner")
	local Json = require("core.text.engine.json")
	local FileSystem = require("core.fs.adapters.file_system")
	local Version = require("updater.engine.version")
	local listed = Json.decode(assert(FileSystem.read(data_dir .. "/word_downloads.json"), "word_downloads.json missing"))
	local release = Version.SOURCE == Version.SOURCE_BUILD and Version.VERSION or nil
	Words.init({
		shared_dir = data_dir,
		learned_path = require("settings.engine.paths").data("dictionary/learned_words.txt"),
		read = FileSystem.read,
		write = FileSystem.write,
		decode_json = Json.decode,
		defer = defer,
		now_ms = require("core.logger.engine.monotonic").now_ms,
		files = function(arrived)
			return require("dictionary.engine.word_downloads").files(listed, release, defer, arrived)
		end,
		-- The layout the daemon emulates, else what the keys of the system's own layout type.
		keyboard = function()
			local status = require("layouts.engine.registry.emulation").status()
			return type(status) == "table" and status.active == true and type(status.id) == "string" and status.id or nil
		end,
		key_text = system_key_text(Json, FileSystem),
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
		caret_steps = daemon.caret_steps,
		record_completion = daemon.record_completion,
		engine = daemon.engine,
		dry_run = daemon.dry_run,
		words = start_words(data_dir, daemon.defer),
	})
	Layer.apply_settings("startup")
end

--- Starts the layer later; a refusal is logged and leaves it off.
--- @param daemon table { engine, defer, overlay, prediction, focus_guard, dry_run,
---   inject = function(erase, text, destination), caret_steps = function(text), record_completion =
---   function(typed, output, erase, category) }.
function M.start(daemon)
	daemon.defer(function()
		local started, failure = pcall(start_layer, daemon)
		if not started then Logger.error(LOG, "The dictionary layer was not started: %s.", tostring(failure)) end
	end)
end

return M
