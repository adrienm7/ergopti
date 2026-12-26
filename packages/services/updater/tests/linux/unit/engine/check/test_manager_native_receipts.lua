--- tests/unit/updater/engine/check/test_manager_native_receipts.lua

--- ==============================================================================
--- MODULE: Receipts of an Owned Transfer (Linux)
--- DESCRIPTION:
--- A transfer that never acquired anything gives the offer back; a failure
--- while its end is being handled keeps the updater busy and signals it once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

--- A transfer refused before it acquired anything.
local function refusing(change)
	return { start = function(h, held)
		held.object.started, held.object.closed_allocation_refusal = false, true
		held.settled = true
		if change then change(held.object) end
		h.terminal(nil, "no space", "download")
		return held.object
	end }
end

--- Downloads the offered release, so a refusal has an offer to give back.
local function offered(h)
	h.manager._test_set_cached_release(h.release)
	return h.manager.download_update(nil, function(...) h.answers[#h.answers + 1] = { ... } end)
end

helpers.describe("owned transfer receipts", function()
	helpers.it("(receipt-allocation) keeps the offer when nothing was acquired", function()
		World.run(refusing(), function(h)
			helpers.assert_eq(offered(h), false)
			helpers.assert_eq({ h.manager.get_state(), h.answers[1][2] }, { "available", "no space" })
		end)
	end)

	helpers.it("(receipt-allocation-idle) a refusal without an earlier offer ends idle", function()
		World.run(refusing(), function(h)
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq(h.manager.get_state(), "idle")
		end)
	end)

	helpers.it("(receipt-busy) no other work starts while a transfer is held", function()
		World.run({}, function(h)
			h.download()
			helpers.assert_eq(h.manager.check_for_updates("main", function() end), false)
			helpers.assert_eq(h.install(), false)
			helpers.assert_eq(h.manager.init({}), false)
			helpers.assert_eq(h.manager.install_update("/verified/archive"), false)
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq(h.dispatches, 1)
		end)
	end)

	helpers.it("(receipt-progress) passes the byte count on and refuses a bad observer", function()
		World.run({}, function(h)
			local progress = function() end
			helpers.assert_eq(h.manager.download_release(h.release, function() end, nil, "often"), false)
			helpers.assert_eq(h.dispatches, 0)
			h.manager.download_release(h.release, function() end, nil, progress)
			helpers.assert_eq(h.ports.on_progress, progress)
		end)
	end)

	helpers.it("(receipt-callback) a caller that raises does not leave the updater busy", function()
		World.run({}, function(h)
			h.manager.download_release(h.release, function() error("window gone") end)
			h.terminal(nil, "no space", "download")
			h.transfer.ack()
			helpers.assert_eq(h.manager.get_state(), "idle")
			helpers.assert_true(h.said("error Update download callback raised: "))
		end)
	end)
end)
