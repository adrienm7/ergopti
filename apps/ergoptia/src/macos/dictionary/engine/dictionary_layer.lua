--- dictionary/engine/dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS)
--- DESCRIPTION:
--- The macOS owner of the offline dictionary layer of
--- {ergoptia.docs}/design/dictionary-autocorrect.md: for the word the
--- keymap just finished or is typing, it answers the correction or the
--- completion of the word engine shared with the phones
--- (common/dictionary/engine/word_owner.lua), in the window in front. The
--- keymap sends a correction as a hotstring
--- (hotstrings/engine/expander/expander.lua try_dictionary_correction); the AI
--- bridge shows a completion in the prediction tooltip (ai/engine/bridge.lua).
---
--- FEATURES & RATIONALE:
--- 1. Never on the boot path: the layer starts only when a mistake or a
---    completion needs it, on a timer turn of its own once the driver reported
---    ready (M.mark_ready), and lets the words go when nothing does.
--- 2. It answers once the words of every language written are here, those typed
---    in one application included: a word of a language without its words must
---    never be taken for a mistake.
--- 3. Fail closed: before that, in an application of the shipped
---    exclusions (by display name, like the secure applications) or of
---    hotstrings.dictionary.disabled_apps (by bundle identifier), or while the
---    application in front is unknown, the layer answers nothing.
--- 4. A word counts only when the keymap saw it start: the letters after a
---    non-letter, or from the buffer start when that start is a known word
---    boundary.
--- 5. It learns the words it leaves, and keeps a word whose correction Backspace
---    took back.
--- 6. Return and Tab wait for their correction: the keymap holds the key back and
---    presses it once the word is corrected, as it does for a hotstring.
--- ==============================================================================

local Charset = require("dictionary.engine.charset")
local Choices = require("dictionary.engine.choices")
local Written = require("dictionary.engine.written")
local Dictionary = require("dictionary.engine")
local Codec = require("core.text.engine.toml_codec.codec")
local LanguageFilter = require("hotstrings.engine.expander.language_filter")
local Learned = require("dictionary.engine.learned_owner")
local MenuState = require("dictionary.engine.menu_state")
local Settings = require("dictionary.engine.dictionary_settings")
local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "dictionary.layer"
local PLATFORM = "macos"

--- The setting paths of the layer, their menu-state fields and what a menu state holds of them (menu_state.lua).
M.SETTING, M.field, M.of_state = Choices.PATH, MenuState.field, MenuState.of_state




-- ============================================
-- ============================================
-- ======= 1/ State ===========================
-- ============================================
-- ============================================

local _deps = nil          -- Ports given to M.init (data dir, timer, front application, clock).
local _ready = false       -- The driver reported ready (M.mark_ready).
local _settings = nil      -- Published settings; the manifest defaults until then.
local _charset = nil       -- The letters a word may hold, while the layer is started.
local _excluded = nil      -- Matcher of the shipped exclusions.
local _start_handle = nil  -- The pending start timer.
local _watcher = nil       -- The application watcher, while started.
local _front = { known = false, bundle_id = nil, name = nil }
local _constants = nil     -- constants.toml, once started: the ledger section names what is typed.
local _words = nil         -- The word engine shared with the phones, once it started.

--- The settings in force.
local function settings()
	if _settings == nil then _settings = Settings.normalized({}) end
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
		-- Without activations the window in front would stay the one read at the start.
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
	_words.follow(settings().languages, lists, settings().next_word)
end

--- Lets the words and the application watcher go.
local function release()
	if _start_handle ~= nil then
		_deps.clock.cancel(_start_handle)
		_start_handle = nil
	end
	if _words ~= nil then _words.release() end
	if _charset == nil then return end
	_charset, _excluded = nil, nil
	stop_front_tracking()
	Logger.info(LOG, "Dictionary layer released: autocorrection and completion are off.")
end

