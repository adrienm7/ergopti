--- tests/support/platform/input/keyboard_hook/keyboard_hook_dispatch_rows.lua

--- ==============================================================================
--- MODULE: Scripted Number Row For The Hook's Dispatch Tests
--- DESCRIPTION:
--- A receiving layout whose digits need Shift, as on a French keyboard: in
--- "digits" mode each number key is written as Shift, key, Shift up, so the wire
--- tells a key the row typed from one that passed as itself. Every row port can
--- be replaced through `rows.on[name](base, ...)`.
--- ==============================================================================

local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Readers = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_reader")

local M = {}

local function row_ports(rows)
	return {
		drive = function() rows.drives = rows.drives + 1; return true end,
		input_allowed = function() return true end,
		prepare = function(codes, mode, position, shift)
			rows.prepared[#rows.prepared + 1] = { codes = codes, mode = mode, position = position, shift = shift }
			return { position = position }
		end,
		preview = function(plan) return { text = tostring(plan.position % 10), identity = "row " .. plan.position } end,
		retire = function(plan) rows.retired[#rows.retired + 1] = plan.position; return true end,
		suppress = function(plan, code) rows.suppressed[#rows.suppressed + 1] = plan.position .. ":" .. code; return true end,
		desired = function(plan) return { code = plan.position + 1, shift = true } end,
		observe = function() return {} end,
		commit = function(plan) return true, tostring(plan.position % 10), "row " .. plan.position end,
		release = function() return true end,
		capture_current = function() return true end,
		close = function() rows.closes = rows.closes + 1; return true end,
	}
end

--- Runs a session whose number row types digits through the scripted rows.
--- @param options table|nil keyboard_hook_dispatch_fixture options.
--- @param body function Receives (session, rows); rows = { on, builds, drives,
---   closes, prepared, retired, suppressed }.
function M.session(options, body)
	options = options or {}
	local rows = { on = {}, builds = 0, drives = 0, closes = 0, prepared = {}, retired = {}, suppressed = {} }
	options.start = options.start or {}
	options.start.numberRowMode = "digits"
	local prepare_session = options.before
	options.before = function(s)
		s.writer.capture_kernel_source = function() return {} end
		s.writer.kernel_source_ports = function() return { close = function() return true end } end
		s.layout.capture_receiving_rows = function() return {} end
		s.layout.receiving_row_ports = function()
			rows.builds = rows.builds + 1
			return Readers.replaceable(row_ports(rows), rows.on)
		end
		if prepare_session then prepare_session(s) end
	end
	Dispatch.session(options, function(s)
		assert(rows.builds == 1, "the controlled number row was not built")
		body(s, rows)
	end)
end

--- The wire of one digit typed by the row: Shift, the key, Shift up.
--- @param code integer Number-row keycode.
--- @return string first, string second, string third
function M.shifted(code) return "42:1", code .. ":1", "42:0" end

return M
