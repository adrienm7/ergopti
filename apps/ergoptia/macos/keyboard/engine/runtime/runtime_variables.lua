--- keyboard/engine/runtime/runtime_variables.lua

--- ==============================================================================
--- MODULE: Karabiner Runtime Variables (macOS)
--- DESCRIPTION:
--- Finds, scopes and checks the variables a Karabiner rule graph sets, tests or
--- reads in an expression: every variable the driver owns carries the token of
--- the generation that deployed it, so an old file never moves a new one's state.
--- ==============================================================================

local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")

local M = {}

local VARIABLE_CONDITION_TYPES = {
	variable_if = true,
	variable_unless = true,
}

--- Visits the variables an expression names, as the visitor sees a name field:
--- a name it rewrites on the holder is rewritten in the expression.
--- @param holder table A condition or a set_variable carrying `expression`.
--- @param visitor function Callback fn(holder, name, path) -> boolean, error.
--- @param path string Diagnostic path.
--- @return boolean valid
--- @return string|nil error_message Visitor rejection.
local function visit_expression_names(holder, visitor, path)
	local refused, refusal = false, nil
	holder.expression = holder.expression:gsub("[%a_][%w_%.]*", function(name)
		if refused then return nil end
		local reference = { name = name }
		local ok, err = visitor(reference, name, path)
		if ok == false then refused, refusal = true, err end
		return reference.name
	end)
	return not refused, refusal
end

--- The variables one node names itself: what it sets, what it tests, and those
--- its expression reads.
--- @return boolean valid
--- @return string|nil error_message Visitor rejection.
local function visit_own_names(node, visitor, path)
	local set = node.set_variable
	if type(set) == "table" and type(set.name) == "string" then
		local ok, err = visitor(set, set.name, path .. ".set_variable")
		if ok == false then return false, err end
	end
	if VARIABLE_CONDITION_TYPES[node.type] and type(node.name) == "string" then
		local ok, err = visitor(node, node.name, path .. ".condition")
		if ok == false then return false, err end
	end
	if type(node.expression) == "string" then return visit_expression_names(node, visitor, path .. ".expression") end
	return true
end

--- Visits every Karabiner runtime-variable producer and consumer in a rule graph.
--- Nested delayed actions are included; unrelated `name` fields are ignored.
--- Shared action tables are visited once and cyclic input cannot recurse forever.
--- @param value any Rule graph node.
--- @param visitor function Callback fn(holder, name, path) -> boolean, error.
--- @param path string|nil Diagnostic path.
--- @param seen table|nil Already-visited table identities.
--- @return boolean valid Whether every visited reference was accepted.
--- @return string|nil error_message Visitor rejection.
function M.walk(value, visitor, path, seen)
	if type(value) ~= "table" then return true end
	seen = seen or {}
	if seen[value] then return true end
	seen[value] = true
	path = path or "rules"
	local own_ok, own_err = visit_own_names(value, visitor, path)
	if not own_ok then return false, own_err end
	for key, nested in pairs(value) do
		if type(nested) == "table" then
			local ok, err = M.walk(nested, visitor, path .. "." .. tostring(key), seen)
			if not ok then return false, err end
		end
	end
	return true
end

--- Rewrites every driver-owned bare runtime name to one exact generation.
--- Stock Karabiner variables are deliberately left untouched.
--- @param rules table Validated raw managed rule graph.
--- @param token string Canonical generation token.
--- @return boolean scoped Whether every owned reference was scoped.
--- @return string|nil error_message Validation failure.
function M.scope(rules, token)
	return M.walk(rules, function(holder, name, path)
		if LeaseContract.is_managed_variable_name(name) then
			return false, string.format(
				"%s already claims reserved generation variable '%s'",
				path,
				name
			)
		end
		if not LeaseContract.is_runtime_logical_name(name) then return true end
		local scoped_name, scope_err = LeaseContract.runtime_variable_name(name, token)
		if not scoped_name then return false, path .. ": " .. tostring(scope_err) end
		holder.name = scoped_name
		return true
	end)
end

--- Proves that no bare or foreign Ergopti runtime reference can be deployed.
--- @param rule table One centrally gated managed rule.
--- @param token string Token declared by the rule tag.
--- @return boolean valid Whether every runtime reference uses the exact token.
--- @return string|nil error_message Validation failure.
function M.validate_scoped(rule, token)
	return M.walk(rule, function(_holder, name, path)
		if LeaseContract.is_runtime_logical_name(name) then
			return false, string.format("%s retains bare Ergopti runtime variable '%s'", path, name)
		end
		if not LeaseContract.is_runtime_variable_namespace_name(name) then return true end
		local _logical_name, runtime_token = LeaseContract.parse_runtime_variable_name(name)
		if runtime_token ~= token then
			return false, string.format(
				"%s contains foreign or malformed Ergopti runtime variable '%s'",
				path,
				name
			)
		end
		return true
	end)
end

return M
