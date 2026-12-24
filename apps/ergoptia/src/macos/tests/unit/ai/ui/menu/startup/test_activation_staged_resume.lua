--- tests/unit/ai/ui/menu/startup/test_activation_staged_resume.lua

--- ==============================================================================
--- MODULE: Activation Staged Resume
--- DESCRIPTION:
--- Follows the timer the real activation pause owner stages for a committed
--- resume, until the activation continues, completes or is cancelled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_owner = Fixture.with_owner





-- ================================
-- ================================
-- ======= 1/ Staged Resume =======
-- ================================
-- ================================

helpers.describe("activation pause owner: a committed resume (1 of 4)", function()
	helpers.it("continues once the public gate opens, under a new authorization", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.pause()
			helpers.assert_eq(f.stage(), true)
			helpers.assert_eq(f.take_calls(), { "join", "timer.after 0" })
			helpers.assert_eq(f.resumes, {}, "nothing continues before the gate opens")
			f.deliver(f.timers[1])
			helpers.assert_eq(f.resumes, { { 1, true } })
			helpers.assert_eq(f.controller.capture(token), 3)
			helpers.assert_eq(f.controller.is_current(token, 3), true)
			helpers.assert_eq(f.controller.is_current(token, 1), false)
			helpers.assert_eq(f.take_lines(), {})
			f.timers[1].callback()
			helpers.assert_eq(#f.resumes, 1, "a duplicated delivery of a consumed stage is inert")
			f.owner.pause()
			helpers.assert_eq(f.controller.capture(token), 4, "the continued work is fenced by the next pause")
		end)
	end)

	helpers.it("forgets the authorization of before the committed pause", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.pause()
			f.stage()
			f.deliver(f.timers[1])
			f.owner.resume()
			helpers.assert_eq(f.controller.capture(token), 3, "no pause is left to roll back")
			f.owner.pause()
			helpers.assert_eq(f.controller.capture(token), 4, "the next pause fences the continued work")
			f.owner.resume()
			helpers.assert_eq(f.controller.is_current(token, 3), true)
			helpers.assert_eq(f.controller.is_current(token, 1), false)
		end)
	end)

	helpers.it("waits again when the timer runs before the gate opens", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.stage()
			f.paused = true
			f.deliver(f.timers[1])
			helpers.assert_eq(f.resumes, {})
			helpers.assert_eq(f.live(), { 0 })
			f.paused = false
			f.deliver(f.timers[2])
			helpers.assert_eq(f.resumes, { { 1, true } })
			helpers.assert_eq(f.live(), {})
		end)
	end)

	helpers.it("drops a stage of another epoch or over an unreadable state", function()
		for _, change in ipairs({
			function(f) f.epoch = f.epoch + 1 end,
			function(f) f.paused = "unreadable" end,
		}) do
			with_owner(nil, function(f)
				f.begin()
				f.pause()
				f.stage()
				change(f)
				f.deliver(f.timers[1])
				helpers.assert_eq(f.resumes, {})
				helpers.assert_eq(#f.timers, 1)
			end)
		end
	end)
end)

helpers.describe("activation pause owner: a committed resume (2 of 4)", function()
	helpers.it("clears the replay debt only after an accepted continuation", function()
		for _, accepted in ipairs({ true, false }) do
			with_owner(nil, function(f)
				f.begin()
				f.join = { true, true }
				f.pause()
				f.stage()
				f.outcome = accepted
				f.deliver(f.timers[1])
				f.join = { true, false }
				f.outcome = true
				f.owner.pause()
				f.owner.resume()
				helpers.assert_eq(f.resumes, { { 1, true }, { 1, not accepted } })
			end)
		end
	end)

	helpers.it("cancels the staged timer of a repeated pause", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.stage()
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.live(), {})
			f.timers[1].callback()
			helpers.assert_eq(f.resumes, {}, "a queued callback of a cancelled stage is inert")
		end)
	end)

	helpers.it("never continues from a stage whose cancellation was refused", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.stage()
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.owner.pause(), false)
			f.answers["timer.cancel"] = nil
			f.deliver(f.timers[1])
			helpers.assert_eq(f.live(), {})
			helpers.assert_eq(f.resumes, {})
		end)
	end)

	helpers.it("settles a pause that re-enters the acquisition of the stage", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			local reentrant
			f.answers["timer.after"] = function(handle)
				reentrant = f.owner.pause()
				return handle, true
			end
			f.stage()
			helpers.assert_eq(reentrant, true, "no published timer is left to stop")
			f.take_calls()
			f.owner.pause()
			helpers.assert_eq(f.take_calls(), { "join" }, "the settled stage is owned no more")
			f.deliver(f.timers[1])
			helpers.assert_eq(f.resumes, {}, "the fenced stage never continues")
		end)
	end)
end)

