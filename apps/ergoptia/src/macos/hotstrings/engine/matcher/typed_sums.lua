--- hotstrings/engine/matcher/typed_sums.lua

--- ==============================================================================
--- MODULE: Typed Sums (macOS)
--- DESCRIPTION:
--- The result of a sum right after the « = » that ends it: « 12 + 30 = » reads
--- « 12 + 30 = 42 », and « 12+30= » reads « 12+30=42 ». hotstrings.typed_sums says
--- whether a tooltip offers it until Tab types it, or whether it writes itself.
--- The rule is the shared one (hotstrings/engine/matcher/answers/typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. Where the result writes itself, the « = » is held back by the event tap and
---    typed again with the result, in one tagged transaction of the expander's
---    output path, so no key lands between them and the ledger counts both as the
---    driver's own characters.
--- 2. The text read is the keymap's rolling buffer, the line as the keymap typed
---    it: after a click, a focus change or an idle reset it is empty, and nothing
---    is written for a sum the keymap did not see.
--- 3. The Backspace undo takes the result back and leaves the « = », as for an
---    expansion whose trigger is « = ».
--- 4. Where it is offered, the « = » goes through and the result is kept for the
---    preview refresh of the same key, which shows it as the driver's own
---    suggestion (ai/engine/bridge.lua), after the hotstring preview and the AI
---    had their turn. Any other key lets it go.
--- 5. Off costs one comparison per character; on, one more for every character
---    but « = ».
--- ==============================================================================

local M = {}

local Rule = require("hotstrings.engine.matcher.answers.door")
local LlmContext = require("ai.engine.api.context")
local Logger = require("core.logger.engine.logger")
local km_utils = require("hotstrings.engine.expander.utils")
local RatesRefresh = require("hotstrings.engine.matcher.answers.quick_answers.rates_refresh")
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
--- @return string|nil written, string|nil mode, string|nil variant Nil when the setting is off, the text is
---   left alone or nothing answers there; the rest as answers.lua.
function M.written(state, chars)
	if chars ~= EQUALS or QuietTyping.is_on() then return nil end
	local language = require("hotstrings.engine.dynamic.typography.typography_settings").current().language
	return Rule.after(state.buffer, function(leaf) return state[leaf] end, language, shared_json)
end





-- ===========================
-- ===========================
-- ======= 2/ Output =========
-- ===========================
-- ===========================

--- Sends the result, with the « = » when the tap held it back.
--- @param state table The keymap's core state; its buffer ends with « = ».
--- @param ports table { replace = the expander's perform_text_replacement,
---   remember_undo = its Backspace record }.
--- @param written string What M.written gave.
--- @param is_held boolean Whether « = » is not on screen yet.
--- @return boolean applied
local function send(state, ports, written, is_held)
	local buffer_before = state.buffer:sub(1, #state.buffer - #EQUALS)
	local boundary_before = state.start_is_word_boundary
	local result = EQUALS .. written
	local insert = is_held and result or written
	local applied = ports.replace(0,
		function() return km_utils.emit_text(insert) end,
		function()
			state.buffer = buffer_before .. result
			if state.llm_context_text ~= nil then LlmContext.replace_tail(state, is_held and #EQUALS or 0, insert) end
		end,
		false, false, "hotstring", "typed_sum", false)
	if applied ~= true then return false end
	ports.remember_undo(true, EQUALS, result, nil, false, true, buffer_before, boundary_before)
	-- The length only: the sum may be a figure the user would not want logged.
	Logger.debug(LOG, "Typed the result of a sum (%d character(s)).", text_utils.utf8_len(written))
	return true
end

--- Types the « = » held back and the result after it, or keeps the result for
--- the tooltip.
--- @param state table The keymap's core state; its buffer ends with `chars`.
--- @param ports table As send().
--- @param chars string The character typed, not on screen yet.
--- @return boolean consumed Whether the key is consumed, the result sent.
function M.typed(state, ports, chars)
	state.typed_sum_asked = nil
	local written, mode, variant = M.written(state, chars)
	if written == nil then return false end
	if mode == Rule.MODE.OFFER then
		state.typed_sum_asked = { written = written, output = Rule.shown(written, variant), buffer = state.buffer }
		return false
	end
	if send(state, ports, written, true) then return true end
	Logger.warn(LOG, "The result of the sum could not be typed; the key goes through.")
	return false
end

--- The result to offer for a buffer: the one the last key typed asked for.
--- @param state table The keymap's core state.
--- @param buffer string The buffer the preview refresh read.
--- @return table|nil asked { written, output = what the tooltip shows, buffer }.
function M.asked(state, buffer)
	local asked = state.typed_sum_asked
	return asked ~= nil and asked.buffer == buffer and asked or nil
end

--- Types the result the user took from the tooltip.
--- @param state table The keymap's core state.
--- @param ports table As send().
--- @param asked table What M.asked gave.
--- @return boolean applied
function M.take(state, ports, asked)
	state.typed_sum_asked = nil
	if state.buffer ~= asked.buffer then
		Logger.warn(LOG, "The result of the sum was refused: the text changed since it was shown.")
		return false
	end
	if send(state, ports, asked.written, false) then return true end
	Logger.warn(LOG, "The result of the sum taken could not be typed.")
	return false
end

--- Gives the expander its three doors on the sums.
--- @param expander table The expander module; its perform_text_replacement sends.
--- @param state_for function(name) The keymap's core state, nil before the start.
--- @param remember_undo function The expander's Backspace record.
function M.expose(expander, state_for, remember_undo)
	local function ports()
		return { replace = expander.perform_text_replacement, remember_undo = remember_undo }
	end

	--- M.typed for the key held back; true when it is consumed.
	function expander.type_sum(chars)
		local state = state_for("type_sum")
		return state ~= nil and M.typed(state, ports(), chars)
	end

	--- M.asked for the buffer the preview refresh read.
	function expander.sum_on_offer(buffer)
		local state = state_for("sum_on_offer")
		return state and M.asked(state, buffer)
	end

	--- M.take for what sum_on_offer() gave; true when it is typed.
	function expander.apply_sum(asked)
		local state = state_for("apply_sum")
		return state ~= nil and M.take(state, ports(), asked)
	end
end

--- Gives the keymap the settings of the answers: get_<leaf>() and set_<leaf>(mode) for
--- each leaf of answers.lua, get_typed_sums() and set_typed_sums(mode) the first.
--- @param keymap table The keymap module.
--- @param state table Its core state.
--- @param defaults table The manifest default of each leaf, applied at once.
function M.install(keymap, state, defaults)
	for _, leaf in ipairs(Rule.LEAVES) do
		--- "offer", "write" or "off".
		keymap["get_" .. leaf] = function() return state[leaf] end

		--- False for a value the setting does not accept.
		keymap["set_" .. leaf] = function(mode)
			if not Rule.is_mode(mode) then
				Logger.error(LOG, "hotstrings.%s refused: '%s' is not offer, write or off.", leaf, tostring(mode))
				return false
			end
			state[leaf] = mode
			state.typed_sum_asked = nil
			RatesRefresh.sync()
			Logger.debug(LOG, "hotstrings.%s: %s.", leaf, mode)
			return true
		end
		keymap["set_" .. leaf](defaults[leaf])
	end

	--- Whether the exchange rates are asked each day.
	function keymap.is_quick_rates_daily() return state.quick_rates_daily == true end

	--- False for a value that is no boolean.
	function keymap.set_quick_rates_daily(enabled)
		if type(enabled) ~= "boolean" then
			Logger.error(LOG, "hotstrings.quick_rates_daily refused: '%s' is no boolean.", tostring(enabled))
			return false
		end
		state.quick_rates_daily = enabled
		RatesRefresh.sync()
		Logger.debug(LOG, "hotstrings.quick_rates_daily: %s.", tostring(enabled))
		return true
	end
	keymap.set_quick_rates_daily(defaults.quick_rates_daily)
end

return M
