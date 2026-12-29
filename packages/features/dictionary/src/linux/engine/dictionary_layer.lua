--- dictionary/engine/dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux)
--- DESCRIPTION:
--- The Linux owner of the offline autocorrection and word completion of
--- {ergoptia.docs}/design/dictionary-autocorrect.md. The decisions are the shared
--- word engine's, shared with the phones (_shared/dictionary/engine/word_owner.lua);
--- this module owns when it is asked and what its answers become in the daemon: a correction is
--- an autocorrection hotstring result the daemon commits like any other, a
--- completion is a local suggestion in the prediction overlay that Tab accepts.
---
--- FEATURES & RATIONALE:
--- 1. On only while a switch is, and never during the boot: the daemon
---    initializes this owner after « ready », and the words of each language
---    load on later loop turns. Until those of every language written are here,
---    every question answers « not loaded » and nothing is corrected: a word of
---    a language without its words must never be taken for a mistake.
--- 2. Lowest priority: asked only when no hotstring fired on the key and no
---    hotstring preview was on screen; an AI suggestion on screen outranks a
---    completion. Never in a protected field, a shipped excluded application
---    (terminals, code editors) or an application of `disabled_apps`.
--- 3. Only a word whose start the daemon saw: the letters back to the previous
---    end character, or to the start of a buffer that began at a word start.
--- 4. Typed text is never logged: decisions are logged by their reason.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.shim")
local GameKeys = require("layouts.engine.emulation.game_keys")
local EvdevCodes = require("platform.input.evdev_codes")

local LOG = "dictionary.layer"

-- End characters that never finish a word to correct, as on Windows: an
-- apostrophe joins an elision to the next word (« jusqu' », « aujourd'hui »),
-- and Enter or Tab submit or move instead of ending prose.
local NOT_WORD_ENDS = { ["'"] = true, ["’"] = true, ["\n"] = true, ["\r"] = true, ["\t"] = true }

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

local _ports = nil
local _excluded = nil
local _constants = nil
-- Whether a switch is on, so that the word engine follows the languages written.
local _on = false
-- The completion on screen: { candidates, completion }.
local _offer = nil




-- ===================================
-- ===================================
-- ======= 1/ Lifecycle ==============
-- ===================================
-- ===================================

--- Initializes the layer. apply_settings() has the words follow the
--- languages written when a switch is on.
--- @param ports table {
---   data_dir = "<_shared>/dictionary/data", dictionary = _shared/dictionary/engine (the data of the layer),
---   decode_toml = function(text) -> table, settings = dictionary/engine/dictionary_settings,
---   typed_language_lists = function() -> every typed list (global and per application),
---   overlay = core/ui/ui/tooltip/llm or nil, prediction = the AI prediction engine or nil,
---   translate = function(key) -> text, capture_text_owner = function() -> destination|nil,
---   blocks_text = function() -> boolean, inject = function(erase, text, destination) -> delivery,
---   record_completion = function(typed, output, erase, category) ledgers an accepted completion,
---   engine = the hotstring engine, dry_run = boolean,
---   words = _shared/dictionary/engine/word_owner (the word engine shared with the phones) }
function M.init(ports)
	if _ports ~= nil then error("the dictionary layer is already initialized", 2) end
	if type(ports) ~= "table" then error("the dictionary layer needs its ports", 2) end
	for _, name in ipairs({ "typed_language_lists", "translate", "capture_text_owner", "blocks_text", "inject",
		"decode_toml", "record_completion" }) do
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
	_excluded = ports.dictionary.excluded_app_matcher(ports.data_dir, "linux", FileSystem.read)
	_ports = ports
	Logger.success(LOG, "Dictionary layer initialised (overlay %s).",
		ports.overlay and "available" or "unavailable — no completion shown")
	return true
end

--- Whether init() ran.
--- @return boolean
function M.is_initialised()
	return _ports ~= nil
end

--- Whether the words of every language written are here, so that the layer answers.
--- @return boolean
function M.is_ready()
	return _ports ~= nil and _ports.words.is_ready()
end

--- Removes the completion on screen, if it is still this layer's.
function M.withdraw()
	local offer = _offer
	_offer = nil
	if offer and _ports and _ports.overlay and _ports.overlay.shows(offer.candidates) then
		_ports.overlay.hide()
	end
end

--- Lets the words go.
local function release(reason)
	_ports.words.release()
	if not _on then return end
	M.withdraw()
	_on = false
	Logger.info(LOG, "Dictionary layer released (%s): autocorrection and completion are off.", reason)
end

