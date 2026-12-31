--- tests/unit/core/i18n/test_macos_i18n_mutation.lua

--- ==============================================================================
--- MODULE: macOS i18n Module Tests
--- DESCRIPTION:
--- Exact behaviour of the macOS locale manager: the system and saved language,
--- init, lookups, adoption and a committed switch with its single reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, joined, switched, OPEN = fixture.with_i18n, fixture.joined, fixture.switched, fixture.OPEN
local CLEAN, UNDO, KEY, FILES = fixture.CLEAN, fixture.UNDO, fixture.KEY, fixture.FILES
local TABLE = fixture.TABLE





-- =====================================
-- =====================================
-- ======= 1/ Language detection =======
-- =====================================
-- =====================================

helpers.describe("macOS i18n: system language", function()
	for _, case in ipairs({
		{ raw = "de_DE", code = "de" }, { raw = "en", code = "en" },
		{ raw = "nb_NO", code = "no" }, { raw = "nn_NO", code = "no" },
	}) do
		helpers.it("reads " .. case.raw .. " as " .. case.code, function()
			with_i18n({ system = case.raw }, function(i18n, w)
				helpers.assert_eq(i18n.detect_system_locale(), case.code)
				helpers.assert_eq(w.logs, { "debug detect_system_locale: '" .. case.raw .. "' → '" .. case.code .. "'." })
			end)
		end)
	end

	for _, raw in ipairs({ "ja_JP", "DE_de", "d_de", "_de" }) do
		helpers.it("does not support " .. raw, function()
			with_i18n({ system = raw }, function(i18n, w)
				helpers.assert_eq(i18n.detect_system_locale(), "en")
				helpers.assert_eq(w.logs,
					{ "debug detect_system_locale: '" .. raw .. "' not in supported list — falling back to 'en'." })
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "no hs.host", act = function(w) w.hs.host = nil end },
		{ name = "no hs.host.locale", act = function(w) w.hs.host = {} end },
		{ name = "no current()", act = function(w) w.hs.host.locale = { current = "fr_FR" } end },
		{ name = "a raising current()", act = function(w) w.hs.host.locale.current = function() error("x") end end },
		{ name = "an answer that is no text", act = function(w) w.system = 12 end },
		{ name = "an empty answer", act = function(w) w.system = "" end, said = "'' not in supported list" },
	}) do
		helpers.it("falls back to the shared language with " .. case.name, function()
			with_i18n(nil, function(i18n, w)
				case.act(w)
				local locales = require("core.text._generated.identifiers").locales
				local saved = locales.system_fallback
				locales.system_fallback = "zz"
				local code = i18n.detect_system_locale()
				locales.system_fallback = saved
				helpers.assert_eq(code, "zz")
				helpers.assert_eq(w.logs, { "debug detect_system_locale: " .. (case.said or "API unavailable") .. " — falling back to 'zz'." })
			end)
		end)
	end
end)

helpers.describe("macOS i18n: languages of the system settings", function()
	helpers.it("names them in their order", function()
		with_i18n(nil, function(i18n, w)
			w.hs.host.locale.preferredLanguages = function() return { "fr-FR", "en-US" } end
			helpers.assert_eq(i18n.system_locales(), { "fr-FR", "en-US" })
		end)
	end)

	for _, case in ipairs({
		{ name = "no hs.host", act = function(w) w.hs.host = nil end },
		{ name = "no hs.host.locale", act = function(w) w.hs.host = {} end },
		{ name = "no preferredLanguages()", act = function(w) w.hs.host.locale.preferredLanguages = nil end },
		{ name = "a raising preferredLanguages()", act = function(w) w.hs.host.locale.preferredLanguages = function() error("x") end end },
		{ name = "an answer that is no list", act = function(w) w.hs.host.locale.preferredLanguages = function() return "fr" end end },
	}) do
		helpers.it("names none with " .. case.name, function()
			with_i18n(nil, function(i18n, w)
				case.act(w)
				helpers.assert_eq(i18n.system_locales(), {})
			end)
		end)
	end
end)

