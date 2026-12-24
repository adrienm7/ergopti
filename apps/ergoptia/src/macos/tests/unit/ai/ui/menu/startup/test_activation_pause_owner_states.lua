--- tests/unit/ai/ui/menu/startup/test_activation_pause_owner_states.lua

--- ==============================================================================
--- MODULE: Activation Pause Owner States
--- DESCRIPTION:
--- Walks the real owner of ai/ui/menu/activation_pause_owner.lua through every
--- admission, pause, rollback, staged resume, completion and cancellation, and
--- asserts which authorization stays valid and which continuation runs. The
--- exact native timer custody is covered by
--- tests/unit/ai/ui/menu/activation/test_pause_owner_timer_transaction.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

--- Builds the real owner over scripted ports.
--- @param options table|nil Changes to the options given to new().
--- @param body function Receives the fixture.
local function with_owner(options, body)
	Fixture.with_ports(function(f)
		local Owner = helpers.load_with_stubs("ai.ui.menu.activation_pause_owner")
		f.join = { true, false }
		local given = {
			script_control = f.script_control,
			pause_join = function()
				f.calls[#f.calls + 1] = "join"
				if type(f.join) == "function" then return f.join() end
				return f.join[1], f.join[2]
			end,
		}
		for key, value in pairs(options or {}) do given[key] = value end
		f.module = Owner
		f.controller = Owner.new(given)
		f.resumes = {}
		f.outcome = true
		--- The continuation of the enable action.
		function f.continue(token, from_pause)
			f.resumes[#f.resumes + 1] = { token.serial, from_pause }
			if type(f.outcome) == "function" then return f.outcome() end
			return f.outcome
		end
		function f.begin() return f.controller.begin(f.continue) end
		--- Commits a pause: the owner first, then the public bit.
		function f.pause()
			f.epoch = f.epoch + 1
			local settled = f.owner.pause()
			f.paused = true
			return settled
		end
		--- Resumes: the owner stages its work while the public bit is still set.
		function f.stage()
			f.epoch = f.epoch + 1
			local committed = f.owner.resume()
			f.paused = false
			return committed
		end
		f.take_calls()
		body(f)
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ Registration =======
-- ===============================
-- ===============================

helpers.describe("activation pause owner: registration", function()
	helpers.it("registers one owner under its public name", function()
		Fixture.with_ports(function(f)
			local Owner = helpers.load_with_stubs("ai.ui.menu.activation_pause_owner")
			local controller = Owner.new({ script_control = f.script_control })
			helpers.assert_eq(f.take_calls(), { "register llm_activation" })
			helpers.assert_eq(controller.is_registered(), true)
			helpers.assert_true(rawequal(controller.owner_for_test(), f.owner))
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("admits no activation when the registration is refused", function()
		for _, case in ipairs({
			{ answer = false, detail = "false" },
			{ answer = "ok", detail = "ok" },
			{ answer = Fixture.raises("registry sealed"), detail = "registry sealed" },
			{ answer = function() error(true, 0) end, detail = "true" },
		}) do
			Fixture.with_ports(function(f)
				f.answers.register = case.answer
				local Owner = helpers.load_with_stubs("ai.ui.menu.activation_pause_owner")
				local controller = Owner.new({ script_control = f.script_control })
				helpers.assert_eq(controller.is_registered(), false, case.detail)
				helpers.assert_nil(controller.begin(function() return true end), case.detail)
				helpers.assert_eq(f.take_lines(), {
					"error LLM activation pause-owner registration refused: " .. case.detail .. ".",
				})
				helpers.assert_eq(f.tags, { ["menu_llm.activation_pause_owner"] = true })
			end)
		end
	end)

	helpers.it("stays unregistered and silent without a registration port", function()
		for _, control in ipairs({ false, "control", {} }) do
			with_owner({ script_control = control }, function(f)
				helpers.assert_eq(f.controller.is_registered(), false)
				helpers.assert_nil(f.begin())
				helpers.assert_eq(f.take_lines(), {})
			end)
		end
		with_owner(nil, function(f)
			local bare = f.module.new()
			helpers.assert_eq(bare.is_registered(), false)
			helpers.assert_eq(bare.scope_idle(), true)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Admission =======
-- ============================
-- ============================

helpers.describe("activation pause owner: admission", function()
	helpers.it("admits one activation at a time with a valid first authorization", function()
		with_owner(nil, function(f)
			helpers.assert_eq(f.controller.scope_idle(), true)
			local token = f.begin()
			helpers.assert_eq(token.serial, 1)
			helpers.assert_eq(f.controller.capture(token), 1)
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			helpers.assert_eq(f.controller.is_current(token, 2), false)
			helpers.assert_eq(f.controller.scope_idle(), false)
			helpers.assert_nil(f.begin(), "a second activation waits for the first")
			helpers.assert_eq(f.controller.complete(token), true)
			helpers.assert_eq(f.begin().serial, 2)
		end)
	end)

	helpers.it("refuses a continuation that cannot be called", function()
		with_owner(nil, function(f)
			helpers.assert_nil(f.controller.begin(nil))
			helpers.assert_nil(f.controller.begin("resume"))
			helpers.assert_eq(f.controller.scope_idle(), true)
		end)
	end)

	helpers.it("refuses while paused or when the pause state is unreadable", function()
		local raises = Fixture.raises("unreadable")
		for index, state in ipairs({
			{ paused = true, epoch = 0 },
			{ paused = Fixture.silent, epoch = 0 },
			{ paused = raises, epoch = 0 },
			{ paused = function() error(false, 0) end, epoch = 0 },
			{ paused = false, epoch = Fixture.silent },
			{ paused = false, epoch = "3" },
			{ paused = false, epoch = raises },
			{ paused = false, epoch = function() error(7, 0) end },
		}) do
			with_owner(nil, function(f)
				f.paused, f.epoch = state.paused, state.epoch
				helpers.assert_nil(f.begin(), "state " .. index)
				helpers.assert_eq(f.controller.scope_idle(), true, "state " .. index)
			end)
		end
		for _, missing in ipairs({ "is_paused", "get_pause_epoch" }) do
			with_owner(nil, function(f)
				f.script_control[missing] = nil
				helpers.assert_nil(f.begin(), missing)
			end)
		end
	end)

	helpers.it("ties an authorization to its token, the epoch and a readable open gate", function()
		with_owner(nil, function(f)
			f.epoch = 4
			local token = f.begin()
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			helpers.assert_eq(f.controller.is_current({}, 1), false)
			local other = f.module.new({ script_control = f.script_control })
			local foreign = other.begin(f.continue)
			helpers.assert_eq(other.is_current(foreign, 1), true)
			helpers.assert_eq(f.controller.is_current(foreign, 1), false, "the token of another owner")
			helpers.assert_nil(f.controller.capture(foreign))
			f.epoch = 5
			helpers.assert_eq(f.controller.is_current(token, 1), false, "another epoch")
			f.epoch = 4
			f.paused = true
			helpers.assert_eq(f.controller.is_current(token, 1), false, "paused")
			f.paused = "unreadable"
			helpers.assert_eq(f.controller.is_current(token, 1), false, "unreadable")
			f.paused = false
			helpers.assert_eq(f.controller.is_current(token, 1), true, "the gate reopened")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Pause And Rollback =======
-- =====================================
-- =====================================

helpers.describe("activation pause owner: a rolled-back pause", function()
	helpers.it("fences the work, joins the requirements and restores the authorization", function()
		with_owner(nil, function(f)
			local token = f.begin()
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.take_calls(), { "join" })
			helpers.assert_eq(f.controller.capture(token), 2)
			helpers.assert_eq(f.controller.is_current(token, 1), false)
			helpers.assert_eq(f.controller.is_current(token, 2), false, "a paused token is never authorized")
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.resumes, { { 1, false } }, "nothing was revoked, so nothing is replayed")
			helpers.assert_eq(f.controller.capture(token), 1)
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			helpers.assert_eq(#f.timers, 0)
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("keeps the first authorization across a repeated pause", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.owner.pause()
			f.owner.pause()
			helpers.assert_eq(f.controller.capture(token), 2, "the second pause has nothing left to fence")
			f.owner.resume()
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			f.owner.pause()
			helpers.assert_eq(f.controller.capture(token), 2, "a new pause fences again")
			f.owner.resume()
			helpers.assert_eq(f.controller.is_current(token, 1), true)
		end)
	end)

	helpers.it("adopts the epoch of the reopened gate", function()
		with_owner(nil, function(f)
			local token = f.begin()
			f.owner.pause()
			f.epoch = 9
			f.owner.resume()
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			f.epoch = 0
			helpers.assert_eq(f.controller.is_current(token, 1), false)
		end)
	end)

	helpers.it("keeps the live authorization when resumed without a pause", function()
		with_owner(nil, function(f)
			local token = f.begin()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.controller.is_current(token, 1), true)
			helpers.assert_eq(f.resumes, { { 1, false } })
		end)
	end)

	helpers.it("replays the requirement work only while a joined task awaits its replay", function()
		with_owner(nil, function(f)
			f.begin()
			f.join = { true, true }
			f.owner.pause()
			f.outcome = false
			helpers.assert_eq(f.owner.resume(), false)
			f.join = { true, false }
			f.owner.pause()
			f.outcome = true
			helpers.assert_eq(f.owner.resume(), true)
			f.owner.pause()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.resumes, { { 1, true }, { 1, true }, { 1, false } })
		end)
	end)

	helpers.it("reports a continuation that refuses or raises", function()
		for _, case in ipairs({
			{ outcome = false, detail = "false" },
			{ outcome = "later", detail = "later" },
			{ outcome = Fixture.raises("bootstrap gone"), detail = "bootstrap gone" },
			{ outcome = function() error(true, 0) end, detail = "true" },
		}) do
			with_owner(nil, function(f)
				f.begin()
				f.owner.pause()
				f.outcome = case.outcome
				helpers.assert_eq(f.owner.resume(), false, case.detail)
				helpers.assert_eq(f.take_lines(),
					{ "error LLM activation continuation refused: " .. case.detail .. "." })
			end)
		end
	end)

	helpers.it("refuses pause and resume until the requirement join settles", function()
		for _, case in ipairs({
			{ join = { false, false }, detail = "false" },
			{ join = { nil, false }, detail = "nil" },
			{ join = Fixture.raises("task alive"), detail = "task alive" },
			{ join = function() error(true, 0) end, detail = "true" },
		}) do
			with_owner(nil, function(f)
				f.begin()
				f.join = case.join
				helpers.assert_eq(f.owner.pause(), false, case.detail)
				helpers.assert_eq(f.take_lines(),
					{ "error LLM activation requirement-task join refused: " .. case.detail .. "." })
				helpers.assert_eq(f.owner.resume(), false, case.detail)
				helpers.assert_eq(f.resumes, {}, case.detail)
				f.join = { true, false }
				helpers.assert_eq(f.owner.pause(), true)
				helpers.assert_eq(f.owner.resume(), true)
				helpers.assert_eq(#f.resumes, 1)
			end)
		end
	end)

	helpers.it("owns an unsettled join even without an activation", function()
		with_owner(nil, function(f)
			f.join = { false, true }
			helpers.assert_eq(f.owner.pause(), false)
			helpers.assert_eq(f.controller.scope_idle(), false)
			helpers.assert_eq(f.owner.resume(), false)
			f.join = { true, false }
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.controller.scope_idle(), true)
			helpers.assert_eq(f.owner.resume(), true)
		end)
	end)

	helpers.it("starts a new activation without the replay debt of the previous one", function()
		local endings = {
			resume = function(f) f.owner.resume() end,
			complete = function(f, token) f.controller.complete(token) end,
			cancel = function(f) f.controller.cancel() end,
		}
		for name, finish in pairs(endings) do
			with_owner(nil, function(f)
				local token = name ~= "resume" and f.begin() or nil
				f.join = { true, true }
				f.owner.pause()
				finish(f, token)
				f.begin()
				f.join = { true, false }
				f.owner.pause()
				f.owner.resume()
				helpers.assert_eq(f.resumes[#f.resumes][2], false, name)
			end)
		end
	end)

	helpers.it("admits a new activation over the refused join of the previous one", function()
		with_owner(nil, function(f)
			f.join = { false, true }
			f.owner.pause()
			f.begin()
			helpers.assert_eq(f.owner.resume(), true, "the join belongs to the replaced work")
			helpers.assert_eq(f.resumes, { { 1, false } })
		end)
	end)

	helpers.it("settles its pause when the menu supplies no join", function()
		with_owner({ pause_join = "none" }, function(f)
			f.begin()
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.resumes, { { 1, false } })
		end)
	end)

	helpers.it("refuses to resume over an unreadable pause state", function()
		with_owner(nil, function(f)
			f.begin()
			f.owner.pause()
			f.paused = "unreadable"
			helpers.assert_eq(f.owner.resume(), false)
			f.script_control.is_paused = nil
			helpers.assert_eq(f.owner.resume(), false)
			helpers.assert_eq(f.resumes, {})
			helpers.assert_eq(#f.timers, 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Staged Resume =======
-- ================================
-- ================================

helpers.describe("activation pause owner: a committed resume", function()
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
			{ after = function() return nil, false end, detail = "nil", owned = 0 },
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
-- ======= 5/ Completion And Cancel =======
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
