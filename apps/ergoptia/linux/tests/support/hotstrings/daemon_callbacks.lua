--- tests/support/hotstrings/daemon_callbacks.lua

--- ==============================================================================
--- MODULE: Daemon Key Callbacks (Linux tests)
--- DESCRIPTION:
--- Compiles Main's actual character and control callbacks over controlled
--- dependencies, and builds the dependencies most cases leave alone.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Main's source between two markers, the second excluded.
local function section(source, opening, closing)
	local first = assert(source:find(opening, 1, true), "Main lost " .. opening)
	return source:sub(first, assert(source:find(closing, first, true), "Main lost " .. closing) - 1)
end

--- Extracts Main's two callbacks.
--- @param environment table Controlled callback dependencies.
--- @return function character
--- @return function control
--- @return function undo Current undo record.
function M.load(environment)
	local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
	local source = file:read("*a")
	assert(file:close())
	local body = table.concat({ "local _undoable; local on_char; ",
		section(source, "\tlocal function handle_char(", "\n\ton_char = input_capture_gate.guard(handle_char)"),
		section(source, "\tlocal function handle_control(", "\n\tlocal on_control = input_capture_gate.guard(handle_control)"),
		"\non_char=handle_char; return handle_char,handle_control,function() return _undoable end" })
	if loadstring then return setfenv(assert(loadstring(body)), environment)() end
	return assert(load(body, "actual Main callbacks", "t", environment))()
end

local function nothing() end
local function never() return false end

--- A table of functions that do nothing.
--- @param names table Array of names.
--- @return table
function M.silent(names)
	local out = {}
	for _, name in ipairs(names) do out[name] = nothing end
	return out
end

--- The dependencies of both callbacks, over a real engine.
--- @param state table { now } The controlled clock.
--- @param engine table The hotstring engine.
--- @param own table The case's own dependencies, which win.
--- @return table environment For M.load.
function M.environment(state, engine, own)
	local keystats = M.silent({ "discard_roi", "record_roi_text", "suppress", "unsuppress", "on_keydown",
		"record_hotstring", "record_suggestion", "record_roi_key", "row_marker", "record_correction", "record_shortcut" })
	keystats.is_unrecorded_app = never
	local environment = {
		engine = engine, LOG = "test", keystats = keystats,
		Logger = M.silent({ "debug", "info", "warn", "error", "success", "start" }),
		script_actions = { is_paused = never },
		keyboard_hook = { held_modifiers = function() return {} end },
		Monotonic = { now_ms = function() return state.now end, resolution_ms = function() return 1 end },
		MagicKey = { get = function() return "★" end }, RepeatKey = { is_enabled = never },
		CommitFollowup = require("hotstrings.engine.expander.commit_followup"),
		opts = { dry_run = false }, PREVIEW_MAX_CANDIDATES = 8,
	}
	for name, value in pairs(own) do environment[name] = value end
	return setmetatable(environment, { __index = _G })
end

return M
