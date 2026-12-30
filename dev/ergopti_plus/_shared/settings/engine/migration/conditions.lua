--- _shared/settings/engine/migration/conditions.lua

--- ==============================================================================
--- MODULE: Migration Conditions
--- DESCRIPTION:
--- The `when` list of the set_if_absent_when op: what a registry may write there,
--- and whether it holds for one configuration. A condition reads one key of
--- config.toml, or of a companion file, that holds one scalar or is absent.
--- ==============================================================================

local M = {}

local SECTION_PATTERN = "^[%w_%-]+$"
local COMPANION_FILE_PATTERN = "^[%w_%-]+%.toml$"
local FIELDS = { file = true, section = true, key = true, value = true, absent = true }
local SCALARS = { string = true, number = true, boolean = true }

--- Whether a value is a dotted path of bare keys.
--- @param path any
--- @return boolean
local function is_path(path)
	if type(path) ~= "string" then return false end
	for segment in (path .. "."):gmatch("([^%.]*)%.") do
		if not segment:match(SECTION_PATTERN) then return false end
	end
	return true
end

--- Whether a value is one condition.
--- @param value any
--- @return boolean
local function is_condition(value)
	if type(value) ~= "table" or not is_path(value.section) then return false end
	if type(value.key) ~= "string" or not value.key:match(SECTION_PATTERN) then return false end
	if value.file ~= nil and not tostring(value.file):match(COMPANION_FILE_PATTERN) then return false end
	for field in pairs(value) do
		if not FIELDS[field] then return false end
	end
	if value.absent ~= nil then return value.absent == true and value.value == nil end
	return SCALARS[type(value.value)] == true
end

--- Why a set_if_absent_when op is refused, nil when it is valid.
--- @param op table The op, its section and key already checked.
--- @return string|nil detail
function M.refusal(op)
	if not SCALARS[type(op.value)] then return "set_if_absent_when writes a scalar" end
	if type(op.when) ~= "table" or #op.when == 0 then return "set_if_absent_when needs a non-empty when" end
	for _, condition in pairs(op.when) do
		if not is_condition(condition) then
			return "each when entry is { file?, section, key, value | absent = true }"
		end
	end
	return nil
end

--- The sections a companion condition reads. A companion that is absent or
--- malformed holds nothing, as the driver itself starts from its neutral state
--- then; one the driver did not hand raises, like import_companion.
--- @param file string
--- @param context table|nil The driver's context.
--- @param read_companion function (file) -> sections, raising on an unusable one.
--- @param parse function (content) -> model|nil.
--- @return table sections
local function companion_source(file, context, read_companion, parse)
	local companions = type(context) == "table" and context.companions or {}
	local handed = companions[file]
	if type(handed) == "table" and handed.status == "ok" and type(handed.content) == "string"
		and not parse(handed.content) then return {} end
	return read_companion(file)
end

--- Whether every condition holds.
--- @param conditions table The op's validated `when`.
--- @param sections table The flat sections of config.toml.
--- @param context table|nil The driver's context.
--- @param read_companion function (file) -> sections.
--- @param parse function (content) -> model|nil.
--- @return boolean
function M.hold(conditions, sections, context, read_companion, parse)
	for _, condition in ipairs(conditions) do
		local source = condition.file and companion_source(condition.file, context, read_companion, parse) or sections
		local entry = source[condition.section] and source[condition.section][condition.key]
		if condition.absent then
			if entry ~= nil then return false end
		elseif entry == nil or type(entry.value) ~= type(condition.value) or entry.value ~= condition.value then
			return false
		end
	end
	return true
end

return M
