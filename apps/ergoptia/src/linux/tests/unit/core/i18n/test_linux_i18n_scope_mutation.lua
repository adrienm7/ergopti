--- tests/unit/core/i18n/test_linux_i18n_scope_mutation.lua

--- ==============================================================================
--- MODULE: Linux i18n Setter And Scope Tests
--- DESCRIPTION:
--- Choosing a locale, and the locale field lent to the configuration scope.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, files, token, LOCALE = fixture.with_i18n, fixture.files, fixture.token, fixture.LOCALE
local CORE = fixture.CORE





-- ==========================
-- ==========================
-- ======= 5/ Setters =======
-- ==========================
-- ==========================

--- Runs the case over an initialised module with its logs cleared.
local function started_for_choice(setup, case)
	setup = setup or {}
	setup.store = setup.store or { locale = "fr" }
	with_i18n(setup, function(i18n, w)
		i18n.init()
		w.logs = {}
		case(i18n, w)
	end)
end


--- Setters, their refusals and the choices they skip.
local function cases_choice()
	helpers.it("commits an available code through the scope owner and says so", function()
		started_for_choice(nil, function(i18n, w)
			helpers.assert_eq(i18n.persist_locale("de"), true)
			helpers.assert_eq(w.edits, { "de" })
			helpers.assert_eq(w.logs, { { "info", "i18n", "Locale set to 'de' (persisted)." } })
			helpers.assert_eq(i18n.persist_locale("fr"), true, "the same locale still needs a storage answer")
			helpers.assert_eq(w.edits, { "de", "fr" })
		end)
	end)

	helpers.it("reports a refused commit", function()
		started_for_choice({ commit = false }, function(i18n, w)
			helpers.assert_eq(i18n.persist_locale("de"), false)
			helpers.assert_eq(w.logs, { { "error", "i18n", "Locale 'de' was not committed." } })
		end)
	end)

	helpers.it("warns about an unavailable code and ignores what is no code", function()
		started_for_choice(nil, function(i18n, w)
			helpers.assert_eq(i18n.persist_locale("xx"), false)
			helpers.assert_eq(i18n.persist_locale(""), false)
			helpers.assert_eq(i18n.persist_locale(nil), false)
			helpers.assert_eq(i18n.persist_locale(4), false)
			helpers.assert_eq(w.edits, {})
			helpers.assert_eq(w.logs, { { "warn", "i18n", "set_locale('xx'): locale not available — ignored." } })
		end)
	end)

	helpers.it("skips only a choice that is both shown and saved", function()
		started_for_choice(nil, function(i18n, w)
			helpers.assert_eq(i18n.set_locale("fr"), true)
			helpers.assert_eq(w.edits, {})
			helpers.assert_eq(i18n.set_locale("de"), true)
			helpers.assert_eq(w.edits, { "de" })
			w.store.locale = "de"
			helpers.assert_eq(i18n.set_locale("de"), true, "saved but not shown")
			helpers.assert_eq(w.edits, { "de", "de" })
			w.store.locale = nil
			helpers.assert_eq(i18n.set_locale("fr"), true, "shown but not saved")
			helpers.assert_eq(w.edits, { "de", "de", "fr" })
		end)
	end)

	helpers.it("refuses every change while the previous one is unsettled", function()
		started_for_choice({ retry = false }, function(i18n, w)
			helpers.assert_eq(i18n.persist_locale("de"), false)
			helpers.assert_eq(i18n.set_locale("fr"), false)
			helpers.assert_eq(i18n.set_locale("de"), false)
			helpers.assert_eq(w.edits, {})
			helpers.assert_eq(w.logs, {})
		end)
	end)

	helpers.it("refuses every change while a transaction holds the locale", function()
		started_for_choice(nil, function(i18n, w)
			local owner = token()
			helpers.assert_eq(i18n.scope_acquire(owner), true)
			helpers.assert_eq(i18n.init(), false)
			helpers.assert_eq(i18n.persist_locale("de"), false)
			helpers.assert_eq(i18n.set_locale("fr"), false)
			helpers.assert_eq(i18n.set_locale_injector(function() end), false)
			helpers.assert_eq(w.edits, {})
			helpers.assert_eq(w.logs, {})
			helpers.assert_eq(i18n.scope_release(owner), true)
			helpers.assert_eq(i18n.set_locale_injector(function() end), nil)
		end)
	end)
end

helpers.describe("Linux i18n: choosing a locale", function()
	cases_choice()
end)





-- ======================================
-- ======================================
-- ======= 6/ Configuration scope =======
-- ======================================
-- ======================================

local assert_round_trip = require("tests.lua.i18n.scope_round_trip")

--- Runs the case over an initialised module with a fresh transaction token.
local function started_for_scope(setup, case)
	setup = setup or {}
	setup.store = setup.store or { locale = "fr" }
	with_i18n(setup, function(i18n, w)
		i18n.init()
		w.set = {}
		case(i18n, w, token())
	end)
end

local function captured(i18n, owner)
	assert(i18n.scope_acquire(owner), "acquire")
	return assert(i18n.scope_capture(owner), "capture")
end


