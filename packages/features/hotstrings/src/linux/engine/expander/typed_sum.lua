--- hotstrings/engine/expander/typed_sum.lua

--- ==============================================================================
--- MODULE: Typed Sum (Linux)
--- DESCRIPTION:
--- The result of a sum when « = » ends it: « 12 + 30 = » becomes « 12 + 30 = 42 »,
--- « 12+30= » becomes « 12+30=42 ». hotstrings.typed_sums says whether a tooltip
--- offers it until Tab types it, or whether it writes itself. The rule is the
--- shared one (hotstrings/engine/matcher/typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. The text the rule reads is the daemon's word buffer, the only record of what
---    stands before the caret: a sum typed across a click, a pause or Enter is
---    not in it and gives nothing, which is the safe side.
--- 2. Written by itself, the result is an ordinary edit for the daemon to commit: it
---    erases the « = » and types it back with the result, through the same injector,
---    ledger, field admission and Backspace undo as every hotstring, so an immediate
---    Backspace leaves the sum as the user typed it.
--- 3. Offered, it takes the overlay and the Tab of the word completion
---    (local_offer.lua). A hotstring preview and an AI suggestion on screen outrank
---    it; the completion of a word never meets it, no word ending with « = ». The
---    same Backspace undo follows.
--- 4. Off costs one comparison per character: the setting is read only for « = ».
--- ==============================================================================

local M = {}

local Rule = require("hotstrings.engine.matcher.answers")
local WordReset = require("hotstrings.engine.word_reset")
local MagicKey = require("hotstrings.engine.magic_key")
local TypographySettings = require("hotstrings.engine.dynamic.typography.typography_settings")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
local LocalOffer = require("hotstrings.engine.expander.local_offer")
local Logger = require("core.logger.engine.shim")

local LOG = "hotstrings.typed_sum"

-- The sign that asks for the result.
local EQUALS = "="

-- What names the key that takes the offer.
local ACCEPT_LABEL_KEY = "ui_typing.key_tab"

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"






-- ==================================
-- ==================================
-- ======= 1/ After « = » ===========
-- ==================================
-- ==================================

--- Counts code points.
local function codepoints(text)
	local count = 0
	for _ in text:gmatch(CODEPOINT) do count = count + 1 end
	return count
end

--- Reads one shared JSON file, for the shared rule.
local function shared_json(path)
	local text = require("core.fs.adapters.file_system").read(require("core.fs.engine.paths").shared(path))
	return assert(require("core.text.engine.json").decode(assert(text, path .. " is unreadable")), path .. " is not JSON")
end

--- What to type after the « = » that just ended a sum.
--- @param ch string The character typed, already in the engine's buffer and on screen.
--- @param engine table The hotstring engine.
--- @param readable boolean Whether the field is known not to be a password.
--- @param mode string The choice that asks (answers.lua).
--- @return string|nil written, string|nil variant Nil when the setting says otherwise or nothing answers here.
local function written_after(ch, engine, readable, mode)
	if ch ~= EQUALS or not readable then return nil end
	-- A magic key « = » ends a trigger, and its undo would give back no « = ».
	if MagicKey.get() == EQUALS then return nil end
	-- Not where only the user's own hotstrings run (hotstrings.personal_only_apps).
	if QuietTyping.is_on() or require("hotstrings.engine.catalogue.language_settings").personal_only() then return nil end
	local written, chosen, variant = Rule.after(engine:current_buffer(), WordReset.answer_mode, TypographySettings.current().language,
		shared_json)
	if chosen ~= mode then return nil end
	return written, variant
end

--- The edit that types « = » again with the result after it.
local function edit_of(written, engine)
	return {
		trigger = EQUALS, typed_trigger = EQUALS, replacement = EQUALS .. written, backspace_count = 1,
		end_char = false, consume_terminator = false, final_result = false,
		-- A sum read out of a private expansion is derived from it.
		is_private = engine:derives_from_private(1),
		-- No hotstring use to record.
		unrecorded = true,
	}
end

--- The edit that writes the result of the sum « = » just ended, where it writes itself.
--- @param ch string As written_after.
--- @param engine table The hotstring engine.
--- @param readable boolean Whether the field is known not to be a password.
--- @return table|nil result An edit for the daemon to commit; nil when no sum ends here.
function M.result(ch, engine, readable)
	local written = written_after(ch, engine, readable, Rule.MODE.WRITE)
	if written == nil then return nil end
	-- The numbers are typed text: only the result's length reaches the log.
	Logger.debug(LOG, "A typed sum: its result follows « = » (%d char(s)).", codepoints(written))
	return edit_of(written, engine)
end





-- ===========================
-- ===========================
-- ======= 2/ On Offer =======
-- ===========================
-- ===========================

local _ports = nil
local _offers = nil

-- What the daemon gives the offer, beside its tables.
local PORTS = { "translate", "preview_showing", "undo", "blocks_text", "capture_text_owner", "inject" }

--- Gives the offer the daemon's ports.
--- @param ports table What LocalOffer.new reads, and { translate = function(key) -> text,
---   preview_showing = function() -> whether a hotstring preview is on screen,
---   undo = function(edit, destination, buffer, boundary) keeps the Backspace undo of the edit }.
function M.start(ports)
	if _ports ~= nil then error("the offer of a typed sum is already initialized", 2) end
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then error("the offer of a typed sum needs the " .. name .. " port", 2) end
	end
	_ports, _offers = ports, LocalOffer.new(ports, LOG, "Result of a sum")
end

--- Removes the result on offer, if it is still on screen.
function M.withdraw()
	if _offers then _offers.withdraw() end
end

--- Why the result cannot be offered now, or nil.
local function offer_refusal()
	if _ports.overlay == nil then return "no_overlay" end
	if _ports.preview_showing() then return "preview_shown" end
	return _offers.ai_offers() and "ai_offer" or nil
end

--- Offers the result of the sum « = » just ended.
--- @param ch string As written_after.
--- @param readable boolean Whether the field is known not to be a password.
--- @return boolean shown, string|nil reason
function M.offer(ch, readable)
	if _ports == nil then return false, "not_started" end
	local written, variant = written_after(ch, _ports.engine, readable, Rule.MODE.OFFER)
	if written == nil then return false, "no_sum" end
	local refusal = offer_refusal()
	if refusal then return false, refusal end
	local edit = edit_of(written, _ports.engine)
	-- The space the sum is written with is typed, not shown.
	local result = Rule.shown(written, variant)
	return _offers.show({ output = result, chunks = { { type = "insert", text = result } }, label = _ports.translate(ACCEPT_LABEL_KEY),
		erase = 0, text = written,
		before = function()
			return { buffer = _ports.engine:current_buffer(), boundary = _ports.engine:buffer_starts_at_word_boundary() }
		end,
		landed = function(destination, before)
			Logger.debug(LOG, "The result of a sum was taken (%d char(s)).", codepoints(written))
			_ports.undo(edit, destination, before.buffer, before.boundary)
		end })
end

--- Types the result on offer with a bare Tab.
--- @param detail table The key press { code, mods }.
--- @return boolean consumed True when Tab must not reach the application.
function M.handle_shortcut(detail)
	return _offers ~= nil and _offers.take(detail)
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _offers = nil, nil
end

return M
