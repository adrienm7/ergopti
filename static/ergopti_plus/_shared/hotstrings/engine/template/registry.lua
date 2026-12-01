--- _shared/hotstrings/engine/template/registry.lua

--- ==============================================================================
--- MODULE: Hotstring Template Registry Index
--- DESCRIPTION:
--- Indexes the one data file that defines the template language,
--- `_shared/hotstrings/data/template_variables.json`: its variables, filters,
--- limits, key names, refusal vocabulary and per-OS availability. The parser, the
--- renderer, the editor picker, the documentation and the AutoHotkey port all
--- read that file, so a new variable is declared once.
---
--- FEATURES & RATIONALE:
--- 1. Fails fast: a malformed registry raises at load, never at the first
---    expansion a user types.
--- 2. The file is decoded by the caller (the drivers own their JSON reader and
---    their shared-path resolver), so this module stays pure.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local M = {}

local REQUIRED_LISTS = {
	"variables", "filters", "keys", "date_tokens", "offset_units", "lorem_words", "pi_fields",
	"provider_reasons", "parse_refusals", "render_refusals", "modifier_order",
}
local REQUIRED_TABLES = { "limits", "modifiers", "chord_modifiers", "key_aliases", "default_formats", "english_names", "slug_fold" }

--- Builds the lookup tables of a decoded registry.
--- @param data table The decoded `template_variables.json`.
--- @return table registry { data, limits, var, filter, key, pi_field, parse_refusal, render_refusal, provider_reason }
function M.index(data)
	assert(type(data) == "table" and data.version == 1, "template registry: version 1 expected")
	for _, name in ipairs(REQUIRED_LISTS) do
		assert(type(data[name]) == "table" and #data[name] > 0, "template registry: list " .. name .. " is missing")
	end
	for _, name in ipairs(REQUIRED_TABLES) do
		assert(type(data[name]) == "table", "template registry: table " .. name .. " is missing")
	end
	local function set_of(list)
		local set = {}
		for _, item in ipairs(list) do set[item] = true end
		return set
	end
	local registry = {
		data = data,
		limits = data.limits,
		var = {},
		filter = {},
		key = set_of(data.keys),
		pi_field = set_of(data.pi_fields),
		parse_refusal = set_of(data.parse_refusals),
		render_refusal = set_of(data.render_refusals),
		provider_reason = set_of(data.provider_reasons),
	}
	for _, variable in ipairs(data.variables) do
		assert(registry.var[variable.id] == nil, "template registry: duplicate variable " .. variable.id)
		registry.var[variable.id] = variable
	end
	for _, filter in ipairs(data.filters) do
		assert(registry.filter[filter.id] == nil, "template registry: duplicate filter " .. filter.id)
		registry.filter[filter.id] = filter
	end
	return registry
end

return M
