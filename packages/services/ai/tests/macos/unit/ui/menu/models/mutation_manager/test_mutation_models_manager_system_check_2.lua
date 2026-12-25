--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_models_manager_system_check_2.lua

--- ==============================================================================
--- MODULE: Models Manager System Check Behaviour
--- DESCRIPTION:
--- Behaviour of the models manager: system check. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")
local Kit = require("tests.support.ai.models_mutation.manager_kit")

local eq, same, with, cancelled, has_error, BOUNDARIES = Kit.eq, Kit.same, Kit.with, Kit.cancelled, Kit.has_error, Kit.BOUNDARIES
local drive, check_boundary = Kit.drive, Kit.check_boundary





helpers.describe("models manager: system check revocation", function()
	helpers.it("stops at each boundary once the caller turns stale", function()
		for index, expected in ipairs(BOUNDARIES) do
			with(function(f)
				f.stale_at = index
				drive(f)
				check_boundary(f, expected, "boundary " .. index)
				cancelled(f, "Stale model system-check cancellation", nil)
				eq(f.settles, 1, "boundary " .. index)
				eq(Fixture.lines(f, "error"), {})
			end)
		end
		with(function(f)
			drive(f)
			eq(f.freshness, 9)
		end)
	end)

	helpers.it("stops at each boundary once paused, without reading freshness again", function()
		for index, expected in ipairs(BOUNDARIES) do
			with(function(f)
				f.current_hook = function(n) if n == index then f.pause_join() end; return true end
				drive(f)
				check_boundary(f, expected, "boundary " .. index)
				eq(f.freshness, index, "boundary " .. index)
				eq(#f.cancels, 0, "the pause owner cancels, not the check")
				eq(f.settles, 1, "boundary " .. index)
			end)
		end
	end)

	helpers.it("rechecks authority after a lookup, focus, dialog or abort reset re-enters pause", function()
		for _, case in ipairs({ { "on_app", 4, 0, 0 }, { "on_focus", 5, 1, 0 }, { "on_dialog", 7, 1, 1 } }) do
			with(function(f)
				f[case[1]] = function() f.pause_join(); return "menu.llm.btn_download" end
				drive(f)
				eq({ f.freshness, f.focus, #f.dialogs, f.downloads }, { case[2], case[3], case[4], 0 }, case[1])
				eq(f.settles, 1)
			end)
		end
		with(function(f)
			f.deps.clear_download_abort = function() f.pause_join(); return true end
			drive(f)
			eq(f.downloads, 0)
			eq(f.freshness, 8)
		end)
	end)
end)

helpers.describe("models manager: system check timer", function()
	helpers.it("arms one retry timer from the shared timing and observes its settlement", function()
		with(function(f)
			f.start()
			f.finish_probes()
			eq(f.timing, { "ui", "model_manager_retry_ms" })
			eq(f.timers[1].delay, 1.25)
			same(f.observed, f.timers[1].handle)
			eq(#f.dialogs, 0)
			eq(f.settles, 0)
		end)
	end)

	helpers.it("delivers once, in either order of the callback and the settlement", function()
		with(function(f)
			f.start()
			f.finish_probes()
			eq(f.fire(), true)
			eq(#f.dialogs, 0, "not before the native timer settled")
			eq(f.settles, 0)
			eq(f.fire(), false, "a second delivery is refused while pending")
			f.settle_timer()
			eq(#f.dialogs, 1)
			eq(f.downloads, 1)
			eq(f.settles, 1)
			eq(f.fire(), false, "a consumed check never runs again")
			f.settle_timer()
			eq(#f.dialogs, 1)
			eq(f.settles, 1)
		end)
		with(function(f)
			f.start()
			f.finish_probes()
			f.settle_timer()
			eq(#f.dialogs, 0, "settlement alone delivers nothing")
			eq(f.settles, 0, "the armed check keeps its owner")
			eq(f.fire(), true)
			eq(#f.dialogs, 1)
			eq(f.settles, 1)
		end)
	end)

	helpers.it("holds a callback fired while arming until the timer settles", function()
		with(function(f)
			f.on_after = function(timer) f.inline = timer.fn() end
			f.start()
			f.finish_probes()
			eq(f.inline, true)
			eq(#f.dialogs, 0)
			eq(f.settles, 0)
			f.settle_timer()
			eq(#f.dialogs, 1)
			eq(f.settles, 1)
		end)
	end)

	helpers.it("delivers once armed when the callback and settlement both came first", function()
		with(function(f)
			f.on_after = function(timer) timer.fn() end
			local Scheduler = require("core.events.timer_scheduler")
			local observe = Scheduler.onSettled
			Scheduler.onSettled = function(handle, observer)
				observe(handle, observer)
				observer()
				return true
			end
			f.start()
			f.finish_probes()
			eq(#f.dialogs, 1)
			eq(f.downloads, 1)
			eq(f.settles, 1)
		end)
	end)
end)

helpers.describe("models manager: system check timer", function()
	helpers.it("keeps the owner while a delivered check is still running", function()
		with(function(f)
			f.on_dialog = function()
				f.during = { f.pause_join(), f.settles }
				return "common.cancel"
			end
			f.run_check()
			eq(f.during, { false, 0 })
			eq(f.settles, 1)
		end)
	end)

	helpers.it("cancels the armed timer on pause, settling once", function()
		with(function(f)
			f.start()
			f.finish_probes()
			eq(f.pause_join(), true)
			eq(f.cancel_calls, { f.timers[1].handle })
			eq(f.settles, 1)
			f.settle_timer()
			f.fire()
			eq(#f.dialogs, 0)
			eq(f.settles, 1)
		end)
		with(function(f)
			f.cancel_mode = "sync"
			f.start()
			f.finish_probes()
			eq(f.pause_join(), true)
			eq(f.settles, 1)
			eq(Fixture.lines(f, "error"), {})
		end)
	end)

	helpers.it("reports a cancellation that does not settle and can retry it", function()
		for _, mode in ipairs({ false, "yes", "throw" }) do
			with(function(f)
				f.start()
				f.finish_probes()
				f.cancel_mode = mode
				eq(f.pause_join(), false, tostring(mode))
				local line = has_error(f, "Model system-check cancellation remains unsettled: ")
				eq(line:sub(-1), ".")
				if mode == "throw" then helpers.assert_true(line:find("cancel raised", 1, true) ~= nil) end
				if mode == false then eq(line, "Model system-check cancellation remains unsettled: false.") end
				eq(f.settles, 0)
				f.cancel_mode = true
				eq(f.pause_join(), true)
				eq(f.settles, 1)
			end)
		end
	end)

	helpers.it("keeps a paused owner whose settlement is refused", function()
		with(function(f)
			f.start()
			f.finish_probes()
			f.settle_mode = false
			eq(f.pause_join(), false)
			eq(f.settles, 1)
		end)
	end)
end)

helpers.describe("models manager: system check timer", function()
	helpers.it("refuses a timer that cannot be armed", function()
		local cases = {
			{ set = function(f) f.after_mode = "throw" end, detail = "after raised", cancels = 0 },
			{ set = function(f) f.after_mode = "no_handle" end, detail = "", cancels = 0 },
			-- The detail of a refused start is not pinned: production prints the
			-- handle's address there instead of the refusal.
			{ set = function(f) f.committed = false end, detail = "", cancels = 1 },
			{ set = function(f) f.committed = "yes" end, detail = "armed: yes.", cancels = 1 },
		}
		for index, case in ipairs(cases) do
			with(function(f)
				case.set(f)
				f.start()
				f.finish_probes()
				local line = has_error(f, "Model system-check timer could not be armed: ")
				helpers.assert_true(line:find(case.detail, 1, true) ~= nil, index .. " " .. line)
				cancelled(f, "System-check timer refusal", nil)
				eq(#f.cancel_calls, case.cancels, index)
				eq(f.settles, 1, index)
				eq(f.pause_join(), true)
				eq(f.settles, 1, "a released owner is not settled twice")
			end)
		end
	end)

	helpers.it("keeps the refused timer's callback from delivering", function()
		with(function(f)
			f.committed = false
			f.cancel_mode = false
			f.start()
			f.finish_probes()
			f.fire()
			f.settle_timer()
			eq(#f.dialogs, 0)
			eq(f.settles, 1, "the observer releases the refused timer once it settles")
		end)
	end)

	helpers.it("unwinds a timer whose settlement cannot be observed", function()
		for _, mode in ipairs({ "false", "truthy", "throw" }) do
			for _, cancel in ipairs({ true, false, "throw" }) do
				with(function(f)
					local label = mode .. " " .. tostring(cancel)
					f.observe_mode, f.cancel_mode = mode, cancel
					f.start()
					f.finish_probes()
					local line = has_error(f, "Model system-check settlement observation failed: ")
					if mode == "throw" then helpers.assert_true(line:find("observe raised", 1, true) ~= nil) end
					if mode == "false" then eq(line, "Model system-check settlement observation failed: false.") end
					cancelled(f, "System-check settlement-observer failure", nil)
					eq(f.cancel_calls, { f.timers[1].handle })
					eq(f.settles, cancel == true and 1 or 0, label)
					eq(#Fixture.lines(f, "error"), 1, label)
					f.fire()
					eq(#f.dialogs, 0)
				end)
			end
		end
	end)
end)

helpers.describe("models manager: system check timer", function()
	helpers.it("gives up a timer armed after a pause arrived during arming", function()
		with(function(f)
			f.on_after = function() f.during = f.pause_join() end
			f.start()
			f.finish_probes()
			eq(f.during, false)
			eq(f.cancel_calls, { f.timers[1].handle })
			eq(f.settles, 1)
			eq(#f.cancels, 0)
			f.fire()
			eq(#f.dialogs, 0)
		end)
		with(function(f)
			f.on_after = function() f.pause_join() end
			f.cancel_mode = false
			f.start()
			f.finish_probes()
			eq(f.settles, 0, "an unsettled timer keeps its owner")
			has_error(f, "Model system-check cancellation remains unsettled: ")
		end)
	end)
end)
