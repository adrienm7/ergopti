--- tests/unit/onboarding/permissions_flow/test_permissions_flow_poll_rearm.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Poll Armed Again
--- DESCRIPTION:
--- Without its poll the assistant never notices a permission granted in System
--- Settings. A poll that could not be armed is therefore armed again at the next
--- entry: a row's click, a reopen or a retry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow
local ALL_MISSING = Fixture.ALL_MISSING

local POLL_SECONDS = 2
local ARMED = "every:" .. POLL_SECONDS

--- Answers whatever reads are pending, each with the same status.
local function answer_pending(h, status)
	for _, def in ipairs(h.Flow.PERMISSIONS) do
		local done = h.reads[def.id]
		if done then
			h.reads[def.id] = nil
			done(status)
		end
	end
end

local ENTRIES = {
	{ "a click on a row", function(h) h.flow.grant("accessibility") end },
	{ "a reopen", function(h) h.flow.open() end },
	{ "a retry of one check", function(h) h.flow.retry("accessibility") end },
}

helpers.describe("permissions assistant whose poll could not be armed", function()
	for _, entry in ipairs(ENTRIES) do
		helpers.it("arms it again at " .. entry[1] .. ", and then notices the grant", function()
			with_flow(function(h)
				h.every_committed = false
				h.flow.open()
				h.answer(ALL_MISSING)
				h.every_committed = nil
				h.clear()
				entry[2](h)
				helpers.assert_eq(h.count(ARMED), 1)
				-- The user turns the switch on in System Settings: only the poll can see it.
				answer_pending(h, "missing")
				h.timer(POLL_SECONDS).fn()
				answer_pending(h, "granted")
				helpers.assert_eq(h.flow.phase(), "restart", "every grant was noticed")
			end)
		end)

		helpers.it("keeps the one poll it has at " .. entry[1], function()
			with_flow(function(h)
				h.flow.open()
				h.answer(ALL_MISSING)
				h.clear()
				entry[2](h)
				helpers.assert_eq(h.count(ARMED), 0)
			end)
		end)
	end

	helpers.it("arms no poll when a finished assistant is raised", function()
		with_flow(function(h)
			h.flow.open()
			h.answer(Fixture.ALL_GRANTED)
			h.clear()
			h.flow.open()
			helpers.assert_eq(h.count(ARMED), 0)
		end)
	end)
end)
