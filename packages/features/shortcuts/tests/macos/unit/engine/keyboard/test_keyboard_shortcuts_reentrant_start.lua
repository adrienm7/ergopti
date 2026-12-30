--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_reentrant_start.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Starts Re-Entered Mid-Way
--- DESCRIPTION:
--- A port can run other work while a start is in progress: a hotkey that fires
--- before the commit, a second start, an older start that fails late, or a
--- lifecycle reset. Nothing delivers early and the layer stays startable.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local function gates()
	return { paused = function() return false end, inhibited = function() return false end }
end

local function two()
	return { store = { secondary_a = "copy", secondary_b = "paste" } }
end

local function physical_and_named()
	return { store = { physical_ctrl_KeyJ = "copy", secondary_a = "cut" } }
end

--- Runs `act` on the first stop of the physical owner the subject builds.
local function on_first_physical_stop(act)
	local hook = package.loaded["shortcuts.adapters.physical_shortcut_hook"]
	local build, done = hook.new, false
	hook.new = function(model)
		local owner = build(model)
		local stop = owner.stop
		owner.stop = function()
			if not done then
				done = true
				act()
			end
			return stop()
		end
		return owner
	end
end





-- =========================================
-- =========================================
-- ======= 1/ Nothing delivers early =======
-- =========================================
-- =========================================

helpers.describe("keyboard shortcuts: a start still in progress", function()
	for label, before in pairs({
		["a hotkey that fires before the commit"] = function() end,
		["a hotkey that fires after a second start was refused"] = function(subject)
			helpers.assert_eq(subject.start(), false)
		end,
	}) do
		helpers.it("runs nothing for " .. label, function()
			desk.run(two(), function(subject, ctx)
				local answer
				ctx.on.bind = function()
					if #ctx.binds ~= 1 or answer ~= nil then return end
					before(subject)
					answer = ctx.binds[1].callback()
				end
				helpers.assert_eq(subject.start(), true)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(#ctx.executed, 0)
			end)
		end)
	end

	helpers.it("lets an older start fail without canceling the newer one", function()
		desk.run(two(), function(subject, ctx)
			local reads = 0
			ctx.on.config_path = function()
				reads = reads + 1
				if reads <= 2 and coroutine.yield() then error("source withdrawn") end
			end
			local older, newer = coroutine.create(subject.start), coroutine.create(subject.start)
			helpers.assert_true(coroutine.resume(older))
			subject.pause()
			subject.release_pause_admission()
			helpers.assert_true(coroutine.resume(newer))
			local _, older_started = coroutine.resume(older, true)
			helpers.assert_eq(older_started, false)
			local _, newer_started = coroutine.resume(newer, false)
			helpers.assert_eq(newer_started, true)
			helpers.assert_eq(subject.is_started(), true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Overtaken starts =======
-- ===================================
-- ===================================

helpers.describe("keyboard shortcuts: an overtaken start", function()
	helpers.it("stays startable after a reset during the configuration read", function()
		desk.run(two(), function(subject, ctx)
			ctx.on.config_path = function()
				ctx.on.config_path = nil
				subject.release_pause_admission()
			end
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(subject.start(), true)
		end)
	end)

	helpers.it("never starts the ★ slot after a reset during the physical release", function()
		desk.run(physical_and_named(), function(subject, ctx)
			subject.configure_star_slot(gates())
			on_first_physical_stop(function() subject.release_pause_admission() end)
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(ctx.star_starts, 0)
			helpers.assert_eq(next(ctx.live), nil)
		end)
	end)

	helpers.it("releases a refused physical owner itself, then with the whole layer", function()
		desk.run(physical_and_named(), function(subject, ctx)
			ctx.physical_refuses = true
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(ctx.physical_stops, 3)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Lifecycle fences =======
-- ===================================
-- ===================================

helpers.describe("keyboard shortcuts: a lifecycle reset on a running layer", function()
	for label, reset in pairs({
		["released pause admission"] = function(subject) subject.release_pause_admission() end,
		["resume without a pause"] = function(subject) subject.resume_after_pause() end,
	}) do
		helpers.it("retires the delivery guard on a " .. label, function()
			desk.run(two(), function(subject)
				helpers.assert_eq(subject.start(), true)
				local guard = subject.capture_action_delivery_guard("keyboard__secondary_a", "copy")
				helpers.assert_eq(guard(), true)
				reset(subject)
				helpers.assert_eq(guard(), false)
			end)
		end)
	end

	helpers.it("retires the ★ owner's parent with its lifecycle", function()
		desk.run(two(), function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(ctx.star.is_current(), true)
			subject.release_pause_admission()
			helpers.assert_eq(ctx.star.is_current(), false)
		end)
	end)

	for label, edit in pairs({
		["a refused edit"] = function(subject, ctx)
			ctx.publish_raises = true
			helpers.assert_eq(subject.set_action("secondary_b", "cut"), false)
		end,
		["a saved edit and new ★ gates"] = function(subject)
			helpers.assert_eq(subject.set_action("secondary_b", "cut"), true)
			helpers.assert_eq(subject.configure_star_slot(gates()), true)
		end,
	}) do
		helpers.it("keeps another slot's delivery guard retired after " .. label, function()
			desk.run(two(), function(subject, ctx)
				helpers.assert_eq(subject.start(), true)
				local guard = subject.capture_action_delivery_guard("keyboard__secondary_a", "copy")
				edit(subject, ctx)
				helpers.assert_eq(guard(), false)
			end)
		end)
	end
end)