helpers.describe("activation pause owner: a committed resume (3 of 4)", function()
	helpers.it("retains a stage whose cancellation is refused", function()
		for _, case in ipairs({
			{ answer = false, detail = "false" },
			{ answer = Fixture.silent, detail = "nil" },
			{ answer = Fixture.raises("stop failed"), detail = "stop failed" },
			{ answer = function() error(true, 0) end, detail = "true" },
		}) do
			with_owner(nil, function(f)
				local token = f.begin()
				f.pause()
				f.stage()
				f.take_calls()
				f.answers["timer.cancel"] = case.answer
				local refusal = "error LLM activation resume-stage cancellation refused: " .. case.detail .. "."
				helpers.assert_eq(f.owner.pause(), false, case.detail)
				helpers.assert_eq(f.take_lines(), { refusal })
				helpers.assert_eq(f.owner.resume(), false, case.detail)
				helpers.assert_eq(#f.timers, 1, "no sibling stage beside an unsettled one")
				helpers.assert_eq(f.controller.complete(token), false, case.detail)
				helpers.assert_eq(f.controller.is_current(token, 2), false)
				helpers.assert_nil(f.controller.capture(token), "a completed token captures nothing")
				f.answers["timer.cancel"] = nil
				helpers.assert_eq(f.controller.complete(token), true)
				helpers.assert_eq(f.controller.scope_idle(), true)
				helpers.assert_eq(f.live(), {})
			end)
		end
	end)

	helpers.it("observes a refused stop once, then continues when it settles", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.stage()
			f.answers["timer.cancel"] = false
			local timer = f.timers[1]
			f.deliver(timer)
			timer.callback()
			helpers.assert_eq(#timer.observers, 1)
			helpers.assert_eq(f.resumes, {})
			f.answers["timer.cancel"] = nil
			f.deliver(timer)
			helpers.assert_eq(f.resumes, { { 1, true } })
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("reports a refused observation and asks again on the next delivery", function()
		for _, case in ipairs({
			{ answer = false, detail = "false" },
			{ answer = Fixture.raises("observer full"), detail = "observer full" },
			{ answer = function() error(true, 0) end, detail = "true" },
		}) do
			with_owner(nil, function(f)
				f.begin()
				f.pause()
				f.stage()
				f.answers["timer.cancel"] = false
				f.answers["timer.onSettled"] = case.answer
				local timer = f.timers[1]
				f.deliver(timer)
				helpers.assert_eq(f.take_lines(),
					{ "error LLM activation resume-stage observation refused: " .. case.detail .. "." })
				f.answers["timer.onSettled"] = nil
				timer.callback()
				f.answers["timer.cancel"] = nil
				f.deliver(timer)
				helpers.assert_eq(f.resumes, { { 1, true } }, case.detail)
			end)
		end
	end)
end)

helpers.describe("activation pause owner: a committed resume (4 of 4)", function()
	helpers.it("holds an unsettled stage when settlement cannot be observed", function()
		with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.stage()
			f.answers["timer.cancel"] = false
			f.scheduler.onSettled = nil
			f.deliver(f.timers[1])
			helpers.assert_eq(f.resumes, {})
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("refuses a resume whose timer was not acquired", function()
		local cases = {
			{ after = function(handle) handle.timer = nil; return handle, true end, detail = "true", owned = 0 },
			{ after = function() return nil, false end, detail = "false", owned = 0 },
			{ after = function(handle) return handle, false end, owned = 1 },
			{ after = function(handle) return handle end, owned = 1 },
			{ after = function(handle) handle.callback(); return handle, true end, detail = "true", owned = 1 },
			{ after = Fixture.raises("no native timer"), detail = "no native timer", owned = 0 },
		}
		for index, case in ipairs(cases) do
			with_owner(nil, function(f)
				local token = f.begin()
				f.pause()
				f.take_calls()
				f.answers["timer.after"] = case.after
				helpers.assert_eq(f.stage(), false, "case " .. index)
				helpers.assert_eq(f.resumes, {}, "case " .. index)
				local lines = f.take_lines()
				helpers.assert_eq(#lines, 1, "case " .. index)
				local prefix = "error LLM activation resume-stage acquisition refused: "
				helpers.assert_eq(lines[1]:sub(1, #prefix), prefix)
				if case.detail then helpers.assert_eq(lines[1]:sub(#prefix + 1), case.detail .. ".") end
				f.take_calls()
				helpers.assert_eq(f.controller.complete(token), true)
				helpers.assert_eq(#f.take_calls(), case.owned,
					"case " .. index .. ": only a live candidate is left to cancel")
				helpers.assert_eq(f.controller.scope_idle(), true, "case " .. index)
			end)
		end
	end)
end)





-- ========================================
-- ========================================
-- ======= 2/ Completion And Cancel =======
-- ========================================
-- ========================================

helpers.describe("activation pause owner: completion and cancellation", function()
	helpers.it("completes only the current activation, once", function()
		with_owner(nil, function(f)
			local token = f.begin()
			helpers.assert_eq(f.controller.complete({}), false)
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			helpers.assert_eq(f.controller.complete(token), true)
			helpers.assert_eq(f.controller.is_current(token, 1), false)
			helpers.assert_eq(f.controller.complete(token), false)
			helpers.assert_eq(f.controller.scope_idle(), true)
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.resumes, {})
		end)
	end)

	helpers.it("cancels an activation, and has nothing to do without one", function()
		with_owner(nil, function(f)
			helpers.assert_eq(f.controller.cancel(), true)
			local token = f.begin()
			helpers.assert_eq(f.controller.cancel(), true)
			helpers.assert_eq(token.authorization, 2, "work that captured the token finds it revoked")
			helpers.assert_eq(f.controller.is_current(token, 2), false)
			helpers.assert_eq(f.controller.scope_idle(), true)
		end)
	end)

	helpers.it("keeps a cancelled activation until its stage settles, then drops it", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.join = { true, true }
			f.pause()
			f.stage()
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.controller.cancel(), false)
			helpers.assert_eq(f.controller.is_current(token, 3), false)
			helpers.assert_nil(f.begin(), "the cancelled activation still owns a timer")
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.controller.scope_idle(), true)
			helpers.assert_eq(f.resumes, {}, "a cancelled activation never continues")
			f.begin()
			f.join = { true, false }
			f.owner.pause()
			f.owner.resume()
			helpers.assert_eq(f.resumes, { { 2, false } })
		end)
	end)

	helpers.it("does not fence a cancelled activation a second time", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.pause()
			f.stage()
			f.answers["timer.cancel"] = false
			f.controller.cancel()
			local revoked = token.authorization
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(token.authorization, revoked)
		end)
	end)
end)
