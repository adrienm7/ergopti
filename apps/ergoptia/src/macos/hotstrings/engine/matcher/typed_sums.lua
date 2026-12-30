--- hotstrings/engine/matcher/typed_sums.lua

--- ==============================================================================
--- MODULE: Typed Sums (macOS)
--- DESCRIPTION:
--- Types the result of a sum right after the « = » that ends it
--- (hotstrings.typed_sums_enabled): « 12 + 30 = » reads « 12 + 30 = 42 », and
--- « 12+30= » reads « 12+30=42 ». The rule is the shared one
--- (hotstrings/engine/matcher/typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. The « = » is held back by the event tap and typed again with the result,
---    in one tagged transaction of the expander's output path, so no key lands
---    between them and the ledger counts both as the driver's own characters.
--- 2. The text read is the keymap's rolling buffer, the line as the keymap typed
---    it: after a click, a focus change or an idle reset it is empty, and nothing
---    is written for a sum the keymap did not see.
--- 3. The Backspace undo takes the result back and leaves the « = », as for an
---    expansion whose trigger is « = ».
--- 4. Off costs one boolean per character; on, one byte comparison for every
---    character but « = ».
--- ==============================================================================

local M = {}

local Rule = require("hotstrings.engine.matcher.typed_sum")
local LlmContext = require("ai.engine.api.context")
local Logger = require("core.logger.engine.logger")
local km_utils = require("hotstrings.engine.expander.utils")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
local text_utils = require("core.text.engine.utils")

local LOG = "keymap.typed_sums"

-- What ends a sum.
local EQUALS = "="






-- =========================
-- =========================
-- ======= 1/ Rule =========
-- =========================
-- =========================

--- Reads one shared JSON file, for the shared rule.
local function shared_json(path)
	local text = require("core.fs.adapters.file_system").read(require("core.fs.engine.paths").shared(path))
	return assert(require("core.text.engine.json").decode(assert(text, path .. " is unreadable")), path .. " is not JSON")
end

--- What to type right after the « = » the buffer ends with.
--- @param state table The keymap's core state.
--- @param chars string The character typed, the end of the buffer.
--- @return string|nil written Nil when the setting is off, the text is left alone or no sum ends there.
function M.written(state, chars)
	if state.typed_sums_enabled ~= true or chars ~= EQUALS or QuietTyping.is_on() then return nil end
	return Rule.written(state.buffer, Rule.decimal_comma(require("hotstrings.engine.dynamic.typography.typography_settings").current().language, shared_json))
end





-- ===========================
-- ===========================
-- ======= 2/ Output =========
-- ===========================
-- ===========================

--- Types the « = » held back and the result after it.
--- @param state table The keymap's core state; its buffer ends with `chars`.
--- @param ports table { replace = the expander's perform_text_replacement,
---   remember_undo = its Backspace record }.
--- @param chars string The character typed, not on screen yet.
--- @return boolean consumed Whether the key is consumed, the result sent.
function M.typed(state, ports, chars)
	local written = M.written(state, chars)
	if written == nil then return false end
	local buffer_before = state.buffer:sub(1, #state.buffer - #chars)
	local boundary_before = state.start_is_word_boundary
	local insert = chars .. written
	local typed = text_utils.utf8_len(chars)
	local applied = ports.replace(0,
		function() return km_utils.emit_text(insert) end,
		function()
			state.buffer = buffer_before .. insert
			if state.llm_context_text ~= nil then LlmContext.replace_tail(state, typed, insert) end
		end,
		false, false, "hotstring", "typed_sum", false)
	if applied ~= true then
		Logger.warn(LOG, "The result of the sum could not be typed; the key goes through.")
		return false
	end
	ports.remember_undo(true, chars, insert, nil, false, true, buffer_before, boundary_before)
	-- The length only: the sum may be a figure the user would not want logged.
	Logger.debug(LOG, "Typed the result of a sum (%d character(s)).", text_utils.utf8_len(written))
	return true
end

--- Gives the keymap its setting.
--- @param keymap table The keymap module.
--- @param state table Its core state.
--- @param default boolean The manifest default, applied at once.
function M.install(keymap, state, default)
	--- Whether hotstrings.typed_sums_enabled is on.
	function keymap.is_typed_sums_enabled() return state.typed_sums_enabled == true end

	--- Sets hotstrings.typed_sums_enabled; false for a value that is no boolean.
	function keymap.set_typed_sums_enabled(enabled)
		if type(enabled) ~= "boolean" then
			Logger.error(LOG, "Typed sums refused: '%s' is not a boolean.", tostring(enabled))
			return false
		end
		state.typed_sums_enabled = enabled
		Logger.debug(LOG, "Result written after a typed sum: %s.", tostring(enabled))
		return true
	end
	keymap.set_typed_sums_enabled(default)
end

return M
