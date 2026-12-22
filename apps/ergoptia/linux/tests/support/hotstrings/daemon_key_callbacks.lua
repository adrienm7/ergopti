--- tests/support/hotstrings/daemon_key_callbacks.lua

--- ==============================================================================
--- MODULE: Daemon Key Callbacks (Linux test support)
--- DESCRIPTION:
--- Main's actual character and control callbacks over controlled dependencies,
--- for the layers they ask after the hotstrings (dictionary, typography). Only
--- what a case overrides differs from an ordinary editable field.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

-- Where Main declares each callback, and where it guards it.
local CALLBACKS = {
	{ from = "\tlocal function handle_char(", to = "\n\ton_char = input_capture_gate.guard(handle_char)" },
	{ from = "\tlocal function handle_control(", to = "\n\tlocal on_control = input_capture_gate.guard(handle_control)" },
}

--- Main's text between two markers.
local function excerpt(source, bounds)
	local start = assert(source:find(bounds.from, 1, true), "Main lost " .. bounds.from)
	local stop = assert(source:find(bounds.to, start, true), "Main lost " .. bounds.to)
	return source:sub(start, stop - 1)
end

--- Extracts Main's two callbacks.
--- @param environment table Controlled callback dependencies.
--- @return function character, function control
local function main_callbacks(environment)
	local path = helpers.driver_root() .. "/ergopti_hotstrings.lua"
	local file = assert(io.open(path, "r"))
	local source = file:read("*a")
	file:close()
	local pieces = { "local _undoable; local on_char;" }
	for _, bounds in ipairs(CALLBACKS) do pieces[#pieces + 1] = excerpt(source, bounds) end
	pieces[#pieces + 1] = "on_char = handle_char; return handle_char, handle_control"
	local body, name = table.concat(pieces, "\n"), "actual Main key callbacks"
	if not setfenv then return assert(load(body, name, "t", environment))() end
	return setfenv(assert(loadstring(body, name)), environment)()
end

local function noop() end

--- Builds the two callbacks.
--- @param options table { engine, injector, now = function() -> ms, app = identity,
---   is_terminator = function(ch) -> boolean, blocks_text = function() -> boolean,
---   automation_mode = "field"|"window", observe_key = function(ms) -> idle,
---   record_hotstring = function(...) }
--- @return function character, function control, table destination
function M.new(options)
	local destination = { field = "owned" }
	return main_callbacks(setmetatable({
		injector = options.injector, engine = options.engine, LOG = "test",
		Logger = { debug = noop, info = noop, warn = noop, error = noop, success = noop, start = noop },
		secure_focus_guard = {
			text_automation = function() return true, options.automation_mode or "field" end,
			blocks_text = options.blocks_text or function() return false end,
			current_context = function() return nil end,
			capture_text_owner = function() return destination end,
			invalidate = noop,
		},
		script_actions = { is_paused = function() return false end },
		keyboard_hook = { held_modifiers = function() return {} end },
		Monotonic = { now_ms = options.now, resolution_ms = function() return 1 end },
		WordReset = { observe_key = options.observe_key or function() return false end, apply_typed_newline = noop,
			cascade_max_arrows = function() return 1 end, backspace_restore_enabled = function() return true end,
			backspace_restore_window_ms = function() return 500 end,
			apply_control = function() return "edited" end },
		terminators_mod = { is_terminator = options.is_terminator, terminator_is_consumed = function() return false end },
		MagicKey = { get = function() return "★" end },
		RepeatKey = { is_enabled = function() return false end },
		CommitFollowup = require("hotstrings.engine.expander.commit_followup"),
		opts = { dry_run = false }, PREVIEW_MAX_CANDIDATES = 8,
		_cached_app_id = options.app,
		keystats = { discard_roi = noop, record_roi_text = noop, is_unrecorded_app = function() return false end,
			suppress = noop, unsuppress = noop, on_keydown = noop, record_suggestion = noop, record_roi_key = noop,
			record_correction = noop, record_hotstring = options.record_hotstring or noop },
	}, { __index = _G }))
end

return M
