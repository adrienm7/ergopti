--- tests/unit/ai/ui/menu/startup/test_activation_pause_owner_states.lua

--- ==============================================================================
--- MODULE: Activation Pause Owner States
--- DESCRIPTION:
--- Walks the real activation pause owner through every admission, pause and
--- rollback, and asserts which authorization stays valid and which continuation
--- runs. The staged resume has its own suite.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_owner = Fixture.with_owner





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

helpers.describe("activation pause owner: a rolled-back pause (1 of 3)", function()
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
end)

helpers.describe("activation pause owner: a rolled-back pause (2 of 3)", function()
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
end)

helpers.describe("activation pause owner: a rolled-back pause (3 of 3)", function()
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
