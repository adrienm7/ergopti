--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_assignment.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Assignment
--- DESCRIPTION:
--- Choosing an action for a slot: an unknown action or slot binds and saves
--- nothing, a refused publication restores what was live, and every rollback
--- that cannot complete is named.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local function one(action)
	return { store = { secondary_a = action or "copy" } }
end

local function context()
	return { paused = function() return false end, inhibited = function() return false end }
end

--- Runs the desk with a started layer.
local function started(options, scenario)
	desk.run(options, function(subject, ctx)
		helpers.assert_eq(subject.start(), true)
		ctx.logs = {}
		scenario(subject, ctx)
	end)
end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("keyboard shortcut choice: what is refused", function()
	helpers.it("names an action the catalogue does not have, and binds nothing", function()
		started(one(), function(subject, ctx)
			helpers.assert_eq(subject.set_action("secondary_b", "gone_action"), false)
			helpers.assert_eq(ctx.logs,
				{ "warn: set_action(): refusing unknown action 'gone_action' for slot 'secondary_b'." })
			helpers.assert_eq(ctx.writes, 0)
			helpers.assert_eq(#ctx.binds, 1)
		end)
	end)

	helpers.it("says why it refuses values that are not names", function()
		started(one(), function(subject, ctx)
			for _, case in ipairs({ { 1, "copy" }, { "secondary_b", false } }) do
				ctx.logs = {}
				helpers.assert_eq(subject.set_action(case[1], case[2]), false)
				helpers.assert_eq(ctx.logs, { "error: set_action(): both arguments must be strings." })
			end
		end)
	end)

	helpers.it("saves nothing for a slot no group offers", function()
		started(one(), function(subject, ctx)
			helpers.assert_eq(subject.set_action("secondary_nothing", "copy"), false)
			helpers.assert_eq(ctx.writes, 0)
			helpers.assert_eq(ctx.store.secondary_nothing, nil)
		end)
	end)

	helpers.it("refuses a second edit while one is being saved", function()
		started(one(), function(subject, ctx)
			local nested, during
			ctx.on.publish = function()
				nested = subject.set_action("secondary_b", "paste")
				during = subject.apply_configuration({})
			end
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), true)
			helpers.assert_eq({ nested, during }, { false, false })
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), true, "the fence is released")
		end)
	end)

	helpers.it("refuses an edit while a start is reading the file", function()
		desk.run(one(), function(subject, ctx)
			local during
			ctx.on.bind = function()
				ctx.on.bind = nil
				during = subject.set_action("secondary_b", "paste")
			end
			subject.start()
			helpers.assert_eq(during, false)
			helpers.assert_eq(ctx.writes, 0)
		end)
	end)
end)

helpers.describe("keyboard shortcut choice: what is refused, continued", function()
	helpers.it("saves an edit while paused without binding, for the resume", function()
		started(one(), function(subject, ctx)
			subject.pause()
			local binds = #ctx.binds
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), true)
			helpers.assert_eq(#ctx.binds, binds)
			helpers.assert_eq(ctx.store.secondary_b, "paste")
		end)
	end)

	helpers.it("refuses a chord registration the system refuses, saving nothing", function()
		started(one(), function(subject, ctx)
			ctx.bind_refuses = true
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), false)
			helpers.assert_eq(ctx.writes, 0)
			helpers.assert_eq(subject.get_action("secondary_b"), "none")
		end)
	end)

	helpers.it("reports a failed save to the caller's diagnostic owner", function()
		started(one(), function(subject, ctx)
			local categories = {}
			ctx.on.config_path = function() error("paths broke") end
			helpers.assert_eq(subject.set_action("secondary_a", "cut", function(category)
				categories[#categories + 1] = category
			end), false)
			helpers.assert_eq(categories, { "assignment" })
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), false)
			helpers.assert_true(desk.logged(ctx, "error: Keyboard assignment failed: "))
			ctx.on.config_path = nil
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), true, "not left locked")
		end)
	end)

	helpers.it("hands the caller's diagnostic owner and observer to the publisher", function()
		started(one(), function(subject)
			local Preferences = require("settings.engine.preferences.preferences")
			local real, received = Preferences.publish_owned, nil
			Preferences.publish_owned = function(path, rows, source, on_error, observer)
				received = { path = path, on_error = on_error, observer = observer }
				return real(path, rows, source, on_error, observer)
			end
			local function on_error() end
			local function observer() return true end
			helpers.assert_eq(subject.set_action("secondary_a", "cut", on_error, observer), true)
			Preferences.publish_owned = real
			helpers.assert_eq(received.path, "keyboard-fixture-config")
			helpers.assert_true(received.on_error == on_error and received.observer == observer)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Rollback =======
-- ===========================
-- ===========================

helpers.describe("keyboard shortcut choice: a save that fails", function()
	helpers.it("releases delivery of a newly bound chord again", function()
		started(one(), function(subject, ctx)
			ctx.publish_raises = true
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), false)
			local record = desk.bound(ctx, "Ctrl+B")
			helpers.assert_eq(record.enabled, false)
			helpers.assert_eq(subject.get_action("secondary_b"), "none")
			helpers.assert_eq(desk.logged(ctx, "rollback"), false, "a clean rollback reports no debt")
		end)
	end)

	helpers.it("says when that chord cannot be released", function()
		started(one(), function(subject, ctx)
			ctx.publish_raises, ctx.enable_refuses = true, true
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), false)
			helpers.assert_true(desk.logged(ctx, "error: Failed to set slot 'secondary_b' enabled=false: false"))
			helpers.assert_true(desk.logged(ctx, "error: Slot 'secondary_b' publication rollback is incomplete"))
		end)
	end)

	helpers.it("arms the chord again when clearing it cannot be saved", function()
		started(one(), function(subject, ctx)
			ctx.publish_raises = true
			local record = desk.bound(ctx, "Ctrl+A")
			helpers.assert_eq(subject.set_action("secondary_a", "none"), false)
			helpers.assert_eq(record.enabled, true)
			helpers.assert_eq(subject.get_action("secondary_a"), "copy")
			helpers.assert_eq(desk.logged(ctx, "rollback"), false)
		end)
	end)

	helpers.it("says when that chord cannot be armed again", function()
		started(one(), function(subject, ctx)
			ctx.on.publish = function() ctx.enable_raises = true; error("refused") end
			helpers.assert_eq(subject.set_action("secondary_a", "none"), false)
			helpers.assert_true(desk.logged(ctx, "error: Failed to set slot 'secondary_a' enabled=true: "))
			helpers.assert_true(desk.logged(ctx, "error: Slot 'secondary_a' rollback could not restore delivery"))
		end)
	end)
