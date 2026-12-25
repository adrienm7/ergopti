--- tests/unit/core/network/engine/managed_http/test_publication.lua

--- ==============================================================================
--- MODULE: Managed HTTP Publication and Cancellation
--- DESCRIPTION:
--- What a caller is told, when, and how often: the logical end of a boolean
--- request, the physical end of an owned one, the detached final result, the
--- settlement listeners, the stream, and every way a request is cancelled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

--- Starts one direct request.
--- @param options table|nil
--- @param more table|nil
--- @return table run { state, curl, operation, results, coordinator }
local function direct(options, more)
	local coordinator, state = Ports.new()
	local operation, results = state.start(options, more)
	return { state = state, curl = state.curls[1], operation = operation, results = results, coordinator = coordinator }
end

helpers.describe("managed HTTP: the final result", function()
	--- An answer carrying private receipts and unusual headers.
	--- @return table result
	local function rich()
		return { ok = true, status = 200, body = "body", redirect_receipt = { private = true },
			etag_receipt = { value = "tag", matched = false, bytes = 7, nested = {}, [1] = "x" },
			headers = { ["content-type"] = "text/plain", count = 3, [1] = "y" } }
	end
	local ETAG = { value = "tag", matched = false }

	helpers.it("removes the private hop receipt and keeps only the tag's plain facts", function()
		for _, owned in ipairs({ true, false }) do
			local run = direct({ owned_api = owned })
			local answer = rich()
			if owned then run.curl.finish(answer) else run.curl.logical(answer) end
			helpers.assert_eq(run.results[1], { ok = true, status = 200, body = "body", etag_receipt = ETAG, headers = answer.headers })
			helpers.assert_true(answer.redirect_receipt ~= nil, "the native result is not changed")
		end
		local run = direct()
		run.curl.finish({ ok = true, etag_receipt = "tag" })
		helpers.assert_eq(run.operation:settled_result(), { ok = true }, "a tag that is no receipt says nothing")
		helpers.assert_eq(run.results[1], { ok = true })
		run = direct()
		run.curl.finish({ ok = true, redirect_receipt = {} })
		helpers.assert_eq(run.results[1], { ok = true })
	end)

	helpers.it("is readable after the retirement only, detached from what the callers got", function()
		local run = direct()
		local answer = rich()
		run.curl.done(answer)
		helpers.assert_nil(run.operation:settled_result())
		run.curl.settle()
		local expected = { ok = true, status = 200, body = "body", etag_receipt = ETAG, headers = { ["content-type"] = "text/plain" } }
		helpers.assert_eq(run.operation:settled_result(), expected)
		local copy = run.operation:settled_result()
		copy.body, copy.headers["content-type"], copy.etag_receipt.value = "changed", "changed", "changed"
		run.results[1].body, answer.headers["content-type"] = "changed", "changed"
		helpers.assert_eq(run.operation:settled_result(), expected)
		run = direct()
		run.curl.finish({ ok = true, headers = "raw" })
		helpers.assert_eq(run.operation:settled_result(), { ok = true, headers = "raw" })
	end)

	helpers.it("keeps the native terminal as it was before its consumer changed it", function()
		local run = direct({ owned_api = false }, { done = function(result) result.body = "consumed" end })
		local answer = Ports.success("native")
		run.curl.logical(answer)
		run.curl.logical(answer)
		run.curl.finish(answer)
		helpers.assert_eq(answer.body, "consumed")
		helpers.assert_eq(run.operation:settled_result(), { ok = true, status = 200, body = "native" })
		-- The same holds while the timer still closes, for an answer told as a copy.
		run = direct({ owned_api = false }, { done = function(result) result.headers.kind = "consumed" end })
		run.state.hold_deadlines = true
		answer = { ok = true, status = 200, headers = { kind = "native" }, redirect_receipt = {} }
		run.curl.logical(answer)
		run.curl.finish(answer)
		run.state.deadlines[1].settle()
		helpers.assert_eq(run.operation:settled_result().headers, { kind = "native" })
		run = direct({ owned_api = false })
		run.curl.logical(Ports.success("early"))
		run.curl.finish(Ports.success("physical"))
		helpers.assert_eq(run.operation:settled_result().body, "physical", "another physical answer is the final one")
	end)

	helpers.it("says cancelled for a cancelled request, and tells its caller nothing", function()
		local run = direct()
		run.curl.done(Ports.success())
		run.operation:cancel()
		run.curl.settle()
		helpers.assert_eq(run.operation:settled_result(), { ok = false, status = 0, body = "", error = "cancelled" })
		helpers.assert_eq({ #run.results, run.operation:is_settled() }, { 0, true })
	end)
end)

helpers.describe("managed HTTP: the end of a request", function()
	helpers.it("tells a boolean caller at the logical end, an owned one at the retirement, both once", function()
		for _, owned in ipairs({ true, false }) do
			local run = direct({ owned_api = owned })
			local answer = Ports.success()
			helpers.assert_eq(run.coordinator.is_active(Ports.OWNER), true)
			run.curl.logical("text")
			helpers.assert_eq(#run.results, 0, "a terminal that is no result is nothing")
			run.curl.logical(answer)
			helpers.assert_eq({ #run.results, run.coordinator.is_active(Ports.OWNER) }, { owned and 0 or 1, owned })
			run.curl.logical(Ports.success())
			run.curl.finish(answer)
			helpers.assert_eq({ #run.results, run.operation:is_settled(), run.coordinator.is_active(Ports.OWNER) }, { 1, true, false })
			helpers.assert_true(rawequal(run.results[1], answer))
			run.curl.logical(Ports.success()); run.curl.done(Ports.success())
			helpers.assert_eq(#run.results, 1)
		end
	end)

	helpers.it("needs no callback, and reports one that raises without losing the retirement", function()
		for _, owned in ipairs({ true, false }) do
			local coordinator, state = Ports.new()
			local operation = coordinator.start(Ports.URL, {}, nil, { owner = "quiet", timeout_ms = 10, owned_api = owned }, nil, nil)
			state.curls[1].logical(Ports.success())
			state.curls[1].finish(Ports.success())
			helpers.assert_eq({ operation:is_settled(), #state.reports }, { true, 0 })

			local run = direct({ owned_api = owned }, { done = function() error("caller") end })
			local heard = 0
			run.operation:on_settled(function() heard = heard + 1 end)
			run.curl.logical(Ports.success())
			run.curl.finish(Ports.success())
			helpers.assert_eq({ heard, #run.state.reports, run.operation:is_settled() }, { 1, 1, true })
		end
	end)

	helpers.it("tells each settlement listener once, in order, after the completion", function()
		local order = {}
		local run = direct(nil, { done = function() order[#order + 1] = "done" end })
		helpers.assert_eq(run.operation:on_settled("text"), false)
		helpers.assert_eq(run.operation:on_settled(function() order[#order + 1] = "first" end), true)
		helpers.assert_eq(run.operation:on_settled(function() error("listener") end), true)
		helpers.assert_eq(run.operation:on_settled(function() order[#order + 1] = "last" end), true)
		run.curl.finish(Ports.success())
		helpers.assert_eq({ order, #run.state.reports }, { { "done", "first", "last" }, 1 })
		helpers.assert_eq(run.operation:on_settled(function() order[#order + 1] = "late" end), true)
		helpers.assert_eq(order[4], "late")
		helpers.assert_eq(run.operation:on_settled(function() error("late") end), true)
		helpers.assert_eq({ #run.state.reports, run.operation:on_settled(nil), #order }, { 2, false, 4 })
	end)
end)

helpers.describe("managed HTTP: the budget", function()
	helpers.it("waits for the deadline timer's own retirement", function()
		local coordinator, state = Ports.new()
		state.hold_deadlines = true
		local operation, results = state.start()
		state.curls[1].finish(Ports.success())
		helpers.assert_eq({ #results, operation:is_settled(), state.deadlines[1].cancels }, { 0, false, 1 })
		local second, refused = state.start()
		helpers.assert_eq({ second.started, refused[1].error }, { false, "previous request cleanup pending" })
		state.now = 999
		state.deadlines[1].settle()
		helpers.assert_eq({ #results, results[1].ok, operation:is_settled(), coordinator.shutdown() }, { 1, true, true, true })
	end)

	helpers.it("turns a success into a timeout once the budget is over", function()
		for _, late in ipairs({ "transfer", "timer" }) do
			for _, case in ipairs({ { 999, true }, { 1000, false }, { 1001, false } }) do
				local _, state = Ports.new()
				state.hold_deadlines = true
				local operation, results = state.start()
				if late == "transfer" then state.now = case[1] end
				state.curls[1].finish(Ports.success())
				state.now = case[1]
				state.deadlines[1].settle()
				helpers.assert_eq({ #results, results[1].ok, results[1].error or false }, { 1, case[2], not case[2] and "timeout" }, late .. " " .. case[1])
				helpers.assert_eq(operation:settled_result().error or false, not case[2] and "timeout")
			end
		end
	end)

	helpers.it("reports a deadline that refuses to close, and retires it on the next request to cancel", function()
		for _, fault in ipairs({ "refuse", "cancel_error" }) do
			local run = direct()
			local deadline = run.state.deadlines[1]
			deadline[fault] = true
			run.curl.finish(Ports.success())
			helpers.assert_eq({ #run.state.reports, run.operation:is_settled(), #run.results }, { 1, false, 0 }, fault)
			helpers.assert_eq(run.operation:cancel(), false)
			deadline[fault] = nil
			helpers.assert_eq({ run.operation:cancel(), run.operation:is_settled(), #run.results }, { true, true, 0 })
		end
	end)

	helpers.it("expires a request that is still running, and stops its transfer once", function()
		for _, owned in ipairs({ true, false }) do
			local run = direct({ owned_api = owned })
			run.state.now = 1000
			run.state.deadlines[1].expire()
			helpers.assert_eq({ #run.results, run.curl.cancels, run.operation:is_settled(), run.coordinator.is_active(Ports.OWNER) },
				{ owned and 0 or 1, 1, false, false })
			run.state.deadlines[1].expire()
			helpers.assert_eq(run.curl.cancels, 1)
			run.curl.finish(Ports.success())
			helpers.assert_eq({ #run.results, run.results[1], run.operation:is_settled() },
				{ 1, { ok = false, status = 0, body = "", error = "timeout" }, true })
			run.state.deadlines[1].expire()
			helpers.assert_eq({ #run.results, run.curl.cancels }, { 1, 1 }, "a finished request does not expire")
		end
	end)
end)

helpers.describe("managed HTTP: a deadline beside another end", function()
	helpers.it("does nothing when the timer fires after an end or a cancellation", function()
		for _, owned in ipairs({ true, false }) do
			local run = direct({ owned_api = owned })
			run.curl.finish(Ports.success())
			run.state.deadlines[1].expire()
			helpers.assert_eq({ #run.results, run.results[1].ok, run.curl.cancels }, { 1, true, 0 })
			run = direct({ owned_api = owned })
			run.operation:cancel()
			run.state.deadlines[1].expire()
			helpers.assert_eq({ #run.results, run.curl.cancels }, { 0, 1 })
			run = direct({ owned_api = owned })
			run.state.deadlines[1].expire()
			helpers.assert_eq(run.coordinator.is_active(Ports.OWNER), false, "an expired request is over, whatever the clock says")
		end
	end)

	helpers.it("expires on a logical end that comes too late", function()
		for _, case in ipairs({ { 999, true }, { 1000, false } }) do
			local run = direct({ owned_api = false })
			run.state.now = case[1]
			run.curl.logical(Ports.success())
			helpers.assert_eq({ #run.results, run.results[1].ok, run.curl.cancels }, { 1, case[2], case[2] and 0 or 1 })
		end
	end)
end)

helpers.describe("managed HTTP: the stream", function()
	--- Starts a streaming request.
	--- @param owned boolean
	--- @return table run
	--- @return table bytes
	local function stream(owned)
		local bytes = {}
		return direct({ owned_api = owned, buffered = false }, { chunk = function(piece) bytes[#bytes + 1] = piece end }), bytes
	end

	helpers.it("delivers while the request runs, and nothing after its end", function()
		local run, bytes = stream(false)
		run.curl.chunk("a"); run.curl.chunk("")
		run.curl.logical(Ports.success())
		run.curl.chunk("late")
		run.curl.finish(Ports.success())
		run.curl.chunk("later")
		helpers.assert_eq(bytes, { "a", "" })
		run, bytes = stream(true)
		run.operation:cancel()
		run.curl.chunk("cancelled")
		helpers.assert_eq(bytes, {})
	end)

	helpers.it("delivers nothing after the timer fired, whatever the clock says", function()
		local run, bytes = stream(true)
		run.state.deadlines[1].expire()
		run.curl.chunk("late")
		helpers.assert_eq({ bytes, run.curl.cancels }, { {}, 1 })
	end)

	helpers.it("expires at the first piece past the budget", function()
		local run, bytes = stream(true)
		run.state.now = 999
		run.curl.chunk("in time")
		run.state.now = 1000
		run.curl.chunk("late"); run.curl.chunk("later")
		run.curl.settle()
		helpers.assert_eq({ bytes, run.curl.cancels, #run.results, run.results[1].error }, { { "in time" }, 1, 1, "timeout" })
	end)

	helpers.it("cancels a stream that is not text, and reports a consumer that raises", function()
		local run, bytes = stream(true)
		run.curl.chunk(7)
		helpers.assert_eq({ bytes, run.curl.cancels }, { {}, 1 })
		run.curl.settle()
		helpers.assert_eq({ #run.results, run.operation:is_settled() }, { 0, true })
		run = direct(nil, { chunk = function() error("consumer") end })
		run.curl.chunk("a")
		helpers.assert_eq({ #run.state.reports, run.curl.cancels }, { 1, 0 })
		run.curl.finish(Ports.success())
		helpers.assert_eq(run.results[1].ok, true)
		run = direct()
		run.curl.chunk("nobody listens")
		helpers.assert_eq(#run.state.reports, 0)
	end)

	helpers.it("delivers nothing when the clock it reads cancels the request", function()
		local run, bytes = stream(true)
		run.state.on_clock = function() run.operation:cancel() end
		run.curl.chunk("cancelled")
		helpers.assert_eq({ bytes, run.curl.cancels }, { {}, 1 })
	end)
end)

helpers.describe("managed HTTP: cancellation", function()
	helpers.it("accepts at once, stays owed until the transfer retires, and tells nothing", function()
		for _, owned in ipairs({ true, false }) do
			for _, kind in ipairs({ "curl", "proxy" }) do
				local coordinator, state = Ports.new()
				if kind == "proxy" then state.route = { mode = "system" } end
				local operation, results = state.start({ owned_api = owned })
				local child = (kind == "curl" and state.curls or state.proxies)[1]
				helpers.assert_eq({ operation:request_cancel(), operation:cancel(), operation:is_settled() }, { true, false, false })
				helpers.assert_eq({ child.cancels, coordinator.is_active(Ports.OWNER) }, { 2, false })
				if child.logical then child.logical(Ports.success()) end
				child.finish(Ports.success())
				helpers.assert_eq({ #results, #state.curls, operation:is_settled(), operation:cancel(), operation:request_cancel() },
					{ 0, kind == "curl" and 1 or 0, true, true, true })
				helpers.assert_eq(child.cancels, 2, "a retired child is left alone")
			end
		end
	end)

	helpers.it("settles at once when the transfer retires inside its cancellation", function()
		local run = direct()
		run.curl.on_cancel = function() run.curl.settle() end
		helpers.assert_eq({ run.operation:cancel(), run.operation:is_settled(), #run.results }, { true, true, 0 })
	end)

	helpers.it("lets a boolean request go on when its cancellation is refused, never an owned one", function()
		for _, owned in ipairs({ true, false }) do
			for _, fault in ipairs({ "refuse", "cancel_error" }) do
				local run = direct({ owned_api = owned })
				run.curl[fault] = true
				helpers.assert_eq(run.operation:request_cancel(), false)
				helpers.assert_eq(run.coordinator.is_active(Ports.OWNER), true, "an unaccepted cancellation is not an end")
				run.curl.finish(Ports.success())
				helpers.assert_eq({ #run.results, run.operation:is_settled() }, { owned and 0 or 1, true })
			end
		end
	end)

	helpers.it("keeps an accepted cancellation when a later one is refused", function()
		local run = direct({ owned_api = false })
		helpers.assert_eq(run.operation:request_cancel(), true)
		run.curl.refuse = true
		helpers.assert_eq(run.operation:request_cancel(), false)
		run.curl.finish(Ports.success())
		helpers.assert_eq(#run.results, 0)
	end)

	helpers.it("keeps owning a transfer whose retirement cannot be read", function()
		local run = direct()
		run.curl.probe_error = true
		run.curl.finish(Ports.success())
		helpers.assert_eq({ run.operation:is_settled(), #run.results }, { false, 0 })
		run.curl.probe_error = nil
		run.operation:cancel()
		helpers.assert_eq(run.operation:is_settled(), true)
	end)
end)

helpers.describe("managed HTTP: cancellation by owner or during construction", function()
	helpers.it("cancels by owner: the running request and the one queued behind it", function()
		local coordinator, state = Ports.new()
		helpers.assert_eq(coordinator.cancel("nobody"), true)
		local _, other = state.start({ owner = "other" })
		local first, first_results = state.start({ owned_api = false })
		local queued, queued_results = state.start({ owned_api = false })
		helpers.assert_eq({ #state.curls, state.curls[2].cancels, coordinator.is_active(Ports.OWNER) }, { 2, 1, true })
		helpers.assert_eq({ coordinator.cancel(Ports.OWNER), coordinator.is_active(Ports.OWNER), queued:is_settled() }, { true, false, true })
		state.curls[2].finish(Ports.success())
		helpers.assert_eq({ first:is_settled(), #first_results, #queued_results, #state.curls }, { true, 0, 0, 2 })
		helpers.assert_eq({ coordinator.is_active(Ports.OWNER), coordinator.is_active("other") }, { false, true })
		state.curls[1].finish(Ports.success())
		helpers.assert_eq(#other, 1, "another owner is untouched")
	end)

	helpers.it("says no by owner when either the running or the queued request refuses", function()
		for _, refused in ipairs({ "running", "queued" }) do
			local coordinator, state = Ports.new()
			state.start({ owned_api = false })
			state.start({ owned_api = false })
			if refused == "running" then state.curls[1].refuse = true else state.deadlines[2].refuse = true end
			helpers.assert_eq(coordinator.cancel(Ports.OWNER), false, refused)
		end
	end)

	helpers.it("cancels a child that was being built when the cancellation came", function()
		for _, kind in ipairs({ "curl", "proxy" }) do
			local coordinator, state = Ports.new()
			if kind == "proxy" then state.route = { mode = "system" } end
			local accepted, child
			state["on_" .. kind] = function(item) child = item; accepted = coordinator.cancel(Ports.OWNER) end
			local operation, results = state.start()
			helpers.assert_eq({ accepted, child.cancels, operation:is_settled() }, { true, 1, false }, kind)
			child.finish(Ports.success())
			helpers.assert_eq({ operation:is_settled(), #results }, { true, 0 })
		end
	end)

	helpers.it("stops a child that was being built when the deadline came", function()
		for _, owned in ipairs({ true, false }) do
			local _, state = Ports.new()
			state.on_curl = function() state.now = 1000; state.deadlines[1].expire() end
			local operation, results = state.start({ owned_api = owned })
			helpers.assert_eq({ state.curls[1].cancels, #results, operation:is_settled() }, { 1, owned and 0 or 1, false })
			state.curls[1].settle()
			helpers.assert_eq({ #results, results[1].error, operation:is_settled() }, { 1, "timeout", true })
		end
	end)

	helpers.it("ends a request whose deadline comes while it is armed, without a transfer", function()
		local _, state = Ports.new()
		state.on_deadline = function(item) state.now = 1000; item.expire() end
		local operation, results = state.start()
		helpers.assert_eq({ #results, results[1].error, #state.curls, operation:is_settled() }, { 1, "timeout", 0, true })
	end)
end)

return helpers