--- Starts the layer (timer callback): its data, the application in front, then the words.
local function start()
	_start_handle = nil
	if not wanted() or _charset ~= nil then return end
	local data_dir = _deps.data_dir
	Logger.start(LOG, "Starting the dictionary layer…")
	local ok, err = xpcall(function()
		local text = _deps.read_file(data_dir .. "/constants.toml")
		if type(text) ~= "string" then error("constants.toml unreadable under " .. data_dir) end
		_constants = Codec.decode(text)
		_excluded = Dictionary.excluded_app_matcher(data_dir, PLATFORM, _deps.read_file)
		_charset = Charset.load(data_dir .. "/charset.txt", _deps.read_file)
	end, debug.traceback)
	if not ok then
		_charset, _excluded = nil, nil
		Logger.error(LOG, "The dictionary layer could not start — it stays off: %s", tostring(err))
		return
	end
	start_front_tracking()
	Logger.success(LOG, "Dictionary layer started.")
	follow_words()
end

--- Asks for the start on its own timer turn, when the layer is on.
local function schedule_start()
	if not _ready or _deps == nil or _charset ~= nil or _start_handle ~= nil or not wanted() then return end
	-- A zero delay: the start runs on the timer turn after the one that asked for it.
	local handle, committed = _deps.clock.after(0, function()
		local ok, err = xpcall(start, debug.traceback)
		if not ok then Logger.error(LOG, "The start of the dictionary layer raised: %s", tostring(err)) end
	end)
	if committed ~= true then
		Logger.error(LOG, "The start of the dictionary layer could not be scheduled.")
		return
	end
	_start_handle = handle
end

local PORTS = { "read_file", "start_words", "learnable" }
local CLOCK_PORTS = { "after", "cancel" }
local FRONT_PORTS = { "read", "watch" }

--- Whether a table holds a function under each name.
local function has_functions(holder, names)
	for _, name in ipairs(names) do
		if type(holder[name]) ~= "function" then return false end
	end
	return true
end

--- Gives the layer its ports. Once per driver life.
--- @param deps table { data_dir, read_file(path),
---   clock = { after(sec, fn) -> handle, committed; cancel(handle) },
---   front = { read() -> ok, bundle_id, name; watch(fn) -> watcher },
---   start_words() -> the word engine shared with the phones, started,
---   learnable() -> whether the field in front may teach }
function M.init(deps)
	if _deps ~= nil then error("dictionary layer: init called twice", 2) end
	if not (type(deps) == "table" and type(deps.data_dir) == "string" and has_functions(deps, PORTS)
		and type(deps.clock) == "table" and has_functions(deps.clock, CLOCK_PORTS)
		and type(deps.front) == "table" and has_functions(deps.front, FRONT_PORTS)) then
		error("dictionary layer: init needs data_dir, " .. table.concat(PORTS, ", ") .. ", clock and front ports", 2)
	end
	Logger.start(LOG, "Initializing the dictionary layer…")
	_deps = deps
	Logger.success(LOG, "Dictionary layer initialized (%s).", wanted() and "on" or "off")
end

--- The driver is ready: the layer may start now. Once per driver life.
function M.mark_ready()
	if _deps == nil then error("dictionary layer: mark_ready before init", 2) end
	if _ready then error("dictionary layer: mark_ready called twice", 2) end
	_ready = true
	Logger.debug(LOG, "Driver ready — dictionary layer %s.", wanted() and "starts now" or "stays off")
	schedule_start()
end

