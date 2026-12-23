--- _shared/shortcuts/engine/sequences/check.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Check
--- DESCRIPTION:
--- Finds the problems of a list of double-tap and chord-sequence bindings
--- (ADR 013) before the engine loads them: a repeated trigger, a sequence that
--- is the prefix of another, repeated taps on a chord that starts a sequence, a
--- step an assigned keyboard slot already takes. The later binding is dropped
--- and reported; a chord the OS reserves is only reported. Scopes that cannot
--- meet never conflict.
--- ==============================================================================

local Grammar = require("shortcuts.engine.sequences.grammar")

local M = {}

local Data = Grammar.data

--- The problems check() reports. Refusals drop the binding; warnings keep it.
M.REFUSALS = {
	invalid = true, no_leader = true, duplicate = true, prefix = true,
	too_many_taps = true, double_vs_sequence = true, slot_taken = true, invalid_scope = true,
}
M.WARNINGS = { os_reserved = true }

local SCOPES = {}
for _, value in ipairs(Data.scope_modes) do SCOPES[value] = true end

--- Normalizes a scope: nil is global; only/except need at least one app.
--- @param scope table|nil { mode = string, apps = { string } }.
--- @return table|nil scope { mode, apps = set } or nil when invalid.
local function normalize_scope(scope)
	if scope == nil then return { mode = "all", apps = {} } end
	if type(scope) ~= "table" or not SCOPES[scope.mode] then return nil end
	local apps, count = {}, 0
	for _, app in ipairs(scope.apps or {}) do
		if type(app) ~= "string" or app == "" then return nil end
		apps[app:lower()] = true
		count = count + 1
	end
	if scope.mode == "all" then return { mode = "all", apps = {} } end
	if count == 0 then return nil end
	return { mode = scope.mode, apps = apps }
end

--- Whether two normalized scopes can apply in the same application.
local function scopes_meet(a, b)
	if a.mode == "all" or b.mode == "all" then return true end
	if a.mode == "except" and b.mode == "except" then return true end
	if a.mode == "only" and b.mode == "only" then
		for app in pairs(a.apps) do
			if b.apps[app] then return true end
		end
		return false
	end
	local only, except = a, b
	if a.mode == "except" then only, except = b, a end
	for app in pairs(only.apps) do
		if not except.apps[app] then return true end
	end
	return false
end

--- Joins steps into a key for comparisons.
local function joined(steps, last)
	return table.concat(steps, Data.separator, 1, last or #steps)
end

--- The kind of clash between two bindings that can meet in an application.
--- @return string|nil kind "duplicate", "double_vs_sequence" or "prefix".
local function clash_kind(one, other)
	local a, b = one.steps, other.steps
	if one.kind ~= other.kind then return a[1] == b[1] and "double_vs_sequence" or nil end
	if one.count == other.count and joined(a) == joined(b) then return "duplicate" end
	if one.kind ~= Grammar.SEQUENCE or #a == #b then return nil end
	local shorter = math.min(#a, #b)
	return joined(a, shorter) == joined(b, shorter) and "prefix" or nil
end

--- The first accepted binding a candidate clashes with.
--- @return string|nil kind
--- @return string|nil other Its trigger.
local function find_clash(candidate, accepted)
	for _, other in ipairs(accepted) do
		local kind = scopes_meet(candidate.scope, other.scope) and clash_kind(candidate, other) or nil
		if kind ~= nil then return kind, other.trigger end
	end
	return nil
end

--- Why a binding is wrong by itself, whatever the others are.
--- @return string|nil kind A key of REFUSALS.
--- @return string|nil other
local function own_refusal(binding, parsed, scope, steps, slots)
	if Grammar.too_many_taps(binding.trigger) then return "too_many_taps", tostring(Data.max_taps) end
	if parsed == nil or type(binding.action) ~= "string" or binding.action == "" then return "invalid" end
	if scope == nil then return "invalid_scope" end
	if steps == nil then return "no_leader" end
	if slots[steps[1]] then return "slot_taken", steps[1] end
	return nil
end

--- Checks a binding list: the accepted bindings and every problem.
--- @param bindings table Array of { trigger, action, swallow?, scope? }.
--- @param opts table { leader?, slots? = { slot ids already assigned }, driver? }.
--- @return table accepted Array of normalized bindings, in input order.
--- @return table problems Array of { trigger, kind, other? }.
function M.check(bindings, opts)
	assert(type(bindings) == "table", "sequences: bindings array required")
	opts = opts or {}
	local leader, leader_reason = Grammar.leader(opts.leader)
	if leader_reason ~= nil then error("sequences: invalid leader " .. tostring(opts.leader) .. ": " .. leader_reason, 2) end
	local slots = {}
	for _, slot in ipairs(opts.slots or {}) do slots[slot] = true end
	local accepted, problems = {}, {}
	local function report(trigger, kind, other)
		problems[#problems + 1] = { trigger = trigger, kind = kind, other = other }
	end
	for _, binding in ipairs(bindings) do
		local parsed = Grammar.parse(binding.trigger)
		local scope = normalize_scope(binding.scope)
		local steps = parsed and Grammar.expand(parsed, leader)
		local kind, other = own_refusal(binding, parsed, scope, steps, slots)
		local candidate = kind == nil and {
			trigger = binding.trigger, action = binding.action, kind = parsed.kind, count = parsed.count,
			steps = steps, display = parsed.steps, swallow = binding.swallow == true, scope = scope,
		} or nil
		if candidate then kind, other = find_clash(candidate, accepted) end
		if kind ~= nil then
			report(binding.trigger, kind, other)
		else
			if opts.driver ~= nil and Grammar.os_reserved(opts.driver, steps[1]) then
				report(binding.trigger, "os_reserved", steps[1])
			end
			accepted[#accepted + 1] = candidate
		end
	end
	return accepted, problems
end

return M
