--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_retention.lua

--- ==============================================================================
--- MODULE: What The Guard Keeps After The Desktop Moves On
--- DESCRIPTION:
--- A destination, a verdict or a pending answer must not outlive what proved it.
--- These cases move the desktop under the guard and state what it still admits,
--- what it names as the reason and what it asks the desktop again.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.guard_world")

local OPEN_POLICY = function() return true end

--- A guard whose window policy admits every window, so the window mode exists.
local function world(options)
	options = options or {}
	options.opts = options.opts or {}
	if options.opts.window_policy == nil then options.opts.window_policy = OPEN_POLICY end
	return World.new(options)
end

local function reason_of(guard)
	local _, mode, reason = guard.text_automation()
	return mode .. ":" .. reason
end

--- What a withdrawal threw away.
local function withdrawals(state)
	return state.cancels .. "/" .. state.resets
end

helpers.describe("The reasons that leave the window mode open", function()
	it("admits by the window while the field's context is being read", function()
		local guard = world()
		guard.refresh(true)
		helpers.assert_eq(reason_of(guard), "window:context_pending")
	end)

	it("admits by the window when the context could not be read", function()
		local guard, state = world()
		guard.refresh(true)
		state.answer(nil, false)
		guard.refresh(true)
		helpers.assert_eq(reason_of(guard), "window:context_unavailable")
	end)

	it("admits by the window a field the detector cannot judge", function()
		local guard, state = world({ mode = "watch" })
		state.accept_focus = false
		helpers.assert_eq(reason_of(guard), "window:field_unknown")
		helpers.assert_true(guard.blocks_text(), "metrics stay closed")
	end)

	it("names a password field, and records nothing from it", function()
		local guard, state = world({ mode = "watch" })
		state.field = World.field("/pw", World.PASSWORD)
		helpers.assert_eq(reason_of(guard), "closed:password_field")
		local pending, other = world()
		other.field = World.field("/pw", World.PASSWORD)
		helpers.assert_eq(reason_of(pending), "closed:password_field")
		helpers.assert_true(pending.blocks_text())
	end)

	it("keeps a text field whose context is pending out of the metrics", function()
		local guard = world()
		helpers.assert_true(guard.blocks_text())
		helpers.assert_eq(reason_of(guard), "window:context_pending")
	end)

	it("reports the field mode once the field is admitted", function()
		local guard, state = world()
		state.join()
		helpers.assert_eq(reason_of(guard), "field:field_admitted")
		helpers.assert_eq(guard.automation_state().mode, "field")
		helpers.assert_eq(state.states[#state.states], "field:field_admitted")
	end)
end)

helpers.describe("A move while the context is being read", function()
	for _, case in ipairs({
		{ "an event on another field", function(_, state) state.listener(World.field("/b")) end },
		{ "a navigation", function(guard) guard.invalidate() end },
	}) do
		it("looks at the desktop again after " .. case[1], function()
			local guard, state = world()
			guard.refresh(true)
			case[2](guard, state)
			state.now = state.now + 250
			state.field = World.field("/pw", World.PASSWORD)
			local pumps = state.pumps
			helpers.assert_eq(reason_of(guard), "closed:password_field")
			helpers.assert_true(state.pumps > pumps, "the abandoned read no longer hides the field")
		end)
	end

	it("asks the desktop nothing while the read is under way", function()
		local guard, state = world()
		guard.refresh(true)
		local pumps, barriers = state.pumps, #state.barriers
		helpers.assert_true(guard.blocks_text())
		helpers.assert_eq(state.pumps, pumps)
		helpers.assert_eq(#state.barriers, barriers)
	end)

	it("pumps the watcher on each refresh, but not from inside its own read", function()
		local guard, state = world({ mode = "sync" })
		local inner
		state.capture = function()
			local pumps = state.pumps
			inner = { guard.refresh(true), state.pumps - pumps }
			return World.context()
		end
		local pumps = state.pumps
		guard.refresh(true)
		helpers.assert_true(state.pumps > pumps)
		helpers.assert_eq(inner[1], false)
		helpers.assert_eq(inner[2], 0)
	end)

	it("does not start a second read from inside one, even after a navigation", function()
		local guard, state = world({ mode = "sync" })
		state.capture = function()
			if state.captures == 1 then
				guard.invalidate()
				state.now = state.now + 250
				guard.refresh(true)
			end
			return World.context()
		end
		guard.refresh(true)
		helpers.assert_eq(state.captures, 1)
	end)

	it("withdraws once when a navigation lands on a detector it cannot reset", function()
		local guard, state = world({ without = { "invalidateFocus" } })
		state.join()
		guard.invalidate()
		helpers.assert_true(guard.is_pending())
		state.now = state.now + 250
		local before = withdrawals(state)
		guard.blocks_text()
		helpers.assert_eq(withdrawals(state), before)
	end)
end)

helpers.describe("Telling apart two fields", function()
	for _, mode in ipairs({ "async", "watch" }) do
		it("does not read two objects' path and role as one field (" .. mode .. ")", function()
			local guard, state = world({ mode = mode })
			state.field = World.field("/a", 61)
			if mode == "async" then state.join() else guard.refresh(true); guard.blocks_text() end
			state.take()
			state.listener(World.field("/a6", 1))
			helpers.assert_true(state.take() ~= "", "the other object withdraws the verdict")
		end)
	end
end)

helpers.describe("A new title while the guard is publishing it", function()
	it("leaves alone a navigation made during the publication", function()
		local guard, state = world()
		state.join()
		state.publish = function()
			guard.invalidate()
			return false
		end
		local before = state.cancels
		state.listener(World.field(), "New title")
		helpers.assert_eq(state.cancels - before, 1, "the navigation withdrew, the refusal adds nothing")
	end)
end)

helpers.describe("Retrying a context that failed", function()
	it("does not ask again before the retry interval", function()
		local guard, state = world()
		guard.refresh(true)
		state.answer(nil, false)
		helpers.assert_eq(guard.refresh(true), false)
		state.now = state.now + 999
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(#state.requests, 1)
		state.now = state.now + 1
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 2)
	end)

	for _, case in ipairs({
		{ "an event on another field", function(_, state)
			local other = World.field("/b")
			state.field = other
			state.listener(other)
		end },
		{ "a successful read and a navigation", function(guard, state)
			state.notify = false
			state.now = state.now + 1000
			guard.refresh(true)
			state.answer()
			guard.refresh(true)
			guard.invalidate()
		end },
	}) do
		it("waits for the desktop after a read the detector abandoned, after " .. case[1], function()
			local guard, state = world()
			guard.refresh(true)
			state.answer(nil, false)
			guard.refresh(true)
			case[2](guard, state)
			state.dispatch = function(request)
				state.epoch = state.epoch + 1
				return request.operation
			end
			state.now = state.now + 250
			guard.refresh(true)
			local asked = #state.requests
			state.requests[asked].settled = true
			state.now = state.now + 5000
			guard.refresh(true)
			guard.refresh(true)
			helpers.assert_eq(#state.requests, asked)
		end)
	end

	it("does not count an answer for a field the detector has already left", function()
		local guard, state = world()
		state.dispatch = function(request)
			state.epoch = state.epoch + 1
			return request.operation
		end
		guard.refresh(true)
		state.requests[1].settled = true
		guard.refresh(true)
		helpers.assert_eq(reason_of(guard), "window:context_pending")
	end)

	it("counts as a failure an answer that arrives after the detector moved", function()
		local guard, state = world()
		guard.refresh(true)
		state.epoch = state.epoch + 1
		state.answer()
		guard.refresh(true)
		helpers.assert_eq(reason_of(guard), "window:context_unavailable")
	end)

	it("starts nothing once stopped", function()
		local guard, state = world()
		guard.stop()
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(#state.requests, 0)
	end)
end)

helpers.describe("Releasing the helper at stop", function()
	it("is done with a helper that returned no operation", function()
		local guard, state = world()
		state.dispatch = function() return nil end
		guard.refresh(true)
		helpers.assert_eq(guard.stop(), true)
		helpers.assert_eq(guard.has_context_operation(), false)
	end)

	it("keeps the debt of a helper that failed without saying what it started", function()
		local guard, state = world()
		state.dispatch = function() error("launch") end
		guard.refresh(true)
		helpers.assert_eq(guard.stop(), false)
		helpers.assert_eq(guard.has_context_operation(), true)
	end)

	it("cancels once when the cancellation itself reports a navigation", function()
		local guard, state = world()
		guard.refresh(true)
		local reentered = false
		state.on_operation_cancel = function()
			if reentered then return end
			reentered = true
			guard.invalidate()
		end
		guard.invalidate()
		helpers.assert_eq(state.requests[1].cancels, 1)
	end)

	it("drops the joined field, its text and its prediction", function()
		local guard, state = world()
		state.join()
		local cancels, resets = state.cancels, state.resets
		guard.stop()
		helpers.assert_eq(guard.current_context(), nil)
		helpers.assert_eq(state.cancels, cancels + 1)
		helpers.assert_eq(state.resets, resets + 1)
	end)

	it("answers its own cancellation of the watcher as refused", function()
		local guard, state = world({ mode = "watch" })
		guard.invalidate()
		helpers.assert_eq(state.echo_answer, false)
	end)
end)
