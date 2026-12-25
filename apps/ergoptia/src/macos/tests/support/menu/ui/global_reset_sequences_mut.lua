--- tests/support/menu/ui/global_reset_sequences_mut.lua

--- ==============================================================================
--- MODULE: Factory Reset Call Sequences
--- DESCRIPTION:
--- Names, over the factory reset world, the calls of each phase and of each
--- inverse, the lines a refusal logs, and the check that nothing stayed changed.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")
local Reset = require("tests.support.menu.ui.global_reset_world_mut")

M.ERROR = "error|menu_global_actions|"
M.WARN = "warn|menu_global_actions|"
M.INFO = "info|menu_global_actions|"
M.START = "start|menu_global_actions|Starting global reset transaction…"
M.APPLIED = "success|menu_global_actions|Global reset transaction applied; handing off to the reload."
M.ROLLED_BACK = M.INFO .. "Global reset transaction rolled back exactly."

M.SNAPSHOT = { "terminal?", "capture", "remap-snapshot", "gesture?left", "gesture?right", "keys", "assignments",
	"get:llm_api_entries", "get:llm_api_entry_id" }
M.SYNCHRONOUS = { "sync:false", "gesture!left=none", "gesture!right=tab", "script!enter=none",
	"script!escape=reload", "key!alt_v=none", "key!cmd_x=none", "set:llm_api_entries=" .. helpers.inspect({}), "get:llm_api_entries",
	'set:llm_api_entry_id=""', "get:llm_api_entry_id" }
M.FILES = { "file-capture:/a", "file-capture:/b", "recovery-prepare:true,/a,/b", "file-move:/a", "file-move:/b",
	"recovery-commit", "reload" }
M.UNDO_FILES = { "recovery-prepared", "file-restore:/b", "file-restore:/a", "recovery-clear" }
M.UNDO_SETTINGS = { 'set:llm_api_entry_id="old"', "get:llm_api_entry_id",
	"set:llm_api_entries=" .. helpers.inspect({ { id = "old" } }), "get:llm_api_entries" }
M.UNDO_KEYS = { "key!cmd_x=cut", "key!alt_v=paste" }
M.UNDO_STATE = { "restore-state:true", "sync:true", "gestures-on", "gesture!left=back", "gesture!right=forward",
	"script!enter=pause", "script!escape=quit" }

--- Flattens call names and call lists into one expected journal.
function M.sequence(...)
	local joined = {}
	for _, part in ipairs({ ... }) do
		if type(part) == "string" then joined[#joined + 1] = part
		else for _, entry in ipairs(part) do joined[#joined + 1] = entry end end
	end
	return joined
end

--- Names the failed candidate's log line.
function M.failed(reason)
	return M.ERROR .. "Global reset transaction failed; exact compensation retained: " .. reason .. "."
end

--- Asserts that every piece of live state returned to its first value.
function M.assert_restored(world, master)
	local expected = Reset.copy(world.initial)
	expected.gesture_master = master or "on"
	helpers.assert_eq(world.live, expected)
	helpers.assert_eq(world.owner.is_pending(), false)
	helpers.assert_eq(world.owner.is_exclusive_blocked(), false)
end

return M
