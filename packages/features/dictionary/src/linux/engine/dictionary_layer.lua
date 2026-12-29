--- dictionary/engine/dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux)
--- DESCRIPTION:
--- The Linux owner of the offline autocorrection and word completion of
--- {ergoptia.docs}/design/dictionary-autocorrect.md. The decisions are the shared
--- engine's (_shared/dictionary/engine/); this module owns when it is loaded,
--- when it is asked and what its answers become in the daemon: a correction is
--- an autocorrection hotstring result the daemon commits like any other, a
--- completion is a local suggestion in the prediction overlay that Tab accepts.
---
--- FEATURES & RATIONALE:
--- 1. Loaded only while a switch is on, and never during the boot: the daemon
---    initialises this owner after « ready », and the dictionaries are read on
---    a later loop turn of their own. Until then every question answers « not
---    loaded », so the hotstring engine never waits for it.
--- 2. Lowest priority: asked only when no hotstring fired on the key and no
---    hotstring preview was on screen; an AI suggestion on screen outranks a
---    completion. Never in a protected field, a shipped excluded application
---    (terminals, code editors) or an application of `disabled_apps`.
--- 3. Only a word whose start the daemon saw: the letters back to the previous
---    end character, or to the start of a buffer that began at a word start.
--- 4. Typed text is never logged: decisions are logged by their reason.
--- 5. Enter, Tab and the shortcut that sends correct the last word before the
---    key reaches the application (before_key), and the Backspace that follows
---    Enter gives it back as typed (take_back).
--- 6. The word engine shared with the phones (word_owner.lua) answers once the words
---    of every language written are here, the shipped dictionaries until then.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local Choices = require("dictionary.engine.choices")
local GameKeys = require("layouts.engine.emulation.game_keys")
local EvdevCodes = require("platform.input.evdev_codes")
local LEAF = require("settings.engine.keys").LEAF

local LOG = "dictionary.layer"

-- The keys that leave the line or send it, and the end of word each one is.
local SENDING_KEYS = { [EvdevCodes.KEY_ENTER] = "\n", [EvdevCodes.KEY_TAB] = "\t" }

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

local _ports = nil
local _available = nil
local _excluded = nil
local _constants = nil
-- The shared engine while the dictionaries are loaded, and the languages it
-- holds: their load key and their set.
local _engine = nil
local _loaded_key = nil
local _loaded = {}
-- The load scheduled for a later loop turn: { key }.
local _pending = nil
-- The completion on screen: { candidates, completion }.
local _offer = nil
-- The correction made just before Enter reached the application, that the Backspace after it takes back:
-- { typed, text, kept, ended_by, destination, committed_ms, before, at_boundary }.
local _sent = nil




-- ===================================
-- ===================================
-- ======= 1/ Lifecycle ==============
-- ===================================
-- ===================================

--- Initialises the layer. The dictionaries are not read here: apply_settings()
--- schedules them when a switch is on.
--- @param ports table {
---   data_dir = "<_shared>/dictionary/data", dictionary = the shared engine module,
---   decode_toml = function(text) -> table, settings = dictionary/engine/dictionary_settings,
---   typed_languages = function(app) -> codes typed in that application,
---   typed_language_lists = function() -> every typed list (global and per application),
---   defer = function(fn) runs fn on a later loop turn,
---   overlay = core/ui/ui/tooltip/llm or nil, prediction = the AI prediction engine or nil,
---   translate = function(key) -> text, capture_text_owner = function() -> destination|nil,
---   blocks_text = function() -> boolean, inject = function(erase, text, destination) -> delivery,
---   caret_steps = function(text) -> how many Backspaces erase it,
---   record_completion = function(typed, output, erase, category) ledgers an accepted completion or a correction
---   made before Enter or Tab,
---   engine = the hotstring engine, dry_run = boolean,
---   words = _shared/dictionary/engine/word_owner (the word engine shared with the phones) }
function M.init(ports)
	if _ports ~= nil then error("the dictionary layer is already initialized", 2) end
	if type(ports) ~= "table" then error("the dictionary layer needs its ports", 2) end
	for _, name in ipairs({ LEAF.TYPED_LANGUAGES, "typed_language_lists", "defer", "translate",
		"capture_text_owner", "blocks_text", "inject", "caret_steps", "decode_toml", "record_completion" }) do
		if type(ports[name]) ~= "function" then error("the dictionary layer needs the " .. name .. " port", 2) end
	end
	for _, name in ipairs({ "dictionary", "settings", "engine", "words" }) do
		if type(ports[name]) ~= "table" then error("the dictionary layer needs the " .. name .. " port", 2) end
	end
	if type(ports.data_dir) ~= "string" or ports.data_dir == "" then error("the dictionary layer needs its data_dir", 2) end
	if type(ports.dry_run) ~= "boolean" then error("the dictionary layer needs the dry_run flag", 2) end
	Logger.start(LOG, "Dictionary layer initialising…")
	_constants = ports.decode_toml(assert(FileSystem.read(ports.data_dir .. "/constants.toml"),
		"dictionary constants.toml missing"))
	assert(type(_constants) == "table", "dictionary constants.toml is malformed")
	_available = ports.dictionary.available_languages(ports.data_dir, FileSystem.read)
	_excluded = ports.dictionary.excluded_app_matcher(ports.data_dir, "linux", FileSystem.read)
	_ports = ports
	Logger.success(LOG, "Dictionary layer initialised (shipped languages: %s; overlay %s).",
		table.concat(_available, ","), ports.overlay and "available" or "unavailable — no completion shown")
	return true
