--- tests/unit/core/i18n/test_macos_i18n_reload_mutation.lua

--- ==============================================================================
--- MODULE: macOS i18n Reload Tests
--- DESCRIPTION:
--- The debounced reload of a switched locale: refusals, retries, deferred
--- deliveries and the switches that overtake them.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, joined, switched, OPEN = fixture.with_i18n, fixture.joined, fixture.switched, fixture.OPEN
local CLEAN, UNDO = fixture.CLEAN, fixture.UNDO





-- ====================================
-- ====================================
-- ======= 6/ Reload scheduling =======
-- ====================================
-- ====================================

--- A reload timer that is refused or cannot be cancelled.
local function cases_timer_refusals()
	for _, plan in ipairs({ "settled", "debt" }) do
		helpers.it("refuses the switch when the timer is " .. plan, function()
			with_i18n(nil, function(i18n, w)
				w.answer("after", plan)
				helpers.assert_eq(i18n.set_locale("de"), false)
				helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale de", "after 0.15 " .. plan },
					UNDO, { "unrewrite de" }))
				helpers.assert_eq(w.logs[2], "error Locale switch reload timer was refused; locale remains unchanged.")
				helpers.assert_eq(#w.logs, 2)
				w.clear()
				helpers.assert_eq(i18n.set_locale("en"), true)
				if plan == "debt" then
					helpers.assert_eq(w.journal[4], "cancel 1", "the retained candidate is stopped first")
				else
					helpers.assert_eq(w.journal[4], "after 0.15 ok")
				end
			end)
		end)
	end

	helpers.it("blocks a switch while the pending reload cannot be cancelled", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.clear()
			w.answer("cancel", false)
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale en", "cancel 1" }, UNDO, { "unrewrite en" }))
			helpers.assert_eq(w.logs[2], "error Locale switch blocked by pending reload cleanup debt.")
			helpers.assert_eq(i18n.get_locale(), "de")
		end)
	end)
end

--- Accepted reloads that a refused later switch must keep or report.
local function cases_rearmed_reloads()
	helpers.it("re-arms the accepted reload after a later switch is refused", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.clear()
			w.answer("verify", false)
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale en", "cancel 1", "after 0.15 ok",
				"publish en true", "verify", "cancel 2", "after 0.15 ok" },
				{ "restore", "release", "forget", "read", "remove", "unrewrite en" }))
			w.clear()
			w.fire(3)
			helpers.assert_eq(w.journal, { "reload" })
			helpers.assert_eq(w.logs, { "success Locale set to 'de' — reloading." })
		end)
	end)

	helpers.it("owes no reload for a timer that was never accepted", function()
		with_i18n(nil, function(i18n, w)
			w.answer("after", "debt")
			assert(i18n.set_locale("de") == false)
			w.answer("after", "settled")
			w.clear()
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(w.journal, joined(OPEN, { "rewrite script.locale en", "cancel 1", "after 0.15 settled" },
				UNDO, { "unrewrite en" }))
		end)
	end)

	helpers.it("says the accepted reload is lost when it cannot be re-armed", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.clear()
			w.answer("after", "settled", "settled")
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(w.logs[3], "error The accepted locale reload could not be rescheduled.")
		end)
	end)

	helpers.it("says the accepted reload waits behind a timer it cannot stop", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.clear()
			w.answer("after", "debt")
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(w.logs[3], "error The accepted locale reload waits behind retained timer cleanup.")
			helpers.assert_eq(#w.timers, 2)
		end)
	end)
end

