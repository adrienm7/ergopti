--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_lifecycle.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Lifecycle
--- DESCRIPTION:
--- Start, stop, pause and resume of the configurable shortcuts: nothing stays
--- bound after a withdrawal, cleanup debt is retried before a new start, and a
--- start overtaken half-way rolls back.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local CTRL_A = "Ctrl+A"

local function two()
	return { store = { secondary_a = "copy", secondary_b = "paste" } }
end





-- =================================
-- =================================
-- ======= 1/ Start and stop =======
-- =================================
-- =================================

helpers.describe("keyboard shortcuts: start and stop", function()
	helpers.it("starts once, and only re-opens delivery when asked again", function()
		desk.run(two(), function(subject, ctx)
			helpers.assert_eq(subject.is_started(), false)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.is_started(), true)
			local binds = #ctx.binds
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(#ctx.binds, binds)
			helpers.assert_true(desk.logged(ctx, "debug: M.start() called again"))
			helpers.assert_eq(subject.start({}), false, "a candidate cannot replace live bindings")
			helpers.assert_eq(subject.start(7), false)
		end)
	end)

	helpers.it("releases every chord on stop, then has nothing left to stop", function()
		desk.run(two(), function(subject, ctx)
			subject.start()
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(next(ctx.live), nil)
			helpers.assert_eq(#ctx.unbound, 2)
			helpers.assert_eq(subject.is_started(), false)
			helpers.assert_true(desk.logged(ctx, "success: Keyboard shortcuts stopped."))
			ctx.logs = {}
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(ctx.logs, { "debug: stop() called before start() — nothing to stop." })
		end)
	end)
end)

helpers.describe("keyboard shortcuts: start and stop, continued", function()
	for label, set in pairs({
		refused = function(ctx) ctx.unbind_refuses = true end,
		raised = function(ctx) ctx.unbind_raises = true end,
	}) do
		helpers.it("keeps a chord whose release " .. label .. ", and will not start over it", function()
			desk.run(two(), function(subject, ctx)
				subject.start()
				set(ctx)
				helpers.assert_eq(subject.stop(), false)
				helpers.assert_true(desk.logged(ctx, "error: Failed to release slot 'secondary_a': "))
				helpers.assert_true(desk.logged(ctx,
					"error: Keyboard shortcuts stop is incomplete and remains retryable."))
				helpers.assert_true(subject.is_slot_bound("secondary_a"))
				helpers.assert_eq(subject.start(), false)
				helpers.assert_true(desk.logged(ctx,
					"error: Keyboard shortcuts cannot start while native cleanup is pending."))
				helpers.assert_eq(#ctx.binds, 2)
				ctx.unbind_refuses, ctx.unbind_raises = false, false
				helpers.assert_eq(subject.start(), true)
				helpers.assert_eq(#ctx.binds, 4)
			end)
		end)
	end

	helpers.it("reports an unreadable configuration and can start later", function()
		desk.run(two(), function(subject, ctx)
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = { secondary_a = "gone" } } }), false)
			helpers.assert_true(desk.logged(ctx,
				"error: Keyboard shortcut assignments could not be loaded: "))
			helpers.assert_eq(#ctx.binds, 0)
			helpers.assert_eq(subject.start(), true)
		end)
	end)

	helpers.it("rolls back when the native claims are refused", function()
		desk.run(two(), function(subject, ctx)
			helpers.assert_eq(subject.configure_star_slot({ paused = function() return false end,
				inhibited = function() return false end }), true)
			ctx.claims_refused = true
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(#ctx.binds, 0)
			ctx.claims_refused = false
			helpers.assert_eq(subject.start(), true)
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 2/ Overtaken and paused =======
-- =======================================
-- =======================================

local function pause_during(port, options)
	return function(subject, ctx)
		ctx.on[port] = function()
			ctx.on[port] = nil
			subject.pause()
		end
		helpers.assert_eq(subject.start(), false, port)
		helpers.assert_eq(subject.is_started(), false)
		helpers.assert_eq(next(ctx.live), nil, "nothing stays bound after " .. port)
		if options then options(subject, ctx) end
	end
end

helpers.describe("keyboard shortcuts: a start overtaken by a pause", function()
	helpers.it("rolls back a pause during the configuration read", function()
		desk.run(two(), pause_during("config_path", function(_, ctx)
			helpers.assert_eq(#ctx.binds, 0)
		end))
	end)

	helpers.it("rolls back a pause during a chord registration", function()
		desk.run(two(), pause_during("bind", function(_, ctx)
			helpers.assert_eq(#ctx.binds, 1, "no further slot is acquired")
			helpers.assert_true(desk.logged(ctx, "error: Slot '"))
			helpers.assert_true(desk.logged(ctx, "acquisition was superseded"))
			helpers.assert_true(desk.logged(ctx, "error: Keyboard shortcuts startup superseded during slot '"))
		end))
	end)

	helpers.it("keeps a superseded chord it could not release, for the next stop", function()
		desk.run(two(), function(subject, ctx)
			ctx.on.bind = function()
				ctx.on.bind = nil
				ctx.unbind_refuses = true
				subject.pause()
			end
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(subject.is_slot_bound(ctx.binds[1].chord == CTRL_A and "secondary_a"
				or "secondary_b"), true)
			ctx.unbind_refuses = false
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(next(ctx.live), nil)
		end)
	end)

	for _, port in ipairs({ "physical_start", "star_start" }) do
		helpers.it("rolls back a pause during " .. port, function()
			desk.run({ store = { secondary_a = "copy", physical_ctrl_KeyJ = "copy" } }, function(subject, ctx)
				subject.configure_star_slot({ paused = function() return false end,
					inhibited = function() return false end })
				pause_during(port)(subject, ctx)
			end)
		end)
	end
end)

helpers.describe("keyboard shortcuts: a start overtaken by a pause, continued", function()
	helpers.it("refuses to start while paused, and reports itself stopped", function()
		desk.run(two(), function(subject, ctx)
			subject.start()
			helpers.assert_eq(subject.pause(), true)
			helpers.assert_eq(subject.is_started(), false)
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(#ctx.binds, 2)
			helpers.assert_eq(subject.release_pause_admission(), true)
			helpers.assert_eq(subject.start(), true)
			subject.pause()
			helpers.assert_eq(subject.resume_after_pause(), true)
			helpers.assert_eq(subject.is_started(), true)
		end)
	end)

	helpers.it("refuses a start nested in a start", function()
		desk.run(two(), function(subject, ctx)
			local nested
			ctx.on.bind = function()
				ctx.on.bind = nil
				nested = subject.start()
			end
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#ctx.binds, 2)
		end)
	end)

	helpers.it("answers false to a pause while a chord is being registered", function()
		desk.run(two(), function(subject, ctx)
			local paused
			ctx.on.bind = function()
				ctx.on.bind = nil
				paused = subject.pause()
			end
			subject.start()
			helpers.assert_eq(paused, false)
			helpers.assert_eq(subject.stop(), true)
		end)
	end)
end)

return true
