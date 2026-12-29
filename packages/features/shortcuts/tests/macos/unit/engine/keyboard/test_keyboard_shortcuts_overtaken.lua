--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_overtaken.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Work Overtaken Mid-Way
--- DESCRIPTION:
--- A lifecycle change can land while a port is running, without a stop to clean
--- up after it: whatever was being acquired, retried or delivered is then given
--- back and reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local function gates(ctx)
	return { paused = function() return false end, inhibited = function() return ctx.inhibit == true end }
end

--- Runs `act` once, the first time (or the nth time) a port is reached.
local function once(ctx, port, act, nth)
	local seen = 0
	ctx.on[port] = function()
		seen = seen + 1
		if seen == (nth or 1) then act() end
	end
end

local TWO = { secondary_a = "copy", secondary_b = "paste" }

local function two()
	return { store = { secondary_a = "copy", secondary_b = "paste" } }
end





-- =====================================
-- =====================================
-- ======= 1/ An overtaken start =======
-- =====================================
-- =====================================

helpers.describe("keyboard shortcuts: a start overtaken without a pause", function()
	for label, overtake in pairs({
		stop = function(subject) subject.stop() end,
		["a lifecycle reset"] = function(subject) subject.release_pause_admission() end,
	}) do
		helpers.it("gives back every chord after " .. label .. " during the second one", function()
			desk.run(two(), function(subject, ctx)
				once(ctx, "bind", function() overtake(subject) end, 2)
				helpers.assert_eq(subject.start(), false)
				helpers.assert_eq(subject.is_started(), false)
				helpers.assert_eq(next(ctx.live), nil)
			end)
		end)
	end

	helpers.it("gives back every chord when the ★ slot's start was overtaken", function()
		desk.run(two(), function(subject, ctx)
			subject.configure_star_slot(gates(ctx))
			once(ctx, "star_start", function() subject.release_pause_admission() end)
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(next(ctx.live), nil)
		end)
	end)

	helpers.it("fails the start when only the lifecycle moved during the physical hook", function()
		desk.run({ store = { physical_ctrl_KeyJ = "copy", secondary_a = "cut" } }, function(subject, ctx)
			once(ctx, "physical_start", function() subject.release_pause_admission() end)
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(next(ctx.live), nil)
		end)
	end)

	helpers.it("claims no key once the configuration read was overtaken", function()
		desk.run(two(), function(subject, ctx)
			subject.configure_star_slot(gates(ctx))
			ctx.claims = nil
			once(ctx, "config_path", function() subject.pause() end)
			helpers.assert_eq(subject.start(), false)
			helpers.assert_nil(ctx.claims)
		end)
	end)

	helpers.it("gives back the chords of a refused edit that had already bound", function()
		desk.run(two(), function(subject, ctx)
			once(ctx, "bind", function() ctx.bind_refuses = true end, 2)
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = TWO } }), false)
			helpers.assert_eq(next(ctx.live), nil)
		end)
	end)

	helpers.it("does not start when a pause lands during its own cleanup", function()
		desk.run(two(), function(subject, ctx)
			subject.start()
			ctx.unbind_refuses = true
			subject.stop()
			ctx.unbind_refuses = false
			once(ctx, "unbind", function() subject.pause() end)
			ctx.logs = {}
			local binds = #ctx.binds
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(#ctx.binds, binds)
			helpers.assert_eq(desk.logged(ctx, "start: Starting keyboard shortcuts"), false)
		end)
	end)

	helpers.it("logs the start and the stop it performs", function()
		desk.run(two(), function(subject, ctx)
			subject.start()
			helpers.assert_true(desk.logged(ctx, "start: Starting keyboard shortcuts…"))
			subject.stop()
			helpers.assert_true(desk.logged(ctx, "start: Stopping keyboard shortcuts…"))
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 2/ An overtaken single bind =======
-- ===========================================
-- ===========================================

helpers.describe("keyboard shortcuts: an edit overtaken during its registration", function()
	for label, overtake in pairs({
		stop = function(subject) subject.stop() end,
		["a lifecycle reset"] = function(subject) subject.release_pause_admission() end,
	}) do
		helpers.it("releases the new chord after " .. label, function()
			desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
				subject.start()
				once(ctx, "bind", function() overtake(subject) end)
				helpers.assert_eq(subject.set_action("secondary_b", "paste"), false)
				helpers.assert_eq(subject.is_slot_bound("secondary_b"), false)
				helpers.assert_eq(ctx.store.secondary_b, nil)
			end)
		end)

		helpers.it("saves nothing after " .. label .. " during a held chord's re-enable", function()
			desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
				subject.start()
				subject.set_action("secondary_a", "none")
				once(ctx, "set_enabled", function() overtake(subject) end)
				helpers.assert_eq(subject.set_action("secondary_a", "cut"), false)
				helpers.assert_eq(subject.is_slot_bound("secondary_a"), false)
				helpers.assert_eq(ctx.store.secondary_a, "none")
			end)
		end)
	end

	helpers.it("keeps an overtaken held chord it cannot release", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			subject.start()
			subject.set_action("secondary_a", "none")
			ctx.unbind_refuses = true
			once(ctx, "set_enabled", function() subject.release_pause_admission() end)
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), false)
			helpers.assert_eq(subject.is_slot_bound("secondary_a"), true)
		end)
	end)

	helpers.it("records why an overtaken retry left the slot waiting", function()
		desk.run(two(), function(subject, ctx)
			ctx.bind_refuses = "Ctrl+A"
			subject.start()
			ctx.bind_refuses = nil
			once(ctx, "bind", function() subject.release_pause_admission() end)
			helpers.assert_eq(subject.bind_pending(false), false)
			helpers.assert_eq(subject.pending_slots(), { secondary_a = "its binding was refused" })
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 3/ Retries =======
-- ==========================
-- ==========================

--- Both chords refused at start.
local function both_refused(scenario)
	desk.run(two(), function(subject, ctx)
		ctx.bind_refuses = true
		subject.start()
		ctx.logs = {}
		scenario(subject, ctx)
	end)
end

helpers.describe("keyboard shortcuts: retrying several slots", function()
	helpers.it("retries every waiting slot in one pass", function()
		both_refused(function(subject, ctx)
			ctx.bind_refuses = nil
			helpers.assert_eq(subject.bind_pending(false), true)
			helpers.assert_true(subject.is_slot_bound("secondary_a"))
			helpers.assert_true(subject.is_slot_bound("secondary_b"))
		end)
	end)

	helpers.it("stops the pass when the lifecycle moves", function()
		both_refused(function(subject, ctx)
			ctx.bind_refuses = nil
			local binds = #ctx.binds
			once(ctx, "bind", function() subject.release_pause_admission() end)
			subject.bind_pending(false)
			helpers.assert_eq(#ctx.binds, binds + 1)
		end)
	end)

	helpers.it("leaves a start's waiting slots to that start", function()
		desk.run(two(), function(subject, ctx)
			ctx.bind_refuses = true
			local during
			once(ctx, "bind", function() during = { subject.bind_pending(false), #ctx.binds } end, 2)
			subject.start()
			helpers.assert_eq(during, { false, 1 }, "the second chord is still the start's to bind")
		end)
	end)

	helpers.it("requires the layout's key again after the final retry", function()
		both_refused(function(subject, ctx)
			ctx.bind_refuses = nil
			subject.bind_pending(true)
			helpers.assert_eq(subject.set_action("secondary_space", "cut"), true)
			helpers.assert_eq(ctx.binds[#ctx.binds].options.require_layout_key, true)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: retrying several slots, continued", function()
	helpers.it("reports no failure for a rebind that ran", function()
		desk.run(two(), function(subject, ctx)
			ctx.bind_refuses, ctx.refusal = true, "os refused"
			subject.start()
			subject.bind_pending(false, 1)
			helpers.assert_eq(ctx.rebinds, 1)
			helpers.assert_eq(desk.logged(ctx, "rebind raised"), false)
		end)
	end)

	helpers.it("cancels the pending retry timer on stop", function()
		both_refused(function(subject, ctx)
			subject.stop()
			helpers.assert_eq(ctx.timers[1].cancelled, true)
		end)
	end)

	helpers.it("runs nothing for an old chord whose slot the new configuration dropped", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			subject.start()
			local press = desk.bound(ctx, "Ctrl+A").callback
			subject.stop()
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = {} } }), true)
			helpers.assert_eq(press(), false)
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)

	helpers.it("disarms an AI chord without an error line", function()
		desk.run({ store = { secondary_a = "llm_generate_prediction" } }, function(subject, ctx)
			ctx.ai.on = false
			subject.start()
			helpers.assert_eq(desk.bound(ctx, "Ctrl+A").enabled, false)
			helpers.assert_eq(desk.problems(ctx), { "error: The complete keyboard source cannot publish "
				.. "its binding catalogue." }, "only the reduced test catalogue is refused")
		end)
	end)

	helpers.it("keeps an AI chord released when clearing it cannot be saved", function()
		desk.run({ store = { secondary_a = "llm_generate_prediction" } }, function(subject, ctx)
			ctx.ai.on = false
			subject.start()
			ctx.publish_raises = true
			helpers.assert_eq(subject.set_action("secondary_a", "none"), false)
			helpers.assert_eq(desk.bound(ctx, "Ctrl+A").enabled, false)
		end)
	end)
end)

return true
