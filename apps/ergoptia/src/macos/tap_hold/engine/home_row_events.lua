--- tap_hold/engine/home_row_events.lua

--- ==============================================================================
--- MODULE: Home Row Events (Karabiner)
--- DESCRIPTION:
--- The words the home row rules are written in (home_row_rules.lua): a variable
--- set or read, a term on Karabiner's clock, a combination of modifiers as one
--- number, and a key under each combination a variable may hold.
---
--- FEATURES & RATIONALE:
--- 1. Every variable is a ke_held_ name, which the deploy scopes to its lease.
--- 2. A combination is one bit per modifier, because a condition compares one
---    variable with one value.
--- ==============================================================================

local TableUtil = require("core.text.engine.table_util")

local M = {}

-- The order and the bit of each modifier in a combination, and the Karabiner key
-- it is, the left one as a tap-hold's.
M.MODIFIERS = {
	{ id = "ctrl", bit = 1, key = "left_control" },
	{ id = "shift", bit = 2, key = "left_shift" },
	{ id = "alt", bit = 4, key = "left_option" },
	{ id = "super", bit = 8, key = "left_command" },
}
-- How many combinations four modifiers make.
M.COMBINATIONS = 15

local function variable(name)
	return "ke_held_hr_" .. name
end

--- The variable's name for ke_variables.set, for one the driver sets and no rule:
--- `test_field`, 1 while the window's test field reads the keys.
--- @param name string
--- @return string
function M.name(name) return variable(name) end

--- Sets a variable.
--- @param name string
--- @param value number
--- @return table event
function M.set(name, value)
	return { set_variable = { name = variable(name), value = value } }
end

--- Adds to a variable.
--- @param name string
--- @param amount integer
--- @return table event
function M.add(name, amount)
	return { set_variable = { name = variable(name), expression = string.format("%s + %d", variable(name), amount) } }
end

--- Sets a variable to the last instant of a term that begins now.
function M.set_instant(name, ms)
	return { set_variable = { name = variable(name), expression = string.format("system.now.milliseconds + %d", ms - 1) } }
end

--- Sets a variable to the sum of others, and of numbers.
function M.copy_of(name, ...)
	local names = {}
	for index, other in ipairs({ ... }) do names[index] = type(other) == "string" and variable(other) or tostring(other) end
	return { set_variable = { name = variable(name), expression = table.concat(names, " + ") } }
end

--- Whether a variable has a value.
--- @param name string
--- @param value number
--- @return table condition
function M.is(name, value)
	return { type = "variable_if", name = variable(name), value = value }
end

--- Whether a variable has another value.
--- @param name string
--- @param value number
--- @return table condition
function M.is_not(name, value)
	return { type = "variable_unless", name = variable(name), value = value }
end

--- Whether the sum of some variables is at least one.
function M.any_of(...)
	local names = {}
	for index, name in ipairs({ ... }) do names[index] = variable(name) end
	return { type = "expression_if", expression = table.concat(names, " + ") .. " >= 1" }
end

--- Whether the term a variable ends is over.
--- @param name string
--- @return table condition
function M.past(name)
	return { type = "expression_if", expression = "system.now.milliseconds >= " .. variable(name) .. " + 1" }
end

--- Whether the term a variable ends still runs.
--- @param name string
--- @return table condition
function M.before(name)
	return { type = "expression_if", expression = "system.now.milliseconds <= " .. variable(name) }
end

--- Gives an event conditions of its own.
--- @param event table
--- @param ... table Conditions, copied: the deploy renames variables in place.
--- @return table event
function M.when(event, ...)
	event.conditions = event.conditions or {}
	for _, condition in ipairs({ ... }) do event.conditions[#event.conditions + 1] = TableUtil.deep_copy(condition) end
	return event
end

--- Adds events to a list, each under the conditions given.
--- @param list table
--- @param more table
--- @param ... table Conditions.
--- @return table list
function M.extend(list, more, ...)
	for _, event in ipairs(more) do list[#list + 1] = M.when(event, ...) end
	return list
end

--- The Karabiner names of a combination's modifiers.
function M.names_of(combination)
	local names = {}
	for _, modifier in ipairs(M.MODIFIERS) do
		if math.floor(combination / modifier.bit) % 2 == 1 then names[#names + 1] = modifier.key end
	end
	return names
end

--- A key under each combination `name` may hold, counted from `base`.
function M.chords(key_code, name, base)
	local events = {}
	for combination = 1, M.COMBINATIONS do
		events[combination] = M.when({ key_code = key_code, modifiers = M.names_of(combination) }, M.is(name, base + combination))
	end
	return events
end

--- Whether a variable is at least, or at most, a number.
--- @param name string
--- @param operator string ">=" or "<=".
--- @param number integer
--- @return table condition
function M.compare(name, operator, number)
	return { type = "expression_if", expression = string.format("%s %s %d", variable(name), operator, number) }
end

return M