helpers.describe("macOS i18n: init", function()
	helpers.it("shows French before init", function()
		with_i18n(nil, function(i18n) helpers.assert_eq(i18n.get_locale(), "fr") end)
	end)

	helpers.it("adopts the saved locale and hands it to the backend", function()
		with_i18n({ settings = { [KEY] = "de" }, system = "en_GB" }, function(i18n, w)
			w.inject(i18n)
			helpers.assert_eq(i18n.init(), nil)
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.journal, { "inject de" })
			helpers.assert_eq(w.logs, { "trace Initialising i18n…", "done i18n initialised (locale: 'de')." })
		end)
	end)

	for _, case in ipairs({ { saved = "xx", warned = "xx" }, { saved = 7, warned = "7" } }) do
		helpers.it("warns about the saved value " .. case.warned .. " and follows the system", function()
			with_i18n({ settings = { [KEY] = case.saved }, system = "de_DE" }, function(i18n, w)
				i18n.init()
				helpers.assert_eq(i18n.get_locale(), "de")
				helpers.assert_eq(w.logs[3],
					"warn Persisted locale '" .. case.warned .. "' is unavailable — using the system locale 'de'.")
				helpers.assert_eq(#w.logs, 4)
			end)
		end)
	end

	for _, saved in ipairs({ "absent", "" }) do
		helpers.it("follows the system silently when the saved value is " .. saved, function()
			local settings = {}
			if saved ~= "absent" then settings[KEY] = saved end
			with_i18n({ settings = settings, system = "de_DE" }, function(i18n, w)
				i18n.init()
				helpers.assert_eq(i18n.get_locale(), "de")
				helpers.assert_eq(#w.logs, 3, "no warning")
			end)
		end)
	end
end)

helpers.describe("macOS i18n: lookups and rows", function()
	helpers.it("answers the translation, the miss answer and a strict has()", function()
		with_i18n({ translations = { a = "A", empty = "", yes = true, t = "{2}+{1} {3}" } }, function(i18n)
			helpers.assert_eq(i18n.get("a"), "A")
			helpers.assert_eq(i18n.get("empty"), "?empty")
			helpers.assert_eq(i18n.get("none"), "?none")
			helpers.assert_eq(i18n.has("yes"), true)
			helpers.assert_eq(i18n.has("a"), false)
			helpers.assert_eq(i18n.has("none"), false)
			helpers.assert_eq({ i18n.format("t", "x", 5) }, { "5+x {3}" })
			helpers.assert_eq(i18n.decorate_section("T"), "<T>")
			helpers.assert_eq(i18n.section("a"), "<A>")
		end)
	end)

	helpers.it("formats two-digit positions and returns a non-text answer as is", function()
		with_i18n({ translations = { t = "{10}{1}" } }, function(i18n)
			helpers.assert_eq(i18n.format("t", 1, 2, 3, 4, 5, 6, 7, 8, 9, "ten"), "ten1")
			local row = { "row" }
			i18n.get = function() return row end
			helpers.assert_true(rawequal(i18n.format("t", "x"), row))
		end)
	end)

	helpers.it("lists a copy of the locales and the menu rows in table order", function()
		with_i18n(nil, function(i18n, w)
			local copy = i18n.get_sorted_locales()
			helpers.assert_eq(copy, i18n.locales())
			helpers.assert_eq(rawequal(copy, i18n.locales()), false)
			helpers.assert_true(rawequal(i18n.locales(), package.loaded[TABLE]))
			local rows = i18n.build_language_menu_items()
			local seen = {}
			for _, row in ipairs(rows) do seen[#seen + 1] = { row.label, row.checked } end
			helpers.assert_eq(seen, { { "D Deutsch", false }, { "E English", false }, { "F Français", true }, { "N Norsk", false } })
			helpers.assert_eq(w.journal, {})
			rows[1].action()
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.journal, switched("de"))
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ In-memory adoption =======
-- =====================================
-- =====================================

helpers.describe("macOS i18n: adopting without reload", function()
	helpers.it("adopts a saved locale that differs", function()
		with_i18n({ settings = { [KEY] = "de" } }, function(i18n, w)
			w.inject(i18n)
			helpers.assert_eq(i18n.adopt_saved_locale(), true)
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.journal, { "inject de" })
			helpers.assert_eq(w.logs, { "info Locale 'de' from config.toml wins at start." })
			helpers.assert_eq(i18n.adopt_saved_locale(), false)
			helpers.assert_eq(w.journal, { "inject de" })
		end)
	end)

	for _, saved in ipairs({ "absent", "fr", "xx", 4 }) do
		helpers.it("adopts nothing from the saved value " .. tostring(saved), function()
			local settings = {}
			if saved ~= "absent" then settings[KEY] = saved end
			with_i18n({ settings = settings }, function(i18n, w)
				w.inject(i18n)
				helpers.assert_eq(i18n.adopt_saved_locale(), false)
				helpers.assert_eq(i18n.get_locale(), "fr")
				helpers.assert_eq(w.journal, {})
			end)
		end)
	end

	helpers.it("changes memory and backend only, and works without an injector", function()
		with_i18n(nil, function(i18n, w)
			i18n.set_locale_no_reload("en")
			helpers.assert_eq(i18n.get_locale(), "en")
			w.inject(i18n)
			i18n.set_locale_no_reload("de")
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.journal, { "inject de" })
			helpers.assert_eq(i18n.set_locale_no_reload("xx"), nil)
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.logs, { "warn Unknown locale 'xx' — ignoring." })
			helpers.assert_eq(w.journal, { "inject de" })
		end)
		with_i18n({ settings = { [KEY] = "de" } }, function(i18n)
			helpers.assert_eq(i18n.adopt_saved_locale(), true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Committed change =======
-- ===================================
-- ===================================

--- Committed switches and their reload.
local function cases_commit_and_reload()
	helpers.it("journals the whole transaction, then reloads once", function()
		with_i18n(nil, function(i18n, w)
			helpers.assert_eq(i18n.set_locale("de"), true)
			helpers.assert_eq(w.journal, switched("de"))
			helpers.assert_eq(w.logs, { "start Switching locale to 'de'…" })
			helpers.assert_eq(w.published.path, "/cfg/config.toml.locale-101-1.settings")
			helpers.assert_eq(w.published.updates, { i18n_locale = { present = true, value = "de" } })
			helpers.assert_true(rawequal(w.published.files, package.loaded[FILES]))
			helpers.assert_eq(w.encoded, { format = "ergopti-owned-settings-v1", cells = { "cell" } })
			helpers.assert_eq(w.files, {})
			w.clear()
			w.fire(1)
			helpers.assert_eq(w.journal, { "reload" })
			helpers.assert_eq(w.logs, { "success Locale set to 'de' — reloading." })
			w.clear()
			w.fire(1)
			helpers.assert_eq(w.journal, {}, "a delivery of a consumed timer is ignored")
		end)
	end)

	helpers.it("numbers each backup", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.persist_locale("de"))
			assert(i18n.persist_locale("en"))
			helpers.assert_eq(w.published.path, "/cfg/config.toml.locale-102-2.settings")
		end)
	end)

	helpers.it("reloads once even when its spent timer cannot be stopped", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.clear()
			w.answer("cancel", false)
			w.timers[1].callback()
			helpers.assert_eq(w.journal, { "cancel 1", "reload" })
			helpers.assert_eq(w.logs, { "warn Locale reload timer has fired and could not be stopped; reloading anyway.",
				"success Locale set to 'de' — reloading." })
			w.clear()
			w.timers[1].callback()
			helpers.assert_eq(w.journal, {}, "a consumed timer never reloads twice")
		end)
	end)

	helpers.it("cancels the pending reload before arming the next one", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.clear()
			helpers.assert_eq(i18n.set_locale("en"), true)
			helpers.assert_eq(w.journal,
				joined(OPEN, { "rewrite script.locale en", "cancel 1", "after 0.15 ok", "publish en true", "verify" }, CLEAN))
			w.clear()
			w.timers[1].callback()
			helpers.assert_eq(w.journal, {}, "the replaced reload does nothing")
			w.fire(2)
			helpers.assert_eq(w.journal, { "reload" })
		end)
	end)

	helpers.it("skips only a choice both shown and saved", function()
		with_i18n({ settings = { [KEY] = "fr" } }, function(i18n, w)
			helpers.assert_eq(i18n.set_locale("fr"), true)
			helpers.assert_eq(w.journal, joined(OPEN, { "release", "forget" }))
			helpers.assert_eq(w.logs, {})
			w.clear()
			helpers.assert_eq(i18n.set_locale("de"), true)
			helpers.assert_eq(w.journal, switched("de"))
			w.settings[KEY] = "en"
			w.clear()
			helpers.assert_eq(i18n.set_locale("de"), true)
			helpers.assert_eq(w.journal[3], "rewrite script.locale de", "shown but not saved")
			w.clear()
			helpers.assert_eq(i18n.set_locale("en"), true)
			helpers.assert_eq(w.journal[3], "rewrite script.locale en")
		end)
	end)
end

--- Persistence without reload and unknown codes.
local function cases_commit_persistence()
	helpers.it("persists without changing memory or arming a reload", function()
		with_i18n(nil, function(i18n, w)
			helpers.assert_eq(i18n.persist_locale("de"), true)
			helpers.assert_eq(w.journal,
				joined(OPEN, { "rewrite script.locale de", "publish de true", "verify" }, CLEAN))
			helpers.assert_eq(w.logs, { "debug Locale 'de' persisted to settings (no reload)." })
			helpers.assert_eq(i18n.get_locale(), "fr")
		end)
	end)

	for _, case in ipairs({ { setter = "set_locale", prefix = "Unknown locale" },
		{ setter = "persist_locale", prefix = "persist_locale: unknown locale" } }) do
		helpers.it(case.setter .. " refuses an unknown code with a warning", function()
			with_i18n(nil, function(i18n, w)
				helpers.assert_eq(i18n[case.setter]("xx"), false)
				helpers.assert_eq(w.journal, joined(OPEN, UNDO))
				helpers.assert_eq(w.logs, { "warn " .. case.prefix .. " 'xx' — ignoring." })
			end)
		end)
	end
end

helpers.describe("macOS i18n: a committed switch", function()
	cases_commit_and_reload()
	cases_commit_persistence()
end)
