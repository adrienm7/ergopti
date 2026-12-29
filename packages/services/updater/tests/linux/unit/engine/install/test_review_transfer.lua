--- tests/unit/updater/engine/install/test_review_transfer.lua

--- ==============================================================================
--- MODULE: Transfer Review Guards
--- DESCRIPTION:
--- A transport that became unfollowable while the artifact was being asked keeps
--- the transfer unsettled, and a settled transfer drops its listeners.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.transfer_world")

--- An archive request that cannot be followed to its settlement.
local function unfollowable(operation)
	operation.on_settled = function() return false end
	return operation
end

helpers.describe("transfer settlement under reentry", function()
	helpers.it("(review-transfer-reentry) holds a transfer whose next request became unfollowable", function()
		local h
		local asked = 0
		h = World.start({ shape = { archive = unfollowable }, hooks = { artifact_settled = function()
			asked = asked + 1
			-- The checksum answers while the artifact is being asked.
			if asked == 1 then h.children.checksum.reply({ ok = true, body = World.BODY }) end
			return true
		end } })
		h.children.checksum.ack()
		helpers.assert_true(h.requests.archive ~= nil)
		helpers.assert_eq({ h.operation:is_settled(), #h.callbacks }, { false, 0 })
		helpers.assert_eq(h.factory:start(World.release(), function() end), nil)
	end)

	helpers.it("(review-transfer-listeners) drops the listeners it has told", function()
		local h = World.start()
		local held = setmetatable({}, { __mode = "v" })
		local mark = {}
		local listener = function() return mark end
		held[1] = listener
		h.operation:on_settled(listener)
		listener = nil
		World.complete(h)
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_eq({ h.operation:is_settled(), held[1] }, { true })
	end)
end)
