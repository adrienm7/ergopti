--- dictionary/engine/dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux)
--- DESCRIPTION:
--- The Linux owner of the offline autocorrection and word completion of
--- {ergoptia.docs}/design/dictionary-autocorrect.md. The decisions are the
--- word engine's, shared with the phones (common/dictionary/engine/word_owner.lua);
--- this module owns when it is asked and what its answers become in the daemon: a correction is
--- an autocorrection hotstring result the daemon commits like any other, a
--- completion is a local suggestion in the prediction overlay that Tab accepts.
---
--- FEATURES & RATIONALE:
--- 1. On only while a mistake or a completion needs it, and never during the boot:
---    the daemon initializes this owner after « ready », and the words of each
---    language load on later loop turns. Until those of every language written are
---    here, every question answers « not loaded » and nothing is corrected: a word
---    of a language without its words must never be taken for a mistake.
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
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.shim")
local Choices = require("dictionary.engine.choices")
local Written = require("dictionary.engine.written")
local GameKeys = require("layouts.engine.emulation.game_keys")
local EvdevCodes = require("platform.input.evdev_codes")
local HotstringResult = require("dictionary.engine.hotstring_result")
local LastWord = require("dictionary.engine.last_word")
local Learned = require("dictionary.engine.learned_owner")
local TypedWord = require("dictionary.engine.typed_word")

local LOG = "dictionary.layer"

local codepoints = TypedWord.count

local _ports = nil
local _excluded = nil
local _constants = nil
-- Whether something needs the words, so that they follow the languages written.
local _on = false
-- The completion on screen: { candidates, completion }.
local _offer = nil




-- ===================================
-- ===================================
-- ======= 1/ Lifecycle ==============
-- ===================================
-- ===================================

-- What each port the layer cannot do without is.
local PORT_KINDS = {
	typed_language_lists = "function", translate = "function", capture_text_owner = "function",
	blocks_text = "function", inject = "function", caret_steps = "function", decode_toml = "function",
	record_completion = "function", dictionary = "table", settings = "table", engine = "table", words = "table",
}

--- Initializes the layer. apply_settings() has the words follow the
--- languages written when something needs them.
--- @param ports table {
---   data_dir = "<common>/dictionary/data", dictionary = common/dictionary/engine (the data of the layer),
---   decode_toml = function(text) -> table, settings = dictionary/engine/dictionary_settings,
---   typed_language_lists = function() -> every typed list (global and per application),
---   overlay = core/ui/ui/tooltip/llm or nil, prediction = the AI prediction engine or nil,
---   translate = function(key) -> text, capture_text_owner = function() -> destination|nil,
---   blocks_text = function() -> boolean, inject = function(erase, text, destination) -> delivery,
---   caret_steps = function(text) -> how many Backspaces erase it,
---   record_completion = function(typed, output, erase, category) ledgers an accepted completion or a correction
---   made before Enter or Tab,
---   engine = the hotstring engine, dry_run = boolean,
---   words = common/dictionary/engine/word_owner (the word engine shared with the phones) }
function M.init(ports)
	if _ports ~= nil then error("the dictionary layer is already initialized", 2) end
	if type(ports) ~= "table" then error("the dictionary layer needs its ports", 2) end
	for name, kind in pairs(PORT_KINDS) do
		if type(ports[name]) ~= kind then error("the dictionary layer needs the " .. name .. " port", 2) end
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

--- Follows the settings: the words follow the languages written while something
--- needs them, and are let go when nothing does.
--- @param reason string What asked, for the log.
--- @return string state "off", "ready" or "waiting" for words.
function M.apply_settings(reason)
	if _ports == nil then error("the dictionary layer is not initialized", 2) end
	local settings = _ports.settings.current()
	Learned.set_times(settings.learn_times)
	if not Choices.needs_words(settings) then
		release(reason)
		return "off"
	end
	if not _on then
		_on = true
		Logger.info(LOG, "Dictionary layer on (%s).", reason)
	end
	_ports.words.configure(Choices.engine_choices(settings))
	_ports.words.follow(settings.languages, _ports.typed_language_lists(), settings.next_word)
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

