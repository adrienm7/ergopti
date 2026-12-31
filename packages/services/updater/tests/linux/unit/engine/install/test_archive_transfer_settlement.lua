--- tests/unit/updater/engine/install/test_archive_transfer_settlement.lua

--- ==============================================================================
--- MODULE: Archive Transfer Settlement
--- DESCRIPTION:
--- Canceling and ending a download transaction: it answers and lets go only
--- once every request and the artifact confirmed they are over.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.transfer_world")

local function throws() error("port failed") end

--- Started, with a listener counting the moment the transaction is over.
local function watched(setup)
	local h = World.start(setup)
	h.ends = 0
	h.operation:on_settled(function() h.ends = h.ends + 1 end)
	return h
end

local function over(h, label)
	helpers.assert_eq({ h.operation:is_settled(), h.ends }, { true, 1 }, label)
end

local function open(h, label)
	helpers.assert_eq({ h.operation:is_settled(), h.ends, #h.callbacks }, { false, 0, 0 }, label)
	helpers.assert_nil(h.factory:start(World.release(), print), label)
end

helpers.describe("archive transfer cancellation", function()
	helpers.it("(transfer-cancel) signals each owner once and waits for both", function()
		local h = watched()
		h.artifact_physical = false
		helpers.assert_eq(h.operation:request_cancel(), true)
		h.operation:request_cancel()
		helpers.assert_eq({ h.children.checksum.cancels, #h.retired }, { 1, 1 })
		helpers.assert_eq(h.operation:cancel(), false)
		open(h, "nothing confirmed yet")
		h.children.checksum.ack()
		open(h, "the artifact is still open")
		h.artifact_physical = true
		h.artifact_listener()
		over(h)
		helpers.assert_eq({ #h.callbacks, h.operation:cancel() }, { 0, true })
		helpers.assert_eq({ h.children.checksum.cancels, #h.retired }, { 1, 1 })
		helpers.assert_not_nil(h.factory:start(World.release(), print))
	end)

	helpers.it("(transfer-cancel) starts no further request for a late answer", function()
		local h = watched()
		h.operation:request_cancel()
		h.children.checksum.finish({ ok = true, body = World.BODY })
		helpers.assert_eq({ h.requests.archive, h.bound, #h.callbacks }, { nil, nil, 0 })
		over(h)
	end)

	helpers.it("(transfer-cancel) takes a cancel made while the source is being asked", function()
		local h = watched()
		h.hooks.current = function(world)
			world.hooks.current = nil
			world.operation:request_cancel()
			return true
		end
		World.checksum(h)
		helpers.assert_eq({ h.requests.archive, h.bound, #h.callbacks }, { nil, nil, 0 })
		over(h)
	end)

	helpers.it("(transfer-listeners) tells each listener once, late ones at once", function()
		local h = watched()
		helpers.assert_eq(h.operation:on_settled("no"), false)
		local order = {}
		helpers.assert_eq(h.operation:on_settled(function() order[#order + 1] = "first" end), true)
		h.operation:on_settled(function() error("listener failed") end)
		h.operation:on_settled(function() order[#order + 1] = "third" end)
		World.complete(h)
		helpers.assert_eq(order, { "first", "third" })
		helpers.assert_eq(h.operation:on_settled(function() order[#order + 1] = "late" end), true)
		helpers.assert_eq(order, { "first", "third", "late" })
		h.children.checksum.ack()
		helpers.assert_eq({ #order, h.ends }, { 3, 1 })
	end)

	helpers.it("(transfer-physical) does not end on a request or artifact it cannot confirm", function()
		for index, spoil in ipairs({
			function(h) h.children.checksum.probe = throws end,
			function(h) h.hooks.artifact_settled = throws end,
			function(h) h.hooks.artifact_settled = function() return "closing" end end,
		}) do
			local h = watched()
			spoil(h)
			h.operation:request_cancel()
			h.children.checksum.ack()
			open(h, "case " .. index)
		end
	end)

	helpers.it("(transfer-answer) reports a failure only once every owner is closed", function()
		local h = watched()
		h.artifact_physical = false
		h.children.checksum.finish({ ok = false, error = "http 500" })
		helpers.assert_eq({ #h.callbacks, h.operation:is_settled() }, { 0, false })
		h.artifact_physical = true
		h.artifact_listener()
		helpers.assert_eq({ #h.callbacks, h.callbacks[1][2], h.ends }, { 1, "http 500", 1 })
		h.artifact_listener()
		helpers.assert_eq(#h.callbacks, 1)
	end)
end)

helpers.describe("archive transfer owners", function()
	helpers.it("(transfer-answer-order) reads one answer, and only once it is confirmed", function()
		local silent = World.start()
		silent.children.checksum.ack()
		helpers.assert_eq({ silent.bound, #silent.callbacks }, { nil, 0 }, "settled without an answer")
		local h = World.start()
		h.children.checksum.reply({ ok = true, body = World.BODY })
		h.children.checksum.reply({ ok = false, error = "a second answer" })
		helpers.assert_nil(h.bound, "an answer waits until its request is over")
		h.children.checksum.ack()
		helpers.assert_not_nil(h.requests.archive)
		helpers.assert_eq(#h.callbacks, 0)
		for _, probe in ipairs({ throws, function() end }) do
			local waiting = World.start()
			waiting.children.checksum.probe = probe
			waiting.children.checksum.reply({ ok = true, body = World.BODY })
			waiting.children.checksum.listeners[1]()
			helpers.assert_nil(waiting.bound)
		end
	end)

	helpers.it("(transfer-immediate) reads an answer given while the request was starting", function()
		local h = World.start({ shape = { checksum = function(operation, work, done)
			work.physical = true
			done({ ok = true, body = World.BODY })
			return operation
		end } })
		helpers.assert_eq(h.operation.started, true)
		helpers.assert_not_nil(h.requests.archive)
	end)

	helpers.it("(transfer-owner) keeps a request it cannot follow", function()
		local shapes = {
			function() error("dispatch failed") end,
			function() return nil end,
			function(operation) operation.is_settled = nil; return operation end,
			function(operation) operation.request_cancel = nil; return operation end,
			function(operation) operation.on_settled = nil; return operation end,
			function(operation) operation.on_settled = function() return false end; return operation end,
			function(operation) operation.on_settled = throws; return operation end,
		}
		for index, shape in ipairs(shapes) do
			local h = watched({ shape = { checksum = shape } })
			open(h, "shape " .. index)
			helpers.assert_eq(#h.retired, 1, "the artifact is retired for shape " .. index)
			local started = h.operation.started
			helpers.assert_true(not started, "shape " .. index)
		end
	end)

	helpers.it("(transfer-owner) cancels with cancel when that is the only signal", function()
		local signalled = 0
		local h = watched({ shape = { checksum = function(operation)
			operation.request_cancel = nil
			operation.cancel = function() signalled = signalled + 1 end
			return operation
		end } })
		helpers.assert_eq(h.operation.started, true)
		h.operation:request_cancel()
		helpers.assert_eq(signalled, 1)
	end)

	helpers.it("(transfer-refused-dispatch) says a request that was not sent", function()
		local h = watched({ shape = { checksum = function(operation, work)
			operation.started, work.physical = false, true
			return operation
		end } })
		helpers.assert_eq(h.operation.started, false)
		helpers.assert_eq({ h.callbacks[1][2], h.callbacks[1][3] }, { "update request was not dispatched", "download" })
		helpers.assert_eq({ h.children.checksum.cancels, #h.retired }, { 1, 1 })
		over(h)
		local answered = World.start({ shape = { checksum = function(operation, work, done)
			operation.started, work.physical = false, true
			done({ ok = false, error = "no transport" })
			return operation
		end } })
		helpers.assert_eq(answered.callbacks[1][2], "no transport")
	end)
end)

helpers.describe("archive transfer cleanup retry", function()
	--- A canceled transfer whose artifact stays open until told otherwise.
	local function stuck(retry)
		local h = watched({ ports = function(ports)
			if retry then ports.artifact.retry_transfer_cleanup = retry end
		end })
		h.artifact_physical = false
		h.operation:request_cancel()
		h.children.checksum.ack()
		return h
	end

	helpers.it("(transfer-retry) retries the cleanup of a canceled transfer and reports it", function()
		local asked = {}
		local h
		h = stuck(function(brand) asked[#asked + 1] = brand; h.artifact_physical = true; return true end)
		helpers.assert_eq(h.operation:retry_cleanup(), true)
		helpers.assert_true(#asked == 1 and asked[1] == h.artifact)
		over(h)
		helpers.assert_eq(h.operation:retry_cleanup(), false, "nothing is left to retry")
		helpers.assert_eq(#asked, 1)
	end)

	helpers.it("(transfer-retry) claims success only when the cleanup is confirmed", function()
		for _, case in ipairs({
			{ function() return true end, false },
			{ function(h) h.artifact_physical = true; return false end, true },
			{ function() error("retry failed") end, false },
		}) do
			local h
			h = stuck(function() return case[1](h) end)
			helpers.assert_eq(h.operation:retry_cleanup(), false)
			helpers.assert_eq(h.operation:is_settled(), case[2])
		end
	end)

	helpers.it("(transfer-retry) refuses without a retry port, a cancel or a free transaction", function()
		helpers.assert_eq(stuck().operation:retry_cleanup(), false)
		local retries = 0
		local running = watched({ ports = function(ports)
			ports.artifact.retry_transfer_cleanup = function() retries = retries + 1; return true end
		end })
		helpers.assert_eq(running.operation:retry_cleanup(), false, "not cancelled")
		helpers.assert_eq(retries, 0)
		local h
		h = stuck(function()
			retries = retries + 1
			helpers.assert_eq(h.operation:retry_cleanup(), false, "no retry inside a retry")
			return true
		end)
		h.operation:retry_cleanup()
		helpers.assert_eq(retries, 1)
		h.operation:retry_cleanup()
		helpers.assert_eq(retries, 2, "the next call may retry again")
	end)
end)

helpers.describe("archive transfer canceled by its own source probe", function()
	helpers.it("(transfer-late-cancel) ends at the artifact's next signal, not by asking again", function()
		local canceling, missed = false, false
		local h
		h = World.start({ hooks = {
			current = function()
				if canceling then
					canceling, missed = false, true
					h.operation:request_cancel()
				end
				return true
			end,
			artifact_settled = function()
				if not missed then return true end
				missed = false
				h.artifact_listener()
				return false
			end,
		} })
		h.children.checksum.ack()
		canceling = true
		h.children.checksum.reply({ ok = true, body = World.BODY })
		helpers.assert_eq(h.operation:is_settled(), false)
		h.artifact_listener()
		helpers.assert_eq(h.operation:is_settled(), true)
	end)
end)

helpers.describe("archive transfer ended by its owner", function()
	helpers.it("(transfer-cancel) stops the running request on a plain cancel", function()
		local h = watched()
		helpers.assert_eq(h.operation:cancel(), false)
		helpers.assert_eq({ h.children.checksum.cancels, #h.retired }, { 1, 1 })
		h.children.checksum.ack()
		over(h)
	end)

	helpers.it("(transfer-answer) ends at once when the answer comes after the consent is gone", function()
		local h = watched()
		h.children.checksum.ack()
		h.hooks.current = function() return false end
		h.children.checksum.reply({ ok = true, body = World.BODY })
		helpers.assert_eq({ h.requests.archive, h.bound, #h.callbacks }, { nil, nil, 0 })
		over(h)
	end)
end)
