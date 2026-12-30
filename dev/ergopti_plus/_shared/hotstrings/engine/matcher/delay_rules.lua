--- _shared/hotstrings/engine/matcher/delay_rules.lua

--- ==============================================================================
--- MODULE: The Delays Between Two Keys (shared)
--- DESCRIPTION:
--- Whether an expansion came soon enough after the last letter of its input, by how
--- much a slower keystroke widens that delay, and whether a pause starts a word.
---
--- FEATURES & RATIONALE:
--- 1. Pure: each driver passes its clock's readings, its resolution and the values
---    of the shared timing registry.
--- ==============================================================================

local M = {}

-- Lua 5.4 only: LuaJIT has no integer subtype, so the guarded use stays inert there.
local math_type = math.type

--- Whether a timed match stayed within its configured expansion delay: the time
--- between the LAST LETTER OF THE INPUT and the EXPANDER, to decide whether to
--- give the output (the expander is the magic key when the trigger ends with it,
--- otherwise the end character that completes the trigger).
--- A zero delay disables expiry. A positive delay fails closed when the caller
--- did not provide monotonic timestamps for the letter and its expander.
---
--- A gap is the difference of two clock readings, which overstates the real
--- pause by up to the clock's resolution: on a whole-second clock two keys
--- typed a millisecond apart read 1000 ms apart when the second turns over
--- between them, and a 0.75 s delay then dropped the trigger. So only a pause
--- that exceeds the delay by more than the resolution expires the match.
--- @param result table Match returned by engine:on_char().
--- @param delay_sec number Maximum last-letter-to-expander pause in seconds; zero disables it.
--- @param resolution_ms number Resolution of the clock that stamped the keys; zero when exact.
--- @return boolean
function M.within_expansion_delay(result, delay_sec, resolution_ms, multiplier)
	if type(resolution_ms) ~= "number" or resolution_ms < 0 then
		error("within_expansion_delay(): the clock resolution must be a non-negative number, got "
			.. tostring(resolution_ms), 2)
	end
	local limit = tonumber(delay_sec)
	if not limit or limit <= 0 then return true end
	if multiplier ~= nil and (type(multiplier) ~= "number" or multiplier < 1) then
		error("within_expansion_delay(): the complex-key multiplier must be a number of at least 1, got "
			.. tostring(multiplier), 2)
	end
	if type(result) ~= "table" then return false end
	local gap_ms = tonumber(result.expander_gap_ms)
	-- Whole milliseconds, as Windows (Round(seconds * 1000)) and macOS: 1.005 s is
	-- 1005 ms, not 1004.9999999999999, so the exact deadline instant fires. The
	-- multiplier widens the allowed delay (never the measured gap).
	return gap_ms ~= nil and gap_ms - resolution_ms <= math.floor(limit * (multiplier or 1) * 1000 + 0.5)
end

--- The factor that widens the expansion delay for a complex keystroke (PAR-7).
---
--- A Shift, Alt or AltGr/Option keystroke is slower than a bare letter, so the
--- allowed delay is multiplied when the EXPANDER keystroke is complex, or when
--- the REFERENCE keystroke (the last letter of the input) was complex and the
--- gap to the expander is at most `carry_ms` (the lag between releasing Shift
--- and pressing the next key). The factor and the carry are the shared timing
--- registry's `[hotstrings] complex_key_delay_multiplier` / `complex_key_carry_ms`,
--- passed in by each driver; this function owns the rule, never the values.
--- Autocorrections are not widened: they fire on letter combinations.
--- @param expander_complex boolean Shift/Alt/AltGr was held on the expander keystroke.
--- @param reference_complex boolean Shift/Alt/AltGr was held on the reference keystroke.
--- @param gap_ms number|nil Reference-to-expander gap in milliseconds; nil when unknown.
--- @param multiplier number The registry's complex_key_delay_multiplier (at least 1).
--- @param carry_ms number The registry's complex_key_carry_ms (not negative).
--- @param widenable boolean|nil False for a category that is never widened (autocorrection).
--- @return number factor `multiplier` or 1.
function M.complex_delay_multiplier(expander_complex, reference_complex, gap_ms, multiplier, carry_ms, widenable)
	if type(multiplier) ~= "number" or multiplier < 1 then
		error("complex_delay_multiplier(): the multiplier must be a number of at least 1, got "
			.. tostring(multiplier), 2)
	end
	if type(carry_ms) ~= "number" or carry_ms < 0 then
		error("complex_delay_multiplier(): the carry must be a non-negative number of milliseconds, got "
			.. tostring(carry_ms), 2)
	end
	if widenable == false then return 1 end
	if expander_complex == true then return multiplier end
	if reference_complex == true and type(gap_ms) == "number" and gap_ms <= carry_ms then return multiplier end
	return 1
end

--- Whether a value is a valid `hotstrings.idle_reset_seconds`: a finite
--- non-negative number of seconds, 0 meaning the reset is disabled.
--- @param value any Candidate read from config.toml or a menu prompt.
--- @return boolean
function M.valid_idle_reset_seconds(value)
	return type(value) == "number" and value == value and value >= 0 and value ~= math.huge
end

--- Whether the pause before the current keystroke starts a new word.
---
--- Without it the buffer kept the last word for as long as the user stayed
--- away, so the first key typed after a pause was read as the middle of that
--- word and every word-start hotstring stayed silent until a delimiter. The
--- caller resets its buffer at a known word boundary when this is true. The
--- Windows engine applies the same rule in HSE_IdleResetsWord.
--- @param last_ms number|nil Monotonic time of the previous keystroke, nil before any.
--- @param now_ms number Monotonic time of the current keystroke.
--- As in within_expansion_delay, a gap read on a coarse clock overstates the
--- real pause by up to its resolution, so only a gap that still reaches the
--- delay once the resolution is taken off starts a new word: two keys typed
--- together across a whole-second turnover must not split a word.
--- @param idle_seconds number `hotstrings.idle_reset_seconds`; 0 disables the reset.
--- @param resolution_ms number Resolution of the clock that stamped the keys; zero when exact.
--- @return boolean
function M.idle_resets_word(last_ms, now_ms, idle_seconds, resolution_ms)
	if not M.valid_idle_reset_seconds(idle_seconds) then
		error("idle_resets_word(): the idle delay must be a non-negative number of seconds, got "
			.. tostring(idle_seconds), 2)
	end
	if type(resolution_ms) ~= "number" or resolution_ms < 0 then
		error("idle_resets_word(): the clock resolution must be a non-negative number, got "
			.. tostring(resolution_ms), 2)
	end
	if idle_seconds == 0 or last_ms == nil then return false end
	-- Preserve exact reachable integer deadlines. Beyond this Int64 quotient,
	-- floating scaling prevents Lua 5.4 integer wrap without capping the setting.
	local exact_integer = math_type and math_type(idle_seconds) == "integer"
	local milliseconds = exact_integer and idle_seconds <= 9223372036854775 and idle_seconds * 1000 or idle_seconds * 1000.0
	return now_ms - last_ms - resolution_ms >= milliseconds
end

return M
