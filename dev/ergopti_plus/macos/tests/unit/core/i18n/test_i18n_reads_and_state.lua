--- tests/unit/core/i18n/test_i18n_reads_and_state.lua

--- ==============================================================================
--- MODULE: i18n Reads and In-memory State Tests
--- DESCRIPTION:
--- Pins the exact results of locale detection, lookup, formatting, the language
--- menu rows and the three in-memory locale changes (init, adopt, no reload),
--- each on both sides of its refusal. A wrong branch here shows the menu in the
--- wrong language or prints a raw placeholder to the user.
--- ==============================================================================

local helpers = require("tests.helpers")

local with_i18n = require("tests.support.core.i18n.reads_fixture").with_i18n

helpers.describe("i18n: system locale detection", function()
	local cases = {
		{ "fr_FR", "fr" }, { "en_GB", "en" }, { "de_AT", "de" }, { "pt", "pt" },
		{ "nb_NO", "no" }, { "nn_NO", "no" }, { "zz_ZZ", "en" }, { "FR_FR", "en" }, { "f", "en" },
		{ "", "en" }, { 42, "en" },
	}
	for _, case in ipairs(cases) do
		helpers.it("maps " .. tostring(case[1]) .. " to " .. case[2], function()
			with_i18n({ system = case[1] }, function(f)
				helpers.assert_eq(f.i18n.detect_system_locale(), case[2])
			end)
		end)
	end

	helpers.it("falls back to English without a usable locale API", function()
		local hosts = {
			false, {}, { locale = {} }, { locale = { current = "fr_FR" } },
			{ locale = { current = function() error("native refused") end } },
		}
		for _, host in ipairs(hosts) do
			with_i18n({ host = host }, function(f)
				helpers.assert_eq(f.i18n.detect_system_locale(), "en")
			end)
		end
	end)
end)

helpers.describe("i18n: init", function()
	helpers.it("starts in French until initialised", function()
		with_i18n({}, function(f) helpers.assert_eq(f.i18n.get_locale(), "fr") end)
	end)

	local cases = {
		{ name = "a saved known locale wins over the system", saved = "de", want = "de", warns = 0 },
		{ name = "nothing saved takes the system one", saved = nil, want = "es", warns = 0 },
		{ name = "an empty saved value is the neutral one", saved = "", want = "es", warns = 0 },
		{ name = "an unknown saved code warns", saved = "zz", want = "es", warns = 1 },
		{ name = "a saved non-string warns", saved = 3, want = "es", warns = 1 },
	}
	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_i18n({ saved = case.saved, system = "es_ES" }, function(f)
				f.inject()
				f.i18n.init()
				helpers.assert_eq(f.read_key, "i18n_locale")
				helpers.assert_eq(f.i18n.get_locale(), case.want)
				helpers.assert_eq(f.injected, { case.want })
				helpers.assert_eq(f.warns, case.warns)
			end)
		end)
	end

	helpers.it("works before any injector is wired", function()
		with_i18n({ saved = "it" }, function(f)
			f.i18n.init()
			helpers.assert_eq(f.i18n.get_locale(), "it")
		end)
	end)
end)

helpers.describe("i18n: adopting and setting in memory", function()
	helpers.it("adopts a saved locale that differs, once, and publishes it", function()
		with_i18n({ saved = "de" }, function(f)
			f.inject()
			helpers.assert_eq(f.i18n.adopt_saved_locale(), true)
			helpers.assert_eq(f.i18n.get_locale(), "de")
			helpers.assert_eq(f.i18n.adopt_saved_locale(), false)
			helpers.assert_eq(f.injected, { "de" })
		end)
	end)

	helpers.it("adopts without an injector", function()
		with_i18n({ saved = "de" }, function(f)
			helpers.assert_eq(f.i18n.adopt_saved_locale(), true)
			helpers.assert_eq(f.i18n.get_locale(), "de")
		end)
	end)

	for _, saved in ipairs({ "zz", "fr", 7, false }) do
		helpers.it("does not adopt " .. tostring(saved), function()
			with_i18n({ saved = saved }, function(f)
				f.inject()
				helpers.assert_eq(f.i18n.adopt_saved_locale(), false)
				helpers.assert_eq(f.i18n.get_locale(), "fr")
				helpers.assert_eq(f.injected, {})
			end)
		end)
	end

	helpers.it("sets a known locale in memory and publishes it", function()
		with_i18n({}, function(f)
			f.i18n.set_locale_no_reload("sv")
			helpers.assert_eq(f.i18n.get_locale(), "sv")
			f.inject()
			f.i18n.set_locale_no_reload("da")
			helpers.assert_eq(f.i18n.get_locale(), "da")
			helpers.assert_eq(f.injected, { "da" })
		end)
	end)

	helpers.it("ignores an unknown locale with a warning", function()
		with_i18n({}, function(f)
			f.inject()
			helpers.assert_nil(f.i18n.set_locale_no_reload("zz"))
			helpers.assert_eq(f.i18n.get_locale(), "fr")
			helpers.assert_eq(f.warns, 1)
			helpers.assert_eq(f.injected, {})
		end)
	end)
end)

