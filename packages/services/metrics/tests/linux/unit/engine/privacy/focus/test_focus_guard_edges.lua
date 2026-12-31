--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_edges.lua

--- ==============================================================================
--- MODULE: Late, Repeated And Contradicting Focus Answers
--- DESCRIPTION:
--- A helper that answers late, a detector moved while it was asked and a check
--- made while the guard is still joining must none of them open recording or
--- give generated text a destination.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.guard_world")

local TARGET = "atspi::1.7:/a"
local ALLOW = { window_policy = function() return true end }

local function joined(options)
	local guard, state = World.new(options)
	state.join()
	return guard, state
end

local function reason(guard)
	return select(3, guard.text_automation())
end

helpers.describe("The window mode's reasons", function()
	it("admits ordinary text when the context failed or the field stays unknown", function()
		local guard, state = World.new({ opts = ALLOW })
		guard.refresh(true)
		state.answer(1, false)
		guard.refresh(true)
		local allowed, mode, why = guard.text_automation()
		helpers.assert_eq(tostring(allowed) .. " " .. mode .. " " .. why, "true window context_unavailable")
		local probe = World.new({ mode = "probe", opts = ALLOW })
		allowed, mode, why = probe.text_automation()
		helpers.assert_eq(tostring(allowed) .. " " .. mode .. " " .. why, "true window field_unknown")
	end)

	it("names an unknown field when the watcher's field is not admitted", function()
		local guard, state = World.new({ mode = "watch" })
		state.accept_focus = false
		helpers.assert_eq(reason(guard), "field_unknown")
		local same, two = World.new({ mode = "watch" })
		two.accept_focus = false
		two.field = World.field("/b")
		helpers.assert_eq(reason(same), "field_unknown")
	end)

	it("records the field mode", function()
		local guard = joined()
		guard.text_automation()
		helpers.assert_eq(guard.automation_state().mode, "field")
	end)
end)

