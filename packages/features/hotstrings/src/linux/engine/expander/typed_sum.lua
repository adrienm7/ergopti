--- hotstrings/engine/expander/typed_sum.lua

--- ==============================================================================
--- MODULE: Typed Sum (Linux)
--- DESCRIPTION:
--- Writes the result of a sum when « = » ends it (hotstrings.typed_sums_enabled):
--- « 12 + 30 = » becomes « 12 + 30 = 42 », « 12+30= » becomes « 12+30=42 ». The
--- rule is the shared one (hotstrings/engine/matcher/typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. The text the rule reads is the daemon's word buffer, the only record of what
---    stands before the caret: a sum typed across a click, a pause or Enter is
---    not in it and gives nothing, which is the safe side.
--- 2. The result is an ordinary edit for the daemon to commit: it erases the « = »
---    and types it back with the result, through the same injector, ledger, field
---    admission and Backspace undo as every hotstring, so an immediate Backspace
---    leaves the sum as the user typed it.
--- 3. Off costs one comparison per character: the setting is read only for « = ».
--- ==============================================================================

local M = {}

local Rule = require("hotstrings.engine.matcher.typed_sum")
local WordReset = require("hotstrings.engine.word_reset")
local MagicKey = require("hotstrings.engine.magic_key")
local TypographySettings = require("hotstrings.engine.dynamic.typography.typography_settings")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
local Logger = require("core.logger.engine.shim")

local LOG = "hotstrings.typed_sum"

-- The sign that asks for the result.
local EQUALS = "="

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

--- The edit that writes the result of the sum « = » just ended.
--- @param ch string The character typed, already in the engine's buffer and on screen.
--- @param engine table The hotstring engine.
--- @param readable boolean Whether the field is known not to be a password.
--- @return table|nil result An edit for the daemon to commit; nil when no sum ends here.
function M.result(ch, engine, readable)
	if ch ~= EQUALS or not readable or not WordReset.typed_sums_enabled() then return nil end
	-- A magic key « = » ends a trigger, and its undo would give back no « = ».
	if MagicKey.get() == EQUALS then return nil end
	-- Not where only the user's own hotstrings run (hotstrings.personal_only_apps).
	if QuietTyping.is_on() or require("hotstrings.engine.catalogue.language_settings").personal_only() then return nil end
	local written = Rule.written(engine:current_buffer(), Rule.decimal_comma(TypographySettings.current().language, shared_json))
	if written == nil then return nil end
	-- The numbers are typed text: only the result's length reaches the log.
	Logger.debug(LOG, "A typed sum: its result follows « = » (%d char(s)).", codepoints(written))
	return {
		trigger = EQUALS, typed_trigger = EQUALS, replacement = EQUALS .. written, backspace_count = 1,
		end_char = false, consume_terminator = false, final_result = false,
		-- A sum read out of a private expansion is derived from it.
		is_private = engine:derives_from_private(1),
		-- No hotstring use to record.
		unrecorded = true,
	}
end

return M