helpers.describe("i18n: the scope holds the locale", function()
	helpers.it("refuses every ordinary change while a transaction holds it", function()
		with_i18n({ saved = "de" }, function(f)
			local strings = { a = "b" }
			local locale = package.loaded["core.i18n.engine.locale"]
			local current = "fr"
			locale.current_locale = function() return current end
			locale.all = function() return strings end
			locale.set_locale = function() end
			f.i18n.set_locale_injector(function(code)
				f.injected[#f.injected + 1] = code
				current = code
			end)
			local owner = { pending = function() return false end }
			helpers.assert_eq(f.i18n.scope_acquire(owner), true)

			helpers.assert_eq(f.i18n.init(), false)
			helpers.assert_eq(f.i18n.adopt_saved_locale(), false)
			helpers.assert_eq(f.i18n.set_locale_no_reload("sv"), false)
			helpers.assert_eq(f.i18n.set_locale_injector(function() end), false)
			helpers.assert_eq(f.i18n.get_locale(), "fr")
			helpers.assert_eq(f.injected, {})

			helpers.assert_eq(f.i18n.scope_release(owner), true)
			helpers.assert_eq(f.i18n.adopt_saved_locale(), true)
		end)
	end)
end)

helpers.describe("i18n: lookup and formatting", function()
	helpers.it("returns the string, and the shared miss answer for nil or empty", function()
		with_i18n({}, function(f)
			f.strings.a, f.strings.empty = "Bonjour", ""
			helpers.assert_eq(f.i18n.get("a"), "Bonjour")
			helpers.assert_eq(f.i18n.get("empty"), "missing:empty")
			helpers.assert_eq(f.i18n.get("none"), "missing:none")
		end)
	end)

	helpers.it("has() is a strict boolean", function()
		with_i18n({}, function(f)
			for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
				f.has_answer = case[1]
				helpers.assert_eq(f.i18n.has("k"), case[2])
			end
		end)
	end)

	helpers.it("substitutes numbered placeholders only for the values given", function()
		with_i18n({}, function(f)
			f.strings.t = "{1}/{2}/{3}/{0}/{01}"
			helpers.assert_eq(f.i18n.format("t", "x", "y"), "x/y/{3}/{0}/{01}")
			helpers.assert_eq(f.i18n.format("t", nil, 5), "nil/5/{3}/{0}/{01}")
			f.strings.u = "{2} {1}"
			helpers.assert_eq(f.i18n.format("u", "{2}", "b"), "b {2}")
			f.strings.n = "{10}{1}"
			helpers.assert_eq(f.i18n.format("n", 1, 2, 3, 4, 5, 6, 7, 8, 9, "ten"), "ten1")
		end)
	end)

	helpers.it("returns a non-string translation as it is", function()
		with_i18n({}, function(f)
			local value = {}
			f.strings.t = value
			helpers.assert_true(rawequal(f.i18n.format("t", "x"), value))
		end)
	end)

	helpers.it("decorates section titles", function()
		with_i18n({}, function(f)
			f.strings.s = "Titre"
			helpers.assert_eq(f.i18n.decorate_section("Titre"), "— Titre —")
			helpers.assert_eq(f.i18n.section("s"), "— Titre —")
		end)
	end)
end)

helpers.describe("i18n: locale list and language menu", function()
	helpers.it("copies the canonical order", function()
		with_i18n({}, function(f)
			local canonical = require("_generated.locale_table")
			local sorted = f.i18n.get_sorted_locales()
			helpers.assert_true(not rawequal(sorted, canonical))
			helpers.assert_eq(sorted, canonical)
			helpers.assert_true(rawequal(f.i18n.locales(), canonical))
		end)
	end)

	helpers.it("builds one row per locale with only the active one checked", function()
		with_i18n({}, function(f)
			f.i18n.set_locale_no_reload("de")
			local chosen
			f.i18n.set_locale = function(code) chosen = code end
			local rows, locales = f.i18n.build_language_menu_items(), f.i18n.locales()
			helpers.assert_eq(#rows, #locales)
			for index, loc in ipairs(locales) do
				helpers.assert_eq(rows[index].label, loc.flag .. " " .. loc.name)
				helpers.assert_eq(rows[index].checked, loc.code == "de")
				rows[index].action()
				helpers.assert_eq(chosen, loc.code)
			end
		end)
	end)
end)

return true
