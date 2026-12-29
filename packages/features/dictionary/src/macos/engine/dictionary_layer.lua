--- dictionary/engine/dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS)
--- DESCRIPTION:
--- The macOS owner of the offline dictionary layer of
--- {ergoptia.docs}/design/dictionary-autocorrect.md: it holds the shared engine
--- (_shared/dictionary/engine/) and answers, for the word the keymap just
--- finished or is typing, the correction or the completion the engine gives in
--- the window in front. The keymap sends a correction as a hotstring
--- (hotstrings/engine/expander/expander.lua try_dictionary_correction); the AI
--- bridge shows a completion in the prediction tooltip (ai/engine/bridge.lua).
---
--- FEATURES & RATIONALE:
--- 1. Never on the boot path: the dictionaries load only when a mistake or a
---    completion needs them, on a timer turn of their own once the driver
---    reported ready (M.mark_ready), and are released when nothing does.
--- 2. Every shipped dictionary is loaded: the typed languages of « Je tape
---    aussi en » (per application) guard a word too, and they change without
---    this module being told.
--- 3. Fail closed: before the load, in an application of the shipped
---    exclusions (by display name, like the secure applications) or of
---    hotstrings.dictionary.disabled_apps (by bundle identifier), or while the
---    application in front is unknown, the layer answers nothing.
--- 4. A word counts only when the keymap saw it start: the letters after a
---    non-letter, or from the buffer start when that start is a known word
---    boundary.
--- 5. The word engine shared with the phones (_shared/dictionary/engine/word_owner.lua)
---    answers once the words of every language written are here, from the text
---    before the cursor; it learns the words it leaves, and keeps a word whose
---    correction Backspace took back. The shipped dictionaries answer until then.
--- 6. Return and Tab wait for their correction: the keymap holds the key back and
---    presses it once the word is corrected, as it does for a hotstring.
--- ==============================================================================

local Choices = require("dictionary.engine.choices")
local Dictionary = require("dictionary.engine")
local Codec = require("core.text.engine.toml_codec.codec")
local Conflicts = require("hotstrings.engine.language_conflicts")
local LanguageFilter = require("hotstrings.engine.expander.language_filter")
local ConfigKeys = require("settings.engine.keys")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Manifest = require("menu.engine.manifest_reader")
local ValueCheck = require("settings.engine.value_check")
local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "dictionary.layer"
local PLATFORM = "macos"

--- The setting paths of the layer.
M.SETTING = {
	correct = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT,
	correct_send = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT_SEND,
	grammar = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_GRAMMAR,
	completion = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_COMPLETION,
	learn_times = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_TIMES,
	learn_next = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_NEXT,
	words_bold = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_BOLD,
	words_mild = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_MILD,
	languages = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LANGUAGES,
	disabled_apps = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_DISABLED_APPS,
}

--- The menu-state field of a setting (settings/engine/preferences/preferences.lua).
--- @param name string A key of M.SETTING.
--- @return string
function M.field(name) return "dictionary_" .. name end

--- The settings a menu state holds, by name; nil for one left at its manifest default.
--- @param state table
--- @return table
function M.of_state(state)
	local leaves = {}
	for name in pairs(M.SETTING) do leaves[name] = state[M.field(name)] end
	return leaves
end




-- ============================================
-- ============================================
-- ======= 1/ State ===========================
-- ============================================
-- ============================================

local _deps = nil          -- Ports given to M.init (data dir, timer, front application, clock).
local _ready = false       -- The driver reported ready (M.mark_ready).
local _settings = nil      -- Published settings; the manifest defaults until then.
local _engine = nil        -- The loaded shared engine, nil until loaded or once released.
local _available = nil     -- The languages loaded in _engine.
local _excluded = nil      -- Matcher of the shipped exclusions.
local _load_handle = nil   -- The pending load timer.
local _watcher = nil       -- The application watcher, while loaded.
local _front = { known = false, bundle_id = nil, name = nil }
local _constants = nil     -- constants.toml, once loaded: the ledger section names what is typed.
local _words = nil         -- The word engine shared with the phones, once started on the load turn.

