--- ai/engine/settings/settings.lua

--- ==============================================================================
--- MODULE: LLM Generation Settings (Linux)
--- DESCRIPTION:
--- The generation values a user can change, held here so the prediction engine
--- reads durable settings rather than constants.
---
--- WHY THIS EXISTS:
--- The manifest declares these values as features, which means they are
--- settings. Linux originally read their shared defaults without offering a
--- control, so they could not honestly be declared supported.
---
--- FEATURES & RATIONALE:
--- 1. The shipped answer comes from the shared manifest, never from a literal
---    here. A driver that writes its own default is not configurable, it is
---    coincidentally similar.
--- 2. Only a CHANGE is stored. Persisting the default too would freeze today's
---    default for anyone who had already run the driver: a later change to what
---    ships would reach new installs and nobody else.
--- 3. Every value is clamped to the range the manifest declares, and a value
---    outside it is refused rather than clipped silently. A temperature of 12
---    is not a user asking for more creativity, it is a caller with a bug, and
---    clipping it to the maximum hides that for ever.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Manifest = require("menu.engine.manifest_reader")
local ConfigKeys = require("settings._generated.keys")
local ContextBuffer = require("ai.engine.policy.context_buffer")
local KEY, LEAF = ConfigKeys.KEY, ConfigKeys.LEAF

local LOG = "ai.engine.settings.settings"

-- What each setting accepts: its declaration in the shared value schema
-- (common/settings/data/value_schema), the one source the menu, a hand-edited
-- config and the other drivers are judged against.
--
-- Temperature above 1.3 stops being creativity and becomes noise; the shared
-- inference canon caps its own diversity ladder at exactly that (the schema's
-- maximum is pinned to it). Below about eighty characters of context the model
-- has less than a sentence to work from; the upper bound is the context
-- buffer's limit.
local ValueCheck = require("settings.engine.value_check")

--- The bounds of one declared setting.
--- @param key string Value schema key.
--- @return table bounds { min, max, integer }
local function declared(key)
	local entry = ValueCheck.declaration(key)
	return { min = entry.min, max = entry.max, integer = entry.type == "integer" }
end

local BOUNDS = {
	temperature = declared(KEY.LLM_GENERATION_TEMPERATURE),
	context_length = declared(KEY.LLM_GENERATION_CONTEXT_LENGTH),
	min_words = declared(KEY.LLM_GENERATION_MIN_WORDS),
	max_words = declared(KEY.LLM_GENERATION_MAX_WORDS),
}
assert(BOUNDS.context_length.max == ContextBuffer.MAX_CONTEXT_LENGTH,
	"the declared context length maximum must be the context buffer's limit")

-- The manifest paths behind each setting, which are also the storage keys:
-- one key each rather than one blob, so a corrupt entry costs one setting
-- instead of all of them.
local FEATURE_PATH = {
	temperature = KEY.LLM_GENERATION_TEMPERATURE,
	context_length = KEY.LLM_GENERATION_CONTEXT_LENGTH,
	min_words = KEY.LLM_GENERATION_MIN_WORDS,
	max_words = KEY.LLM_GENERATION_MAX_WORDS,
	auto_raise_temp = KEY.LLM_GENERATION_AUTO_RAISE_TEMP,
	reset_on_nav = KEY.LLM_GENERATION_RESET_ON_NAV,
	-- Read by the shared request plan, as on macOS and Windows (PPT-03).
	sequential_mode = KEY.LLM_GENERATION_SEQUENTIAL_MODE,
}

-- Resolved shipped answers, read once.
local _shipped = nil

-- The live values, nil until first read.
local _values = {}




-- =========================================
-- =========================================
-- ======= 1/ The shipped answers ==========
-- =========================================
-- =========================================

--- The manifest's answer for both settings.
--- @return table
local function shipped()
	if _shipped then return _shipped end
	_shipped = {}
	for name, path in pairs(FEATURE_PATH) do
		local ok, value = pcall(Manifest.default_for, path)
		if ok and (type(value) == "number" or type(value) == "boolean") then
			_shipped[name] = value
		else
			-- Loud, and then unusable: a setting with no shipped answer cannot be
			-- offered, because "reset to default" would have nothing to reset to.
			Logger.error(LOG, "No manifest default for '%s' — that setting is unavailable.", path)
		end
	end
	return _shipped
end

