--- dictionary/engine/daemon_start.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Start (Linux)
--- DESCRIPTION:
--- Gives the dictionary layer its settings, its word engine and the daemon's
--- ports, on a later turn of the event loop: the boot never waits for it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "dictionary.start"

-- The daemon's side, once the layer took its ports.
local _daemon = nil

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

--- What each key of the system's layout types, by its W3C code: the letters one hits by mistake are its neighbors.
local function system_key_text(Json, FileSystem)
	local path = require("core.fs.engine.paths").shared("layouts/data/keycodes/physical_keys.json")
	local keys = Json.decode(assert(FileSystem.read(path), "physical_keys.json missing")).keys
	local KeyboardLayout = require("layouts.adapters.keyboard_layout")
	return function(code)
		local typed = KeyboardLayout.base_symbol(keys[code].evdev)
		return typed and not typed.dead and typed.text or nil
	end
end

--- The words the user types often, counted by the statistics while they are on.
local function statistics(folder, read, owner)
	local Keystats = require("metrics.engine.keystats")
	return require("dictionary.engine.statistics_words").of_driver(folder, read, {
		is_on = Keystats.is_enabled,
		days = Keystats.word_days,
		words_of = Keystats.day_words,
		erasures = require("metrics.engine.studio_snapshot").erasures,
	}, require("core.logger.engine.monotonic").now_ms, owner)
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
		files = function(arrived, kind)
			return require("dictionary.engine.word_downloads").files(listed, release, daemon.defer, later, arrived, kind)
		end,
		statistics = function(owner) return statistics(data_dir, FileSystem.read, owner) end,
		locales = function() return require("core.i18n.engine.i18n").system_locales() end,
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
	local guard = daemon.focus_guard
	local words = start_words(data_dir, daemon)
	require("dictionary.engine.learned_start").start(data_dir, require("core.fs.adapters.file_system").read, os,
		function(word) words.forget(word) end)
	Layer.init({
		data_dir = data_dir,
		dictionary = require("dictionary.engine"),
		decode_toml = require("core.text.engine.toml_codec.codec").decode,
		settings = require("dictionary.engine.dictionary_settings"),
		typed_language_lists = function() return typed_language_lists(LanguageSettings.current()) end,
		overlay = daemon.overlay,
		prediction = daemon.prediction,
		translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
		capture_text_owner = function() return guard.capture_text_owner() end,
		blocks_text = function() return guard.blocks_text() == true end,
		inject = function(erase, text, destination) return daemon.injector.inject(erase, text, false, nil, destination) end,
		caret_steps = daemon.injector.caret_steps,
		-- An accepted completion and a last word corrected join the typing ledger as the corrections do.
		record_completion = function(typed, output, erase, category)
			daemon.keystats.record_hotstring(daemon.app_id() or "Unknown", typed, output,
				math.floor(require("core.logger.engine.monotonic").now_ms()), category, erase, false)
		end,
		engine = daemon.engine,
		dry_run = daemon.dry_run,
		words = words,
	})
	_daemon = daemon
	Layer.apply_settings("startup")
end

--- Starts the layer later; a refusal is logged and leaves it off.
--- @param daemon table { engine, defer, overlay, prediction, focus_guard, dry_run, injector, keystats,
---   dyn_hotstrings = the dynamic hotstrings or nil,
---   refresh_menu = function() or nil, learnable = function() -> whether the field may teach,
---   app_id = function() -> the application in front or nil, preview_showing = function() -> boolean }.
function M.start(daemon)
	daemon.defer(function()
		local started, failure = pcall(start_layer, daemon)
		if not started then Logger.error(LOG, "The dictionary layer was not started: %s.", tostring(failure)) end
	end)
end

--- What the daemon knows of the field as a key that leaves the line is pressed.
local function read_field()
	local daemon = _daemon
	return { app_id = daemon.app_id(), is_terminator = require("layouts.engine.layers.terminators").is_terminator, preview_showing = daemon.preview_showing(),
		blocked = daemon.focus_guard.blocks_text(), learnable = daemon.learnable(),
		claimed = function(word)
			local engine, dynamic = daemon.engine, daemon.dyn_hotstrings
			return engine:is_known_trigger(word) or (dynamic ~= nil and dynamic.is_enabled()
				and dynamic.claims(engine:current_buffer(), engine:buffer_starts_at_word_boundary()))
		end }
end

--- Enter, Tab and the shortcut that sends correct the last word before they reach the application.
--- @param detail table The key press { code, mods }.
--- @return boolean corrected
function M.before_key(detail)
	return _daemon ~= nil and require("dictionary.engine.dictionary_layer").before_key(detail, read_field)
end

--- Right after Enter, a Backspace gives back the word it corrected.
--- @return boolean restored True when the word buffer already follows it.
function M.take_back()
	if _daemon == nil then return false end
	local WordReset = require("hotstrings.engine.word_reset")
	return require("dictionary.engine.dictionary_layer").take_back({ enabled = WordReset.backspace_restore_enabled(),
		window_ms = WordReset.backspace_restore_window_ms() })
end

return M