end

--- Whether init() ran.
--- @return boolean
function M.is_initialised()
	return _ports ~= nil
end

--- Whether the word engine shared with the phones answers.
local function words_ready()
	return _ports ~= nil and _ports.words.is_ready()
end

--- Whether the dictionaries are loaded and answering.
--- @return boolean
function M.is_ready()
	return _engine ~= nil or words_ready()
end

--- The languages to load: those the layer produces and those typed anywhere,
--- restricted to the shipped dictionaries. Sorted.
local function languages_to_load(settings)
	local shipped, wanted, out = {}, {}, {}
	for _, code in ipairs(_available) do shipped[code] = true end
	local function add(list)
		for _, code in ipairs(list or {}) do
			if shipped[code] and not wanted[code] then wanted[code] = true; out[#out + 1] = code end
		end
	end
	add(settings.languages)
	for _, list in ipairs(_ports.typed_language_lists()) do add(list) end
	table.sort(out)
	return out
end

--- Whether the engine holds every language the settings use. They change at
--- once and the dictionaries a loop turn later: the engine is not asked in
--- between, since it cannot judge a word of a language it does not hold.
local function loaded_for(settings)
	for _, code in ipairs(languages_to_load(settings)) do
		if not _loaded[code] then return false end
	end
	return true
end

--- Reads the dictionaries now. Runs on its own loop turn (apply_settings).
local function load(languages, key)
	Logger.start(LOG, "Loading the dictionaries (%s)…", key)
	local started = Monotonic.now_ms()
	local loaded, engine = pcall(_ports.dictionary.new,
		{ data_dir = _ports.data_dir, languages = languages, constants = _constants,
			read_file = FileSystem.read })
	if not loaded then
		_engine, _loaded_key, _loaded = nil, nil, {}
		Logger.error(LOG, "The dictionaries (%s) were not loaded; the layer stays off: %s.", key, tostring(engine))
		return false
	end
	_engine, _loaded_key, _loaded = engine, key, {}
	for _, code in ipairs(languages) do _loaded[code] = true end
	Logger.success(LOG, "Dictionaries (%s) loaded in %.0f ms.", key, Monotonic.now_ms() - started)
	return true
end

--- Removes the completion on screen, if it is still this layer's.
function M.withdraw()
	local offer = _offer
	_offer = nil
	if offer and _ports and _ports.overlay and _ports.overlay.shows(offer.candidates) then
		_ports.overlay.hide()
	end
end

--- Drops the dictionaries.
local function release(reason)
	_ports.words.release()
	if _engine == nil and _pending == nil and _offer == nil then return end
	M.withdraw()
	_engine, _loaded_key, _loaded, _pending = nil, nil, {}, nil
	Logger.info(LOG, "Dictionary layer released (%s): autocorrection and completion are off.", reason)
end

--- Follows the settings: schedules a load when something needs them and the loaded
--- languages differ, releases the dictionaries when nothing needs them.
--- @param reason string What asked, for the log.
--- @return string state "off", "ready" or "pending".
function M.apply_settings(reason)
	if _ports == nil then error("the dictionary layer is not initialized", 2) end
	local settings = _ports.settings.current()
	if not Choices.needs_words(settings) then
		release(reason)
		return "off"
	end
	_ports.words.configure(Choices.engine_choices(settings))
	_ports.words.follow(settings.languages, _ports.typed_language_lists())
	local languages = languages_to_load(settings)
	local key = table.concat(languages, ",")
	if _engine ~= nil and _loaded_key == key then
		-- A load queued for languages no longer wanted must not replace this engine.
		_pending = nil
		return "ready"
	end
	if _pending ~= nil and _pending.key == key then return "pending" end
	local token = { key = key }
	_pending = token
	Logger.info(LOG, "Dictionaries (%s) scheduled to load (%s).", key, reason)
	_ports.defer(function()
		-- A newer request or a release replaced this one meanwhile.
		if _pending ~= token then return end
		_pending = nil
		load(languages, key)
	end)
	return "pending"
end

--- Reads the settings again after a configuration change.
--- @param reason string What changed, for the log.
--- @return boolean applied False before init or when the file is unreadable.
function M.on_config_changed(reason)
	if _ports == nil then
		Logger.debug(LOG, "Configuration change (%s) before the layer started; its start reads it.", reason)
		return false
	end
	if not _ports.settings.refresh() then return false end
	_ports.words.refresh_keys()
	M.apply_settings(reason)
	return true
end




-- ===================================
-- ===================================
-- ======= 2/ Typed word =============
-- ===================================
-- ===================================

--- The letters typed since the last end character, when their start was seen.
--- @param buffer string The hotstring engine's buffer.
--- @param at_boundary boolean Whether that buffer began at a word start.
--- @param is_terminator function(ch) -> boolean
--- @param ends_with_terminator boolean True when the buffer's last character is the end character just typed.
--- @return string|nil word, string|nil reason
function M.word_before(buffer, at_boundary, is_terminator, ends_with_terminator)
	local cps = {}
	for cp in buffer:gmatch(CODEPOINT) do cps[#cps + 1] = cp end
	local last = ends_with_terminator and #cps - 1 or #cps
	local first = last
	while first >= 1 and not is_terminator(cps[first]) do first = first - 1 end
	if first == 0 and not at_boundary then return nil, "word_start_unseen" end
	if first == last then return nil, "empty" end
	return table.concat(cps, "", first + 1, last)
end

--- Counts code points.
local function codepoints(text)
	local count = 0
	for _ in text:gmatch(CODEPOINT) do count = count + 1 end
	return count
end

--- Why the application in front refuses the layer, or nil.
local function app_refusal(settings, app_id)
	if app_id == nil then return nil end
	if _excluded(app_id) then return "excluded_app" end
	local key = GameKeys.app_key("linux", app_id)
	for _, app in ipairs(settings.disabled_apps) do
		if GameKeys.app_key("linux", app) == key then return "disabled_app" end
	end
	return nil
end

--- The languages in force for an application.
local function active_for(settings, app_id)
	return _ports.dictionary.active_languages(settings.languages, _ports.typed_languages(app_id), _available)
end




-- ===================================
-- ===================================
-- ======= 3/ Correction =============
-- ===================================
-- ===================================

--- Why the layer never reads the word an end character just finished, or nil.
local function reading_refusal(settings, ctx)
	if ctx.preview_showing then return "preview_shown" end
	if ctx.blocked then return "protected_field" end
	return app_refusal(settings, ctx.app_id)
end

--- A correction as a hotstring match result: the word and the end character after it are erased, the end
--- character typed again after the correction.
local function correction_result(ctx, typed, output, erase, category, section, dictionary)
	return {
		trigger            = typed,
		typed_trigger      = typed,
		replacement        = output,
		backspace_count    = erase + codepoints(ctx.terminator),
		terminator         = ctx.terminator,
		end_char           = true,
		consume_terminator = false,
		replay_terminator  = ctx.terminator,
		final_result       = false,
		-- The category and section of _shared/dictionary/data/constants.toml [ledger].
		group              = category,
		section            = section,
		is_private         = false,
		dictionary         = dictionary,
	}
end

--- The correction of the word engine shared with the phones, which reads the text before the cursor; a word it
--- leaves is learned.
--- @param refusal string|nil Why nothing may be corrected here: the word is then only learned.
local function words_correction(ctx, settings, refusal)
	local cps = {}
	for cp in ctx.buffer:gmatch(CODEPOINT) do cps[#cps + 1] = cp end
	local before = table.concat(cps, "", 1, #cps - codepoints(ctx.terminator))
	local made = not refusal and _ports.words.correct(before, settings.words_bold, ctx.terminator)
	if not made then
		_ports.words.learn(before, ctx.terminator)
		return nil, refusal or "no_correction"
	end
	Logger.debug(LOG, "Correction (%s, words in context): %d char(s) replaced.", made.kind, made.erase)
	return correction_result(ctx, made.word, made.text, made.erase, _constants.ledger.category,
		_constants.ledger.correction_section, { kind = made.kind, word = made.word })
end

--- The correction of the shipped dictionaries, while the words of a language written are not here.
--- @return table|nil correction, string|nil reason
local function shipped_correction(settings, word, app_id)
	if _engine == nil or not loaded_for(settings) then return nil, "not_loaded" end
	return _engine:correct(word, active_for(settings, app_id))
end

--- The correction of the word before a key that leaves the line, by the engine that answers.
--- @return table|nil { word, text, erase, kind, category }
local function correction_before(settings, before, word, ended_by, app_id)
	if words_ready() then
		local made = _ports.words.correct(before, settings.words_bold, ended_by)
		return made and { word = made.word, text = made.text, erase = made.erase, kind = made.kind,
			category = _constants.ledger.category } or nil
	end
	local correction = shipped_correction(settings, word, app_id)
	return correction and { word = word, text = correction.output, erase = correction.erase, kind = correction.kind,
		category = correction.category } or nil
end

--- The autocorrection of the word an end character just finished, as a
--- hotstring match result the daemon commits like a catalogue one.
--- @param ctx table { buffer, at_boundary, terminator, app_id, is_terminator, preview_showing, blocked }
--- @return table|nil result, string|nil reason
function M.correction(ctx)
	if not M.is_ready() then return nil, "not_loaded" end
	local settings = _ports.settings.current()
	local reason = reading_refusal(settings, ctx)
	if reason then return nil, reason end
	local word, unread
	if words_ready() then
		local before = Choices.judged(ctx.buffer:sub(1, #ctx.buffer - #ctx.terminator))
		word, unread = M.word_before(before, ctx.at_boundary, ctx.is_terminator, false)
	else
		word, unread = M.word_before(ctx.buffer, ctx.at_boundary, ctx.is_terminator, true)
	end
	if not word then return nil, unread end
	local refusal = Choices.correction_refusal(settings, ctx.terminator)
	-- Enter and Tab already reached the application: what they end was corrected before (before_key).
	if Choices.SENDING[ctx.terminator] then refusal = refusal or "not_a_word_end" end
	if words_ready() then return words_correction(ctx, settings, refusal) end
	if refusal then return nil, refusal end
	local correction, unknown = shipped_correction(settings, word, ctx.app_id)
	if not correction then return nil, unknown end
	Logger.debug(LOG, "Correction (%s, %s): %d char(s) replaced.", correction.kind, correction.language, correction.erase)
	return correction_result(ctx, word, correction.output, correction.erase, correction.category, correction.section,
		{ kind = correction.kind, language = correction.language })
end

--- The end of word a key about to reach the application is: Enter, alone or in the shortcut that sends, or Tab.
--- @param detail table The key press { code, mods }.
--- @return string|nil ended_by, boolean|nil chord Whether a shortcut sends rather than the key itself.
local function sending(detail)
	local ended_by = SENDING_KEYS[detail.code]
	if ended_by == nil then return nil end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	if mods.alt or mods.altgr then return nil end
	local chord = (mods.ctrl or mods.meta) and true or false
	if ended_by == "\t" and (chord or mods.shift) then return nil end
	return ended_by, chord
end

--- Corrects the word before the cursor as Enter, Tab or the shortcut that sends is about to reach the application.
--- @param detail table The key press { code, mods }.
--- @param ctx table { app_id, is_terminator, preview_showing, blocked, claimed = function(word) -> whether a hotstring
---   takes that word at this key }
--- @return boolean corrected
function M.before_key(detail, ctx)
	if type(detail) ~= "table" then return false end
	-- Only the very next key takes the last correction back, and only when it is Backspace (take_back).
	if detail.code ~= EvdevCodes.KEY_BACKSPACE then _sent = nil end
	if not M.is_ready() or _ports.dry_run then return false end
	local ended_by, chord = sending(detail)
	if ended_by == nil then return false end
	local settings = _ports.settings.current()
	if Choices.correction_refusal(settings, ended_by) or reading_refusal(settings, ctx) then return false end
	local before, at_boundary = _ports.engine:current_buffer(), _ports.engine:buffer_starts_at_word_boundary()
	-- A word a space already ended was judged there: nothing is left to judge.
	local word = M.word_before(words_ready() and Choices.judged(before) or before, at_boundary, ctx.is_terminator, false)
	if not word or ctx.claimed(word) then return false end
	local made = correction_before(settings, before, word, ended_by, ctx.app_id)
	if not made then
		if chord and words_ready() then _ports.words.learn(before, ended_by) end
		return false
	end
	local destination = _ports.capture_text_owner()
	if not destination then return false end
	local called, delivery = pcall(_ports.inject, made.erase, made.text, destination)
	if not called or type(delivery) ~= "table" or delivery.ok ~= true then
		_ports.engine:reset(false, nil, nil, "gone")
		Logger.error(LOG, "The last word was not corrected; the word buffer is reset: %s.",
			tostring(called and type(delivery) == "table" and delivery.error or delivery))
		return false
	end
	_ports.engine:apply_expansion({ backspace_count = made.erase, replacement = made.text })
	_ports.record_completion(made.word, made.text, made.erase, made.category)
	Logger.debug(LOG, "Last word corrected before it is sent (%s): %d char(s) replaced.", made.kind, made.erase)
	-- What a shortcut leaves in the field is unknown and Tab moves elsewhere: only after Enter does the field still
	-- hold the word, when it holds anything.
	if ended_by == "\n" and not chord then
		local cps = {}
		for cp in before:gmatch(CODEPOINT) do cps[#cps + 1] = cp end
		_sent = { typed = made.word, text = made.text, ended_by = ended_by, destination = destination,
			committed_ms = Monotonic.now_ms(), before = table.concat(cps, "", 1, #cps - made.erase),
			at_boundary = at_boundary }
	end
	return true
end

--- A Backspace that reached the application: right after Enter, it gives back the word it corrected. Enter
--- is not typed again, since it may send what the field holds.
--- @param ctx table { enabled = whether a Backspace undoes at all, window_ms = for how long }
--- @return boolean restored True when the word buffer already follows it.
function M.take_back(ctx)
	local sent = _sent
	_sent = nil
	if sent == nil or not ctx.enabled then return false end
	if Monotonic.now_ms() - sent.committed_ms > ctx.window_ms then return false end
	local buffer, expected = _ports.engine:current_buffer(), sent.text .. sent.ended_by
	if buffer:sub(-#expected) ~= expected then return false end
	-- Another field, or one nobody can answer for: nothing is written there.
	if type(sent.destination.current) == "function" and sent.destination.current() ~= true then return false end
	if words_ready() then _ports.words.keep(sent.typed) end
	local called, delivery = pcall(_ports.inject, _ports.caret_steps(sent.text), sent.typed, sent.destination)
	if called and type(delivery) == "table" and delivery.ok == true then
		_ports.engine:restore(sent.before .. sent.typed, sent.at_boundary, math.floor(Monotonic.now_ms()))
		Logger.debug(LOG, "The last word is back as typed (%d char(s)).", codepoints(sent.typed))
		return true
	end
	_ports.engine:reset(false, nil, nil, "gone")
	Logger.error(LOG, "The last word was not given back: %s.",
		tostring(called and type(delivery) == "table" and delivery.error or delivery))
	return true
end

--- A letter is about to leave the word buffer, erased by the user: one erased twice and typed again is meant.
function M.erased()
	if words_ready() then _ports.words.erased(_ports.engine:current_buffer()) end
end

--- A correction of the word engine taken back by Backspace: the word typed is a word from now on.
function M.undone(dictionary)
	if type(dictionary) == "table" and type(dictionary.word) == "string" and words_ready() then
		_ports.words.keep(dictionary.word)
	end
end




-- ===================================
-- ===================================
-- ======= 4/ Completion =============
-- ===================================
-- ===================================

--- Whether the completion offer is still the one on screen.
local function offer_current(offer)
	if not (_ports.overlay and _ports.overlay.shows(offer.candidates)) then return false end
	return not (_ports.prediction and _ports.prediction.has_suggestions())
end

--- Why no completion is offered after this key, or nil.
local function completion_refusal(settings, ctx)
	if not Choices.offers(settings) then return "off" end
	if ctx.expanded then return "expanded" end
	-- After a space, only the word that usually follows is offered.
	if ctx.is_terminator and not (words_ready() and ctx.buffer:sub(-1) == " ") then return "word_end" end
	if ctx.preview_showing then return "preview_shown" end
	if ctx.blocked then return "protected_field" end
	if not _ports.overlay then return "no_overlay" end
	if _ports.prediction and _ports.prediction.has_suggestions() then return "ai_offer" end
	return app_refusal(settings, ctx.app_id)
end

--- What the bubble offers for the word being typed, or nil and why.
local function completion_of(settings, ctx)
	local word, unread
	if not ctx.is_terminator then
		word, unread = M.word_before(ctx.buffer, ctx.at_boundary, ctx.is_terminator_char, false)
		if not word then return nil, unread end
	end
	if words_ready() then
		local offer = Choices.offer(_ports.words, settings, word, ctx.buffer, _constants.ledger)
		return offer, offer == nil and "no_completion" or nil
	end
	if _engine == nil or not loaded_for(settings) or not settings.completion then return nil, "not_loaded" end
	local completion, refusal = _engine:complete(word, active_for(settings, ctx.app_id))
	if completion then completion.typed = word end
	return completion, refusal
end

--- Offers the completion of the word being typed after a text key, or
--- withdraws the previous one.
--- @param ctx table { expanded, is_terminator, buffer, at_boundary, app_id, is_terminator_char,
---   preview_showing, blocked }
--- @return boolean shown, string|nil reason
function M.on_key(ctx)
	if not M.is_ready() then return false, "not_loaded" end
	local settings = _ports.settings.current()
	local reason = completion_refusal(settings, ctx)
	local completion
	if not reason then
		completion, reason = completion_of(settings, ctx)
		if completion then
			local chunks = completion.suffix and completion.typed ~= ""
				and { { type = "equal", text = completion.typed }, { type = "insert", text = completion.suffix } }
				or { { type = "insert", text = completion.output } }
			local candidates = { { to_type = completion.output, chunks = chunks,
				shortcut_label = _ports.translate(completion.accept_label_key) } }
			-- Someone else's overlay content (an AI answer arriving) is never replaced.
			local mine = _offer ~= nil and _ports.overlay.shows(_offer.candidates)
			if not mine and _ports.overlay.is_showing() then
				_offer = nil
				return false, "overlay_busy"
			end
			if _ports.overlay.show(candidates, {}) ~= true then
				_offer = nil
				return false, "overlay_refused"
			end
			_offer = { candidates = candidates, completion = completion, typed = completion.typed }
			return true
		end
	end
	M.withdraw()
	return false, reason
end

--- Accepts the completion on screen with a bare Tab.
--- @param detail table The key press { code, mods }.
--- @return boolean consumed True when Tab must not reach the application.
function M.handle_shortcut(detail)
	local offer = _offer
	if offer == nil or type(detail) ~= "table" or detail.code ~= EvdevCodes.KEY_TAB then return false end
	for _, held in pairs(type(detail.mods) == "table" and detail.mods or {}) do
		if held then return false end
	end
	if not offer_current(offer) then
		_offer = nil
		return false
	end
	M.withdraw()
	if _ports.blocks_text() then
		Logger.info(LOG, "Completion withdrawn: the field no longer admits text automation.")
		return false
	end
	if _ports.dry_run then
		Logger.info(LOG, "Completion not typed: dry-run mode.")
		return true
	end
	local destination = _ports.capture_text_owner()
	if not destination then
		Logger.info(LOG, "Completion withdrawn: the typing target is unavailable.")
		return false
	end
	local completion = offer.completion
	local erase, text = 0, completion.suffix
	if text == nil then erase, text = completion.erase, completion.output end
	local called, delivery = pcall(_ports.inject, erase, text, destination)
	if called and type(delivery) == "table" and delivery.ok == true then
		-- The field holds the accepted word: the buffer follows it as after an expansion.
		_ports.engine:apply_expansion({ backspace_count = erase, replacement = text })
		_ports.record_completion(offer.typed, completion.output, erase, completion.category)
		Logger.debug(LOG, "Completion accepted (%s): %d char(s) erased, %d typed.",
			completion.language, erase, codepoints(text))
		return true
	end
	_ports.engine:reset(false, nil, nil, "gone")
	Logger.error(LOG, "Completion not typed; the word buffer is reset: %s.",
		tostring(called and type(delivery) == "table" and delivery.error or delivery))
	return true
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _available, _excluded, _constants = nil, nil, nil, nil
	_engine, _loaded_key, _loaded, _pending, _offer, _sent = nil, nil, {}, nil, nil, nil
end

return M
