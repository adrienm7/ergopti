--- keyboard/engine/runtime/recommended_keys.lua

--- ==============================================================================
--- MODULE: Recommended Keys (macOS)
--- DESCRIPTION:
--- What the first-run wizard may import: the shipped recommendation of each
--- tap-hold key, and whether a key already holds the user's own setting. Pure:
--- the engine owns the settings, their transaction and their file.
--- ==============================================================================

local M = {}

local Binding = require("keyboard.engine.runtime.key_binding")
local Defaults = require("keyboard.engine.runtime.defaults")

--- A key's binding as the first-run wizard sees it: nil when it holds nothing,
--- "recommended" when it is exactly the shipped preset (with no per-key delay,
--- as the preset has none), "customised" for any other setting.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param cfg table|nil The key's binding (key_binding.lua).
--- @return string|nil state
function M.state(key_id, cfg)
	local timeout_ms = type(cfg) == "table" and cfg.timeout_ms or nil
	if not Binding.is_bound(cfg) and timeout_ms == nil then return nil end
	if type(Defaults.tap_hold[key_id]) == "table" and timeout_ms == nil
		and Binding.same_actions(cfg, Binding.recommended(key_id)) then
		return "recommended"
	end
	return "customised"
end

--- The shipped recommendation of each key the first-run wizard imports. The
--- wizard only adds keys: one holding the user's own setting refuses the whole
--- import, whatever the page sent.
--- @param key_ids any The wizard's key ids.
--- @param key_defs table Available key definitions (tap_hold_keys.json).
--- @param config table The settings' tap_hold_config the import would change.
--- @return table|nil bindings key id -> binding (key_binding.lua).
--- @return string|nil err Why the keys were refused.
function M.bindings(key_ids, key_defs, config)
	if type(key_ids) ~= "table" or #key_ids == 0 then return nil, "no key to import" end
	local known = {}
	for _, key_def in ipairs(key_defs or {}) do known[key_def.id] = true end
	local bindings = {}
	for _, key_id in ipairs(key_ids) do
		if type(key_id) ~= "string" or not known[key_id] then
			return nil, "unknown tap-hold key '" .. tostring(key_id) .. "'"
		end
		if bindings[key_id] then return nil, "'" .. key_id .. "' is imported twice" end
			local preset = Binding.recommended(key_id)
		if not Binding.is_bound(preset) then
			return nil, "the shipped defaults recommend nothing for '" .. key_id .. "'"
		end
		if M.state(key_id, config[key_id]) == "customised" then
			return nil, "'" .. key_id .. "' holds the user's own setting"
		end
		bindings[key_id] = preset
	end
	return bindings
end

--- Writes the imported keys into a detached settings candidate: each key
--- becomes exactly its recommendation and the Tap-Holds switch turns on; every
--- other key keeps its binding.
--- @param candidate table Detached settings state.
--- @param bindings table From M.bindings().
function M.apply(candidate, bindings)
	candidate.tap_holds_enabled = true
	for key_id, binding in pairs(bindings) do
		candidate.tap_hold_config[key_id] = Binding.copy(binding)
	end
end

return M