--- Whether a value is inside the range its setting declares.
--- @param name string
--- @param value any
--- @return boolean
local function in_bounds(name, value)
	if name == LEAF.AUTO_RAISE_TEMP or name == LEAF.RESET_ON_NAV or name == LEAF.SEQUENTIAL_MODE then
		return type(value) == "boolean"
	end
	local bounds = BOUNDS[name]
	if not bounds or type(value) ~= "number" then return false end
	return value >= bounds.min and value <= bounds.max
		and (bounds.integer ~= true or value == math.floor(value))
end




-- =========================================
-- =========================================
-- ======= 2/ Reading and writing ==========
-- =========================================
-- =========================================

--- The current value of one setting.
--- @param name string "temperature" or "context_length".
--- @return number|nil
function M.get(name)
	if _values[name] ~= nil then return _values[name] end
	local default = shipped()[name]
	if default == nil then return nil end

	local ok, Storage = pcall(require, "ai.engine.preferences")
	if ok and Storage then
		local stored = Storage.get(FEATURE_PATH[name], nil)
		-- A stored value outside the range is REFUSED, not clipped. It can only
		-- come from a hand-edited config or an older schema, and clipping would
		-- silently apply a setting the user never chose while the menu showed the
		-- clipped one as if they had.
		if in_bounds(name, stored) then
			_values[name] = stored
			return stored
		elseif stored ~= nil then
			-- Outdated configuration: named once, offered by the cleanup.
			ConfigOutdated.report(FEATURE_PATH[name], ConfigOutdated.REFUSED, Logger)
		end
	end
	_values[name] = default
	return default
end

--- Changes one setting.
--- @param name string
--- @param value number
--- @param expected_source table|nil Exact source retained by a deferred editor.
--- @param admission function|nil Final originating configuration admission.
--- @return boolean Whether it was accepted.
local function set_with_reason(name, value, expected_source, admission, on_notice, publication_guard)
	local default = shipped()[name]
	if default == nil then
		Logger.error(LOG, "set(): '%s' has no shipped default — refusing to store it.", tostring(name))
		return false, "invalid"
	end
	if not in_bounds(name, value) then
		local bounds = BOUNDS[name]
		local expectation = bounds and string.format("%s..%s", bounds.min, bounds.max) or "a boolean"
		Logger.error(LOG, "set(): %s = %s is invalid (expected %s) — refused.",
			name, tostring(value), expectation)
		return false, "invalid"
	end
	local ok, Storage = pcall(require, "ai.engine.preferences")
	if not ok or not Storage then
		Logger.error(LOG, "No storage — '%s' was not changed.", name)
		return false, "persistence"
	end
	-- Both bounds belong to one source image. A previously cached opposite
	-- bound cannot authorize a write against a newer configuration.
	local relation_source
	if name == LEAF.MIN_WORDS or name == LEAF.MAX_WORDS then
		local other = name == LEAF.MIN_WORDS and LEAF.MAX_WORDS or LEAF.MIN_WORDS
		local read_ok, values, source = pcall(Storage.get_many, { FEATURE_PATH[other] })
		if not read_ok or type(values) ~= "table" or type(source) ~= "table" then
			Logger.error(LOG, "Generation bounds could not be read; setting refused.")
			return false, "persistence"
		end
		if expected_source ~= nil and (type(expected_source) ~= "table"
				or expected_source.status ~= source.status or expected_source.content ~= source.content) then
			Logger.error(LOG, "Generation bounds changed since the edit began; setting refused.")
			return false, "persistence"
		end
		local bound = values[FEATURE_PATH[other]]
		if not in_bounds(other, bound) then bound = shipped()[other] end
		if type(bound) ~= "number" then return false, "persistence" end
		if (name == LEAF.MIN_WORDS and bound > 0 and value > bound)
				or (name == LEAF.MAX_WORDS and value > 0 and value < bound) then
			Logger.error(LOG, "set(): min_words cannot exceed max_words — refused.")
			return false, "invalid"
		end
		relation_source = source
	end
	local values_owner, previous_value = _values, _values[name]
	local persisted
	if expected_source ~= nil or admission ~= nil then
		if type(expected_source) ~= "table" or type(admission) ~= "function"
			or type(Storage.set_many) ~= "function" then return false, "invalid" end
		if on_notice then
			persisted = Storage.set_many_with_notice({ [FEATURE_PATH[name]] = value }, expected_source, admission, on_notice)
		else persisted = Storage.set_many({ [FEATURE_PATH[name]] = value }, expected_source, admission) end
	elseif relation_source then
		if on_notice then
			persisted = Storage.set_many_with_notice({ [FEATURE_PATH[name]] = value }, relation_source, nil, on_notice)
		else
			persisted = Storage.set_many({ [FEATURE_PATH[name]] = value }, relation_source)
		end
	elseif on_notice then
		persisted = Storage.set_with_notice(FEATURE_PATH[name], value, on_notice)
	elseif value == default then
		-- Back to the default means back to no entry, so the shipped answer stays
		-- live for this user rather than being pinned at the moment they touched it.
		persisted = Storage.delete(FEATURE_PATH[name])
	else
		persisted = Storage.set(FEATURE_PATH[name], value)
	end
	if not persisted then
		Logger.error(LOG, "Could not persist '%s' — the active value was not changed.", name)
		return false, "persistence"
	end
	local may_publish = not publication_guard or publication_guard()
	if _values == values_owner and _values[name] == previous_value then
		-- Other settings may have changed in the source used for this write.
		-- Resolve them again on demand instead of retaining an older image.
		if may_publish then _values = { [name] = value }
		else _values[name] = nil end
	end
	Logger.info(LOG, "%s: %s.", name, tostring(value))
	return true
