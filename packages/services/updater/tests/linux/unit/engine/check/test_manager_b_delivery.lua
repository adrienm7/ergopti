--- tests/unit/updater/engine/check/test_manager_b_delivery.lua

--- ==============================================================================
--- MODULE: Delivery of an Owned Transfer (Linux)
--- DESCRIPTION:
--- When the answer of a transfer is delivered, what a withdrawn source turns it
--- into, and which questions a transfer that lost its authority still asks.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

local ARCHIVE = "/verified/archive"

--- Downloads under a caller that counts how often it is consulted.
local function counted(h)
	local asked = { 0 }
	h.download(nil, function() asked[1] = asked[1] + 1; return true end)
	return asked
end

helpers.describe("revoked transfer authority", function()
	helpers.it("(revoked-cancel) asks the caller nothing once canceled or re-routed", function()
		for index, revoke in ipairs({ function(h) h.manager.cancel_update() end,
			function(h) h.manager._http_client = {} end }) do
			World.run({}, function(h)
				local asked = counted(h)
				revoke(h)
				local before = asked[1]
				helpers.assert_eq(h.source(), false, "case " .. index)
				helpers.assert_eq(asked[1], before)
			end)
		end
	end)

	helpers.it("(revoked-release) asks the caller nothing about a changed release", function()
		for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
			World.run({}, function(h)
				local asked = counted(h)
				h.release[key] = "changed"
				local before = asked[1]
				helpers.assert_eq(h.source(), false, key)
				helpers.assert_eq(asked[1], before)
			end)
		end
	end)
end)

helpers.describe("delivery of a transfer answer", function()
	helpers.it("(deliver-receipt) delivers when the answer follows the end of the process", function()
		World.run({}, function(h)
			h.download()
			h.transfer.settled = true
			h.terminal(ARCHIVE, nil, nil, nil, h.brand)
			helpers.assert_eq({ #h.answers, h.answers[1] and h.answers[1][1] }, { 1, ARCHIVE })
		end)
	end)

	helpers.it("(deliver-once) probes once when the end is announced during the probe", function()
		World.run({}, function(h)
			h.download()
			h.terminal(ARCHIVE, nil, nil, nil, h.brand)
			local probes = 0
			h.transfer.probe = function()
				probes = probes + 1
				if probes == 1 then h.transfer.ack() end
			end
			h.transfer.ack()
			helpers.assert_eq({ probes, #h.answers }, { 1, 1 })
		end)
	end)

	helpers.it("(deliver-failure) keeps the transfer's own failure once its source is withdrawn", function()
		World.run({}, function(h)
			h.download()
			h.manager._http_client = {}
			h.terminal(nil, "checksum mismatch", "verify")
			h.transfer.ack()
			helpers.assert_eq({ h.answers[1][2], h.answers[1][3] }, { "checksum mismatch", "verify" })
		end)
	end)

	helpers.it("(deliver-revoked) turns an archive of a withdrawn source into a download failure", function()
		World.run({}, function(h)
			h.download()
			h.manager._http_client, h.closed = {}, true
			h.terminal(ARCHIVE, nil, nil, nil, h.brand)
			h.transfer.ack()
			helpers.assert_eq({ h.answers[1][1], h.answers[1][2], h.answers[1][3] },
				{ nil, "update source revoked before archive publication", "download" })
		end)
	end)
end)
