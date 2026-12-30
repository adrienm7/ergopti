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
--- 5. The word engine shared with the phones (word_owner.lua) answers once the words
---    of every language written are here, the shipped dictionaries until then.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local GameKeys = require("layouts.engine.emulation.game_keys")
local EvdevCodes = require("platform.input.evdev_codes")
local LEAF = require("settings.engine.keys").LEAF
local Learned = require("dictionary.engine.learned_owner")
local LearnedTyping = require("dictionary.engine.learned_typing")
local TypedWord = require("dictionary.engine.typed_word")

local LOG = "dictionary.layer"

-- End characters that never finish a word to correct, as on Windows: an
-- apostrophe joins an elision to the next word (« jusqu' », « aujourd'hui »),
-- and Enter or Tab submit or move instead of ending prose.
local NOT_WORD_ENDS = { ["'"] = true, ["’"] = true, ["\n"] = true, ["\r"] = true, ["\t"] = true }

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
---   record_completion = function(typed, output, erase, category) ledgers an accepted completion,
---   engine = the hotstring engine, dry_run = boolean,
---   words = _shared/dictionary/engine/word_owner (the word engine shared with the phones) }
function M.init(ports)
	if _ports ~= nil then error("the dictionary layer is already initialized", 2) end
	if type(ports) ~= "table" then error("the dictionary layer needs its ports", 2) end
	for _, name in ipairs({ LEAF.TYPED_LANGUAGES, "typed_language_lists", "defer", "translate",
		"capture_text_owner", "blocks_text", "inject", "decode_toml", "record_completion" }) do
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

--- Follows the settings: schedules a load when a switch is on and the loaded
--- languages differ, releases the dictionaries when both switches are off.
--- @param reason string What asked, for the log.
--- @return string state "off", "ready" or "pending".
function M.apply_settings(reason)
	if _ports == nil then error("the dictionary layer is not initialized", 2) end
	local settings = _ports.settings.current()
	if not (settings.autocorrect or settings.completion) then
		release(reason)
		return "off"
	end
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

M.word_before = TypedWord.before
local codepoints = TypedWord.length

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

--- Whether the words typed are learned: while a feature of the layer that uses them is on, as on the phone.
local function learning(settings)
	return settings.learn and (settings.autocorrect or settings.completion)
end

--- Why the layer leaves the word an end character just finished, whatever the switches, or nil.
local function word_refusal(settings, ctx)
	if require("hotstrings.engine.matcher.quiet_typing").is_on() then return "quiet_typing" end
	if ctx.preview_showing then return "preview_shown" end
	if ctx.blocked then return "protected_field" end
	if NOT_WORD_ENDS[ctx.terminator] then return "not_a_word_end" end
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
--- leaves is learned, unless `hotstrings.dictionary.learn` is off.
local function words_correction(settings, ctx)
	local before = ctx.buffer:sub(1, #ctx.buffer - #ctx.terminator)
	local made = settings.autocorrect and _ports.words.correct(before, _constants.words.strength) or nil
	if not made then
		if learning(settings) and ctx.learnable then _ports.words.learn(before) end
		return nil, settings.autocorrect and "no_correction" or "off"
	end
	Logger.debug(LOG, "Correction (%s, words in context): %d char(s) replaced.", made.kind, made.erase)
	return correction_result(ctx, made.word, made.text, made.erase, _constants.ledger.category,
		_constants.ledger.correction_section, { kind = made.kind, word = made.word })
end

--- The correction of a word, or nil and why it stays: the user's own words always do.
local function correction_of(word, settings, ctx)
	if Learned.owns(word) then return nil, "learned" end
	if words_ready() then return words_correction(settings, ctx) end
	if not settings.autocorrect then return nil, "off" end
	if _engine == nil or not loaded_for(settings) then return nil, "not_loaded" end
	local correction, refusal = _engine:correct(word, active_for(settings, ctx.app_id))
	if not correction then return nil, refusal end
	Logger.debug(LOG, "Correction (%s, %s): %d char(s) replaced.", correction.kind, correction.language, correction.erase)
	return correction_result(ctx, word, correction.output, correction.erase, correction.category, correction.section,
		{ kind = correction.kind, language = correction.language, word = word })
end

--- The autocorrection of the word an end character just finished, as a
--- hotstring match result the daemon commits like a catalogue one.
--- @param ctx table { buffer, at_boundary, terminator, app_id, is_terminator, preview_showing, blocked,
---   learnable = whether the word may be learned: an ordinary field, no private window }
--- @return table|nil result, string|nil reason
function M.correction(ctx)
	if not M.is_ready() then return nil, "not_loaded" end
	local settings = _ports.settings.current()
	if not (settings.autocorrect or learning(settings)) then return nil, "off" end
	local word, reason = nil, word_refusal(settings, ctx)
	if not reason then word, reason = M.word_before(ctx.buffer, ctx.at_boundary, ctx.is_terminator, true) end
	local result = nil
	if word then result, reason = correction_of(word, settings, ctx) end
	if result then
		result.dictionary.learnable = ctx.learnable
		return result
	end
	-- A word nothing corrects teaches; one the dictionaries did not judge yet does not.
	if word and reason ~= "not_loaded" and learning(settings) and ctx.learnable then
		LearnedTyping.left(ctx.buffer, word, ctx.terminator)
	end
	return nil, settings.autocorrect and reason or "off"
end

--- A correction taken back by Backspace: the word typed is one of the user's own from now on.
function M.undone(dictionary)
	if type(dictionary) ~= "table" or type(dictionary.word) ~= "string" then return end
	if dictionary.learnable then Learned.keep(dictionary.word) end
	if words_ready() then _ports.words.keep(dictionary.word) end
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
	if not settings.completion then return "off" end
	if ctx.expanded then return "expanded" end
	if ctx.is_terminator then return "word_end" end
	if ctx.preview_showing then return "preview_shown" end
	if ctx.blocked then return "protected_field" end
	if not _ports.overlay then return "no_overlay" end
	if _ports.prediction and _ports.prediction.has_suggestions() then return "ai_offer" end
	return app_refusal(settings, ctx.app_id)
end

--- The best word of the word engine shared with the phones for the word being typed, as a completion.
local function words_completion(word, ctx)
	local best = _ports.words.best_ending(word, ctx.buffer, _constants.words.strength)
	if best == nil then return nil, "no_completion" end
	return LearnedTyping.completion(word, best, _constants.ledger)
end

--- The completion of the word being typed, or nil and why.
local function completion_of(word, settings, ctx)
	local own = LearnedTyping.ending(word, _constants)
	if own then return own end
	if words_ready() then return words_completion(word, ctx) end
	if _engine == nil or not loaded_for(settings) then return nil, "not_loaded" end
	return _engine:complete(word, active_for(settings, ctx.app_id))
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
		local word
		word, reason = M.word_before(ctx.buffer, ctx.at_boundary, ctx.is_terminator_char, false)
		if word then completion, reason = completion_of(word, settings, ctx) end
		if completion then
			local chunks = completion.suffix
				and { { type = "equal", text = word }, { type = "insert", text = completion.suffix } }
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
			_offer = { candidates = candidates, completion = completion, typed = word }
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
	_engine, _loaded_key, _loaded, _pending, _offer = nil, nil, {}, nil, nil
end

return M
