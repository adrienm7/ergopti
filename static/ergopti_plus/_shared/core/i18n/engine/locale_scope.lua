--- _shared/core/i18n/engine/locale_scope.lua

--- ==============================================================================
--- MODULE: Locale Scope
--- DESCRIPTION:
--- The two checks the Lua drivers' i18n modules hand to their configuration
--- scope: whether the locale backend is ready on the published locale, and the
--- publication of a new locale through the backend.
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers: macOS and Linux each spelled both checks.
---    Each driver adds only what it alone owns (macOS's pending locale writes
---    and its injected setter, Linux's list of available locales).
--- 2. Raw identity: the backend must still be the module registered under its
---    name, so a replaced backend never reads as ready.
--- 3. A publication raises on refusal, so the scope rolls the change back.
--- ==============================================================================

local M = {}

-- The backend's package name.
local BACKEND = "core.i18n.engine.locale"

--- Whether the backend is the registered one, on the given locale, with strings.
--- @param locale_mod table The backend the driver required.
--- @param locale string|nil The locale the driver published.
--- @param admitted boolean The driver's own readiness conditions.
--- @return boolean ready
function M.ready(locale_mod, locale, admitted)
	if not rawequal(package.loaded[BACKEND], locale_mod) then return false end
	if not admitted or locale_mod.current_locale() ~= locale then return false end
	local strings = locale_mod.all()
	return type(strings) == "table" and next(strings) ~= nil
end

--- Publishes one locale through the driver's setter, raising on refusal.
--- @param set_locale function The driver's setter: false refuses.
--- @param locale_mod table The backend.
--- @param locale string The locale to publish.
--- @param refused string The error raised when the setter refuses.
function M.publish(set_locale, locale_mod, locale, refused)
	if set_locale(locale) == false then error(refused, 2) end
	local strings = locale_mod.all()
	if type(strings) ~= "table" or next(strings) == nil then error("native locale strings are unavailable", 2) end
end

return M
