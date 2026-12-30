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
--- 1. Never on the boot path: the dictionaries load only when autocorrect or
---    completion is on, on a timer turn of their own once the driver reported
---    ready (M.mark_ready), and are released when both are off.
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
--- ==============================================================================

local Dictionary = require("dictionary.engine")
local Codec = require("core.text.engine.toml_codec.codec")
local Conflicts = require("hotstrings.engine.language_conflicts")
local LanguageFilter = require("hotstrings.engine.expander.language_filter")
local ConfigKeys = require("settings.engine.keys")
local Learned = require("dictionary.engine.learned_owner")
local LearnedTyping = require("dictionary.engine.learned_typing")
local Manifest = require("menu.engine.manifest_reader")
local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "dictionary.layer"
local PLATFORM = "macos"

--- The setting paths of the layer.
M.SETTING = {
	autocorrect = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_AUTOCORRECT,
	completion = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_COMPLETION,
	learn = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN,
	languages = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LANGUAGES,
	disabled_apps = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_DISABLED_APPS,
}

-- End characters that never finish a correctable word, as on Windows: an
-- apostrophe continues it (« jusqu' » is no misspelling of « jusque »), and
-- Return or Tab are keys the application acts on, not a word end to rewrite.
local NOT_A_WORD_END = { ["'"] = true, ["\u{2019}"] = true, ["\r"] = true, ["\n"] = true, ["\t"] = true }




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
local _constants = nil     -- constants.toml, once loaded: the strength and ledger sections of the word engine.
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
--- @param raw table { autocorrect, completion, learn, languages, disabled_apps }
--- @return table
local function normalised(raw)
	if type(raw) ~= "table" then error("dictionary settings must be a table", 2) end
	local out = {}
	for _, key in ipairs({ "autocorrect", "completion", "learn" }) do
		local value = raw[key]
		if value == nil then value = default_of(key) end
		if type(value) ~= "boolean" then error("dictionary settings: " .. key .. " must be a boolean", 2) end
		out[key] = value
	end
	local languages = raw.languages
	if languages == nil then languages = default_of("languages") end
	out.languages = string_list(languages, "languages")
	local apps = raw.disabled_apps
	if apps == nil then apps = default_of(ConfigKeys.LEAF.DISABLED_APPS) end
	out.disabled_apps, out.disabled_set = string_list(apps, ConfigKeys.LEAF.DISABLED_APPS)
	return out
end

--- The settings in force.
local function settings()
	if _settings == nil then _settings = normalised({}) end
	return _settings
end

--- Whether a feature of the layer is on.
local function wanted()
	local s = settings()
	return s.autocorrect or s.completion
end

--- Whether the words typed are learned: while a feature of the layer that uses them is on, as on the phone.
local function learning()
	return settings().learn and wanted()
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

local PORTS = { "read_file", "after", "cancel", "now_ns", "elapsed_ms", "start_words", "learnable" }
local FRONT_PORTS = { "read", "watch" }

--- Whether a table holds a function under each name.
local function has_functions(holder, names)
	for _, name in ipairs(names) do
		if type(holder[name]) ~= "function" then return false end
	end
	return true
end

--- Gives the layer its ports. Once per driver life.
--- @param deps table { data_dir, read_file(path), after(sec, fn) -> handle, committed,
---   cancel(handle), now_ns(), elapsed_ms(start_ns), front = { read() -> ok, bundle_id, name; watch(fn) -> watcher },
---   start_words() -> the word engine shared with the phones, started,
---   learnable() -> whether the field in front may teach }
function M.init(deps)
	if _deps ~= nil then error("dictionary layer: init called twice", 2) end
	if not (type(deps) == "table" and type(deps.data_dir) == "string" and has_functions(deps, PORTS)
		and type(deps.front) == "table" and has_functions(deps.front, FRONT_PORTS)) then
		error("dictionary layer: init needs data_dir, " .. table.concat(PORTS, ", ") .. " and front ports", 2)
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
--- @param raw table { autocorrect, completion, learn, languages, disabled_apps }; nil fields are the defaults.
--- @return boolean committed
function M.configure(raw)
	_settings = normalised(raw)
	Logger.debug(LOG, "Settings: autocorrect %s, completion %s, learn %s, languages %s, %d disabled application(s).",
		tostring(_settings.autocorrect), tostring(_settings.completion), tostring(_settings.learn),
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
--- @return table { autocorrect, completion, learn, languages, disabled_apps }
function M.settings()
	local s = settings()
	return { autocorrect = s.autocorrect, completion = s.completion, learn = s.learn,
		languages = s.languages, disabled_apps = s.disabled_apps }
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

--- What the word engine shared with the phones answers for the text before the end character: its correction, else the
--- word is learned, unless `hotstrings.dictionary.learn` is off.
local function words_correction(before)
	local s = settings()
	local made = s.autocorrect and _words.correct(before, _constants.words.strength) or nil
	if made == nil then
		if learning() and _deps.learnable() then _words.learn(before) end
		return nil, s.autocorrect and "no_correction" or "off"
	end
	return { word = made.word, output = made.text, erase = utf8.len(made.word), kind = made.kind,
		section = _constants.ledger.correction_section, words = true }
end

--- The correction of a word, or nil and why it stays: the user's own words always do.
local function correction_of(before, word)
	if Learned.owns(word) then return nil, "learned" end
	if _words ~= nil and _words.is_ready() then return words_correction(before) end
	if not settings().autocorrect then return nil, "off" end
	local result, reason = _engine:correct(word, active_languages())
	if result == nil then return nil, reason end
	return { word = word, output = result.output, erase = result.erase, kind = result.kind, language = result.language,
		section = result.section }
end

--- Why an end character starts no judgment of the word before it, or nil.
--- @param end_chars string
--- @return string|nil
local function no_word_to_judge(end_chars)
	if NOT_A_WORD_END[end_chars] then return "not_a_word_end" end
	if _engine == nil then return "not_loaded" end
	return not (settings().autocorrect or learning()) and "off" or nil
end

--- The correction of the word that ends `before` (the buffer without the end
--- character just typed), or nil and why there is none.
--- @param before string
--- @param start_is_word_boundary boolean
--- @param end_chars string The end character typed.
--- @return table|nil, string|nil { word, output, erase, kind, language }
function M.correction_for(before, start_is_word_boundary, end_chars)
	local refusal = no_word_to_judge(end_chars)
	if refusal then return nil, refusal end
	local word, reason, result = nil, front_refusal(), nil
	if reason == nil then
		word = M.trailing_word(_engine.charset, before, start_is_word_boundary)
		if word ~= nil then result, reason = correction_of(before, word) else reason = "no_word" end
	end
	if result ~= nil then return result end
	-- A word nothing corrects teaches, in an ordinary field alone.
	if word ~= nil and learning() and _deps.learnable() then LearnedTyping.left(before, word, "") end
	return nil, settings().autocorrect and reason or "off"
end

--- A correction taken back by Backspace: the word typed is one of the user's own from now on.
--- @param word string The word the correction had replaced.
function M.undone(word)
	if _deps.learnable() then Learned.keep(word) end
	if _words ~= nil and _words.is_ready() then _words.keep(word) end
end

--- Forgets, in the word engine shared with the phones, what the user forgot among the learned words.
--- @param word string|nil Nil for every word.
function M.forgotten(word)
	if _words ~= nil then _words.forget(word) end
end

--- Whether a completion may be asked for now (cheap, eventtap-safe).
--- @return boolean
function M.completion_wanted()
	return _engine ~= nil and settings().completion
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
	if word == nil then return nil, "no_word" end
	local own = LearnedTyping.ending(word, _constants)
	if own then return own end
	if _words ~= nil and _words.is_ready() then
		local best = _words.best_ending(word, buffer, _constants.words.strength)
		if best == nil then return nil, "no_completion" end
		return LearnedTyping.completion(word, best, _constants.ledger)
	end
	local result, reason = _engine:complete(word, active_languages())
	if result == nil then return nil, reason end
	return { word = word, output = result.output, erase = result.erase, suffix = result.suffix,
		language = result.language, section = result.section }
end

return M
