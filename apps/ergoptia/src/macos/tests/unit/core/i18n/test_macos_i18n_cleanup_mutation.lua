--- tests/unit/core/i18n/test_macos_i18n_cleanup_mutation.lua

--- ==============================================================================
--- MODULE: macOS i18n Retained Cleanup Tests
--- DESCRIPTION:
--- Storage and configuration cleanup that does not finish at once, and the
--- changes it blocks until it does.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, token, joined, OPEN = fixture.with_i18n, fixture.token, fixture.joined, fixture.OPEN
local CLEAN, UNDO, KEY, STORAGE = fixture.CLEAN, fixture.UNDO, fixture.KEY, fixture.STORAGE





-- ===================================
-- ===================================
-- ======= 5/ Retained cleanup =======
-- ===================================
-- ===================================

--- Cleanup steps that refuse once and resume.
local function cases_resumed_cleanup()
	--- Each step refuses once; the retry resumes after the last finished step.
	for _, case in ipairs({
		{ port = "release", answer = false, first = { "release" }, retry = CLEAN },
		{ port = "release", answer = "raise", first = { "release" }, retry = CLEAN },
		{ port = "forget", answer = false, first = { "release", "forget" }, retry = { "forget", "read", "remove" } },
		{ port = "read", answer = "error", first = { "release", "forget", "read" }, retry = { "read", "remove" } },
		{ port = "remove", answer = false, first = CLEAN, retry = { "read", "remove" } },
		{ port = "remove", answer = "retry", first = CLEAN, retry = { "retry-cleanup", "read" } },
	}) do
		helpers.it("keeps the commit and resumes when " .. case.port .. " answers " .. tostring(case.answer), function()
			with_i18n(nil, function(i18n, w)
				w.inject(i18n)
				w.answer(case.port, case.answer)
				helpers.assert_eq(i18n.persist_locale("de"), true)
				helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale de", "publish de true", "verify" }, case.first))
				helpers.assert_eq(w.logs, { "debug Locale 'de' persisted to settings (no reload).",
					"error Committed locale settings cleanup remains pending." })
				w.clear()
				helpers.assert_eq(i18n.init(), false, "pending cleanup blocks every change")
				helpers.assert_eq(i18n.adopt_saved_locale(), false)
				helpers.assert_eq(i18n.set_locale_no_reload("en"), false)
				helpers.assert_eq(i18n.set_locale_injector(function() end), false)
				helpers.assert_eq(i18n.scope_acquire(token()), false)
				helpers.assert_eq(w.journal, {})
				helpers.assert_eq(i18n.persist_locale("en"), true)
				helpers.assert_eq(w.journal, joined(case.retry, OPEN,
					{ "rewrite script.locale en", "publish en true", "verify" }, CLEAN))
				helpers.assert_eq(w.files, {})
			end)
		end)
	end

	helpers.it("keeps a backup whose content is not its own", function()
		with_i18n(nil, function(i18n, w)
			w.on("publish", function() w.files[w.published.path] = "other bytes" end)
			helpers.assert_eq(i18n.persist_locale("de"), true)
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal, { "read", "read" }, "once before the change, once to compensate it")
			w.files = {}
			helpers.assert_eq(i18n.persist_locale("en"), true)
		end)
	end)

	helpers.it("keeps the retry of a removal until it succeeds", function()
		with_i18n(nil, function(i18n, w)
			w.answer("remove", "retry")
			assert(i18n.persist_locale("de"))
			w.answer("cleanup", false, false, true)
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal, { "retry-cleanup", "retry-cleanup" })
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), true)
			helpers.assert_eq({ w.journal[1], w.journal[2], w.journal[3] }, { "retry-cleanup", "read", "acquire i18n_locale" })
		end)
	end)

	helpers.it("does not restore a committed choice on a later attempt", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false, false)
			assert(i18n.persist_locale("de"))
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal, { "release", "release", "forget", "read", "remove" })
		end)
	end)
end

