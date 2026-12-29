--- tests/unit/core/i18n/test_macos_i18n_reentry_mutation.lua

--- ==============================================================================
--- MODULE: macOS i18n Reload Re-entry Tests
--- DESCRIPTION:
--- Deliveries and switches that land while a reload is being stopped or armed.
--- A delivery whose timer is still held when it runs (its native stop failed
--- at delivery) is canceled by the module, and that stop can re-enter it.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n = fixture.with_i18n

local function count(journal, entry)
	local found = 0
	for _, line in ipairs(journal) do
		if line == entry then found = found + 1 end
	end
	return found
end

--- While the next cancel runs, saves a locale during which the first timer is
--- delivered again: that delivery is deferred, then resumed by the save.
local function redeliver_during_cancel(i18n, w)
	w.on("cancel", function()
		w.on("publish", function() w.timers[1].callback() end)
		assert(i18n.persist_locale("en"))
	end)
end

--- Asserts that exactly the resumed delivery owns the one remaining reload.
local function assert_one_reload(w)
	helpers.assert_eq(count(w.journal, "reload"), 0, "the overtaken delivery reloads nothing")
	helpers.assert_eq(#w.timers, 2, "one reload is armed")
	w.clear()
	w.fire(2)
	helpers.assert_eq(w.journal, { "reload" })
end

helpers.describe("macOS i18n: a reload re-entered while it stops or arms", function()
	helpers.it("leaves the reload a delivery resumed while the timer stopped", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			redeliver_during_cancel(i18n, w)
			w.clear()
			w.timers[1].callback()
			assert_one_reload(w)
		end)
	end)

	helpers.it("arms no second reload when a deferred one was resumed meanwhile", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function()
				w.timers[1].callback()
				redeliver_during_cancel(i18n, w)
			end)
			w.clear()
			helpers.assert_eq(i18n.persist_locale("no"), true)
			assert_one_reload(w)
		end)
	end)
end)

helpers.describe("macOS i18n: a deferred reload resumed or refused", function()
	helpers.it("resumes a deferred delivery once, even one whose timer could not be stopped", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function() w.timers[1].callback() end)
			w.answer("cancel", false)
			assert(i18n.persist_locale("en"))
			w.clear()
			helpers.assert_eq(i18n.persist_locale("no"), true)
			helpers.assert_eq(count(w.journal, "cancel 1"), 0)
			helpers.assert_eq(#w.timers, 2, "the first change armed the only new reload")
		end)
	end)

	helpers.it("resumes a deferred delivery once, even when a change is refused while its timer stops", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function()
				w.timers[1].callback()
				w.on("cancel", function() helpers.assert_eq(i18n.set_locale("unknown"), false) end)
			end)
			w.clear()
			assert(i18n.persist_locale("en"))
			helpers.assert_eq(count(w.journal, "cancel 1"), 1)
			assert_one_reload(w)
		end)
	end)

	for _, moment in ipairs({ "retry", "deferred delivery" }) do
		helpers.it("keeps no timer when the " .. moment .. " cannot be armed", function()
			with_i18n(nil, function(i18n, w)
				w.inject(i18n)
				if moment == "retry" then w.answer("release", false, false) end
				assert(i18n.set_locale("de"))
				w.current = "de"
				w.answer("after", "settled")
				if moment == "retry" then
					w.fire(1)
					-- The next change settles the storage cleanup left behind.
					assert(i18n.persist_locale("de"))
				else
					w.on("publish", function() w.fire(1) end)
					assert(i18n.persist_locale("de"))
				end
				helpers.assert_eq(i18n.scope_acquire(fixture.token()), true, "no reload is pending")
			end)
		end)
	end

	helpers.it("stops a retry overtaken by a switch whose timer is refused", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false, false)
			assert(i18n.set_locale("de"))
			w.on("after", function()
				w.answer("after", "settled")
				assert(i18n.set_locale("en") == false)
			end)
			w.clear()
			w.fire(1)
			helpers.assert_eq(w.journal[#w.journal], "cancel 2", "the overtaken candidate is stopped")
			helpers.assert_eq(w.logs[#w.logs],
				"error Locale reload retry could not be scheduled; cleanup remains pending.")
		end)
	end)
end)