--- Publishes the hotstrings.dictionary settings: starts, follows or releases.
--- @param raw table One value by key of M.SETTING; nil fields are the defaults.
--- @return boolean committed
function M.configure(raw)
	_settings = Settings.normalized(raw)
	Learned.set_times(_settings.learn_times)
	Logger.debug(LOG, "Settings: correct %s, completion %s, languages %s, %d disabled application(s), models %s.",
		_settings.correct, tostring(_settings.completion),
		table.concat(_settings.languages, ","), #_settings.disabled_apps, table.concat(_settings.next_word, ","))
	if wanted() then
		schedule_start()
		if _charset ~= nil then follow_words() end
	elseif _deps ~= nil then
		release()
	end
	return true
end

--- Publishes the settings the keymap received: the layer starts
--- or lets its words go on a timer turn of its own.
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

--- The size of the next-word model of each language a release publishes one for (menu rows).
--- @return table code -> bytes
function M.model_sizes()
	if _deps == nil then error("dictionary layer: model_sizes before init", 2) end
	return Dictionary.model_sizes(_deps.data_dir, _deps.read_file)
end

--- The languages with words (menu rows).
--- @return table
function M.available_languages()
	if _deps == nil then error("dictionary layer: available_languages before init", 2) end
	return Dictionary.available_languages(_deps.data_dir, _deps.read_file)
end

--- Whether the layer is started.
--- @return boolean
function M.is_started() return _charset ~= nil end

--- Whether the words of every language written are here, so that the layer answers.
local function answering()
	return _charset ~= nil and _words ~= nil and _words.is_ready()
end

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
--- @param charset table The letters of charset.txt.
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

--- What a word becomes, or nil and why it stays: the user's own words always do.
local function correction_of(before, word, end_chars)
	if Learned.owns(word) then return nil, "learned" end
	local made = Choices.wanted(_words.correct(before, settings().words_bold, end_chars))
	if not made then return nil, "no_correction" end
	return { word = made.word, output = made.text, erase = utf8.len(made.word), kind = made.kind,
		section = _constants.ledger.correction_section }
end

--- The correction of the word that ends `before` (the buffer without the end
--- character just typed), or nil and why there is none.
--- @param before string
--- @param start_is_word_boundary boolean
--- @param end_chars string The end character typed.
--- @return table|nil, string|nil { word, output, erase, kind, section }
function M.correction_for(before, start_is_word_boundary, end_chars)
	if not answering() then return nil, "not_loaded" end
	local silent = front_refusal()
	if silent then return nil, silent end
	local refusal = Choices.correction_refusal(settings(), end_chars)
	local word = M.trailing_word(_charset, Written.judged(before), start_is_word_boundary)
	if word == nil then return nil, "no_word" end
	local made
	if not refusal then made, refusal = correction_of(before, word, end_chars) end
	if made then return made end
	-- A word nothing corrects teaches, in an ordinary field alone.
	if Choices.learns(settings()) and _deps.learnable() then Choices.teach(settings(), _words, before, word, end_chars) end
	return nil, refusal
end

--- A correction taken back by Backspace: the word typed is one of the user's own from now on.
--- @param word string The word the correction had replaced.
function M.undone(word)
	if _deps.learnable() then Learned.keep(Written.judged(word)) end
	if answering() then _words.keep(word) end
end

--- Forgets, in the word engine shared with the phones, what the user forgot among the learned words.
--- @param word string|nil Nil for every word.
function M.forgotten(word)
	if _words ~= nil then _words.forget(word) end
end

--- A letter is about to leave the text before the cursor, erased by the user: one erased twice and typed again is meant.
--- @param before string That text, the letter included.
function M.erased(before)
	if answering() then _words.erased(before) end
end

--- Whether a completion may be asked for now (cheap, eventtap-safe).
--- @return boolean
function M.completion_wanted()
	return Choices.offers(settings()) and answering()
end

--- The completion of the word that ends `buffer`, or nil and why there is none.
--- @param buffer string
--- @param start_is_word_boundary boolean
--- @return table|nil, string|nil { word, output, erase, suffix, section }
function M.completion_for(buffer, start_is_word_boundary)
	if not M.completion_wanted() then return nil, "off" end
	_words.typed()
	local refusal = front_refusal()
	if refusal then return nil, refusal end
	local word = M.trailing_word(_charset, buffer, start_is_word_boundary)
	-- After a space, only the word that usually follows is offered.
	if word == nil and buffer:sub(-1) ~= " " then return nil, "no_word" end
	local offer = Choices.offer(_words, settings(), word, buffer, _constants)
	if offer == nil then return nil, "no_completion" end
	return { word = offer.typed, output = offer.output, erase = offer.erase, suffix = offer.suffix,
		section = offer.section }
end

return M
