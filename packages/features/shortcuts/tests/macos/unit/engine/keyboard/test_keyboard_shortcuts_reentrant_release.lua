--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_reentrant_release.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Releases Re-Entered Mid-Way
--- DESCRIPTION:
--- A registrar or a publication can stop the layer while it is releasing,
--- retrying or saving. A chord already given back is not released twice, a
--- retry never binds on a stopped layer, and no stale refusal survives.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local function two()
	return { store = { secondary_a = "copy", secondary_b = "paste" } }
end

local function one()
	return { store = { secondary_a = "copy" } }
end

--- Leaves the layer stopped with one refusal recorded: a stop lands while the
--- retry of a refused slot is inside the registrar.
local function stopped_with_a_refusal(scenario)
	desk.run(one(), function(subject, ctx)
		ctx.bind_refuses = true
		helpers.assert_eq(subject.start(), true)
		ctx.bind_refuses = false
		ctx.on.bind = function()
			ctx.on.bind = nil
			subject.stop()
		end
		subject.bind_pending()
		helpers.assert_eq(subject.is_started(), false)
		helpers.assert_true(subject.pending_slots().secondary_a ~= nil)
		scenario(subject, ctx)
	end)
end





-- ===================================
-- ===================================
-- ======= 1/ Stopped mid-work =======
-- ===================================
-- ===================================

helpers.describe("keyboard shortcuts: a stop during other work", function()
	helpers.it("settles when the registrar stops the layer while one chord is released", function()
		desk.run(two(), function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			ctx.on.unbind = function()
				ctx.on.unbind = nil
				subject.stop()
			end
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(next(ctx.live), nil)
			helpers.assert_eq(desk.logged(ctx, "Failed to release slot"), false)
		end)
	end)

	helpers.it("reports the incomplete rollback of an edit whose chord a stop released", function()
		desk.run(one(), function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			ctx.publish_raises = true
			ctx.on.publish = function() subject.stop() end
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), false)
			helpers.assert_true(desk.logged(ctx, "publication rollback is incomplete"))
			helpers.assert_eq(desk.logged(ctx, "Failed to set slot"), false)
		end)
	end)

	helpers.it("binds nothing when a retry is asked of the stopped layer", function()
		stopped_with_a_refusal(function(subject, ctx)
			local binds = #ctx.binds
			helpers.assert_eq(subject.bind_pending(), false)
			helpers.assert_eq(#ctx.binds, binds)
			helpers.assert_eq(next(ctx.live), nil)
		end)
	end)

	helpers.it("forgets the refusal of a slot cleared before the next start", function()
		stopped_with_a_refusal(function(subject)
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.pending_slots(), {})
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 2/ A slot bound by hand =======
-- =======================================
-- =======================================

helpers.describe("keyboard shortcuts: a refused slot the user binds again", function()
	helpers.it("is dropped from the retries without touching its chord", function()
		desk.run(one(), function(subject, ctx)
			ctx.bind_refuses = true
			helpers.assert_eq(subject.start(), true)
			ctx.bind_refuses = false
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
			helpers.assert_eq(subject.set_action("secondary_a", "paste"), true)
			ctx.consulted, ctx.enable_refuses = {}, true
			helpers.assert_eq(subject.bind_pending(), true)
			helpers.assert_eq(subject.pending_slots(), {})
			helpers.assert_eq(ctx.consulted, {})
			ctx.enable_refuses = false
		end)
	end)
end)
