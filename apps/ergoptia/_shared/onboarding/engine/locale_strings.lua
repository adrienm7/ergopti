--- _shared/onboarding/engine/locale_strings.lua

--- ==============================================================================
--- MODULE: Onboarding Locale Strings (Shared)
--- DESCRIPTION:
--- The complete string table of a locale, straight from its locale file, with
--- its product names filled: the wizard page resolves every label the catalogue
--- names, so no hand-kept subset can drop one.
---
--- FEATURES & RATIONALE:
--- 1. One reader for both Lua drivers: macOS and Linux each carried this
---    function, which the shared literal inventory refuses for a Lua function
---    both drivers spell. Each driver hands in its own shared-tree reader.
--- 2. A locale that cannot be read or decoded is logged under the caller's
---    owner and answers nil, so the caller keeps the running script's strings.
--- ==============================================================================

local Json         = require("core.text.engine.json")
local Logger       = require("core.logger.engine.shim")
local ProductNames = require("core.i18n.engine.product_names")

local M = {}

--- A reader of locale string tables over one driver's shared-tree reader.
--- @param read function read(relative) -> text|nil, detail|nil, under _shared/.
--- @param owner string The log owner of the calling module.
--- @return function strings(code) -> table|nil, the filled locale or nil (logged).
function M.reader(read, owner)
	assert(type(read) == "function", "onboarding locale strings need the driver's shared reader")
	assert(type(owner) == "string" and owner ~= "", "onboarding locale strings need a log owner")
	return function(code)
		local text, detail = read("core/i18n/data/locales/" .. tostring(code) .. ".json")
		if type(text) ~= "string" then
			Logger.error(owner, "Onboarding locale '%s' is unreadable (%s).", tostring(code), tostring(detail or "no detail"))
			return nil
		end
		local ok, strings = pcall(Json.decode, text)
		if not ok or type(strings) ~= "table" then
			Logger.error(owner, "Onboarding locale '%s' is invalid.", tostring(code))
			return nil
		end
		return ProductNames.fill_catalogue(strings)
	end
end

return M
