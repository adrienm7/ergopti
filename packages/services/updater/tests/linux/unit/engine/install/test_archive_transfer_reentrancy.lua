--- tests/unit/updater/engine/install/test_archive_transfer_reentrancy.lua

--- ==============================================================================
--- MODULE: Archive Transfer Reentrancy And Late Signals
--- DESCRIPTION:
--- A port may call back into the transaction while it is being asked, or signal
--- again long after. Nothing is requested, answered or published twice, or from
--- inside the question.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.transfer_world")

local CHECKSUM_OK = { ok = true, body = World.BODY }

--- Counts the calls of the artifact's bind port.
local function counting_bind()
	local count = { n = 0 }
	return count, function() count.n = count.n + 1; return true end
end

--- A started transfer whose archive request runs the given action while it is
--- still being made.
local function during_download(action, settled)
	local h
	h = World.start({ shape = { archive = function(operation, work)
		work.physical = settled == true
		action(h)
		return operation
	end } })
	-- Settled before it answers, so no later settlement signal ends anything.
	h.children.checksum.ack()
	h.children.checksum.reply(CHECKSUM_OK)
	return h
end

helpers.describe("archive transfer late signals", function()
	helpers.it("(transfer-late-signal) takes a confirmed answer only once", function()
		local binds, hook = counting_bind()
		local h = World.checksum(World.start({ hooks = { bind = hook } }))
		local first = h.requests.archive
		h.children.checksum.ack()
		h.children.checksum.ack()
		helpers.assert_eq(binds.n, 1)
		helpers.assert_true(h.requests.archive == first, "no second download")
	end)

	helpers.it("(transfer-late-answer) reads an answer arriving after the settlement signal", function()
		local h = World.start()
		h.children.checksum.ack()
		h.children.checksum.reply(CHECKSUM_OK)
		helpers.assert_not_nil(h.requests.archive)
	end)

	helpers.it("(transfer-late-signal) asks the artifact nothing once it has answered", function()
		local asked = 0
		local h = World.complete(World.start({ hooks = { artifact_settled = function()
			asked = asked + 1
			return true
		end } }))
		local before = asked
		h.artifact_listener()
		helpers.assert_eq({ asked - before, #h.callbacks }, { 0, 1 })
	end)

	helpers.it("(transfer-late-signal) signals nobody in a transfer nobody canceled", function()
		local h = World.complete(World.start())
		helpers.assert_eq({ h.children.checksum.cancels, h.children.archive.cancels, h.children.adoption.cancels },
			{ 0, 0, 0 })
	end)

	helpers.it("(transfer-busy) lets go of a refused transfer", function()
		local h = World.start()
		h.children.checksum.finish({ ok = false })
		helpers.assert_eq(#h.callbacks, 1)
		helpers.assert_not_nil(h.factory:start(World.release(), print))
	end)

	helpers.it("(transfer-revoked) asks the source nothing more once canceled", function()
		local asked = 0
		local h = World.start({ hooks = { current = function() asked = asked + 1; return true end } })
		h.operation:request_cancel()
		local before = asked
		helpers.assert_eq({ h.reservation.lineage(), h.reservation.current(), h.requests.checksum.options.authorized() },
			{ false, false, false })
		helpers.assert_eq(asked - before, 0)
	end)

	helpers.it("(transfer-revoked) asks a canceled request only whether it has ended", function()
		local h, asked = World.start(), 0
		h.children.checksum.reply(CHECKSUM_OK)
		h.operation:request_cancel()
		h.children.checksum.probe = function() asked = asked + 1 end
		h.children.checksum.ack()
		helpers.assert_eq({ asked, h.operation:is_settled(), h.bound }, { 1, true })
	end)

	helpers.it("(transfer-unsettled) waits while a request says it still runs", function()
		local h = World.start()
		h.operation:request_cancel()
		helpers.assert_eq(h.operation:is_settled(), false)
		h.children.checksum.ack()
		helpers.assert_eq(h.operation:is_settled(), true)
	end)
end)

helpers.describe("archive transfer reentrant ports", function()
	helpers.it("(transfer-probe-reentry) requests nothing from inside a settlement question", function()
		local h = World.start()
		local inside
		h.children.checksum.probe = function()
			if not h.children.checksum.physical then return end
			h.children.checksum.probe = nil
			h.children.checksum.listeners[1]()
			inside = h.requests.archive
		end
		World.checksum(h)
		helpers.assert_nil(inside)
		helpers.assert_not_nil(h.requests.archive)
	end)

	helpers.it("(transfer-probe-reentry) answers nothing from inside the artifact's question", function()
		local h = World.start()
		local inside, armed
		h.hooks.artifact_settled = function(world)
			if armed then
				armed = false
				world.artifact_listener()
				inside = #world.callbacks
			end
			return true
		end
		armed = true
		h.children.checksum.finish({ ok = false, error = "http 500" })
		helpers.assert_eq({ inside, #h.callbacks }, { 0, 1 })
	end)

	helpers.it("(transfer-cancel-during-dispatch) signals the request made meanwhile, once", function()
		local h = during_download(function(world) world.operation:request_cancel() end)
		helpers.assert_eq(h.children.archive.cancels, 1)
		h.operation:request_cancel()
		helpers.assert_eq(h.children.archive.cancels, 1)
		helpers.assert_eq(h.operation:is_settled(), false)
		h.children.archive.ack()
		helpers.assert_eq({ h.operation:is_settled(), #h.callbacks }, { true, 0 })
	end)

	helpers.it("(transfer-cancel-during-dispatch) ends at once when that request is already over", function()
		local h = during_download(function(world) world.operation:request_cancel() end, true)
		helpers.assert_eq({ h.operation:is_settled(), h.children.archive.cancels }, { true, 1 })
	end)

end)

helpers.describe("archive transfer reentrant cleanup retry", function()
	helpers.it("(transfer-retry) refuses to retry while a request is being made", function()
		local retries, accepted = 0, nil
		local h
		h = World.start({
			ports = function(ports)
				ports.artifact.retry_transfer_cleanup = function() retries = retries + 1; return true end
			end,
			shape = { archive = function(operation)
				h.operation:request_cancel()
				accepted = h.operation:retry_cleanup()
				return operation
			end },
		})
		World.checksum(h)
		helpers.assert_eq({ accepted, retries }, { false, 0 })
	end)

	helpers.it("(transfer-retry) refuses to retry beside a request it cannot follow", function()
		local retries = 0
		local h = World.start({
			ports = function(ports)
				ports.artifact.retry_transfer_cleanup = function() retries = retries + 1; return true end
			end,
			shape = { checksum = function() return nil end },
		})
		h.operation:request_cancel()
		helpers.assert_eq({ h.operation:retry_cleanup(), retries }, { false, 0 })
	end)

	helpers.it("(transfer-retry) leaves an artifact without a retry to its own signal", function()
		local h = World.start()
		h.artifact_physical = false
		h.operation:request_cancel()
		h.children.checksum.ack()
		h.artifact_physical = true
		helpers.assert_eq({ h.operation:retry_cleanup(), h.operation:is_settled() }, { false, false })
	end)

	helpers.it("(transfer-retry) reports a retry that ended the transfer from inside", function()
		local h
		h = World.start({ ports = function(ports)
			ports.artifact.retry_transfer_cleanup = function()
				h.artifact_physical = true
				h.artifact_listener()
				return false
			end
		end })
		h.artifact_physical = false
		h.operation:request_cancel()
		h.children.checksum.ack()
		helpers.assert_eq(h.operation:retry_cleanup(), true)
	end)
end)

helpers.describe("archive transfer allocation reasons", function()
	helpers.it("(transfer-allocation) observes no artifact when none was reserved", function()
		local h = World.start({ hooks = { reserve = function() return nil end } })
		helpers.assert_nil(h.artifact_listener)
	end)

	helpers.it("(transfer-allocation) keeps the general reason when the source wavered", function()
		for _, target in ipairs({ false, {} }) do
			local answered = false
			local h = World.start({ hooks = {
				reserve = function(world) return world.artifact, target or nil end,
				current = function(world)
					if world.reservation and not answered then answered = true; return false end
					return true
				end,
			} })
			helpers.assert_eq({ h.callbacks[1][2], h.operation.closed_allocation_refusal },
				{ "owned archive allocation unavailable" })
		end
	end)
end)
