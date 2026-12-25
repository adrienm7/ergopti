--- tests/unit/ai/engine/ollama/test_local_model_offer_requesters.lua

--- ==============================================================================
--- MODULE: Local Model Offer Requesters and Reports
--- DESCRIPTION:
--- A manual action that asked for a missing model stays the owner of its offer
--- only while it says so, and each offer is written in the log. A notification
--- posted by a successor while an older one was failing is not forgotten.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.local_model_offer_fixture")

local MODEL = "qwen2.5:7b"
local AUTO = { automatic = true }

helpers.describe("Local model requester", function()
	for _, case in ipairs({
		{ "says it is current", function() return true end, true },
		{ "answers a truthy value that is not true", function() return "yes" end, false },
		{ "was replaced", function() return false end, false },
		{ "raises", function() error("gone") end, false },
		{ "is no function", "manual", false },
	}) do
		helpers.it((case[3] and "gets" or "gets no") .. " download when it " .. case[1], function()
			Fixture.run(function(Offer, world)
				helpers.assert_eq(Offer.install(MODEL, { current = case[2] }), case[3])
				helpers.assert_eq(#world.installs, case[3] and 1 or 0)
				if not case[3] then helpers.assert_eq(world.service_calls, 0) end
			end)
		end)
	end

	helpers.it("loses a consent given after it was replaced", function()
		Fixture.run(function(Offer, world)
			local alive = true
			world.on_dialog = function() alive = false end
			helpers.assert_eq(Offer.offer(MODEL, { current = function() return alive end }), false)
			helpers.assert_eq({ #world.dialogs, #world.installs }, { 1, 0 })
		end)
	end)
end)

helpers.describe("Local model outcome", function()
	helpers.it("is a success when it was delivered before the download was accepted", function()
		Fixture.run(function(Offer, world)
			world.on_install = function(on_done) on_done(true); return true end
			helpers.assert_true(Offer.install(MODEL))
			helpers.assert_true(world.logged("success", MODEL))
		end)
	end)
end)

helpers.describe("Local model reports", function()
	helpers.it("say that a dialog, a notification or neither is shown", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL)
			Offer.offer(MODEL, AUTO)
			Offer.offer(MODEL, AUTO)
			helpers.assert_true(world.logged("warn", "is not installed; offering its download"))
			helpers.assert_true(world.logged("warn", "is not installed; notifying the user"))
			helpers.assert_true(world.logged("debug", "its notification was already posted"))
			for _, line in ipairs(world.logs) do helpers.assert_eq(line.tag, "llm.local_model_offer") end
		end)
	end)

	helpers.it("keep a successor's notification when the older one could not be posted", function()
		Fixture.run(function(Offer, world)
			world.on_notify = function()
				world.on_notify = nil
				Offer.set_installer(world.installer)
				helpers.assert_eq(Offer.offer(MODEL, AUTO), true)
				world.notify_refuses = true
			end
			helpers.assert_eq(Offer.offer(MODEL, AUTO), false)
			world.notify_refuses = false
			helpers.assert_eq(Offer.offer(MODEL, AUTO), false, "the successor's notification still stands")
			helpers.assert_eq(#world.notices, 2)
		end)
	end)
end)
