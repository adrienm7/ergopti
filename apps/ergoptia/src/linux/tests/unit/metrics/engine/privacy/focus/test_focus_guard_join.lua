--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_join.lua

--- ==============================================================================
--- MODULE: Joining A Field To Its Window Context
--- DESCRIPTION:
--- Typing is recorded only once the focused field and the window that owns it are
--- known to be the same, and allowed by the privacy rules. These cases make
--- every part of that join fail, lie or arrive late.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.privacy.guard_world")

local function closed(guard, state, why)
	helpers.assert_true(guard.blocks_text(), why)
	helpers.assert_nil(guard.current_context(), why)
end

local refusals = {
	{ "a publisher that throws", function(state) state.publish = function() error("no") end end },
	{ "a publisher that refuses", function(state) state.publish = function() return false, false end end },
	{ "a publisher that says nothing of protection", function(state) state.publish = function() return true end end },
	{ "a navigation during publication", function(state, guard)
		state.publish = function() guard.invalidate(); return true, false end
	end },
	{ "a detector that throws", function(state) state.accept_focus = function() error("no") end end },
	{ "a detector that refuses", function(state) state.accept_focus = false end },
	{ "a navigation during admission", function(state, guard)
		state.accept_focus = function() guard.invalidate(); return true end
	end },
}

