--- tests/unit/core/i18n/test_i18n_reload_races.lua

--- ==============================================================================
--- MODULE: i18n Reload Races
--- DESCRIPTION:
--- Timers that fire late, twice or from inside another native call, and timers
--- the port refuses or keeps. An accepted language change must reload exactly
--- once: never lost, never applied twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.i18n.switch_fixture")

local with_i18n, count, fire, levels = Fixture.with_i18n, Fixture.count, Fixture.fire, Fixture.levels

helpers.describe("i18n: stale timers", function()
	helpers.it("ignores a retired timer that stayed armed", function()
		with_i18n(function(f)
			f.plan = { publish = false, cancel = false }
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			f.plan, f.calls = {}, {}
			fire(f, 1)
			helpers.assert_eq(f.calls, {}, "neither cancelled nor cleaned up by a refused choice")
			helpers.assert_not_nil(f.timers[1].timer)
		end)
	end)

	helpers.it("ignores the first delivery of a timer already replaced by a retry", function()
		with_i18n(function(f)
			f.plan.release = false
			f.i18n.set_locale("de")
			fire(f, 1)
			f.calls = {}
			fire(f, 1)
			helpers.assert_eq(f.calls, {})
			helpers.assert_eq(#f.timers, 2)
		end)
	end)

	helpers.it("keeps the current deferred reload when a stale timer fires after it", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.plan.publish = function() fire(f, 2); fire(f, 1); return true end
			helpers.assert_eq(f.i18n.set_locale("es"), true)
			helpers.assert_eq(#f.timers, 3)
			f.plan = {}
			fire(f, 3)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("reloads once when cancelling delivers the pending callback again", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			local delivered = false
			f.plan.cancel = function()
				if not delivered then
					delivered = true
					fire(f, 1)
				end
				return true
			end
			fire(f, 1)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("reloads once when resuming a deferred reload delivers it", function()
		with_i18n(function(f)
			local delivered = false
			f.plan.publish = function() fire(f, 1); return true end
			f.plan.cancel = function()
				if not delivered then
					delivered = true
					fire(f, 1)
				end
				return true
			end
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(f.reloads, 1)
			helpers.assert_eq(#f.timers, 1, "nothing is armed for a reload already done")
		end)
	end)

	helpers.it("reloads for a committed timer the port already released", function()
		with_i18n(function(f)
			f.plan.after = "delivered"
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			fire(f, 1)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)
end)

helpers.describe("i18n: deferred reloads", function()
	helpers.it("re-arms the accepted reload that fired during a refused change", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.plan = { rewrite_refused = true, rewrite = function() fire(f, 1) end }
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(#f.timers, 2)
			f.plan = {}
			fire(f, 2)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("rearms a deferred reload whose spent timer cannot be stopped", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); f.plan.cancel = false; return true end
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			f.plan = {}
			f.saved = "de"
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(#f.timers, 2)
			fire(f, 2)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)

	helpers.it("leaves alone the timer of a choice refused after it fired", function()
		with_i18n(function(f)
			local cancels = 0
			f.plan.publish = function() fire(f, 1); return false end
			f.plan.cancel = function()
				cancels = cancels + 1
				return false
			end
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(cancels, 1, "only the retirement tried")
		end)
	end)

	helpers.it("logs a deferred reload that cannot be scheduled", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); f.plan.after = "refused"; return true end
			helpers.assert_eq(f.i18n.set_locale("de"), true)
			helpers.assert_eq(levels(f), "start error")
		end)
	end)

	helpers.it("logs nothing when a deferred reload is scheduled", function()
		with_i18n(function(f)
			f.plan.publish = function() fire(f, 1); return true end
			f.i18n.set_locale("de")
			helpers.assert_eq(levels(f), "start")
		end)
	end)
end)

helpers.describe("i18n: retry after pending cleanup", function()
	--- Commits "de" with its cleanup refused, so the first delivery retries.
	local function pending(f)
		f.plan.release = false
		f.i18n.set_locale("de")
		f.logs = {}
	end

	helpers.it("logs only the cleanup failure when the retry is armed", function()
		with_i18n(function(f)
			pending(f)
			fire(f, 1)
			helpers.assert_eq(levels(f), "")
			f.plan = {}
			fire(f, 2)
			helpers.assert_eq(levels(f), "success")
		end)
	end)

	helpers.it("logs a retry that cannot be armed", function()
		for _, mode in ipairs({ "refused", "nil" }) do
			with_i18n(function(f)
				pending(f)
				f.plan.after = mode
				fire(f, 1)
				helpers.assert_eq(levels(f), "error", mode)
			end)
		end
	end)

	--- Refuses a second switch from inside the retry's own arming, so its
	--- generation moves on while no timer is published.
	local function superseded_retry(f, inner_mode)
		pending(f)
		f.plan.after = function()
			f.plan = { after = "refused" }
			f.i18n.set_locale("es")
			f.plan, f.logs, f.calls = {}, {}, {}
			return inner_mode
		end
		fire(f, 1)
	end

	helpers.it("cancels a retry superseded while it was armed", function()
		with_i18n(function(f)
			superseded_retry(f, nil)
			-- timers[2] is the refused inner one, timers[3] the superseded retry.
			helpers.assert_nil(f.timers[3].timer)
			helpers.assert_eq(levels(f), "error")
		end)
	end)

	helpers.it("reports a superseded retry that stays armed", function()
		with_i18n(function(f)
			pending(f)
			f.plan.after = function()
				f.plan = { after = "refused" }
				f.i18n.set_locale("es")
				f.plan = { cancel = false }
				f.logs = {}
				return "retained"
			end
			fire(f, 1)
			helpers.assert_eq(levels(f), "error error")
		end)
	end)

	helpers.it("has nothing to cancel on a superseded retry without a timer", function()
		for _, mode in ipairs({ "refused", "nil" }) do
			with_i18n(function(f)
				superseded_retry(f, mode)
				helpers.assert_eq(count(f, "cancel"), 0, mode)
				helpers.assert_eq(levels(f), "error", mode)
			end)
		end
	end)
end)

helpers.describe("i18n: a port that answers no handle", function()
	helpers.it("refuses the switch without raising", function()
		with_i18n(function(f)
			f.plan.after = "nil"
			helpers.assert_eq(f.i18n.set_locale("de"), false)
			helpers.assert_eq(levels(f), "start error", "a refusal, not a raised change")
		end)
	end)
end)

helpers.describe("i18n: a refused switch behind retained cleanup", function()
	helpers.it("arms nothing over a retired timer it could not cancel", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.logs = {}
			local cancels = 0
			-- The first cancel drops the accepted reload, the second the refused one.
			f.plan = { publish = false, cancel = function()
				cancels = cancels + 1
				return cancels == 1
			end }
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(#f.timers, 2)
			helpers.assert_eq(levels(f), "start error error")
		end)
	end)

	helpers.it("logs an accepted reload that cannot be re-armed", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.logs = {}
			f.plan.publish = function() f.plan.after = "refused"; return false end
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(levels(f), "start error error")
		end)
	end)

	helpers.it("restores the accepted reload after a changed configured row", function()
		with_i18n(function(f)
			f.i18n.set_locale("de")
			f.logs = {}
			f.plan.verify = false
			helpers.assert_eq(f.i18n.set_locale("es"), false)
			helpers.assert_eq(levels(f), "start error")
			f.plan = {}
			fire(f, 3)
			helpers.assert_eq(f.reloads, 1)
		end)
	end)
end)

return true
