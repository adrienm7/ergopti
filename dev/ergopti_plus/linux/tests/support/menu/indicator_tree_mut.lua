--- tests/support/menu/indicator_tree_mut.lua

--- ==============================================================================
--- MODULE: Indicator Tree Assertions
--- DESCRIPTION:
--- The trace assertions and fake rows both indicator tree suites share.
--- ==============================================================================

local helpers = require("tests.helpers")

local Trace = require("tests.support.menu.native_trace_mut")

local TAG = "[tray.adapters.appindicator] "

--- Compares two traces line by line.
--- @param actual table
--- @param expected table
local function assert_trace(actual, expected)
	helpers.assert_eq(Trace.difference(actual, expected), "none")
end

--- The line connecting a widget's signal to a numbered action.
--- @param widget string
--- @param signal string
--- @param action integer
--- @return string
local function connected(widget, signal, action)
	return string.format('g_signal_connect_data(%s, "%s", dispatcher:1, id:%d, nil, 0)', widget, signal, action)
end

--- The lines of one fill, around those of its rows.
--- @param branch string
--- @param rows integer
--- @param lines table
--- @return table
local function filled(branch, rows, lines)
	local all = { 'perf.trace("tray.fill")' }
	for _, line in ipairs(lines) do all[#all + 1] = line end
	all[#all + 1] = 'perf.count("tray.rows", ' .. rows .. ")"
	all[#all + 1] = 'perf.count("tray.fills", nil)'
	all[#all + 1] = 'perf.done("tray.fill", 42, "branch ' .. branch .. ", " .. rows .. ' row(s)")'
	return all
end

--- The lines of one silent mark: the handlers blocked around the change.
--- @param widget string
--- @param mark integer
--- @param signals table Handler ids, in blocking order.
--- @return table
local function marked(widget, mark, signals)
	local lines = {}
	for _, id in ipairs(signals) do lines[#lines + 1] = "g_signal_handler_block(" .. widget .. ", " .. id .. ")" end
	lines[#lines + 1] = "gtk_check_menu_item_set_active(" .. widget .. ", " .. mark .. ")"
	for _, id in ipairs(signals) do lines[#lines + 1] = "g_signal_handler_unblock(" .. widget .. ", " .. id .. ")" end
	return lines
end

--- Joins lists of lines.
--- @param ... table
--- @return table
local function joined(...)
	local all = {}
	for _, lines in ipairs({ ... }) do
		for _, line in ipairs(lines) do all[#all + 1] = line end
	end
	return all
end

--- An action recording its name.
--- @param trace table
--- @param name string
--- @return function
local function action(trace, name) return function() trace.say("ran " .. name) end end

return {
	TAG = TAG,
	assert_trace = assert_trace,
	connected = connected,
	filled = filled,
	marked = marked,
	joined = joined,
	action = action,
}