helpers.describe("The asynchronous join", function()
	it("opens metrics for an ordinary field and closes them for a protected one", function()
		for _, case in ipairs({ { false, World.TEXT, "false/true" }, { true, World.TEXT, "true/true" },
			{ false, 41, "false/true" } }) do
			local guard, state = World.new()
			state.protected, state.field.role = case[1], case[2]
			helpers.assert_eq(state.join(), true)
			helpers.assert_eq(state.verdicts[#state.verdicts], case[3], tostring(case[2]))
			helpers.assert_eq(guard.current_context().app_id, "editor")
			helpers.assert_eq(guard.is_pending(), false)
			helpers.assert_eq(guard.has_context_operation(), false)
		end
	end)

	it("hands the helper the field and a label of its own guard", function()
		local first, one = World.new()
		local second, two = World.new()
		first.refresh(true)
		second.refresh(true)
		helpers.assert_eq(one.requests[1].field.path, "/a")
		helpers.assert_eq(one.requests[1].field.role, World.TEXT)
		helpers.assert_true(one.requests[1].owner ~= two.requests[1].owner)
	end)

	it("never asks the helper about a password field, and says it was read", function()
		local guard, state = World.new()
		state.field.role, state.notify = World.PASSWORD, false
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(state.take(), "true/true")
		helpers.assert_eq(#state.requests, 0)
		state.field = nil
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(state.take(), "")
		helpers.assert_eq(#state.requests, 0)
	end)

	it("waits for the focus to settle after a navigation", function()
		local guard, state = World.new()
		state.join()
		state.field.path = "/b"
		guard.invalidate()
		helpers.assert_eq(guard.refresh(), false)
		state.now = state.now + 249
		guard.refresh()
		helpers.assert_eq(#state.requests, 1)
		state.now = state.now + 1
		guard.refresh()
		helpers.assert_eq(#state.requests, 2)
	end)

	it("does nothing once the field is joined", function()
		local guard, state = World.new()
		state.join()
		local barriers = #state.barriers
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(#state.barriers, barriers)
	end)
end)

helpers.describe("The asynchronous join, continued", function()
	for _, case in ipairs({
		{ "no answer", false },
		{ "no application", World.context("") },
		{ "an application that is no text", { app_id = 7, title = "t", native_identity = "n" } },
		{ "a title that is no text", { app_id = "a", title = 7, native_identity = "n" } },
		{ "a window identity that is no text", { app_id = "a", title = "t", native_identity = 7 } },
		{ "an empty window identity", World.context("a", "t", "") },
	}) do
		it("publishes nothing for " .. case[1], function()
			local guard, state = World.new()
			guard.refresh(true)
			state.answer(1, case[2])
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(#state.published, 0)
			closed(guard, state, case[1])
			local _, _, reason = guard.text_automation()
			helpers.assert_eq(reason, "context_unavailable")
		end)
	end

	it("accepts a window with an empty title", function()
		local guard, state = World.new()
		helpers.assert_eq(state.join(World.context("a", "")), true)
		helpers.assert_eq(guard.current_context().title, "")
	end)

	it("says the context is pending before any failure, and again after a success", function()
		local guard, state = World.new()
		local function reason() return select(3, guard.text_automation()) end
		helpers.assert_eq(reason(), "context_pending")
		guard.refresh(true)
		state.answer(1, false)
		guard.refresh(true)
		helpers.assert_eq(reason(), "context_unavailable")
		state.now = state.now + 1000
		helpers.assert_eq(state.join(), true)
		state.field.path = "/b"
		helpers.assert_eq(reason(), "context_pending")
	end)

	it("tries the same field again only after the retry interval", function()
		local guard, state = World.new()
		guard.refresh(true)
		state.answer(1, false)
		guard.refresh(true)
		state.now = state.now + 999
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 1)
		state.now = state.now + 1
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 2)
		helpers.assert_eq(state.join ~= nil, true)
		state.answer(2)
		helpers.assert_eq(guard.refresh(true), true)
	end)
end)

helpers.describe("The asynchronous join, continued 2", function()
	it("drops an answer for a field that moved without a notification", function()
		for _, move in ipairs({
			function(state) state.field.path = "/b" end,
			function(state) state.field.role = 62 end,
			function(state) state.field.bus = ":1.8" end,
			function(state) state.field = nil end,
			function(state) state.epoch = state.epoch + 1 end,
		}) do
			local guard, state = World.new()
			state.notify = false
			guard.refresh(true)
			state.answer(1)
			move(state)
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(#state.published, 0)
			helpers.assert_true(guard.is_pending())
		end
	end)

	it("tells apart two fields whose path and role concatenate alike", function()
		local guard, state = World.new()
		state.field = World.field("/a1", 6)
		state.join()
		state.field = World.field("/a", 16)
		helpers.assert_true(guard.blocks_text())
		helpers.assert_eq(guard.current_context(), nil)
	end)

	for _, case in ipairs(refusals) do
		it("stays closed after " .. case[1], function()
			local guard, state = World.new()
			case[2](state, guard)
			helpers.assert_eq(state.join(), false)
			closed(guard, state, case[1])
			helpers.assert_true(guard.is_pending())
			helpers.assert_true(not state.take():find("false/", 1, true), "metrics were opened")
		end)
	end

	it("passes the protection the publisher found to the detector", function()
		local _, state = World.new()
		state.publish = function() return true, true end
		state.join()
		helpers.assert_eq(state.focus_published.protected, true)
		helpers.assert_eq(state.verdicts[#state.verdicts], "true/true")
	end)
end)

helpers.describe("The helper that runs the join", function()
	it("authorizes only the request still wanted", function()
		local guard, state = World.new()
		guard.refresh(true)
		local authorized = state.requests[1].authorized
		helpers.assert_eq(authorized(), true)
		state.epoch = state.epoch + 1
		helpers.assert_eq(authorized(), false)
		state.epoch = state.epoch - 1
		guard.invalidate()
		helpers.assert_eq(authorized(), false)
		local other, two = World.new()
		other.refresh(true)
		other.stop()
		helpers.assert_eq(two.requests[1].authorized(), false)
	end)

	it("never lets a replaced request authorize or answer", function()
		local guard, state = World.new()
		guard.refresh(true)
		local first = state.requests[1]
		first.settled = true
		state.field.path = "/b"
		state.listener(World.field("/b"))
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 2)
		helpers.assert_eq(first.authorized(), false)
		first.callback(World.context("stale"))
		state.requests[2].settled = true
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(#state.published, 0)
	end)

	it("is canceled at once when the field moves or the user navigates", function()
		for _, move in ipairs({
			function(guard, state) state.field.path = "/b"; state.listener(state.field) end,
			function(guard) guard.invalidate() end,
			function(guard) guard.stop() end,
		}) do
			local guard, state = World.new()
			guard.refresh(true)
			move(guard, state)
			helpers.assert_true(state.requests[1].cancels > 0)
			helpers.assert_true(guard.has_context_operation())
			state.requests[1].settled = true
			helpers.assert_eq(guard.stop(), true)
			helpers.assert_eq(guard.has_context_operation(), false)
		end
	end)

	it("keeps an unfinished helper until it has retired", function()
		local guard, state = World.new()
		guard.refresh(true)
		helpers.assert_eq(guard.stop(), false)
		helpers.assert_true(guard.has_context_operation())
		state.requests[1].settled = true
		helpers.assert_eq(guard.stop(), true)
	end)

	it("retires at once a request the dispatch already made useless", function()
		local guard, state = World.new()
		state.dispatch = function(request) guard.invalidate(); return request.operation end
		guard.refresh(true)
		helpers.assert_true(state.requests[1].cancels >= 1)
	end)
end)

helpers.describe("The helper that runs the join, continued", function()
	it("retires at once a request whose epoch moved during the dispatch", function()
		local guard, state = World.new()
		state.dispatch = function(request)
			state.epoch = state.epoch + 1
			request.settled = true
			return request.operation
		end
		guard.refresh(true)
		helpers.assert_eq(state.requests[1].cancels, 1)
		helpers.assert_eq(guard.has_context_operation(), false)
	end)

	it("takes a helper that returns nothing as a failure to retry later", function()
		local guard, state = World.new()
		state.dispatch = function() return nil end
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(select(3, guard.text_automation()), "context_unavailable")
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(guard.has_context_operation(), false)
		state.dispatch = nil
		state.now = state.now + 1000
		helpers.assert_eq(state.join(), true)
	end)

	it("can stop right after a helper that returned nothing", function()
		local guard, state = World.new()
		state.dispatch = function() return nil end
		guard.refresh(true)
		helpers.assert_eq(guard.stop(), true)
		helpers.assert_eq(guard.has_context_operation(), false)
	end)

	for _, case in ipairs({
		{ "throws", function() error("no helper") end },
		{ "returns no operation table", function() return 5 end },
		{ "returns an operation it cannot cancel", function() return { is_settled = function() return true end } end },
		{ "returns an operation it cannot watch", function() return { cancel = function() end } end },
	}) do
		it("never starts a second helper after one that " .. case[1], function()
			local guard, state = World.new()
			state.dispatch = case[2]
			helpers.assert_eq(guard.refresh(true), false)
			state.now = state.now + 10000
			helpers.assert_eq(guard.refresh(true), false)
			guard.invalidate()
			state.now = state.now + 10000
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(#state.requests, 1)
			helpers.assert_eq(guard.stop(), false)
			helpers.assert_true(guard.has_context_operation())
		end)
	end

	it("cannot be restarted from inside its own cancellation", function()
		local guard, state = World.new()
		guard.refresh(true)
		local inner
		state.on_operation_cancel = function()
			local pumps = state.pumps
			local stopped = guard.stop()
			inner = { stopped = stopped, pumped = state.pumps - pumps }
			state.on_operation_cancel = nil
		end
		guard.invalidate()
		helpers.assert_eq(inner.stopped, false)
		helpers.assert_eq(inner.pumped, 0)
	end)
end)

helpers.describe("Re-entry while the guard is busy", function()
	it("refuses to refresh from inside a refresh, a notification or a cancellation", function()
		local guard, state = World.new()
		local answers = {}
		local function reenter()
			local pumps = state.pumps
			answers[#answers + 1] = tostring(guard.refresh(true)) .. "/" .. (state.pumps - pumps)
		end
		state.on_barrier = function() state.on_barrier = nil; reenter() end
		guard.refresh(true)
		state.on_cancel = reenter
		state.field.path = "/b"
		state.listener(state.field)
		state.on_cancel = nil
		state.on_operation_cancel = reenter
		state.requests[1].settled = false
		state.field.path = "/c"
		guard.invalidate()
		helpers.assert_eq(answers[1], "false/0")
		helpers.assert_eq(answers[2], "false/0")
		helpers.assert_eq(answers[3], "false/0")
	end)

	it("hands a failure of the watcher to the caller and stays usable", function()
		local guard, state = World.new()
		state.on_pump = function() error("watcher failed", 0) end
		local ok, reason = pcall(guard.refresh, true)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "watcher failed")
		state.on_pump = nil
		helpers.assert_eq(state.join(), true)
	end)

	it("does nothing once stopped", function()
		local guard, state = World.new()
		guard.stop()
		local pumps = state.pumps
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(state.pumps, pumps)
		helpers.assert_eq(#state.requests, 0)
		helpers.assert_nil(guard.invalidate())
		helpers.assert_eq(state.pumps, pumps)
	end)
end)

local function sync()
	return World.new({ mode = "sync" })
end

helpers.describe("The synchronous join", function()
	it("opens metrics for an ordinary field and closes them for a protected one", function()
		for _, case in ipairs({ { false, World.TEXT, "false/true" }, { true, World.TEXT, "true/true" },
			{ false, 41, "false/true" } }) do
			local guard, state = sync()
			state.protected, state.field.role = case[1], case[2]
			helpers.assert_eq(guard.refresh(true), true)
			helpers.assert_eq(state.verdicts[#state.verdicts], case[3])
			helpers.assert_eq(guard.current_context().title, "Notes")
			helpers.assert_eq(guard.refresh(true), false, "nothing is pending any more")
			helpers.assert_eq(state.captures, 1)
		end
	end)

	it("asks nothing about a password field or no field, nor before the focus settled", function()
		local guard, state = sync()
		state.notify = false
		state.field.role = World.PASSWORD
		helpers.assert_eq(guard.refresh(true), false)
		state.field = nil
		helpers.assert_eq(guard.refresh(true), false)
		state.field = World.field()
		guard.invalidate()
		helpers.assert_eq(guard.refresh(), false)
		helpers.assert_eq(state.captures, nil)
		state.now = state.now + 250
		helpers.assert_eq(guard.refresh(), true)
	end)

	for _, case in ipairs({
		{ "a helper that throws", function(state) state.capture = function() error("no") end end },
		{ "no context", function(state) state.capture = function() return nil end end },
		{ "no application", function(state) state.capture = function() return World.context("") end end },
		{ "an application that is no text",
			function(state) state.capture = function() return { app_id = 7, title = "t", native_identity = "n" } end end },
		{ "a title that is no text",
			function(state) state.capture = function() return { app_id = "a", title = 7, native_identity = "n" } end end },
		{ "a window identity that is no text",
			function(state) state.capture = function() return { app_id = "a", title = "t", native_identity = 7 } end end },
		{ "an empty window identity", function(state) state.capture = function() return World.context("a", "t", "") end end },
		{ "a field that moved meanwhile", function(state)
			state.notify = false
			state.capture = function() state.field.path = "/b"; return World.context() end
		end },
		{ "a navigation meanwhile", function(state, guard)
			state.notify = false
			state.capture = function() guard.invalidate(); return World.context() end
		end },
		{ "a publisher that throws", function(state) state.publish = function() error("no") end end },
		{ "a publisher that refuses", function(state) state.publish = function() return false, false end end },
		{ "a publisher silent on protection", function(state) state.publish = function() return true end end },
		{ "a navigation during publication", function(state, guard)
			state.publish = function() guard.invalidate(); return true, false end
		end },
		{ "a detector that refuses", function(state) state.accept_focus = false end },
		{ "a navigation during admission", function(state, guard)
			state.accept_focus = function() guard.invalidate(); return true end
		end },
	}) do
		it("stays closed after " .. case[1] .. " and can try again", function()
			local guard, state = sync()
			case[2](state, guard)
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_nil(guard.current_context())
			helpers.assert_true(not state.take():find("false/", 1, true), "metrics were opened")
			state.capture, state.publish, state.accept_focus, state.notify = nil, nil, nil, nil
			state.field = World.field()
			helpers.assert_eq(guard.refresh(true), true, "no join is left open")
		end)
	end
end)

helpers.describe("The synchronous join, continued", function()
	it("cannot join from inside its own join, and withholds text meanwhile", function()
		local guard, state = sync()
		local inner
		state.capture = function()
			if inner then return World.context() end
			inner = {}
			state.field.path = "/b"
			state.listener(state.field)
			inner.refresh = guard.refresh(true)
			inner.reason = select(3, guard.text_automation())
			inner.context = guard.current_context()
			return World.context()
		end
		guard.refresh(true)
		helpers.assert_eq(inner.refresh, false)
		helpers.assert_eq(inner.reason, "context_pending")
		helpers.assert_eq(inner.context, nil)
		helpers.assert_eq(state.captures, 1)
	end)
end)
