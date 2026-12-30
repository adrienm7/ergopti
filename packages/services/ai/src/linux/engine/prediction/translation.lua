--- ai/engine/prediction/translation.lua

--- ==============================================================================
--- MODULE: Selection Translation Data (Linux)
--- DESCRIPTION:
--- Loads what the llm_translate_selection action and its llm_language parameter
--- need from the shared tree: _shared/ai/data/translate.json (prompt, tag,
--- token budget) and the shipped locales (_shared/core/i18n/data/locale_names.json).
--- The logic itself is the shared _shared/ai/engine/prediction/translate.lua; this
--- module only reads the files and hands them to it.
---
--- FEATURES & RATIONALE:
--- 1. The two files are read once and validated as a whole: a missing or
---    malformed one is an installation fault, logged once, and the action and
---    its parameter refuse to run rather than half-work.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")
local Translate = require("ai.engine.prediction.translate")

local LOG = "ai.engine.prediction.translation"

-- The shared files this module reads, relative to _shared/
local CONFIG_FILE = "ai/data/translate.json"
local NAMES_FILE = "core/i18n/data/locale_names.json"

-- The decoded files, loaded once: { config, names }
local _data = nil




-- =========================================
-- =========================================
-- ======= 1/ Loading ======================
-- =========================================
-- =========================================

--- Parses the two files. Exposed for tests.
--- @param config_text string|nil translate.json's content.
--- @param names_text string|nil locale_names.json's content.
--- @return table|nil data { config, names }, string|nil reason
function M.parse(config_text, names_text)
	local config = type(config_text) == "string" and Json.decode(config_text) or nil
	if type(config) ~= "table" then return nil, "translate.json is missing or not JSON" end
	for _, key in ipairs({ "ui_value", "tag", "user_prefix", "prompt", "prediction_prompt" }) do
		if type(config[key]) ~= "string" or config[key] == "" then return nil, "translate.json has no " .. key end
	end
	if type(config.max_tokens) ~= "number" or config.max_tokens < 1 or config.max_tokens % 1 ~= 0 then
		return nil, "translate.json max_tokens is not a positive integer"
	end
	if type(config.max_language_bytes) ~= "number" or config.max_language_bytes < 1
		or config.max_language_bytes % 1 ~= 0 then return nil, "translate.json has no language byte limit" end
	local names = type(names_text) == "string" and Json.decode(names_text) or nil
	if type(names) ~= "table" or type(names.locales) ~= "table" then
		return nil, "locale_names.json is missing or has no locales"
	end
	for code, entry in pairs(names.locales) do
		if type(entry) ~= "table" or type(entry.name) ~= "string" then
			return nil, "locale_names.json has no name for " .. tostring(code)
		end
	end
	return { config = config, names = names }, nil
end

--- Reads one shared file.
--- @param relative string Path under _shared/.
--- @return string|nil text
local function read_shared(relative)
	local path = require("core.fs.engine.paths").shared(relative)
	if not path then return nil end
	local text, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	return status == "ok" and text or nil
end

--- The shipped files, decoded. A missing or malformed one is an installation
--- fault: the action refuses to run and the reason is logged.
--- @return table|nil data { config, names }
function M.data()
	if _data then return _data end
	local data, reason = M.parse(read_shared(CONFIG_FILE), read_shared(NAMES_FILE))
	if not data then
		Logger.error(LOG, "Selection translation unavailable: %s.", tostring(reason))
		return nil
	end
	_data = data
	return _data
end




-- =========================================
-- =========================================
-- ======= 2/ The llm_language parameter ===
-- =========================================
-- =========================================

--- Reports whether a binding value names a target language.
--- @param value string The stored parameter.
--- @return boolean
function M.is_valid(value)
	local data = M.data()
	return data ~= nil and Translate.is_valid(value, data.config, data.names)
end

--- Forgets the loaded files (tests).
function M._reset_for_test()
	_data = nil
end

return M
