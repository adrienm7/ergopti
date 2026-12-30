--- dictionary/engine/hotstring_result.lua

--- ==============================================================================
--- MODULE: Dictionary Correction As A Hotstring (Linux)
--- DESCRIPTION:
--- The match result the daemon commits for a correction made after an end
--- character: the same fields as a catalogue hotstring's, so its delivery, its
--- undo and its ledger entry are the daemon's own.
--- ==============================================================================

local M = {}

local TypedWord = require("dictionary.engine.typed_word")

--- A correction as a hotstring match result: the word and the end character after it are erased, the end
--- character typed again after the correction.
function M.of(ctx, typed, output, erase, category, section, dictionary)
	return {
		trigger            = typed,
		typed_trigger      = typed,
		replacement        = output,
		backspace_count    = erase + TypedWord.count(ctx.terminator),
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

return M