end

--- Sets one value with a closed refusal reason for user-facing callers.
--- @param name string Generation setting name.
--- @param value number|boolean Candidate value.
--- @param expected_source table|nil Exact source retained by a deferred editor.
--- @param admission function|nil Original configuration admission.
--- @return boolean accepted
--- @return string|nil reason "invalid" or "persistence" on refusal.
function M.set_with_reason(name, value, expected_source, admission, on_notice, publication_guard)
	return set_with_reason(name, value, expected_source, admission, on_notice, publication_guard)
end

--- Sets one value, retaining the original single-result contract.
--- @param name string Generation setting name.
--- @param value number|boolean Candidate value.
--- @param expected_source table|nil Exact source retained by a deferred editor.
--- @param admission function|nil Original configuration admission.
--- @return boolean accepted
function M.set(name, value, expected_source, admission)
	local accepted = set_with_reason(name, value, expected_source, admission)
	return accepted
end

--- The values a menu offers for one setting, lowest first.
---
--- Presets rather than a free field: the tray has no text input, and a menu of
--- every representable number is not a menu. They span the declared range so
--- nothing offered is out of bounds.
--- @param name string
--- @return table Array of numbers.
function M.presets(name)
	if name == LEAF.TEMPERATURE then return { 0.0, 0.1, 0.3, 0.5, 0.8, 1.0, 1.3 } end
	if name == LEAF.CONTEXT_LENGTH then return { 100, 250, 500, 1000, 2000, 4000 } end
	if name == LEAF.MIN_WORDS then return { 1, 2, 3, 5, 10, 15, 20 } end
	if name == LEAF.MAX_WORDS then return { 0, 5, 10, 15, 20, 50, 100 } end
	return {}
end

--- The accepted range for one setting, for the tests and the diagnostics.
--- @param name string
--- @return table|nil { min, max }
function M.bounds(name)
	local bounds = BOUNDS[name]
	if not bounds then return nil end
	return { min = bounds.min, max = bounds.max }
end

--- Test seam: forgets what was read.
function M._reset()
	_values = {}
	_shipped = nil
end

--- Marks only generation leaves consumed by this owner.
--- @param document table Parsed canonical configuration.
--- @param mark function Consumed-key collector.
function M.mark_config_reads(document, mark)
	local preferences = require("ai.engine.preferences")
	for name, path in pairs(FEATURE_PATH) do
		preferences.mark_config_read(document, path, mark, function(value) return in_bounds(name, value) end)
	end
end

--- Captures the current cache without reading or publishing preferences.
--- @return table snapshot
function M.configuration_snapshot()
	return { values = _values, shipped = _shipped }
end

--- Restores the exact cache after a refused configuration transaction.
--- @param snapshot table Owner-issued snapshot.
--- @return boolean restored
function M.restore_configuration(snapshot)
	_values = snapshot.values
	_shipped = snapshot.shipped
	return true
end

--- Resolves the detached configuration through this owner's validation rules.
--- @return boolean applied
function M.reload_configuration()
	_values = {}
	for name in pairs(FEATURE_PATH) do
		local value = M.get(name)
		if not in_bounds(name, value) then return false end
	end
	return true
end

return M
