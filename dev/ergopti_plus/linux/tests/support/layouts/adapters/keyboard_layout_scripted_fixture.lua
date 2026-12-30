--- tests/support/layouts/adapters/keyboard_layout_scripted_fixture.lua

--- ==============================================================================
--- MODULE: Scripted session for the keyboard layout adapter
--- DESCRIPTION:
--- Loads keyboard_layout over a capture, a shell and a session that answer what
--- a case names and record what they are asked, in order, so a case can fail
--- one step of a resolution or change the selection in the middle of it.
---
--- FEATURES & RATIONALE:
--- 1. The capture double offers the functions of the real module the adapter
---    calls, with their return arity; receipts are opaque, one per table, and
---    current until the case revokes them.
--- 2. A hook runs once, before the step it names answers: that is where a real
---    desktop notification would land.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "layouts.adapters.keyboard_layout"
local CAPTURE, PROBE = "layouts.adapters.xkb_capture", "layouts.adapters.xkb_source_probe"
local READER, SHELL = "core.fs.engine.regular_file_reader", "core.process.adapters.shell_runner"

M.NATIVE = "libxkbcommon-x11 (in process)"
-- The fewest characters a table may hold before it is a failed parse.
M.FLOOR = 60
-- Keycodes are XKB's in the text (evdev + 8): AD01 is evdev 16.
M.TEXT = table.concat({
	"xkb_keymap {", 'xkb_keycodes "x" {', "\t<AD01> = 24;", "\t<AD02> = 25;", "\t<SPCE> = 65;", "\t<LFSH> = 50;", "};",
	'xkb_symbols "x" {', '\tname[Group1]="French";', '\tname[Group2]="English (US)";',
	"\tkey <AD01> { [ a, A ], [ q, Q ] };", "\tkey <AD02> { [ dead_circumflex, dead_diaeresis ], [ w, W ] };",
	"\tkey <SPCE> { [ space ], [ space ] };", "\tkey <LFSH> { [ Shift_L ], [ Shift_L ] };", "};", "};", "",
}, "\n")

--- A table of `count` characters from "!" on, each on the key of its own code
--- plus `offset`, so a case can tell which table was published.
--- @param count integer
--- @param offset integer|nil
--- @return table
function M.rows(count, offset)
	local rows = {}
	for code = 33, 32 + count do
		rows[string.char(code)] = { keycode = code + (offset or 0), level = 1, mods = {} }
	end
	return rows
end

--- The capture double: every call is traced, hooked and answered by the case.
local function capture_double(state)
	local function step(name, default)
		return function(...)
			local words = { name }
			for index = 1, select("#", ...) do
				local value = select(index, ...)
				if value ~= nil and type(value) ~= "table" and name ~= "load" then words[#words + 1] = tostring(value) end
			end
			state.trace[#state.trace + 1] = table.concat(words, " ")
			local hook = state.on[name]
			if hook then
				state.on[name] = nil
				hook()
			end
			local answer = state.answer[name] or default
			return answer(...)
		end
	end
	local function issue()
		state.live = {}
		return M.rows(state.count, state.offset), nil, state.live
	end
	return {
		load = step("load", function() return true end),
		select_group = step("select_group", function() return true end),
		inverse_table = step("inverse_table", issue),
		inverse_republish = step("inverse_republish", issue),
		inverse_retarget = step("inverse_retarget", issue),
		inverse_current = step("inverse_current", function(receipt) return receipt == state.live end),
		inverse_receipt_group = step("inverse_receipt_group", function() return 1 end),
		inverse_receipt_watched = step("inverse_receipt_watched", function() return true end),
	}
end

--- The shell double: commands answer by the first pattern they contain.
local function shell_double(state)
	return {
		has_command = function(name)
			state.probed[name] = true
			return state.tools[name] == true
		end,
		exec_checked = function(command)
			state.commands[#state.commands + 1] = command
			for _, answer in ipairs(state.answers) do
				if command:find(answer[1], 1, true) then
					if answer.hook then answer.hook() end
					if answer.refused then return false, answer[2], "exit code 1" end
					return true, answer[2], nil
				end
			end
			return false, "", "exit code 127"
		end,
	}
end

--- The file reader double: a named file, or an absent one.
local function reader_double(state)
	return { open_source = function(path)
		state.opened[#state.opened + 1] = path
		local text = state.files[path]
		if text == nil then return nil, "source is absent", 2 end
		return {
			read = function(_, format)
				if text == false then return nil, "Input/output error" end
				-- Anything but « the whole file » answers what io's formats do: less.
				return format == "*a" and text or ""
			end,
			close = function()
				state.closed = state.closed + 1
				if state.close_refused then return nil, "Input/output error" end
				return true
			end,
		}
	end }
end

local function new_state(options)
	local state = {
		trace = {}, on = {}, answer = {}, count = M.FLOOR, offset = 0, native = M.TEXT, probes = 0,
		tools = {}, probed = {}, answers = {}, commands = {}, files = {}, opened = {}, closed = 0,
		env = { HOME = "/nonexistent-home" }, logged = { warn = 0, error = 0 }, levels = {},
	}
	for key, value in pairs(options) do state[key] = value end
	return state
end

--- A logger double recording the level of each of the adapter's own lines,
--- never its wording: the parser it calls has a log of its own.
local function logger_double(state)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "start", "success", "warn", "error" }) do
		logger[level] = function(source)
			if source ~= MODULE then return end
			state.levels[#state.levels + 1] = level
			state.logged[level] = (state.logged[level] or 0) + 1
		end
	end
	local success = logger.success
	logger.success = function(source)
		success(source)
		local hook = state.on.logged_success
		state.on.logged_success = nil
		if hook then hook() end
	end
	return logger
end

--- Runs body(layout, state, capture) over a scripted session, then restores
--- every module and global it replaced.
--- @param options table Fields of the state the case overrides; `session` is
---   the display server and desktop, { "x11", "" } when absent; `missing` is a
---   capture function the module does not have.
--- @param body function
function M.with_session(options, body)
	local state = new_state(options)
	local Display, Paths = require("core.ui.engine.display_server"), require("settings.engine.paths")
	local doubles = { [CAPTURE] = capture_double(state), [SHELL] = shell_double(state), [READER] = reader_double(state),
		[PROBE] = { dump_keymap = function()
			state.probes = state.probes + 1
			if state.native then return state.native end
			return nil, "no in-process dump"
		end } }
	if state.missing then doubles[CAPTURE][state.missing] = nil end
	local old, old_getenv, old_home = { [MODULE] = package.loaded[MODULE] or false }, os.getenv, Paths.config_home
	for name in pairs(doubles) do old[name] = package.loaded[name] or false end
	local session = state.session or { "x11", "" }
	local ok, err = pcall(function()
		for name, double in pairs(doubles) do package.loaded[name] = double end
		Display._set_for_test(session[1], session[2])
		Paths.config_home = function() return "/config" end
		os.getenv = function(name) return state.env[name] end
		local layout = helpers.load_module_with_dependency(MODULE, "core.logger.engine.shim", logger_double(state))
		body(layout, state, doubles[CAPTURE])
	end)
	os.getenv, Paths.config_home = old_getenv, old_home
	Display._set_for_test(nil, nil)
	for name, module in pairs(old) do package.loaded[name] = module or nil end
	if not ok then error(err, 0) end
end

--- Empties and returns what was asked so far.
--- @param state table
--- @return table
function M.take_trace(state)
	local trace = state.trace
	state.trace = {}
	return trace
end

return M