--- The manifest default of one setting.
local function default_of(key)
	return Manifest.default_for(M.SETTING[key])
end

--- Checks a list of strings and returns it as a set too.
--- @return table list, table set
local function string_list(value, label)
	if type(value) ~= "table" then error("dictionary settings: " .. label .. " must be a list", 3) end
	local list, set = {}, {}
	for index, item in ipairs(value) do
		if type(item) ~= "string" or item == "" then
			error(string.format("dictionary settings: %s[%d] is not a non-empty string", label, index), 3)
		end
		list[#list + 1] = item
		set[item] = true
	end
	return list, set
end

--- Normalises published settings, the manifest default standing for an absent value.
--- @param raw table One value by key of M.SETTING.
--- @return table
local function normalised(raw)
	if type(raw) ~= "table" then error("dictionary settings must be a table", 2) end
	local out = {}
	for key, path in pairs(M.SETTING) do
		local entry = assert(Manifest.find_entry_by_path(path), "the feature manifest does not declare " .. path)
		local value = raw[key]
		if value == nil then value = default_of(key) end
		if entry.type == "array" then
			local set
			value, set = string_list(value, key)
			if key == ConfigKeys.LEAF.DISABLED_APPS then out.disabled_set = set end
		else
			local number = entry.type == "number"
				and function(checked) return ValueCheck.check_value(ValueCheck.declaration(path), checked).ok end or nil
			if not ConfigOutdated.manifest_value_fits(entry, value, "hs", number) then
				error("dictionary settings: " .. key .. " refuses this value", 2)
			end
		end
		out[key] = value
	end
	return out
end

--- The settings in force.
local function settings()
	if _settings == nil then _settings = normalised({}) end
	return _settings
end

--- Whether a feature of the layer is on.
local function wanted()
	return Choices.needs_words(settings())
end




-- ============================================
-- ============================================
-- ======= 2/ Front application ===============
-- ============================================
-- ============================================

--- Records the application in front (watcher callback and test seam).
--- @param bundle_id string|nil
--- @param name string|nil
function M.set_front(bundle_id, name)
	_front = { known = true, bundle_id = bundle_id, name = name }
end

--- Reads the application in front once, then follows the activations.
local function start_front_tracking()
	if _watcher ~= nil then return end
	local ok, bundle_id, name = _deps.front.read()
	if ok then
		M.set_front(bundle_id, name)
	else
		_front = { known = false }
		Logger.error(LOG, "The application in front could not be read: %s.", tostring(bundle_id))
	end
	_watcher = _deps.front.watch(M.set_front)
	if _watcher == nil then
		-- Without activations the window in front would stay the one read at load.
		_front = { known = false }
		Logger.error(LOG, "No application watcher — the layer stays silent.")
	end
end

local function stop_front_tracking()
	if _watcher ~= nil then _watcher:stop() end
	_watcher = nil
	_front = { known = false }
end

--- Why the layer stays silent in the window in front, or nil.
--- @return string|nil
local function front_refusal()
	if not _front.known then return "unknown_application" end
	if _excluded(_front.name) then return "excluded_application" end
	if _front.bundle_id ~= nil and settings().disabled_set[_front.bundle_id] then return "disabled_application" end
	return nil
end

--- The engine's language policy for the window in front.
local function active_languages()
	local typed = Conflicts.languages_for(LanguageFilter.settings(), PLATFORM, _front.bundle_id)
	return Dictionary.active_languages(settings().languages, typed, _available)
end




-- ============================================
-- ============================================
-- ======= 3/ Lifecycle =======================
-- ============================================
-- ============================================

--- Gives the word engine shared with the phones the languages written, starting it on its first call.
local function follow_words()
	if _words == nil then
		local started, failure = pcall(function() _words = _deps.start_words() end)
		if not started then
			Logger.error(LOG, "The word engine shared with the phones was not started: %s", tostring(failure))
			return
		end
	end
	_words.configure(Choices.engine_choices(settings()))
	local typed = LanguageFilter.settings()
	local lists = { typed.languages }
	for _, list in pairs(typed.apps or {}) do lists[#lists + 1] = list end
	_words.follow(settings().languages, lists)
end

--- Drops the dictionaries and the application watcher.
local function release()
	if _load_handle ~= nil then
		_deps.cancel(_load_handle)
		_load_handle = nil
	end
	if _words ~= nil then _words.release() end
	if _engine == nil then return end
	_engine, _available, _excluded = nil, nil, nil
	stop_front_tracking()
	Logger.info(LOG, "Dictionaries released: autocorrection and completion are off.")
end

--- Loads every shipped dictionary (timer callback).
local function load()
	_load_handle = nil
	if not wanted() or _engine ~= nil then return end
	local data_dir = _deps.data_dir
	local started = _deps.now_ns()
	Logger.start(LOG, "Loading the dictionaries…")
	local ok, err = xpcall(function()
		local text = _deps.read_file(data_dir .. "/constants.toml")
		if type(text) ~= "string" then error("constants.toml unreadable under " .. data_dir) end
		local available = Dictionary.available_languages(data_dir, _deps.read_file)
		_constants = Codec.decode(text)
		local engine = Dictionary.new({ data_dir = data_dir, languages = available, constants = _constants,
			read_file = _deps.read_file })
		_excluded = Dictionary.excluded_app_matcher(data_dir, PLATFORM, _deps.read_file)
		_engine, _available = engine, available
	end, debug.traceback)
	if not ok then
		_engine, _available, _excluded = nil, nil, nil
		Logger.error(LOG, "The dictionaries could not be loaded — the layer stays off: %s", tostring(err))
		return
	end
	start_front_tracking()
	Logger.success(LOG, "Dictionaries loaded in %.0f ms (%s).",
		_deps.elapsed_ms(started), table.concat(_available, ", "))
	follow_words()
end

--- Asks for the load on its own timer turn, when the layer is on.
local function schedule_load()
	if not _ready or _deps == nil or _engine ~= nil or _load_handle ~= nil or not wanted() then return end
	-- A zero delay: the load runs on the timer turn after the one that asked for it.
	local handle, committed = _deps.after(0, function()
		local ok, err = xpcall(load, debug.traceback)
		if not ok then Logger.error(LOG, "The dictionary load raised: %s", tostring(err)) end
	end)
	if committed ~= true then
		Logger.error(LOG, "The dictionary load could not be scheduled.")
		return
	end
	_load_handle = handle
end

--- Gives the layer its ports. Once per driver life.
--- @param deps table { data_dir, read_file(path), after(sec, fn) -> handle, committed,
---   cancel(handle), now_ns(), elapsed_ms(start_ns), front = { read() -> ok, bundle_id, name; watch(fn) -> watcher },
---   start_words() -> the word engine shared with the phones, started }
function M.init(deps)
	if _deps ~= nil then error("dictionary layer: init called twice", 2) end
	if type(deps) ~= "table" or type(deps.data_dir) ~= "string" or type(deps.read_file) ~= "function"
		or type(deps.after) ~= "function" or type(deps.cancel) ~= "function" or type(deps.now_ns) ~= "function"
		or type(deps.elapsed_ms) ~= "function" or type(deps.start_words) ~= "function"
		or type(deps.front) ~= "table" or type(deps.front.read) ~= "function"
		or type(deps.front.watch) ~= "function" then
		error("dictionary layer: init needs data_dir, read_file, after, cancel, now_ns, elapsed_ms, start_words and front ports", 2)
	end
	Logger.start(LOG, "Initializing the dictionary layer…")
	_deps = deps
	Logger.success(LOG, "Dictionary layer initialized (%s).", wanted() and "on" or "off")
end

--- The driver is ready: the load may run now. Once per driver life.
function M.mark_ready()
	if _deps == nil then error("dictionary layer: mark_ready before init", 2) end
	if _ready then error("dictionary layer: mark_ready called twice", 2) end
	_ready = true
	Logger.debug(LOG, "Driver ready — dictionaries %s.", wanted() and "load now" or "stay unloaded")
	schedule_load()
end

--- Publishes the hotstrings.dictionary settings: loads, keeps or releases.
--- @param raw table One value by key of M.SETTING; nil fields are the defaults.
--- @return boolean committed
function M.configure(raw)
	_settings = normalised(raw)
	Logger.debug(LOG, "Settings: correct %s, completion %s, languages %s, %d disabled application(s).",
		_settings.correct, tostring(_settings.completion),
		table.concat(_settings.languages, ","), #_settings.disabled_apps)
	if wanted() then
		schedule_load()
		if _engine ~= nil then follow_words() end
	elseif _deps ~= nil then
		release()
	end
	return true
end

--- Publishes the settings the keymap received: the layer loads or releases its
--- dictionaries on a timer turn of its own.
--- @param raw table The leaves; an absent one is its manifest default.
--- @return boolean committed False, with an error in the log, for refused settings.
function M.publish(raw)
	local ok, err = pcall(M.configure, raw)
	if not ok then Logger.error(LOG, "Dictionary settings refused: %s", tostring(err)) end
	return ok
end

--- The settings in force (menu rows).
--- @return table One value by key of M.SETTING.
function M.settings()
	local leaves = {}
	for key in pairs(M.SETTING) do leaves[key] = settings()[key] end
	return leaves
end

--- The languages with a shipped dictionary (menu rows).
--- @return table
function M.available_languages()
	if _deps == nil then error("dictionary layer: available_languages before init", 2) end
	return Dictionary.available_languages(_deps.data_dir, _deps.read_file)
end

--- Whether the dictionaries are loaded.
--- @return boolean
function M.is_loaded() return _engine ~= nil end

--- Releases everything and forgets the ports (tests).
function M._reset_for_tests()
	if _deps ~= nil then release() end
	_deps, _ready, _settings, _words, _constants = nil, false, nil, nil, nil
	_front = { known = false }
end




-- ============================================
-- ============================================
-- ======= 4/ Words ===========================
-- ============================================
-- ============================================

--- The word at the end of a text: its dictionary letters after the last
--- character that is not one. Nil when there is none, when the word starts the
--- text and that start is not a known word boundary, or when it is glued to a
--- digit, an underscore or « @ » (`abc123tres`, `@tres`).
--- @param charset table The engine's charset.
--- @param text string
--- @param start_is_word_boundary boolean
--- @return string|nil
function M.trailing_word(charset, text, start_is_word_boundary)
	local start = #text + 1
	while start > 1 do
		local ok, offset = pcall(utf8.offset, text, -1, start)
		if not ok or offset == nil then return nil end
		if charset.to_lower[text:sub(offset, start - 1)] == nil then break end
		start = offset
	end
	if start > #text then return nil end
	if start == 1 then
		return start_is_word_boundary == true and text or nil
	end
	local ok, offset = pcall(utf8.offset, text, -1, start)
	if not ok or offset == nil then return nil end
	if text:sub(offset, start - 1):match("^[%w_@]$") then return nil end
	return text:sub(start)
end

--- The correction of the word that ends `before` (the buffer without the end
--- character just typed), or nil and why there is none.
--- @param before string
--- @param start_is_word_boundary boolean
--- @param end_chars string The end character typed.
--- @return table|nil, string|nil { word, output, erase, kind, language }
function M.correction_for(before, start_is_word_boundary, end_chars)
	if _engine == nil then return nil, "not_loaded" end
	local silent = front_refusal()
	if silent then return nil, silent end
	local refusal = Choices.correction_refusal(settings(), end_chars)
	local with_words = _words ~= nil and _words.is_ready()
	local word = M.trailing_word(_engine.charset, with_words and Choices.judged(before) or before, start_is_word_boundary)
	if word == nil then return nil, "no_word" end
	if with_words then
		local made = not refusal and _words.correct(before, settings().words_bold, end_chars)
		if not made then
			_words.learn(before, end_chars)
			return nil, refusal or "no_correction"
		end
		return { word = made.word, output = made.text, erase = utf8.len(made.word), kind = made.kind,
			section = _constants.ledger.correction_section, words = true }
	end
	if refusal then return nil, refusal end
	local result, reason = _engine:correct(word, active_languages())
	if result == nil then return nil, reason end
	return { word = word, output = result.output, erase = result.erase, kind = result.kind, language = result.language,
		section = result.section }
end

--- A correction of the word engine taken back by Backspace: the word typed is a word from now on.
--- @param word string The word the correction had replaced.
function M.undone(word)
	if _words ~= nil and _words.is_ready() then _words.keep(word) end
end

--- A letter is about to leave the text before the cursor, erased by the user: one erased twice and typed again is meant.
--- @param before string That text, the letter included.
function M.erased(before)
	if _words ~= nil and _words.is_ready() then _words.erased(before) end
end

--- Whether a completion may be asked for now (cheap, eventtap-safe).
--- @return boolean
function M.completion_wanted()
	return _engine ~= nil and Choices.offers(settings())
end

--- The completion of the word that ends `buffer`, or nil and why there is none.
--- @param buffer string
--- @param start_is_word_boundary boolean
--- @return table|nil, string|nil { word, output, erase, suffix, language }
function M.completion_for(buffer, start_is_word_boundary)
	if not M.completion_wanted() then return nil, "off" end
	local refusal = front_refusal()
	if refusal then return nil, refusal end
	local word = M.trailing_word(_engine.charset, buffer, start_is_word_boundary)
	local with_words = _words ~= nil and _words.is_ready()
	-- After a space, only the word that usually follows is offered.
	if word == nil and not (with_words and buffer:sub(-1) == " ") then return nil, "no_word" end
	if with_words then
		local offer = Choices.offer(_words, settings(), word, buffer, _constants.ledger)
		if offer == nil then return nil, "no_completion" end
		return { word = offer.typed, output = offer.output, erase = offer.erase, suffix = offer.suffix,
			section = offer.section }
	end
	if not settings().completion then return nil, "off" end
	local result, reason = _engine:complete(word, active_languages())
	if result == nil then return nil, reason end
	return { word = word, output = result.output, erase = result.erase, suffix = result.suffix,
		language = result.language, section = result.section }
end




-- ============================================
-- ============================================
-- ======= 5/ Production ports ================
-- ============================================
-- ============================================

--- The ports of the running driver.
--- @return table
function M.production_deps()
	local Paths = require("core.fs.engine.paths")
	local TimerScheduler = require("core.events.timer_scheduler")
	local FileSystem = require("core.fs.adapters.file_system")
	local FrontApplication = require("hotstrings.adapters.front_application")
	return {
		data_dir = assert(Paths.shared("dictionary/data"), "the shared tree is unreachable"),
		read_file = FileSystem.read,
		after = TimerScheduler.after,
		cancel = TimerScheduler.cancel,
		now_ns = TimerScheduler.now_ns,
		-- The same monotonic clock as now_ns, read in milliseconds by its owner.
		elapsed_ms = require("metrics.engine.perf.hotpath_profiler").elapsed_ms,
		front = { read = FrontApplication.frontmost_identity, watch = FrontApplication.watch },
		start_words = function()
			local Words = require("dictionary.engine.word_owner")
			Words.init(require("dictionary.engine.word_downloads").ports(Paths.shared("dictionary/data")))
			return Words
		end,
	}
end

return M
