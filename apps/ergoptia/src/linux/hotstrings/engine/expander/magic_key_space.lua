--- hotstrings/engine/expander/magic_key_space.lua

--- ==============================================================================
--- MODULE: Magic Key Space (Linux)
--- DESCRIPTION:
--- Types the space that follows a hotstring the magic key expanded, and lets the
--- next key take it back (hotstrings.magic_key_space_enabled). The rule is the
--- shared one (hotstrings/engine/matcher/automatic_space.lua).
---
--- FEATURES & RATIONALE:
--- 1. The space is the match result's replayed terminator: the injector types it
---    after the text, the ledger counts it as the driver's own character, and
---    the AI context and the word buffer read it, without a second output path.
--- 2. What the next key may do to it lives in the daemon's Backspace undo record,
---    so every click, focus change, reset and key that ends the undo ends it too.
--- 3. The hook re-emits a key before the daemon sees its character, so Enter, which
---    submits the line, takes the space back while the hook still holds it.
--- 4. Off costs one read of a cached boolean per expansion of the magic key. The
---    characters are read from disk the first time a space is wanted.
--- ==============================================================================

local M = {}

local Rule = require("hotstrings.engine.matcher.automatic_space")
local Typography = require("hotstrings.engine.dynamic.typography.layer")
local TypographySettings = require("hotstrings.engine.dynamic.typography.typography_settings")
local WordReset = require("hotstrings.engine.word_reset")
local MagicKey = require("hotstrings.engine.magic_key")
local EvdevCodes = require("platform.input.evdev_codes")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
local Logger = require("core.logger.engine.shim")

local LOG = "hotstrings.magic_key_space"

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

local _rules = nil





-- =====================================
-- =====================================
-- ======= 1/ After an expansion =======
-- =====================================
-- =====================================

--- Reads one shared JSON file.
local function read_json(path)
	local text = require("core.fs.adapters.file_system").read(require("core.fs.engine.paths").shared(path))
	return assert(require("core.text.engine.json").decode(assert(text, path .. " is unreadable")), path .. " is not JSON")
end

--- The shared rule on its data, read once.
local function rules()
	_rules = _rules or Rule.open(read_json, "linux")
	return _rules
end

--- The space to type after a text the magic key expanded.
--- @param text string What the expansion types.
--- @param app_id string|nil The application in front.
--- @return string|nil space Nil when the setting is off, the text is left alone or no space is wanted there.
function M.after(text, app_id)
	if not WordReset.magic_key_space_enabled() or QuietTyping.is_on() or not rules():follows(text, app_id) then return nil end
	return rules().space
end

--- Gives a match result its space, before the daemon commits it.
--- @param result table The matcher's result.
--- @param ch string The character that fired it.
--- @param app_id string|nil The application in front.
--- @param readable boolean Whether the field is known not to be a password.
function M.extend(result, ch, app_id, readable)
	if not readable or not WordReset.magic_key_space_enabled() or ch ~= MagicKey.get() then return end
	-- What an action, a template or a pressed key leaves before the caret is
	-- unknown, and a magic key kept on screen was typed as a character.
	if result.action or result.template or result.has_key_tokens or result.replay_terminator ~= nil then return end
	local space = M.after(result.replacement, app_id)
	if space == nil then return end
	result.terminator, result.replay_terminator = space, space
	result.end_char, result.consume_terminator = true, false
	result.magic_key_space = true
end

--- Records that the driver's space is right before the caret.
--- @param undo table|nil The expansion's undo record, nil when none is kept.
--- @param destination table The field the expansion was typed in.
--- @return table undo
function M.note(undo, destination)
	undo = undo or { space_only = true }
	undo.magic_key_space, undo.destination = true, destination
	return undo
end





-- =================================
-- =================================
-- ======= 2/ The next key =========
-- =================================
-- =================================

--- Whether a key press is Enter with no modifier.
local function is_bare_enter(detail)
	if detail.code ~= EvdevCodes.KEY_ENTER then return false end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	return not (mods.ctrl or mods.alt or mods.altgr or mods.meta or mods.shift)
end

--- Counts code points.
local function codepoints(text)
	local count = 0
	for _ in text:gmatch(CODEPOINT) do count = count + 1 end
	return count
end

--- What typography makes of the character once the space is gone.
--- @param ch string
--- @param before string The buffer before the space.
--- @param engine table
--- @param app_id string|nil
--- @return string erase What precedes the space and goes with it.
--- @return string insert
local function typographic(ch, before, engine, app_id)
	local edit = Typography.typed(ch, {
		before = function() return before end,
		before_is_empty = before == "",
		start_known = engine:buffer_starts_at_word_boundary(),
		application = function() return app_id end,
	})
	if edit == nil then return "", ch end
	return edit.erase:sub(1, #edit.erase - #ch), edit.insert
end

--- The result of the character typed right after the space.
--- @param ch string The character, already in the engine's buffer and on screen.
--- @param engine table The hotstring engine.
--- @param app_id string|nil The application in front.
--- @return table|nil result An edit for the daemon to commit; nil when the space stays.
function M.typed(ch, engine, app_id)
	local space = rules().space
	local buffer, tail = engine:current_buffer(), space .. ch
	-- A pause or a final hotstring empties the buffer while the space stays.
	local before = buffer:sub(-#tail) == tail and buffer:sub(1, #buffer - #tail) or ""
	local effect = rules():next(ch, before, TypographySettings.current().language)
	if effect == Rule.KEEP then return nil end
	local erased, insert = ch, ""
	if effect == Rule.TAKE_BACK then
		local reached
		reached, insert = typographic(ch, before, engine, app_id)
		erased = reached .. tail
	end
	Logger.debug(LOG, "The space after the magic key: %s.", effect)
	return {
		trigger = erased, typed_trigger = erased, replacement = insert, backspace_count = codepoints(erased),
		end_char = false, consume_terminator = false, final_result = false, is_private = false,
		-- No hotstring use to record, and nothing for a Backspace to bring back.
		unrecorded = true, no_undo = true,
	}
end

--- Takes the space back for the end of the line: a bare Enter is still held by the
--- hook, so the space goes before the application reads the key and submits.
--- @param detail table The key press, as the hook's consumption callback has it.
--- @param undo table|false|nil The daemon's undo record.
--- @param engine table The hotstring engine.
--- @param erase function (destination) -> boolean: sends one Backspace there.
--- @return boolean taken True when the space is gone; the record is then void.
function M.before_enter(detail, undo, engine, erase)
	if not undo or not undo.magic_key_space or not is_bare_enter(detail) then return false end
	if not erase(undo.destination) then return false end
	engine:backspace()
	Logger.debug(LOG, "The space after the magic key goes with the end of the line.")
	return true
end

--- Follows a Backspace that removed the space: the expansion is what precedes
--- the caret again, and the next Backspace may undo it.
--- @param undo table The daemon's undo record.
--- @param now_ms number The Backspace's monotonic time.
--- @return table|nil undo What the next Backspace undoes, nil for nothing.
function M.backspaced(undo, now_ms)
	if undo.space_only then return nil end
	undo.magic_key_space, undo.replayed, undo.committed_ms = nil, nil, now_ms
	return undo
end

--- Forgets the characters read (tests).
function M._reset_for_tests()
	_rules = nil
end

return M