--- Follows the settings: the words follow the languages written while a switch
--- is on, and are let go when both are off.
--- @param reason string What asked, for the log.
--- @return string state "off", "ready" or "waiting" for words.
function M.apply_settings(reason)
	if _ports == nil then error("the dictionary layer is not initialized", 2) end
	local settings = _ports.settings.current()
	if not (settings.autocorrect or settings.completion) then
		release(reason)
		return "off"
	end
	if not _on then
		_on = true
		Logger.info(LOG, "Dictionary layer on (%s).", reason)
	end
	_ports.words.follow(settings.languages, _ports.typed_language_lists())
	return M.is_ready() and "ready" or "waiting"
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




-- ===================================
-- ===================================
-- ======= 3/ Correction =============
-- ===================================
-- ===================================

--- Why the layer neither corrects nor learns the word an end character just finished, or nil.
local function correction_refusal(settings, ctx)
	if not (settings.autocorrect or settings.learn) then return "off" end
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

--- What the word engine answers for the text before the end character: its correction, else the word is learned,
--- unless `hotstrings.dictionary.learn` is off.
local function words_correction(settings, ctx)
	local cps = {}
	for cp in ctx.buffer:gmatch(CODEPOINT) do cps[#cps + 1] = cp end
	local before = table.concat(cps, "", 1, #cps - codepoints(ctx.terminator))
	local made = settings.autocorrect and _ports.words.correct(before, _constants.words.strength) or nil
	if not made then
		if settings.learn then _ports.words.learn(before) end
		return nil, settings.autocorrect and "no_correction" or "off"
	end
	Logger.debug(LOG, "Correction (%s): %d char(s) replaced.", made.kind, made.erase)
	return correction_result(ctx, made.word, made.text, made.erase, _constants.ledger.category,
		_constants.ledger.correction_section, { kind = made.kind, word = made.word })
end

--- The autocorrection of the word an end character just finished, as a
--- hotstring match result the daemon commits like a catalogue one.
--- @param ctx table { buffer, at_boundary, terminator, app_id, is_terminator, preview_showing, blocked }
--- @return table|nil result, string|nil reason
function M.correction(ctx)
	if not M.is_ready() then return nil, "not_loaded" end
	local settings = _ports.settings.current()
	local reason = correction_refusal(settings, ctx)
	if reason then return nil, reason end
	local word, unread = M.word_before(ctx.buffer, ctx.at_boundary, ctx.is_terminator, true)
	if not word then return nil, unread end
	return words_correction(settings, ctx)
end

--- A correction of the word engine taken back by Backspace: the word typed is a word from now on.
function M.undone(dictionary)
	if type(dictionary) == "table" and type(dictionary.word) == "string" and M.is_ready() then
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
	if not settings.completion then return "off" end
	if ctx.expanded then return "expanded" end
	if ctx.is_terminator then return "word_end" end
	if ctx.preview_showing then return "preview_shown" end
	if ctx.blocked then return "protected_field" end
	if not _ports.overlay then return "no_overlay" end
	if _ports.prediction and _ports.prediction.has_suggestions() then return "ai_offer" end
	return app_refusal(settings, ctx.app_id)
end

--- The best word for the one being typed, as a completion.
local function completion_of(word, ctx)
	local best = _ports.words.best_ending(word, ctx.buffer, _constants.words.strength)
	if best == nil then return nil, "no_completion" end
	local ledger = _constants.ledger
	return { output = best, erase = codepoints(word),
		suffix = best:sub(1, #word) == word and best:sub(#word + 1) or nil,
		category = ledger.category, section = ledger.completion_section, accept_label_key = ledger.accept_label_key }
end

--- Offers the completion of the word being typed after a text key, or
--- withdraws the previous one.
--- @param ctx table { expanded, is_terminator, buffer, at_boundary, app_id, is_terminator_char,
---   preview_showing, blocked }
--- @return boolean shown, string|nil reason
function M.on_key(ctx)
	if not M.is_ready() then
		-- A language just added has no words yet: what was offered without it goes.
		M.withdraw()
		return false, "not_loaded"
	end
	local reason = completion_refusal(_ports.settings.current(), ctx)
	local completion
	if not reason then
		local word
		word, reason = M.word_before(ctx.buffer, ctx.at_boundary, ctx.is_terminator_char, false)
		if word then completion, reason = completion_of(word, ctx) end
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
		Logger.debug(LOG, "Completion accepted: %d char(s) erased, %d typed.",
			erase, codepoints(text))
		return true
	end
	_ports.engine:reset(false, nil, nil, "gone")
	Logger.error(LOG, "Completion not typed; the word buffer is reset: %s.",
		tostring(called and type(delivery) == "table" and delivery.error or delivery))
	return true
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _excluded, _constants, _on, _offer = nil, nil, nil, false, nil
ending, _offer = nil, nil, {}, nil, nil
end

return M
