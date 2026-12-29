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
		read = FileSystem.read,
		decode_json = Json.decode,
		defer = defer,
		now_ms = require("core.logger.engine.monotonic").now_ms,
		files = function(arrived)
			return require("dictionary.engine.word_downloads").files(listed, release, defer, arrived)
		end,
		-- The layout the daemon emulates; the system's own layout is not known here.
		keyboard = function()
			local status = require("layouts.engine.registry.emulation").status()
			return type(status) == "table" and status.active == true and type(status.id) == "string" and status.id or nil
		end,
	})
	return Words
end

--- Starts the words the user types often, which the word engine follows when one is forgotten.
local function start_learned(data_dir, words)
	local read = require("core.fs.adapters.file_system").read
	local constants = require("core.text.engine.toml_codec.codec").decode(
		assert(read(data_dir .. "/constants.toml"), "constants.toml missing"))
	local letters = require("dictionary.engine.charset").load(data_dir .. "/charset.txt", read)
	local Learned = require("dictionary.engine.learned_owner")
	Learned.init(require("dictionary.engine.learned_ports").ports(letters, constants.learned))
	Learned.follow(function(word, kept) if not kept then words.forget(word) end end)
end

--- Starts the layer over the daemon's ports.
local function start_layer(daemon)
	local Layer = require("dictionary.engine.dictionary_layer")
	local data_dir = require("core.fs.engine.paths").shared("dictionary/data")
	local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
	local Conflicts = require("hotstrings.engine.language_conflicts")
	local guard = daemon.focus_guard
	local words = start_words(data_dir, daemon.defer)
	start_learned(data_dir, words)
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