--- Retried reloads while cleanup is pending.
local function cases_reload_retries()
	helpers.it("retries the reload while cleanup is pending, then reloads", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false, false)
			assert(i18n.set_locale("de"))
			w.clear()
			w.fire(1)
			helpers.assert_eq(w.journal, { "release", "after 0.15 ok" })
			w.clear()
			w.fire(2)
			helpers.assert_eq(w.journal, joined(CLEAN, { "reload" }))
		end)
	end)

	helpers.it("says when the retry itself cannot be armed", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false, false)
			assert(i18n.set_locale("de"))
			w.clear()
			w.answer("after", "settled")
			w.fire(1)
			helpers.assert_eq(w.logs, { "error Locale reload retry could not be scheduled; cleanup remains pending." })
			helpers.assert_eq(w.journal, { "release", "after 0.15 settled" })
		end)
	end)

	for _, moment in ipairs({ "publish", "release" }) do
		helpers.it("defers a delivery during the " .. moment .. " step and re-arms after it", function()
			with_i18n(nil, function(i18n, w)
				w.on(moment, function()
					w.timers[1].callback()
					helpers.assert_eq(w.journal[#w.journal]:find("reload", 1, true), nil)
				end)
				helpers.assert_eq(i18n.set_locale("de"), true)
				helpers.assert_eq(w.journal, joined(switched("de"), { "cancel 1", "after 0.15 ok" }))
				w.clear()
				w.fire(2)
				helpers.assert_eq(w.journal, { "reload" })
				w.clear()
				assert(i18n.persist_locale("en"))
				helpers.assert_eq(#w.timers, 2, "a resumed delivery is not resumed again")
			end)
		end)
	end

	helpers.it("resumes a deferred delivery after a refused change too", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function() w.fire(1) end)
			w.answer("publish", false)
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(w.journal[#w.journal], "after 0.15 ok")
			w.clear()
			w.fire(2)
			helpers.assert_eq(w.journal, { "reload" })
			helpers.assert_eq(w.logs, { "success Locale set to 'de' — reloading." })
		end)
	end)
end

--- Deliveries deferred during a change.
local function cases_deferred_deliveries()
	helpers.it("applies a deferred delivery whose spent timer cannot be stopped", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function() w.timers[1].callback() end)
			w.answer("cancel", false)
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), true)
			helpers.assert_eq(w.logs[#w.logs], "warn Locale reload timer has fired and could not be stopped; reloading anyway.")
			helpers.assert_eq(#w.timers, 2, "the reload is armed again")
			w.clear()
			w.fire(2)
			helpers.assert_eq(w.journal, { "reload" })
		end)
	end)

	helpers.it("says when a deferred reload cannot be armed", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function() w.fire(1) end)
			w.answer("after", "settled")
			w.clear()
			helpers.assert_eq(i18n.persist_locale("en"), true)
			helpers.assert_eq(w.logs[#w.logs], "error Deferred locale reload could not be scheduled.")
		end)
	end)

	helpers.it("never re-arms a deferred delivery of a switch that was then refused", function()
		with_i18n(nil, function(i18n, w)
			w.on("publish", function() w.timers[1].callback() end)
			w.answer("publish", false)
			w.answer("cancel", false)
			helpers.assert_eq(i18n.set_locale("de"), false)
			helpers.assert_eq(#w.timers, 1, "the refused switch gets no new reload")
			local stops = 0
			for _, entry in ipairs(w.journal) do
				helpers.assert_true(entry ~= "reload")
				if entry == "cancel 1" then stops = stops + 1 end
			end
			helpers.assert_eq(stops, 1, "only the retirement tries to stop it")
		end)
	end)

	helpers.it("leaves the reload of a switch made while the deferred timer stops", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function()
				w.timers[1].callback()
				w.on("cancel", function() assert(i18n.set_locale("en")) end)
			end)
			w.clear()
			helpers.assert_eq(i18n.persist_locale("no"), true)
			helpers.assert_eq(#w.timers, 2, "only the newer switch owns a reload")
			w.clear()
			w.fire(2)
			helpers.assert_eq(w.journal, { "reload" })
			helpers.assert_eq(w.logs, { "success Locale set to 'en' — reloading." })
		end)
	end)

	helpers.it("discards the retry of a switch that a refused newer one overtook", function()
		with_i18n(nil, function(i18n, w)
			w.answer("release", false, false)
			assert(i18n.set_locale("de"))
			w.on("after", function()
				w.answer("publish", false)
				assert(i18n.set_locale("en") == false)
			end)
			w.clear()
			w.fire(1)
			helpers.assert_eq(w.journal[#w.journal], "cancel 2", "the overtaken candidate is stopped")
			helpers.assert_eq(w.logs[#w.logs],
				"error Locale reload retry could not be scheduled; cleanup remains pending.")
		end)
	end)
end

--- Reloads overtaken by a newer switch.
local function cases_overtaken_reloads()
	helpers.it("drops a deferred delivery replaced by a later switch", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("publish", function() w.fire(1) end)
			w.clear()
			helpers.assert_eq(i18n.set_locale("en"), true)
			local armed = 0
			for _, entry in ipairs(w.journal) do if entry == "after 0.15 ok" then armed = armed + 1 end end
			helpers.assert_eq(armed, 1)
		end)
	end)

	helpers.it("ignores a delivery whose stop started a newer switch", function()
		with_i18n(nil, function(i18n, w)
			assert(i18n.set_locale("de"))
			w.on("cancel", function() assert(i18n.set_locale("en")) end)
			w.clear()
			w.timers[1].callback()
			helpers.assert_eq(w.journal[1], "cancel 1")
			helpers.assert_eq(i18n.get_locale(), "en")
			for _, entry in ipairs(w.journal) do helpers.assert_true(entry ~= "reload") end
			w.clear()
			w.fire(2)
			helpers.assert_eq(w.journal, { "reload" })
		end)
	end)

	for _, stop in ipairs({ true, false }) do
		helpers.it("stops the timer a newer switch made obsolete while arming (" .. tostring(stop) .. ")", function()
			with_i18n(nil, function(i18n, w)
				w.answer("release", false, false)
				assert(i18n.set_locale("de"))
				w.on("after", function()
					assert(i18n.set_locale("en"))
					w.answer("cancel", stop)
				end)
				w.clear()
				w.fire(1)
				helpers.assert_eq(w.journal[#w.journal], "cancel 2", "the obsolete candidate is stopped")
				local expected = { "start Switching locale to 'en'…" }
				if not stop then
					expected[#expected + 1] = "error Superseded locale reload timer retains native cleanup debt."
				end
				expected[#expected + 1] = "error Locale reload retry could not be scheduled; cleanup remains pending."
				helpers.assert_eq(w.logs, expected)
				w.clear()
				w.fire(3)
				helpers.assert_eq(w.journal, { "reload" }, "the newer switch keeps its reload")
			end)
		end)
	end
end

helpers.describe("macOS i18n: the debounced reload", function()
	cases_timer_refusals()
	cases_rearmed_reloads()
	cases_reload_retries()
	cases_deferred_deliveries()
	cases_overtaken_reloads()
end)
