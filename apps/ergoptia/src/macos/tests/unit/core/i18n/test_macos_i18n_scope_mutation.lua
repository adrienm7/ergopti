--- tests/unit/core/i18n/test_macos_i18n_scope_mutation.lua

--- ==============================================================================
--- MODULE: macOS i18n Scope Field Tests
--- DESCRIPTION:
--- The locale lent to the configuration scope: capture, publication,
--- restoration and the conditions that refuse it.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, token, KEY, LOCALE = fixture.with_i18n, fixture.token, fixture.KEY, fixture.LOCALE
local CORE = fixture.CORE





-- ======================================
-- ======================================
-- ======= 7/ Configuration scope =======
-- ======================================
-- ======================================

local assert_round_trip = require("tests.lua.i18n.scope_round_trip")

--- Runs the case over an initialised module with a fresh transaction token.
local function started(case)
	with_i18n({ settings = { [KEY] = "fr" } }, function(i18n, w)
		w.inject(i18n)
		i18n.init()
		w.clear()
		case(i18n, w, token())
	end)
end

local function captured(i18n, owner)
	assert(i18n.scope_acquire(owner), "acquire")
	return assert(i18n.scope_capture(owner), "capture")
end


--- Publication, restoration and refused values over a capture.
local function cases_scope_publication()
	helpers.it("publishes through the injector and restores the captured locale", function()
		started(function(i18n, w, owner)
			local receipt = captured(i18n, owner)
			assert_round_trip(helpers, i18n, w, owner, receipt)
			helpers.assert_eq(w.journal, { "inject de", "inject fr" })
		end)
	end)

	helpers.it("reads the neutral value as the system language", function()
		started(function(i18n, w, owner)
			local receipt = captured(i18n, owner)
			w.system = "de_DE"
			helpers.assert_eq(i18n.scope_apply(owner, receipt, ""), true)
			helpers.assert_eq(i18n.get_locale(), "de")
		end)
	end)

	helpers.it("refuses a value that is no known locale", function()
		for _, value in ipairs({ "xx", 4, false }) do
			started(function(i18n, w, owner)
				local receipt = captured(i18n, owner)
				helpers.assert_eq(i18n.scope_apply(owner, receipt, value), false)
				helpers.assert_eq(w.journal, {})
			end)
		end
	end)

	helpers.it("does not acknowledge an injector refusal", function()
		with_i18n({ settings = { [KEY] = "fr" } }, function(i18n, w)
			local refuse = false
			i18n.set_locale_injector(function(code)
				w.current = code
				if refuse then return false end
			end)
			i18n.init()
			local owner = token()
			local receipt = captured(i18n, owner)
			refuse = true
			helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), false)
			helpers.assert_eq(i18n.get_locale(), "fr")
		end)
	end)
end

--- Captures that no longer describe the backend, and readiness.
local function cases_scope_readiness()
	for _, case in ipairs({
		{ name = "the backend's locale moved", act = function(w) w.current = "en" end },
		{ name = "the core was replaced", act = function() package.loaded[CORE] = {} end },
		{ name = "the backend was replaced", act = function() package.loaded[LOCALE] = {} end },
		{ name = "the setter was replaced", act = function(w) w.locale_mod.set_locale = function() end end },
		{ name = "the getter was replaced", act = function(w)
			w.locale_mod.current_locale = function() return w.current end end },
		{ name = "the loader was replaced", act = function(w) w.locale_mod.all = function() return w.strings end end },
	}) do
		helpers.it("refuses to apply over a capture when " .. case.name, function()
			started(function(i18n, w, owner)
				local receipt = captured(i18n, owner)
				case.act(w)
				helpers.assert_eq(i18n.scope_apply(owner, receipt, "de"), false)
				helpers.assert_eq(w.journal, {})
			end)
		end)
	end

	helpers.it("is ready only with an injector, no pending reload, a known locale and its strings", function()
		with_i18n(nil, function(i18n)
			helpers.assert_eq(i18n.scope_acquire(token()), false, "no injector")
			i18n.set_locale_injector("text")
			helpers.assert_eq(i18n.scope_acquire(token()), false, "injector is no function")
		end)
		with_i18n({ table = { { code = "de", flag = "D", name = "Deutsch" } }, system = "" }, function(i18n, w)
			w.inject(i18n)
			i18n.init()
			helpers.assert_eq(i18n.get_locale(), "en")
			helpers.assert_eq(i18n.scope_acquire(token()), false, "unknown locale")
		end)
		started(function(i18n, w, owner)
			w.strings = {}
			helpers.assert_eq(i18n.scope_acquire(owner), false, "no strings")
			w.strings = { k = "v" }
			assert(i18n.set_locale("de"))
			w.current = "de"
			helpers.assert_eq(i18n.scope_acquire(owner), false, "a reload is pending")
			w.fire(1)
			helpers.assert_eq(i18n.scope_acquire(owner), true)
		end)
	end)
end

helpers.describe("macOS i18n: the field lent to the configuration scope", function()
	cases_scope_publication()
	cases_scope_readiness()
end)
