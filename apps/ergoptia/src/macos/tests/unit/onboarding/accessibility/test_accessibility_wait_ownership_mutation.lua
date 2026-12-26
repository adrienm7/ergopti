--- tests/unit/onboarding/accessibility/test_accessibility_wait_ownership_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Wait, Ownership Of A Finished Wait
--- DESCRIPTION:
--- A wait that has finished reads nothing on a late timer firing, and clears
--- only its own registration: never the one of a wait that replaced it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Wait = require("tests.support.onboarding.accessibility_wait_mutation_fixture")

helpers.describe("accessibility wait: a finished wait", function()
	helpers.it("reads the permission no more when its timer fires late", function()
		Wait.with_wait(function(h)
			local reads = 0
			local genuine = h.permission.is_trusted
			h.permission.is_trusted = function() reads = reads + 1; return genuine() end
			h.wait.start(h.opts)
			h.reset_done(true)
			h.trusted = true
			h.tick()
			helpers.assert_eq(h.wait.is_waiting(), false)
			helpers.assert_eq(reads, 1)
			h.clear()
			h.tick()
			helpers.assert_eq(reads, 1)
			helpers.assert_eq(h.events, {})
			helpers.assert_eq(h.lines, {})
		end)
	end)

	helpers.it("leaves the registration of another wait alone", function()
		Wait.with_wait(function(h)
			-- The entry is already reset for this install, so no reset holds a grant.
			h.remembered = Wait.IDENTITY
			-- A second wait starts while the first one's timer is being armed: the
			-- first one then takes the registration over.
			local ticks = {}
			local genuine_every = h.opts.every
			h.opts.every = function(seconds, fn)
				ticks[#ticks + 1] = fn
				if #ticks == 1 then helpers.assert_eq(h.wait.start(h.opts), true) end
				return genuine_every(seconds, fn)
			end
			helpers.assert_eq(h.wait.start(h.opts), true)
			h.trusted = true
			-- The second wait, no longer the registered one, finishes.
			ticks[2]()
			helpers.assert_eq(h.wait.is_waiting(), true)
			ticks[1]()
			helpers.assert_eq(h.wait.is_waiting(), false)
		end)
	end)
end)
