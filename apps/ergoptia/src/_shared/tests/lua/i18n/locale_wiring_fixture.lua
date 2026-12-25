--- _shared/tests/lua/i18n/locale_wiring_fixture.lua

--- ==============================================================================
--- MODULE: Locale Wiring Fixture
--- DESCRIPTION:
--- The recording logger and the shared surface every driver's locale wrapper
--- re-exports once the French catalogue is loaded.
--- ==============================================================================

local M = {}

--- A logger recording { level, ... } for each call.
--- @return table logger
--- @return table logs
function M.recording_logger()
	local logs, logger = {}, {}
	for _, level in ipairs({ "debug", "warn", "error" }) do
		logger[level] = function(...) logs[#logs + 1] = { level, ... } end
	end
	return logger, logs
end

--- Switches to German and asserts every re-exported answer and log line.
--- @param helpers table The driver's test helpers.
--- @param Locale table The driver's wrapper over the fr, en and de fixtures.
--- @param logs table The recording logger's lines.
function M.assert_surface(helpers, Locale, logs)
	Locale.set_locale("de")
	helpers.assert_eq(Locale.current_locale(), "de")
	helpers.assert_eq(Locale.has("both"), true)
	helpers.assert_eq(Locale.has("en_only"), false)
	helpers.assert_eq(Locale.all(), { both = "beide" })
	helpers.assert_eq(Locale.catalogue(), { both = "beide", en_only = "only en", fr_only = "seul" })
	Locale.set_display_provider(function(text, key) return key .. "=" .. text end)
	helpers.assert_eq(Locale.get("both"), "both=beide")
	helpers.assert_eq(Locale.missing("gone"), "gone")
	helpers.assert_eq(logs, {
		{ "debug", "locale", "Locale '%s' loaded (%d key(s)).", "fr", 2 },
		{ "debug", "locale", "Locale '%s' loaded (%d key(s)).", "de", 1 },
		{ "debug", "locale", "Locale '%s' loaded (%d key(s)).", "en", 2 },
		{ "warn", "i18n", "No translation for '%s' in the active locale, en or fr — the raw key is displayed.", "gone" },
	})
end

return M
