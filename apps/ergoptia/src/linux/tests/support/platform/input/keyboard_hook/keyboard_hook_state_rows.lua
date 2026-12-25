--- tests/support/platform/input/keyboard_hook/keyboard_hook_state_rows.lua

--- ==============================================================================
--- MODULE: Number-Row Session Fixture
--- DESCRIPTION:
--- Starts the real hook, reader, writer and output custody with a number-row
--- order, over a layout whose row types symbols alone and digits with Shift (as
--- AZERTY does). Only the two native observers are doubles: the kernel source of
--- the output device and the layout's receiving rows. Both keep the arity and
--- the nil answers of the real ports, record every call, and answer what a case
--- puts in `answer`.
--- ==============================================================================

local M = {}

local Session = require("tests.support.core.input_owner_fixture")
local EvdevCodes = require("platform.input.evdev_codes")

M.SYMBOLS = { "&", "e", '"', "'", "(", "-", "r", "_", "c", "a" }
M.DIGITS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }
M.SHIFT, M.KEY_1 = 42, 2

local FIRST_CODE = 2
local HOOKED = { "input_allowed", "prepare", "preview", "desired", "observe", "commit", "release", "retire",
	"suppress", "drive", "close", "capture_current" }

--- The text a key of the row types at a Shift level.
--- @param position integer 1 to 10
--- @param shift boolean
--- @return string
local function level(position, shift)
	return (shift and M.DIGITS or M.SYMBOLS)[position]
end

--- The answers of the layout's receiving rows, before a case changes one.
--- @param row table The recorder.
--- @return table
local function plain_ports(row)
	local ports = {}
	function ports.input_allowed() return true end
	function ports.prepare(_, mode, position, physical_shift)
		return { code = FIRST_CODE + position - 1, position = position,
			shift = (mode == "digits") ~= (physical_shift == true) }
	end
	function ports.preview(plan)
		local text = level(plan.position, plan.shift)
		return { text = text, identity = text }
	end
	function ports.desired(plan) return not row.retired[plan] and plan or nil end
	function ports.observe(plan, shift) return { native_action = { shift = shift }, text = level(plan.position, shift) } end
	function ports.commit(plan, action, _, _, emitted) return true, emitted and action.text or nil, level(plan.position, plan.shift) end
	function ports.release() return true end
	function ports.retire(plan) row.retired[plan] = true; return true end
	function ports.suppress(plan) row.retired[plan] = true; return true end
	function ports.drive() return true end
	function ports.close() return true end
	function ports.capture_current() return true end
	return ports
end

--- Wraps the plain answers: every call is logged, and `row.answer[name]`
--- replaces the answer of one port.
--- @param row table The recorder.
--- @return table ports
local function recorded_ports(row)
	local plain, ports = plain_ports(row), {}
	for _, name in ipairs(HOOKED) do
		ports[name] = function(...)
			row.calls[#row.calls + 1] = { name = name, ... }
			local answer = row.answer[name]
			if answer then return answer(plain[name], ...) end
			return plain[name](...)
		end
	end
	return ports
end

--- A capture double whose keymap has the ordinary modifier roles.
--- @param row table The recorder.
--- @return table capture
local function capture_double(row)
	local down = {}
	return {
		is_ready = function() return true end,
		reset_state = function() down = {}; return true end,
		modifier_role = function(code) return EvdevCodes.MODIFIER_OF[code] end,
		caps_locked = function() return false end,
		restore_compose = function() return true end,
		peek_text = function() return nil end,
		process = function(code, value)
			row.captures[#row.captures + 1] = code .. ":" .. value
			if value == 1 then down[code] = true elseif value == 0 then down[code] = nil end
			local position = code - FIRST_CODE + 1
			if value == 0 or position < 1 or position > 10 then return nil end
			local text = level(position, down[M.SHIFT] == true)
			return text, text
		end,
		capture_receiving_rows = function(kernel)
			row.captured_with = kernel
			if row.answer.capture_rows then return row.answer.capture_rows() end
			row.opened = row.opened + 1
			return { row = true }
		end,
		receiving_row_ports = function(token)
			if row.answer.row_ports then return row.answer.row_ports(token) end
			return recorded_ports(row)
		end,
	}
end

--- Lends the writer a kernel source observer.
--- @param s table The session.
--- @param row table The recorder.
local function lend_kernel_source(s, row)
	s.writer.capture_kernel_source = function()
		if row.answer.kernel then return row.answer.kernel() end
		return { kernel = true }
	end
	s.writer.kernel_source_ports = function()
		if row.answer.kernel_ports then return row.answer.kernel_ports() end
		return { close = function() row.kernel_closes = row.kernel_closes + 1; return true end }
	end
end

--- Counts the logged calls of one port.
--- @param row table The recorder.
--- @param name string
--- @return integer
function M.count(row, name)
	local total = 0
	for _, call in ipairs(row.calls) do if call.name == name then total = total + 1 end end
	return total
end

--- What the desktop received since the last call, as "code:value" words.
--- @param s table The session.
--- @return string
function M.wire(s)
	local words = {}
	for index, edge in ipairs(s.rows) do words[index] = edge[1] .. ":" .. edge[2] end
	for index = #s.rows, 1, -1 do s.rows[index] = nil end
	return table.concat(words, " ")
end

--- The text the hotstrings received since the last call.
--- @param row table The recorder.
--- @return string
function M.typed(row)
	local text = table.concat(row.chars)
	row.chars = {}
	return text
end

--- Starts the hook again with a number-row order.
--- @param s table The session.
--- @param mode string|nil
--- @return boolean|nil started
function M.start(s, mode)
	local options = {}
	for name, value in pairs(s.start_options) do options[name] = value end
	options.numberRowMode = mode
	return s.hook.start(options)
end

--- Runs `body(s, row)` with the hook typing the row in the asked order.
--- @param options table|nil { mode = "digits", prepare = function(row, s), session = table }
--- @param body function
function M.with_rows(options, body)
	options = options or {}
	local row = { calls = {}, answer = {}, captures = {}, chars = {}, retired = setmetatable({}, { __mode = "k" }),
		opened = 0, kernel_closes = 0 }
	local selected = { keys = {} }
	for name, value in pairs(options.session or {}) do selected[name] = value end
	selected.capture = capture_double(row)
	selected.on_char = function(char) row.chars[#row.chars + 1] = char end
	Session.with_session(selected, function(s)
		s.hook.stop()
		s.hook.set_remapper(nil)
		lend_kernel_source(s, row)
		if options.prepare then options.prepare(row, s) end
		s.started = M.start(s, options.mode or "digits")
		body(s, row)
	end)
end

return M
