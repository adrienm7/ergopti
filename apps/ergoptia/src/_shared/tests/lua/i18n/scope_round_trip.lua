--- _shared/tests/lua/i18n/scope_round_trip.lua

--- ==============================================================================
--- MODULE: Scope Locale Round Trip
--- DESCRIPTION:
--- The publication of a locale over a capture and its restoration, asserted the
--- same way by the i18n scope tests of both Lua drivers.
--- ==============================================================================

--- Applies "de" over a capture taken on "fr", then restores it.
--- @param helpers table Driver test API.
--- @param i18n table Driver locale manager holding the capture's owner.
--- @param w table Fake world of the driver's i18n fixture.
--- @param owner table Transaction token.
--- @param receipt table Capture taken for that token.
return function(helpers, i18n, w, owner, receipt)
	helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), true)
	helpers.assert_eq({ i18n.get_locale(), w.current }, { "de", "de" })
	helpers.assert_eq(i18n.scope_restore(owner, receipt), true)
	helpers.assert_eq({ i18n.get_locale(), w.current }, { "fr", "fr" })
end