--- Publication, restoration, refused values and refused publications.
local function cases_scope_publication()
	helpers.it("publishes a locale and restores the captured one", function()
		started_for_scope(nil, function(i18n, w, owner)
			local receipt = captured(i18n, owner)
			assert_round_trip(helpers, i18n, w, owner, receipt)
			helpers.assert_eq(w.set, { "de", "fr" })
		end)
	end)

	helpers.it("reads the neutral value as the session language", function()
		started_for_scope({ env = { LANG = "de_DE" } }, function(i18n, w, owner)
			local receipt = captured(i18n, owner)
			helpers.assert_eq(i18n.scope_apply(owner, receipt, ""), true)
			helpers.assert_eq({ i18n.get_locale(), w.current }, { "de", "de" })
		end)
	end)

	helpers.it("refuses a value with no catalogue without publishing", function()
		for _, value in ipairs({ "xx", 4, false }) do
			started_for_scope(nil, function(i18n, w, owner)
				local receipt = captured(i18n, owner)
				helpers.assert_eq(i18n.scope_apply(owner, receipt, value), false)
				helpers.assert_eq(w.set, {})
				helpers.assert_eq(i18n.get_locale(), "fr")
			end)
		end
	end)

	for _, case in ipairs({
		{ name = "the setter refuses", act = function(w) w.answer = false end },
		{ name = "the setter does not switch", act = function(w) w.stuck = true end },
		{ name = "the new locale has no strings", act = function(w) w.empty = "de" end },
	}) do
		helpers.it("does not acknowledge a publication when " .. case.name, function()
			started_for_scope(nil, function(i18n, w, owner)
				local inner = w.locale_mod.set_locale
				w.locale_mod.set_locale = function(code)
					if not w.stuck then inner(code) end
					w.strings = code == w.empty and {} or { k = "v" }
					return w.answer
				end
				local receipt = captured(i18n, owner)
				case.act(w)
				helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), false)
				w.answer, w.stuck, w.empty = nil, false, nil
				helpers.assert_eq(i18n.scope_restore(owner, receipt), true, "the transaction can compensate")
				helpers.assert_eq({ i18n.get_locale(), w.current }, { "fr", "fr" })
			end)
		end)
	end
end

--- Captures that no longer describe the backend.
local function cases_scope_stale_captures()
	for _, case in ipairs({
		{ name = "the backend's locale moved", act = function(w) w.current = "en" end },
		{ name = "the core was replaced", act = function() package.loaded[CORE] = {} end },
		{ name = "the backend was replaced", act = function(w) package.loaded[LOCALE] = { set_locale = w.locale_mod.set_locale } end },
		{ name = "the setter was replaced", act = function(w) local f = w.locale_mod.set_locale
			w.locale_mod.set_locale = function(code) return f(code) end end },
		{ name = "the getter was replaced", act = function(w)
			w.locale_mod.current_locale = function() return w.current end end },
		{ name = "the loader was replaced", act = function(w) w.locale_mod.all = function() return w.strings end end },
	}) do
		helpers.it("refuses to apply over a capture when " .. case.name, function()
			started_for_scope(nil, function(i18n, w, owner)
				local receipt = captured(i18n, owner)
				case.act(w)
				helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), false)
				helpers.assert_eq(w.set, {})
			end)
		end)
	end
end

--- Captures dropped by a later change, and readiness.
local function cases_scope_lifetime()
	for _, case in ipairs({
		{ name = "a later setter call", act = function(i18n) i18n.set_locale("fr") end },
		{ name = "a later persisted choice", act = function(i18n) i18n.persist_locale("fr") end },
		{ name = "a later init", act = function(i18n) i18n.init() end },
		{ name = "a later injector", act = function(i18n) i18n.set_locale_injector(nil) end },
	}) do
		helpers.it("drops a capture after " .. case.name, function()
			started_for_scope(nil, function(i18n, w, owner)
				local receipt = captured(i18n, owner)
				assert(i18n.scope_release(owner))
				case.act(i18n)
				assert(i18n.scope_acquire(owner))
				helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), false)
				helpers.assert_eq(w.set, {})
			end)
		end)
	end

	helpers.it("keeps a capture when the list is only read", function()
		started_for_scope(nil, function(i18n, w, owner)
			local receipt = captured(i18n, owner)
			assert(i18n.scope_release(owner))
			i18n.list_locales()
			assert(i18n.scope_acquire(owner))
			helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), true)
			helpers.assert_eq(w.set, { "de" })
		end)
	end)

	helpers.it("is ready with a single catalogue", function()
		started_for_scope({ entries = files("fr.json") }, function(i18n, _, owner)
			helpers.assert_eq(i18n.scope_acquire(owner), true)
		end)
	end)

	helpers.it("is ready only initialised, on an available locale, over a loaded backend", function()
		with_i18n(nil, function(i18n)
			helpers.assert_eq(i18n.scope_acquire(token()), false, "not initialised")
		end)
		-- The session fallback "en" has no catalogue here.
		with_i18n({ entries = files("de.json"), order = false }, function(i18n, w)
			i18n.init()
			helpers.assert_eq(i18n.get_locale(), "en")
			helpers.assert_eq(w.current, "en")
			helpers.assert_eq(i18n.scope_acquire(token()), false, "locale without catalogue")
		end)
		started_for_scope(nil, function(i18n, w, owner)
			w.strings = {}
			helpers.assert_eq(i18n.scope_acquire(owner), false, "no strings")
			w.strings, w.current = { k = "v" }, "de"
			helpers.assert_eq(i18n.scope_acquire(owner), false, "backend on another locale")
			w.current = "fr"
			helpers.assert_eq(i18n.scope_acquire(owner), true)
		end)
	end)
end

helpers.describe("Linux i18n: the field lent to the configuration scope", function()
	cases_scope_publication()
	cases_scope_stale_captures()
	cases_scope_lifetime()
end)