--- The letters typed since the last end character (typed_word.lua).
M.word_before = TypedWord.before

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

--- Why the layer never reads the word an end character just finished, or nil.
local function reading_refusal(settings, ctx)
	if require("hotstrings.engine.matcher.quiet_typing").is_on() then return "quiet_typing" end
	if ctx.preview_showing then return "preview_shown" end
	if ctx.blocked then return "protected_field" end
	return app_refusal(settings, ctx.app_id)
end

--- A word left as typed teaches (choices.lua teach()), where learning is allowed.
local function teach(settings, field, before, word, ended_by)
	if field.learnable then Choices.teach(settings, _ports.words, before, word, ended_by) end
end

-- What a word becomes, and the correction of the last word before a key that leaves the line.
local last_word = LastWord.new({ ports = function() return _ports end, ledger = function() return _constants.ledger end,
	is_ready = M.is_ready, refusal = reading_refusal, teach = teach, undone = function(dictionary) M.undone(dictionary) end })

--- The autocorrection of the word an end character just finished, as a
--- hotstring match result the daemon commits like a catalogue one; a word left as typed is learned.
--- @param ctx table { buffer, at_boundary, terminator, app_id, is_terminator, preview_showing, blocked,
---   learnable = whether the word may be learned: an ordinary field, no private window }
--- @return table|nil result, string|nil reason
function M.correction(ctx)
	if not M.is_ready() then return nil, "not_loaded" end
	local settings = _ports.settings.current()
	local reason = reading_refusal(settings, ctx)
	if reason then return nil, reason end
	local before = ctx.buffer:sub(1, #ctx.buffer - #ctx.terminator)
	local word, unread = M.word_before(Written.judged(before), ctx.at_boundary, ctx.is_terminator, false)
	if not word then return nil, unread end
	local refusal = Choices.correction_refusal(settings, ctx.terminator)
	-- Enter and Tab already reached the application: what they end was corrected before (before_key).
	if Choices.SENDING[ctx.terminator] then refusal = refusal or "not_a_word_end" end
	local made
	if not refusal then made, refusal = last_word:correction_of(settings, before, word, ctx.terminator) end
	if made then
		Logger.debug(LOG, "Correction (%s): %d char(s) replaced.", made.kind, made.erase)
		return HotstringResult.of(ctx, made.word, made.text, made.erase, made.category, made.section,
			{ kind = made.kind, word = made.word, learnable = ctx.learnable })
	end
	teach(settings, ctx, before, word, ctx.terminator)
	return nil, refusal
end

--- A correction taken back by Backspace: the word typed is one of the user's own from now on.
function M.undone(dictionary)
	if type(dictionary) ~= "table" or type(dictionary.word) ~= "string" then return end
	if dictionary.learnable then Learned.keep(Written.judged(dictionary.word)) end
	if M.is_ready() then _ports.words.keep(dictionary.word) end
end

--- Corrects the word before the cursor as a key that leaves the line is about to reach the application.
--- @param detail table The key press { code, mods }.
--- @param read_field function What the daemon knows of the field (last_word.lua), asked only at such a key.
--- @return boolean corrected
function M.before_key(detail, read_field)
	return type(detail) == "table" and last_word:before_key(detail, read_field)
end

--- A Backspace that reached the application: right after Enter, it gives back the word it corrected.
--- @param ctx table { enabled = whether a Backspace undoes at all, window_ms = for how long }
--- @return boolean restored True when the word buffer already follows it.
function M.take_back(ctx)
	return last_word:take_back(ctx)
end

--- A letter is about to leave the word buffer, erased by the user: one erased twice and typed again is meant.
function M.erased()
	if M.is_ready() then _ports.words.erased(_ports.engine:current_buffer()) end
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
	if ctx.is_terminator and ctx.buffer:sub(-1) ~= " " then return "word_end" end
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
	local offer = Choices.offer(_ports.words, settings, word, ctx.buffer, _constants)
	return offer, offer == nil and "no_completion" or nil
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
	_ports.words.typed()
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
		Logger.debug(LOG, "Completion accepted: %d char(s) erased, %d typed.", erase, codepoints(text))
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
	last_word:forget()
end

return M
