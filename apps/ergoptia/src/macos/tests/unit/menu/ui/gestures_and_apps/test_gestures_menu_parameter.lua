--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_parameter.lua

--- ==============================================================================
--- MODULE: Gestures menu parameterized action
--- DESCRIPTION:
--- A parameterized choice is deferred, prompted, and committed through the
--- assignment ports the menu hands the prompt: read, apply, restore and the
--- settlement of the held click binding.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local Timings = require("core.timing.engine.timings")
local PENDING = "Gesture click cleanup remains pending for tap_3."

--- Confirms a parameterized action and runs the deferred prompt, whose work is
--- `prompt(f, ports)`; its return value is the transaction's answer.
local function confirm(options, body)
	F.run({ setup = function(runtime, f)
		runtime.specs.open_url = "url"
		if options.setup then options.setup(runtime, f) end
	end }, function(f)
		f.build()
		F.find(F.slot_row(f.item.submenu, "tap_3").menu, "menu.gestures.change_action").fn()
		f.deferred[#f.deferred].work()
		-- The menu contains a raising prompt, so a failed assertion inside one is
		-- kept and raised again once the deferred work returns.
		local failure
		f.prompt = function(ports)
			f.ports = ports
			if not options.prompt then return true end
			local ok, answer = pcall(options.prompt, f, ports)
			if not ok then
				failure = answer
				error(answer, 0)
			end
			return answer
		end
		local receipt = f.pickers[1].picked("open_url", "https://a.example")
		local scheduled = f.deferred[#f.deferred]
		local work = scheduled.work
		scheduled.work = function()
			work()
			if failure and not options.raises then error(failure, 0) end
		end
		body(f, receipt, scheduled)
	end)
end

local function applied(f, ports)
	helpers.assert_eq(ports.apply(), true)
	return true
end

helpers.describe("gestures menu: scheduling a parameter prompt", function()
	helpers.it("answers the schedule and prompts only once the picker is gone", function()
		confirm({}, function(f, receipt, scheduled)
			helpers.assert_eq(receipt, true)
			helpers.assert_eq(scheduled.name, "menu_gestures.action_parameter")
			helpers.assert_eq(scheduled.delay, Timings.sec("ui", "ui_handoff_ms"))
			helpers.assert_eq(#f.prompts, 0)
			scheduled.work()
			local prompt = f.prompts[1]
			helpers.assert_true(prompt.gestures == f.runtime)
			helpers.assert_eq({ prompt.slot, prompt.action, prompt.spec, prompt.picked },
				{ "tap_3", "open_url", "url", "https://a.example" })
			helpers.assert_eq({ prompt.mutation.section, prompt.mutation.key }, { "gestures", "tap_3" })
			helpers.assert_true(prompt.transaction == f.ctx.commit_program_parameter)
			helpers.assert_eq(f.saves, 0, "the plain preference save is not used")
		end)
	end)

	helpers.it("answers false when the prompt cannot be scheduled", function()
		F.run({ setup = function(runtime) runtime.specs.open_url = "url" end }, function(f)
			f.build()
			F.find(F.slot_row(f.item.submenu, "tap_3").menu, "menu.gestures.change_action").fn()
			f.deferred[#f.deferred].work()
			f.refuse_deferred = true
			helpers.assert_eq(f.pickers[1].picked("open_url"), false)
			helpers.assert_eq(#F.calls(f, "set_action"), 0)
		end)
	end)
end)

helpers.describe("gestures menu: the assignment ports of a prompt", function()
	helpers.it("reads the slot's live action", function()
		confirm({ prompt = function(f, ports)
			f.runtime.actions.tap_3 = "lookup"
			helpers.assert_eq(ports.read(), "lookup")
			return false
		end }, function(_, _, scheduled) scheduled.work() end)
	end)

	helpers.it("holds the previous binding, assigns, and releases it as committed", function()
		confirm({ prompt = applied }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(F.calls(f, "begin_click"), { { "begin_click", "tap_3", "none" } })
			helpers.assert_eq(F.calls(f, "set_action"), { { "set_action", "tap_3", "open_url", true } })
			local finishes = F.calls(f, "finish_click")
			helpers.assert_eq(#finishes, 1)
			helpers.assert_true(finishes[1][2] == f.token)
			helpers.assert_eq(finishes[1][3], true)
			helpers.assert_eq(f.ports.recovery_settled(), true, "nothing is held after the release")
			helpers.assert_eq(#F.calls(f, "finish_click"), 1)
			helpers.assert_eq(#F.logged(f, PENDING), 0)
		end)
	end)

	helpers.it("reports a release still pending after the commit", function()
		confirm({ prompt = applied, setup = function(runtime)
			runtime.script.finish_click_binding_change = "false"
		end }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(#F.logged(f, PENDING), 1)
			helpers.assert_eq(f.updates, 1)
		end)
	end)

	helpers.it("assigns without a hold when the action does not change", function()
		confirm({ prompt = function(f, ports)
			f.runtime.actions.tap_3 = "open_url"
			helpers.assert_eq(ports.apply(), true)
			return true
		end }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(#F.calls(f, "begin_click"), 0)
			helpers.assert_eq(F.calls(f, "set_action"), { { "set_action", "tap_3", "open_url", false } })
			helpers.assert_eq(#F.calls(f, "finish_click"), 0)
			helpers.assert_eq(#F.logged(f, PENDING), 0)
		end)
	end)
end)

helpers.describe("gestures menu: refused steps of a prompt", function()
	helpers.it("assigns nothing when the binding cannot be held", function()
		confirm({ setup = function(runtime) runtime.script.begin_click_binding_change = "false" end,
			prompt = function(_, ports)
				helpers.assert_eq(ports.apply(), false)
				return false
			end }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(#F.calls(f, "set_action"), 0)
		end)
	end)

	for _, mode in ipairs({ "false", "nil" }) do
		helpers.it("answers false for an assignment or a restore answering " .. mode, function()
			confirm({ setup = function(runtime) runtime.script.set_action = mode end,
				prompt = function(_, ports)
					helpers.assert_eq(ports.apply(), false)
					helpers.assert_eq(ports.restore("none"), false)
					return false
				end }, function(_, _, scheduled) scheduled.work() end)
		end)
	end

	helpers.it("restores the previous action with the binding still held", function()
		confirm({ prompt = function(f, ports)
			ports.apply()
			helpers.assert_eq(ports.restore("none"), true)
			helpers.assert_eq(F.calls(f, "set_action")[2], { "set_action", "tap_3", "none", true })
			return false
		end }, function(_, _, scheduled) scheduled.work() end)
	end)

	helpers.it("settles the recovery only once the binding is released as not committed", function()
		confirm({ setup = function(runtime)
			runtime.script.finish_click_binding_change = { "false", "true" }
		end, prompt = function(f, ports)
			helpers.assert_eq(ports.recovery_settled(), true, "nothing held yet")
			helpers.assert_eq(#F.calls(f, "finish_click"), 0)
			ports.apply()
			helpers.assert_eq(ports.recovery_settled(), false)
			helpers.assert_eq(ports.recovery_settled(), true)
			helpers.assert_eq(ports.recovery_settled(), true)
			local finishes = F.calls(f, "finish_click")
			helpers.assert_eq(#finishes, 2, "a settled hold is not released again")
			helpers.assert_eq({ finishes[1][3], finishes[2][3] }, { false, false })
			return false
		end }, function(_, _, scheduled) scheduled.work() end)
	end)
end)

helpers.describe("gestures menu: the answer of a prompt", function()
	helpers.it("publishes the commit and shows its conflict", function()
		local conflict = { key = "tap_3" }
		confirm({ setup = function(runtime) runtime.conflict = conflict end, prompt = applied }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(F.calls(f, "on_action_changed"), { { "on_action_changed", "tap_3", "open_url" } })
			helpers.assert_eq(f.updates, 1)
			helpers.assert_eq(#f.notices, 1)
			helpers.assert_true(f.notices[1] == conflict)
			helpers.assert_eq(#f.logs, 0)
		end)
	end)

	helpers.it("publishes without a conflict checker", function()
		confirm({ setup = function(runtime) runtime.on_action_changed = nil end, prompt = applied },
			function(f, _, scheduled)
				scheduled.work()
				helpers.assert_eq(f.updates, 1)
				helpers.assert_eq(#f.logs, 0)
			end)
	end)

	for _, answer in ipairs({ false, "nil" }) do
		helpers.it("publishes nothing for a " .. tostring(answer) .. " answer and keeps the hold", function()
			confirm({ prompt = function(_, ports)
				ports.apply()
				if answer == false then return false end
			end }, function(f, _, scheduled)
				scheduled.work()
				helpers.assert_eq(f.updates, 0)
				helpers.assert_eq(#F.calls(f, "on_action_changed"), 0)
				helpers.assert_eq(#F.calls(f, "finish_click"), 0, "compensation still owns the binding")
				helpers.assert_eq(#f.logs, 0)
			end)
		end)
	end

	helpers.it("releases the hold only for an exact true", function()
		confirm({ prompt = function(_, ports) ports.apply(); return "accepted" end }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(#F.calls(f, "finish_click"), 0)
			helpers.assert_eq(#F.logged(f, PENDING), 0)
		end)
	end)

	helpers.it("reports a prompt that raises and publishes nothing", function()
		confirm({ raises = true, prompt = function(_, ports)
			ports.apply()
			error("scripted prompt failure")
		end }, function(f, _, scheduled)
			scheduled.work()
			helpers.assert_eq(#F.logged(f, "Gesture parameter transaction raised: "), 1)
			helpers.assert_eq(#F.logged(f, "scripted prompt failure"), 1)
			helpers.assert_eq(#F.calls(f, "finish_click"), 0)
			helpers.assert_eq(f.updates, 0)
		end)
	end)
end)