end)

helpers.describe("keyboard shortcut choice: a save that fails, continued", function()
	helpers.it("saves nothing when the current chord cannot be released", function()
		started(one(), function(subject, ctx)
			ctx.enable_refuses = true
			helpers.assert_eq(subject.set_action("secondary_a", "none"), false)
			helpers.assert_eq(ctx.writes, 0)
		end)
	end)

	helpers.it("leaves a saved None slot unbound until it gets an action", function()
		started(one(), function(subject, ctx)
			helpers.assert_eq(subject.set_action("secondary_b", "none"), true)
			helpers.assert_eq(#ctx.binds, 1)
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), true)
			helpers.assert_eq(#ctx.binds, 1, "another action keeps the chord")
			helpers.assert_true(desk.logged(ctx, "debug: Slot 'secondary_a' → 'cut' persisted."))
		end)
	end)

	helpers.it("restores the ★ slot and its claims when the save fails", function()
		desk.run(one(), function(subject, ctx)
			subject.configure_star_slot(context())
			subject.start()
			helpers.assert_eq(subject.set_action("secondary_star", "cut"), true)
			helpers.assert_eq(ctx.star.action, "cut")
			ctx.publish_raises = true
			local seen
			ctx.on.publish = function() seen = ctx.star.action end
			helpers.assert_eq(subject.set_action("secondary_star", "paste"), false)
			helpers.assert_eq(seen, "paste", "the source owner admits the candidate first")
			helpers.assert_eq(ctx.star.action, "cut")
			helpers.assert_eq(subject.get_action("secondary_star"), "cut")
			ctx.star_refuses = true
			ctx.logs = {}
			helpers.assert_eq(subject.set_action("secondary_star", "paste"), false)
			helpers.assert_true(desk.logged(ctx,
				"error: Conditional shortcut publication rollback has native cleanup debt."))
		end)
	end)

	helpers.it("saves nothing when the ★ slot's owner refuses the candidate", function()
		desk.run(one(), function(subject, ctx)
			subject.configure_star_slot(context())
			subject.start()
			local writes = ctx.writes
			ctx.star_refuses = true
			helpers.assert_eq(subject.set_action("secondary_star", "cut"), false)
			helpers.assert_eq(ctx.writes, writes)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Physical keys =======
-- ================================
-- ================================

helpers.describe("keyboard shortcut choice: a physical key", function()
	helpers.it("is edited only while the layer is stopped", function()
		desk.run(one(), function(subject, ctx)
			helpers.assert_eq(subject.set_action("physical_ctrl_KeyJ", "copy"), true)
			helpers.assert_eq(ctx.store.physical_ctrl_KeyJ, "copy")
			subject.start()
			helpers.assert_eq(subject.set_action("physical_ctrl_KeyJ", "cut"), false)
			helpers.assert_eq(subject.set_action("physical_ctrl_KeyJ", "none"), false)
			helpers.assert_eq(ctx.store.physical_ctrl_KeyJ, "copy")
		end)
	end)

	helpers.it("can only be cleared where physical delivery is unavailable", function()
		desk.run(one(), function(subject, ctx)
			subject.physical_delivery_available = function() return false end
			helpers.assert_eq(subject.set_action("physical_ctrl_KeyJ", "copy"), false)
			helpers.assert_eq(ctx.writes, 0)
			helpers.assert_eq(subject.set_action("physical_ctrl_KeyJ", "none"), true)
		end)
	end)

	helpers.it("saves nothing for an identity that names no key", function()
		desk.run(one(), function(subject, ctx)
			helpers.assert_eq(subject.set_action("physical_ctrl_KeyNowhere", "copy"), false)
			helpers.assert_eq(ctx.writes, 0)
		end)
	end)
end)

return true