--- Restores that must settle before the next change.
local function cases_refused_restore()
	helpers.it("retries a refused restore before releasing, and restores only once", function()
		with_i18n(nil, function(i18n, w)
			w.answer("publish", false)
			w.answer("restore", false)
			helpers.assert_eq(i18n.persist_locale("de"), false)
			helpers.assert_eq(w.journal,
				joined(OPEN, { "rewrite script.locale de", "publish de true", "restore", "unrewrite de" }))
			helpers.assert_eq(w.logs, { "error Locale persistence without reload was refused; selection remains unsaved.",
				"error Locale settings rollback remains pending." })
			w.clear()
			w.answer("release", false, false)
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal, { "restore", "release", "release" })
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), true)
			helpers.assert_eq({ w.journal[1], w.journal[2] }, { "release", "forget" })
		end)
	end)

	helpers.it("waits for the same storage backend", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false)
			assert(i18n.persist_locale("de"))
			local backend = package.loaded[STORAGE]
			package.loaded[STORAGE] = {}
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal, {})
			package.loaded[STORAGE] = backend
			helpers.assert_eq(i18n.persist_locale("en"), true)
		end)
	end)

	for _, answer in ipairs({ false, "raise" }) do
		helpers.it("blocks changes until the config restore succeeds (" .. tostring(answer) .. ")", function()
			with_i18n(nil, function(i18n, w)
				w.inject(i18n)
				w.answer("publish", false)
				w.answer("unrewrite", answer, answer, answer)
				helpers.assert_eq(i18n.persist_locale("de"), false)
				helpers.assert_eq(w.logs[2], "error Locale config rollback remains pending; another locale change is blocked.")
				w.clear()
				helpers.assert_eq(i18n.init(), false)
				helpers.assert_eq(i18n.adopt_saved_locale(), false)
				helpers.assert_eq(i18n.set_locale_no_reload("en"), false)
				helpers.assert_eq(i18n.set_locale_injector(function() end), false)
				helpers.assert_eq(i18n.scope_acquire(token()), false)
				helpers.assert_eq(i18n.persist_locale("en"), false)
				helpers.assert_eq(w.journal, { "unrewrite de", "unrewrite de" })
				w.clear()
				helpers.assert_eq(i18n.persist_locale("en"), true)
				helpers.assert_eq(w.journal[1], "unrewrite de")
				helpers.assert_eq(i18n.set_locale_no_reload("en"), nil)
			end)
		end)
	end
end

--- Changes started while another one owns the locale.
local function cases_reentrant_changes()
	helpers.it("refuses every other change while one is being written", function()
		with_i18n({ settings = { [KEY] = "de" } }, function(i18n, w)
			local seen
			w.on("rewrite", function()
				seen = { i18n.init(), i18n.adopt_saved_locale(), i18n.set_locale_no_reload("en"),
					i18n.set_locale_injector(function() end), i18n.set_locale("en"), i18n.persist_locale("en"),
					i18n.scope_acquire(token()) }
			end)
			helpers.assert_eq(i18n.persist_locale("de"), true)
			helpers.assert_eq(seen, { false, false, false, false, false, false, false })
			helpers.assert_eq(i18n.get_locale(), "fr")
		end)
	end)

	helpers.it("refuses every change from the moment the alias is being acquired", function()
		with_i18n({ settings = { [KEY] = "de" } }, function(i18n, w)
			w.inject(i18n)
			local seen
			w.on("acquire", function()
				seen = { i18n.init(), i18n.adopt_saved_locale(), i18n.set_locale_no_reload("en"),
					i18n.set_locale_injector(function() end), i18n.scope_acquire(token()) }
			end)
			helpers.assert_eq(i18n.persist_locale("de"), true)
			helpers.assert_eq(seen, { false, false, false, false, false })
			helpers.assert_eq(i18n.get_locale(), "fr")
		end)
	end)

	helpers.it("does not run a finished removal retry again", function()
		with_i18n(nil, function(i18n, w)
			w.answer("remove", "retry")
			assert(i18n.persist_locale("de"))
			w.answer("read", "error", "error")
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal, { "retry-cleanup", "read", "read" })
		end)
	end)

	helpers.it("leaves nothing pending when the timer port raises", function()
		with_i18n(nil, function(i18n, w)
			w.inject(i18n)
			assert(i18n.set_locale("de"))
			w.current = "de"
			w.answer("after", "raise")
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(i18n.scope_acquire(token()), true, "no reload is pending")
		end)
	end)

	helpers.it("refuses a change started by the reload's own cleanup", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false)
			assert(i18n.set_locale("de"))
			local seen
			w.on("release", function() seen = { i18n.persist_locale("en"), i18n.init() } end)
			w.clear()
			w.fire(1)
			helpers.assert_eq(seen, { false, false })
			helpers.assert_eq(w.journal, joined(CLEAN, { "reload" }))
		end)
	end)

	helpers.it("refuses every change while a configuration transaction holds the locale", function()
		with_i18n({ settings = { [KEY] = "de" } }, function(i18n, w)
			w.inject(i18n)
			local owner = token()
			w.current = "fr"
			assert(i18n.scope_acquire(owner))
			helpers.assert_eq({ i18n.init(), i18n.adopt_saved_locale(), i18n.set_locale_no_reload("en"),
				i18n.set_locale_injector(function() end), i18n.set_locale("en"), i18n.persist_locale("en") },
				{ false, false, false, false, false, false })
			helpers.assert_eq(i18n.get_locale(), "fr")
			helpers.assert_eq(w.journal, joined(OPEN, UNDO, OPEN, UNDO))
		end)
	end)
end

helpers.describe("macOS i18n: storage cleanup that does not finish", function()
	cases_resumed_cleanup()
	cases_refused_restore()
	cases_reentrant_changes()
end)
