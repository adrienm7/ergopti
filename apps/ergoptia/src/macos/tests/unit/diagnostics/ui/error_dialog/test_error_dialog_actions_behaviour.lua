--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_actions_behaviour.lua

--- ==============================================================================
--- MODULE: Error Window Actions Behaviour (macOS)
--- DESCRIPTION:
--- The page's actions of diagnostics/ui/error_dialog.lua and the lease
--- failures it holds while they recover.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")
local with_dialog, fire, open, messages = Fixture.with_dialog, Fixture.fire, Fixture.open, Fixture.messages
local logged, logged_prefix = Fixture.logged, Fixture.logged_prefix

local TEMPLATE = "Karabiner lease %s failed; fencing before publishing failure: %s"

helpers.describe("error window behaviour: page actions", function()
	helpers.it("refuses anything that is not one of its actions", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			for _, message in ipairs({ "x", { body = "close" }, { body = {} }, { body = { action = 1 } },
				{ body = { action = "quit" } } }) do
				world.page(message)
			end
			helpers.assert_eq(#world.performed, 0)
			helpers.assert_eq(world.deleted, 0)
			local refused = 0
			for _, entry in ipairs(world.logs) do
				if entry == "warn|Refused an error window message that is not one of its actions." then refused = refused + 1 end
			end
			helpers.assert_eq(refused, 5)
		end)
	end)

	helpers.it("hands each action to the report owner with the captured session", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			world.page({ body = { action = "report" } })
			world.page({ body = { action = "open_log" } })
			local copy, report, show = world.performed[1], world.performed[2], world.performed[3]
			helpers.assert_eq(copy.action, { action = "copy", text = "SHARED" })
			helpers.assert_eq(report.action, { action = "report", text = "SHARED", fields = { f = 1 } })
			helpers.assert_eq(show.action, { action = "open_path", id = "errors_today" })
			helpers.assert_eq(copy.paths, { errors_today = "/logs/errors.log" })
			helpers.assert_eq(copy.context, { context = true })
			helpers.assert_nil(copy.effects)
			helpers.assert_eq(world.shared_from[1], copy.snapshot)
			helpers.assert_eq(world.shared_from[2], copy.documents.schema)
			helpers.assert_eq(world.shared_from[3], "[notice]")
			helpers.assert_eq(world.cancels, 2, "each action cancels its predecessor")
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.cancels, 3, "closing cancels the pending one")
		end)
	end)

	helpers.it("answers the page with the outcome, and nothing for a stale one", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "open_log" } })
			local first = world.performed[1]
			world.page({ body = { action = "copy" } })
			first.owner.complete({ ok = true })
			helpers.assert_eq(#messages(world), 0)
			local second = world.performed[2]
			helpers.assert_eq(second.owner.current(), true)
			second.snapshot.export_revision = 2
			helpers.assert_eq(second.owner.current(), false, "a newer export revision retires the answer")
			second.snapshot.export_revision = 1
			second.owner.complete({ ok = "yes", missing = true })
			helpers.assert_eq(messages(world)[1], { type = "action", action = "copy", ok = false, missing = true })
			helpers.assert_eq(world.cancels, 1, "a completed request is not cancelled later")
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("releases a request that completed inline", function()
		with_dialog({ inline = { ok = true } }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			helpers.assert_eq(messages(world)[1], { type = "action", action = "copy", ok = true, missing = false })
			helpers.assert_eq(world.cancels, 1)
		end)
	end)
end)

helpers.describe("error window behaviour: page actions (continued)", function()

	helpers.it("answers false when an action raises", function()
		with_dialog({ perform_error = true }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			helpers.assert_true(logged_prefix(world, "error|The error window action 'copy' failed: perform broke"))
			helpers.assert_eq(messages(world)[1], { type = "action", action = "copy", ok = false })
		end)
	end)
end)

--- Installs a lease controller reporting a phase, or raising.
local function lease(phase)
	package.loaded["keyboard.adapters.karabiner.lease_controller"] = { status = function()
		if phase == "raise" then error("no status", 0) end
		return phase
	end }
end

helpers.describe("error window behaviour: held lease failures", function()
	helpers.it("holds exactly sixty seconds, and only the lease failures", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			helpers.assert_eq(Dialog.RECOVERY_GRACE_SEC, 60)
			helpers.assert_eq(Dialog.on_error("karabiner.lease", TEMPLATE, "m"), true)
			helpers.assert_eq(world.timers[1].delay, 60)
			for _, case in ipairs({ { "karabiner.other", TEMPLATE }, { "karabiner.lease", "Another %s failed" } }) do
				world.timers = {}
				Dialog._reset()
				Dialog.init()
				Dialog.on_error(case[1], case[2], "m")
				helpers.assert_eq(world.timers[1].delay, 0.25, case[1] .. " is decided at once")
			end
		end)
	end)

	helpers.it("logs a recovery and shows a failure the status cannot clear", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			lease("active")
			Dialog.on_error("karabiner.lease", TEMPLATE, "m")
			fire(world)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_true(logged(world, "info|A Karabiner lease failure recovered by itself; no error window for it."))
			lease("raise")
			Dialog.on_error("karabiner.lease", TEMPLATE, "m2")
			fire(world)
			helpers.assert_eq(world.timers[1].delay, 0.25)
		end)
	end)

	helpers.it("decides at once when the hold timer is not armed", function()
		with_dialog({ uncommitted = { [60] = true } }, function(Dialog, world)
			Dialog.init()
			helpers.assert_eq(Dialog.on_error("karabiner.lease", TEMPLATE, "m"), true)
			helpers.assert_eq(world.timers[2].delay, 0.25)
			helpers.assert_true(logged(world, "warn|A recoverable error could not be held; deciding it now."))
		end)
	end)

	helpers.it("drops the held failures on reset", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			lease("fenced")
			Dialog.on_error("karabiner.lease", TEMPLATE, "m")
			local held = world.timers[1]
			Dialog._reset()
			helpers.assert_eq(world.cancelled_timer, held.handle)
			Dialog.init()
			world.timers = {}
			held.fn()
			helpers.assert_eq(#world.timers, 0, "a cancelled hold decides nothing")
		end)
	end)
end)