helpers.describe("A check made while the field is being joined", function()
	it("reads nothing from the desktop", function()
		local guard, state = World.new()
		guard.refresh(true)
		local pumps = state.pumps
		helpers.assert_eq(guard.blocks_text(), true)
		helpers.assert_eq(state.pumps, pumps)
		helpers.assert_eq(guard.refresh(true), false)
	end)

	it("reads the desktop again once the field moved or the user navigated", function()
		for _, move in ipairs({
			function(guard, state) state.field = nil; state.listener(nil) end,
			function(guard, state) state.field = nil; guard.invalidate(); state.now = state.now + 250 end,
		}) do
			local guard, state = World.new()
			guard.refresh(true)
			move(guard, state)
			helpers.assert_eq(reason(guard), "atspi_unavailable")
		end
	end)

	it("starts no synchronous join or pump from inside one", function()
		local guard, state = World.new({ mode = "sync" })
		local inner
		state.capture = function()
			if not inner then
				inner = {}
				guard.invalidate()
				local pumps = state.pumps
				inner.answer = guard.refresh(true)
				inner.pumps = state.pumps - pumps
			end
			return World.context()
		end
		guard.refresh(true)
		helpers.assert_eq(inner.answer, false)
		helpers.assert_eq(inner.pumps, 0)
		helpers.assert_eq(state.captures, 1)
	end)

	it("pumps the watcher before a synchronous join", function()
		local guard, state = World.new({ mode = "sync" })
		local pumps = state.pumps
		guard.refresh(true)
		helpers.assert_eq(state.pumps, pumps + 1)
	end)

	it("joins again after a navigation the detector cannot number", function()
		local guard, state = joined({ without = { "invalidateFocus" } })
		guard.invalidate()
		helpers.assert_eq(state.join(), true)
		helpers.assert_eq(#state.requests, 2)
	end)
end)

helpers.describe("A helper answering too late", function()
	it("is ignored when it answers while no longer authorized", function()
		local guard, state = World.new()
		guard.refresh(true)
		state.epoch = state.epoch + 1
		state.answer(1)
		state.epoch = state.epoch - 1
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(#state.published, 0)
	end)

	it("stays retired, and is canceled again until it acknowledges", function()
		local guard, state = World.new()
		state.dispatch = function(request) state.epoch = state.epoch + 1; return request.operation end
		guard.refresh(true)
		local request = state.requests[1]
		state.epoch = state.epoch - 1
		helpers.assert_eq(request.authorized(), false)
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(request.cancels, 2)
		helpers.assert_eq(guard.has_context_operation(), true)
	end)

	it("is canceled once when stopping re-enters its cancellation", function()
		local guard, state = World.new()
		guard.refresh(true)
		local nested = 0
		state.on_operation_cancel = function()
			nested = nested + 1
			if nested == 1 then guard.stop() end
		end
		guard.invalidate()
		helpers.assert_eq(nested, 1)
	end)

	it("answers false while the retry interval runs", function()
		local guard, state = World.new()
		guard.refresh(true)
		state.answer(1, false)
		guard.refresh(true)
		helpers.assert_eq(guard.refresh(true), false)
	end)

	it("leaves a navigation made during a refused title publication in charge", function()
		local guard, state = joined()
		state.take()
		state.publish = function() guard.invalidate(); return false end
		state.listener(World.field(), "Other")
		helpers.assert_eq(state.take(), "true")
	end)

	it("keeps an owner over the first question, and lapses one over a retry for good", function()
		local guard, state = World.new({ opts = ALLOW })
		state.notify = false
		guard.text_automation()
		local first = assert(guard.capture_text_owner())
		guard.refresh(true)
		helpers.assert_eq(first.cached(), true)
		state.answer(1, false)
		guard.refresh(true)
		state.listener(World.field("/b"))
		state.field = World.field("/b")
		guard.refresh(true)
		state.answer(2, false)
		guard.refresh(true)
		state.now = state.now + 1000
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 3)
		helpers.assert_eq(first.cached(), false)
	end)
end)

helpers.describe("The watcher's own echo", function()
	it("is answered as ignored during a navigation", function()
		for _, mode in ipairs({ "async", "watch" }) do
			local guard, state = World.new({ mode = mode })
			state.echo_answer = "unset"
			guard.invalidate()
			helpers.assert_eq(state.echo_answer, false, mode)
		end
	end)

	it("tells apart two watched fields whose path and role concatenate alike", function()
		local _, state = World.new({ mode = "watch" })
		state.listener(World.field("/a1", 6))
		state.cancels = 0
		state.listener(World.field("/a", 16))
		helpers.assert_eq(state.cancels, 1)
	end)
end)

helpers.describe("Stopping", function()
	it("cancels the prediction, drops the pending text and moves the epoch", function()
		local guard, state = joined()
		state.cancels, state.resets, state.invalidations = 0, 0, 0
		guard.stop()
		helpers.assert_eq(state.cancels .. "/" .. state.resets .. "/" .. state.invalidations, "1/1/1")
	end)
end)

helpers.describe("A destination under a disagreeing detector", function()
	it("is never given for a protected context the detector calls ordinary", function()
		local guard, state = joined()
		state.protected = true
		state.secure_answer = function() return false end
		guard.blocks_text()
		helpers.assert_nil(guard.admitted_text_identity())
	end)

	it("is given for any admitted role that is not a password", function()
		local guard, state = World.new()
		state.field.role = 41
		state.join()
		helpers.assert_eq(guard.focused_text_identity(), TARGET)
		helpers.assert_eq(guard.admitted_text_identity(), TARGET)
		local owner = assert(guard.capture_text_owner())
		helpers.assert_eq(owner.current(), true)
	end)

	it("is not named or current when the fresh answer is refused", function()
		local guard, state = joined()
		local owner = assert(guard.capture_text_owner())
		state.secure_answer = function() return true end
		helpers.assert_nil(guard.focused_text_identity())
		helpers.assert_eq(owner.current(), false)
	end)

	it("is not claimed after the detector moved on by itself", function()
		local guard, state = joined()
		state.epoch = state.epoch + 1
		guard.blocks_text()
		helpers.assert_nil(guard.admitted_text_identity())
		helpers.assert_nil(guard.focused_text_identity())
	end)

	it("asks the worker nothing once a port was replaced", function()
		local guard, state = joined()
		state.watch.pump = function() end
		state.barriers = {}
		helpers.assert_nil(guard.capture_field_owner())
		helpers.assert_eq(#state.barriers, 0)
	end)

	it("asks nothing more once a window destination has lapsed", function()
		local guard, state = World.new({ opts = ALLOW })
		state.field = nil
		guard.text_automation()
		local owner = assert(guard.capture_text_owner())
		guard.invalidate()
		local pumps = state.pumps
		helpers.assert_eq(owner.current(), false)
		helpers.assert_eq(state.pumps, pumps)
	end)

	it("does not stay current when a field is announced during its own check", function()
		local guard, state = World.new({ opts = ALLOW })
		state.field = nil
		guard.text_automation()
		local owner = assert(guard.capture_text_owner())
		state.on_pump = function()
			state.on_pump = nil
			state.listener(World.field())
		end
		helpers.assert_eq(owner.current(), false)
	end)
end)

helpers.describe("A port that raises while the field is withdrawn", function()
	--- An admitted field whose clock raises while `broken.clock` is set.
	local function admitted()
		local broken, state, guard = {}, nil, nil
		guard, state = joined({ opts = { now_ms = function()
			if broken.clock then error("the clock is gone") end
			return state and state.now or 1000
		end } })
		helpers.assert_eq(state.metrics_closed, false, "the field was admitted")
		return guard, state, broken
	end

	it("has withdrawn it, and the text typed in it, when the clock raises", function()
		local guard, state, broken = admitted()
		local resets, cancels = state.resets, state.cancels
		broken.clock = true
		helpers.assert_eq(pcall(guard.invalidate), false)
		broken.clock = false
		helpers.assert_eq(state.metrics_closed, true)
		helpers.assert_eq(state.resets, resets + 1, "the typed text is forgotten")
		helpers.assert_eq(state.cancels, cancels + 1, "the prediction is canceled")
		guard.invalidate()
		helpers.assert_eq(state.join(), true, "the next navigation starts over")
	end)

	it("has withdrawn it when the detector raises", function()
		local guard, state = admitted()
		state.on_invalidate = function() error("the detector is gone") end
		helpers.assert_eq(pcall(guard.invalidate), false)
		helpers.assert_eq(state.metrics_closed, true)
	end)

	it("has withdrawn a field the watcher reports lost when the detector raises", function()
		local _, state = admitted()
		state.on_invalidate = function() error("the detector is gone") end
		helpers.assert_eq(pcall(state.listener, nil), false)
		helpers.assert_eq(state.metrics_closed, true)
	end)
end)
