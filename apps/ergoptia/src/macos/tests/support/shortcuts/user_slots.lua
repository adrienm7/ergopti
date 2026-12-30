--- tests/support/shortcuts/user_slots.lua

--- ==============================================================================
--- MODULE: Keyboard Slots Without The Shipped Emoji Combination
--- DESCRIPTION:
--- Cmd+Ctrl+Space is bound from a fresh install. A test that counts the hotkeys
--- of the user's own slots runs without that one; what it does by itself has its
--- tests in test_keyboard_shortcuts_binding.lua and test_manifest_defaults.lua.
--- ==============================================================================

local Assignment = require("shortcuts.engine.assignment")

local M = {}

local EMOJI_SLOT = "primary_secondary_space"
M.EMOJI_CHORD = "Cmd+Ctrl+Space"

--- Wraps a world builder: while it runs, the emoji combination ships unbound.
--- @param build function
--- @return function
function M.only(build)
	return function(...)
		local shipped = Assignment.manifest_defaults
		Assignment.manifest_defaults = function(features)
			local defaults = shipped(features)
			defaults[EMOJI_SLOT] = nil
			return defaults
		end
		local outcome = table.pack(xpcall(build, debug.traceback, ...))
		Assignment.manifest_defaults = shipped
		if not outcome[1] then error(outcome[2], 0) end
		return table.unpack(outcome, 2, outcome.n)
	end
end

return M
