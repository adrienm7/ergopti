--- tests/support/karabiner_conditions.lua

--- What the pinned Karabiner model (karabiner_model.lua) reads of a rule graph:
--- whether the conditions of a manipulator or of a to-event hold, what an
--- expression is worth, and the manipulators of each key in rule order.
local M = {}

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

--- Evaluates one manipulator or to-event condition.
--- @param condition table Karabiner condition.
--- @param variables table Variable name → value; unset variables read 0.
--- @param now number The advance() clock.
--- @return boolean holds
local function condition_holds(condition, variables, now)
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
--- @return boolean holds
function M.hold(conditions, variables, now)
	for _, condition in ipairs(conditions or {}) do
		if not condition_holds(condition, variables, now) then return false end
	end
	return true
end

-- Manipulators by physical key, in rule order, for each rule graph, so find()
-- scans only one key's candidates, and the place of each manipulator in that
-- order. Weak keys release an index with its graph.
local KEY_INDEX = setmetatable({}, { __mode = "k" })
local PLACES = setmetatable({}, { __mode = "k" })

--- Returns the per-key manipulator index of one rule graph.
--- @param rules table The profile's complex_modifications rules.
--- @return table index Key code → manipulators, in rule order.
--- @return table places Manipulator → its place in rule order.
function M.key_index(rules)
	local index = KEY_INDEX[rules]
	if index ~= nil then return index, PLACES[rules] end
	index = {}
	local places, place = {}, 0
	for _, rule in ipairs(rules) do
		for _, manipulator in ipairs(rule.manipulators or {}) do
			place = place + 1
			places[manipulator] = place
			local from = manipulator.from or {}
			if from.key_code ~= nil and from.simultaneous == nil then
				local list = index[from.key_code] or {}
				list[#list + 1] = manipulator
				index[from.key_code] = list
			end
		end
	end
	KEY_INDEX[rules], PLACES[rules] = index, places
	return index, places
end

return M
