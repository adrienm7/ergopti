--- tests/support/karabiner_conditions.lua

--- ==============================================================================
--- MODULE: Karabiner Conditions Model
--- DESCRIPTION:
--- What decides whether a Karabiner manipulator takes a key: the modifiers it
--- names, the variables and the expressions it reads. karabiner_model.lua runs
--- the manipulators over it.
--- ==============================================================================

local M = {}

-- modifier_definition.hpp get_modifier_flags: the flags each `modifiers`
-- name stands for. A to-event modifier presses the first one.
local FLAGS_BY_MODIFIER = {
	any           = {},
	caps_lock     = { "caps_lock" },
	command       = { "left_command", "right_command" },
	control       = { "left_control", "right_control" },
	fn            = { "fn" },
	option        = { "left_option", "right_option" },
	shift         = { "left_shift", "right_shift" },
	left_command  = { "left_command" },
	left_control  = { "left_control" },
	left_option   = { "left_option" },
	left_shift    = { "left_shift" },
	right_command = { "right_command" },
	right_control = { "right_control" },
	right_option  = { "right_option" },
	right_shift   = { "right_shift" },
}

-- modifier_flag_manager.hpp make_modifier_flags: every flag the manager reports.
M.FLAGS = {
	"caps_lock",
	"left_control", "left_shift", "left_option", "left_command",
	"right_control", "right_shift", "right_option", "right_command",
	"fn",
}

-- momentary_switch_event.hpp make_modifier_flag: the key codes that raise a
-- flag of their own. Caps Lock is a lock, not one of them.
M.MODIFIER_KEY_CODES = {
	left_control = true, left_shift = true, left_option = true, left_command = true,
	right_control = true, right_shift = true, right_option = true, right_command = true,
	fn = true,
}

--- Returns the flags one `modifiers` name stands for, failing on an unknown name.
--- @param modifier string Karabiner modifier name.
--- @return table flags Ordered flag names.
function M.flags_of(modifier)
	local flags = FLAGS_BY_MODIFIER[modifier]
	assert(flags ~= nil, "unmodelled Karabiner modifier '" .. tostring(modifier) .. "'")
	return flags
end

--- Reports whether a dense list holds a value.
--- @param list table|nil Candidate list.
--- @param value any Value to find.
--- @return boolean found
function M.contains(list, value)
	for _, item in ipairs(list or {}) do
		if item == value then return true end
	end
	return false
end

--- Whether every pressed flag is a mandatory or an optional one.
--- @param optional table|nil The manipulator's optional modifiers.
--- @param allowed table Set of the mandatory flags, completed here.
--- @param pressed table Set of pressed flag names.
--- @return boolean
local function optional_admits(optional, allowed, pressed)
	if M.contains(optional, "any") then return true end
	for _, modifier in ipairs(optional or {}) do
		for _, flag in ipairs(M.flags_of(modifier)) do allowed[flag] = true end
	end
	for _, flag in ipairs(M.FLAGS) do
		if pressed[flag] and not allowed[flag] then return false end
	end
	return true
end

--- Models from_modifiers_definition::test_modifiers.
--- @param modifiers table|nil The manipulator's `from.modifiers`.
--- @param pressed table Set of pressed flag names.
--- @return table|nil claimed Set of flags the manipulator claims, nil when it does not match.
function M.test_modifiers(modifiers, pressed)
	modifiers = modifiers or {}
	local claimed = {}
	if M.contains(modifiers.mandatory, "any") then
		for _, flag in ipairs(M.FLAGS) do
			if pressed[flag] then claimed[flag] = true end
		end
		return claimed
	end

	local allowed = {}
	for _, modifier in ipairs(modifiers.mandatory or {}) do
		local found = nil
		for _, flag in ipairs(M.flags_of(modifier)) do
			allowed[flag] = true
			if found == nil and pressed[flag] then found = flag end
		end
		if found == nil then return nil end
		claimed[found] = true
	end
	if not optional_admits(modifiers.optional, allowed, pressed) then return nil end
	return claimed
end

-- The clock name Karabiner refreshes before it reads any expression
-- (condition_manager.hpp, queue.hpp set_variable_system_now_milliseconds).
local NOW_NAME = "system.now.milliseconds"

--- Evaluates the expressions the generator emits: a sum of names and whole
--- numbers, or one comparison of two such sums.
--- @param expression string
--- @param variables table Variable name → value; an unset one reads 0.
--- @param now number The advance() clock.
--- @return number value 1 or 0 for a comparison.
function M.evaluate(expression, variables, now)
	local function sum(text)
		local total = 0
		for term in (text .. "+"):gmatch("%s*(.-)%s*%+") do
			if term == NOW_NAME then total = total + now
			elseif tonumber(term) then total = total + tonumber(term)
			else
				assert(term:match("^[%a_][%w_]*$"), "unmodelled Karabiner expression '" .. tostring(expression) .. "'")
				total = total + (variables[term] or 0)
			end
		end
		return total
	end
	local left, operator, right = expression:match("^(.-)([<>]=)(.*)$")
	if not left then return sum(expression) end
	left, right = sum(left), sum(right)
	if operator == "<=" then return left <= right and 1 or 0 end
	return left >= right and 1 or 0
end

--- Models conditions/device.hpp: the fields of one identifier are joined by
--- "and", the identifiers by "or".
--- @param identifiers table
--- @param device table
--- @return boolean
local function on_device(identifiers, device)
	for _, identifier in ipairs(identifiers) do
		local matches = true
		for field, value in pairs(identifier) do matches = matches and device[field] == value end
		if matches then return true end
	end
	return false
end

--- Evaluates one manipulator or to-event condition.
--- @param condition table Karabiner condition.
--- @param variables table Variable name → value; unset variables read 0.
--- @param now number The advance() clock.
--- @param device table The identifiers of the keyboard the event comes from.
--- @return boolean holds
local function condition_holds(condition, variables, now, device)
	if condition.type == "device_if" or condition.type == "device_unless" then
		return on_device(condition.identifiers, device) == (condition.type == "device_if")
	end
	if condition.type == "variable_if" or condition.type == "variable_unless" then
		local value = variables[condition.name]
		if value == nil then value = 0 end
		if condition.type == "variable_if" then return value == condition.value end
		return value ~= condition.value
	end
	if condition.type == "expression_if" or condition.type == "expression_unless" then
		local value = M.evaluate(condition.expression, variables, now)
		if condition.type == "expression_if" then return value ~= 0 end
		return value == 0
	end
	error("unmodelled Karabiner condition type '" .. tostring(condition.type) .. "'")
end

--- Evaluates a condition list; an absent list always holds.
--- @param conditions table|nil Karabiner conditions.
--- @param variables table Variable name → value.
--- @param now number The advance() clock.
--- @param device table|nil The keyboard's identifiers; an ordinary one when nil.
--- @return boolean holds
function M.conditions_hold(conditions, variables, now, device)
	for _, condition in ipairs(conditions or {}) do
		if not condition_holds(condition, variables, now, device or { is_keyboard = true }) then return false end
	end
	return true
end

return M
