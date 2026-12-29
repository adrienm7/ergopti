--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_native_owners.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Native Owners
--- DESCRIPTION:
--- The physical-key hook, the ★ key slot and the chords claimed from the
--- layout: what each is started with, when a physical key is left to an
--- existing binding, and that a refusal of either rolls the whole start back.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local SLOT = "physical_ctrl_KeyJ"

local function context()
	return { paused = function() return false end, inhibited = function() return false end }
end





-- ====================================
-- ====================================
-- ======= 1/ The physical hook =======
-- ====================================
-- ====================================

helpers.describe("keyboard shortcuts: the physical-key hook", function()
	helpers.it("is created only when a physical slot has an action", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(ctx.physical_news, 0)
		end)
		desk.run({ store = { [SLOT] = "copy", secondary_a = "cut" } }, function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			subject.stop()
			subject.start()
			helpers.assert_eq(ctx.physical_news, 1, "one owner, restarted")
			helpers.assert_eq(ctx.physical.assignments, { [SLOT] = "copy" })
			helpers.assert_eq(ctx.physical_model.parse(SLOT).code, "KeyJ")
			helpers.assert_eq(#ctx.binds, 2, "a physical slot binds no chord")
		end)
	end)

	helpers.it("is not started where physical delivery is unavailable", function()
		desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
			subject.physical_delivery_available = function() return false end
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(ctx.physical_news, 0)
		end)
	end)

	helpers.it("is stopped when delivery becomes unavailable, and a refused stop fails the start", function()
		desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
			subject.start()
			subject.stop()
			subject.physical_delivery_available = function() return false end
			ctx.physical_stop_refuses = true
			helpers.assert_eq(subject.start(), false)
			ctx.physical_stop_refuses = false
			local stops = ctx.physical_stops
			helpers.assert_eq(subject.start(), true)
			helpers.assert_true(ctx.physical_stops > stops)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: the physical-key hook, continued", function()
	for _, failure in ipairs({ "physical_refuses", "physical_raises", "physical_stop_refuses" }) do
		helpers.it("rolls the start back when " .. failure, function()
			desk.run({ store = { [SLOT] = "copy", secondary_a = "cut" } }, function(subject, ctx)
				ctx[failure] = true
				helpers.assert_eq(subject.start(), false)
				helpers.assert_eq(subject.is_started(), false)
				helpers.assert_eq(next(ctx.live), nil)
				ctx[failure] = false
				helpers.assert_eq(subject.start(), true)
			end)
		end)
	end

	helpers.it("cannot start while the hook still holds native debt it will not release", function()
		desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
			subject.start()
			subject.stop()
			ctx.physical_debt, ctx.physical_stop_refuses = true, true
			local binds = #ctx.binds
			helpers.assert_eq(subject.start(), false)
			helpers.assert_true(desk.logged(ctx,
				"error: Keyboard shortcuts cannot start while native cleanup is pending."))
			helpers.assert_eq(#ctx.binds, binds)
		end)
	end)

	helpers.it("reports an incomplete stop while the hook will not release", function()
		desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
			subject.start()
			ctx.physical_stop_refuses = true
			helpers.assert_eq(subject.stop(), false)
			helpers.assert_true(desk.logged(ctx, "stop is incomplete"))
		end)
	end)

	helpers.it("answers for the physical slot it is asked about, and for no other", function()
		desk.run(nil, function(subject)
			local descriptor = subject.physical_slot_descriptor("physical_alt_KeyQ")
			helpers.assert_eq(descriptor.code, "KeyQ")
			helpers.assert_true(descriptor.mods.alt == true)
			helpers.assert_nil(subject.physical_slot_descriptor("secondary_a"))
			helpers.assert_nil(subject.physical_slot_descriptor(nil))
			local hs_code = require("core.text.engine.json")
			local file = assert(io.open("../_shared/layouts/data/keycodes/physical_keys.json", "rb"))
			local keycode = hs_code.decode(file:read("*a")).keys.KeyQ.hs
			file:close()
			helpers.assert_eq(subject.physical_code(keycode), "KeyQ")
			helpers.assert_nil(subject.physical_code(5000))
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Keys already taken =======
-- =====================================
-- =====================================

local function with_conflicts(store, scenario)
	store[SLOT] = "copy"
	desk.run({ store = store }, function(subject, ctx)
		subject.start()
		scenario(ctx.physical.conflicts, ctx)
	end)
end

helpers.describe("keyboard shortcuts: a physical key already bound", function()
	helpers.it("yields to a stored chord on the same key, even set to None", function()
		with_conflicts({ secondary_shift_a = "none" }, function(conflicts)
			helpers.assert_eq(conflicts(SLOT, { ctrl = true, shift = true }, "a"), true)
			helpers.assert_eq(conflicts(SLOT, { ctrl = true }, "a"), false)
		end)
	end)

	helpers.it("maps the super modifier to Cmd before comparing", function()
		with_conflicts({ primary_b = "paste" }, function(conflicts, ctx)
			helpers.assert_eq(conflicts(SLOT, { super = true }, "b"), true)
			helpers.assert_eq(conflicts(SLOT, { super = true, alt = true }, "b"), false)
			helpers.assert_eq(ctx.conflict_query.mods, { "alt", "cmd" })
		end)
	end)

	helpers.it("asks the registrar about live bindings, naming itself and the slot", function()
		with_conflicts({}, function(conflicts, ctx)
			ctx.live_conflict = true
			helpers.assert_eq(conflicts(SLOT, { ctrl = true }, 38), true)
			helpers.assert_eq(ctx.conflict_query, { mods = { "ctrl" }, native = 38,
				owner = "shortcuts.keyboard_shortcuts", binding = "keyboard__" .. SLOT })
		end)
	end)

	helpers.it("treats a key the registrar cannot identify as taken", function()
		with_conflicts({}, function(conflicts, ctx)
			ctx.no_identity = true
			helpers.assert_eq(conflicts(SLOT, { ctrl = true }, "j"), true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ The ★ key slot =======
-- =================================
-- =================================

helpers.describe("keyboard shortcuts: the ★ key slot's owner", function()
	helpers.it("accepts only a complete pair of gates", function()
		desk.run(nil, function(subject, ctx)
			for _, bad in ipairs({ "no", { paused = function() end }, { inhibited = function() end },
				{ paused = true, inhibited = function() end } }) do
				helpers.assert_eq(subject.configure_star_slot(bad), false)
			end
			subject.start()
			helpers.assert_eq(ctx.star_starts, 0, "no owner without gates")
			helpers.assert_eq(subject.configure_star_slot(context()), true)
			helpers.assert_eq(ctx.star_starts, 1, "a started layer arms the slot at once")
		end)
	end)

	helpers.it("hands the owner the assignment, its availability and the current generation", function()
		desk.run({ store = { secondary_star = "cut" } }, function(subject, ctx)
			subject.configure_star_slot(context())
			helpers.assert_eq(ctx.star_starts, 0, "stopped: nothing armed")
			subject.start()
			helpers.assert_eq(ctx.star.action, "cut")
			helpers.assert_eq(ctx.star.context.assignment_unavailable, false)
			helpers.assert_true(ctx.star.is_current())
			helpers.assert_true(ctx.star.is_action == require("gestures.engine.actions").is_assignable)
			local generation = ctx.star.configuration_generation
			subject.configure_star_slot(context())
			helpers.assert_true(ctx.star.configuration_generation > generation)
			subject.stop()
			helpers.assert_eq(ctx.star.is_current(), false)
		end)
		desk.run({ store = { secondary_star = "gone_one" } }, function(subject, ctx)
			subject.configure_star_slot(context())
			subject.start()
			helpers.assert_eq(ctx.star.context.assignment_unavailable, true,
				"a retired choice is reported to the owner, never run as the shipped one")
			helpers.assert_nil(ctx.star.action)
		end)
	end)

	helpers.it("tells the owner when the stored choice cannot be used", function()
		desk.run(nil, function(subject, ctx)
			subject.configure_star_slot(context())
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = {} } }, { secondary_star = true }), true)
			helpers.assert_nil(ctx.star.action)
			helpers.assert_eq(ctx.star.context.assignment_unavailable, true)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: the ★ key slot's owner, continued", function()
	helpers.it("runs the slot's action only while the layer still delivers", function()
		desk.run({ store = { secondary_star = "cut" } }, function(subject, ctx)
			subject.configure_star_slot(context())
			subject.start()
			local execute = ctx.star.execute
			helpers.assert_eq(execute("cut", "keyboard__secondary_star"), true)
			helpers.assert_eq(ctx.executed, { { "cut", "keyboard__secondary_star" } })
			helpers.assert_eq(ctx.callback_labels, { "Conditional configurable shortcut" })
			helpers.assert_eq(execute("cut", "b", function() return true end), true)
			helpers.assert_eq(execute("cut", "b", function() return false end), false)
			helpers.assert_eq(execute("cut", "b", "not a proof"), false)
			ctx.execute_answer = false
			helpers.assert_eq(execute("cut", "b"), false)
			local count = #ctx.executed
			helpers.assert_eq(execute("cut", "b", function() subject.stop(); return true end), false)
			helpers.assert_eq(execute("cut", "b"), false)
			helpers.assert_eq(#ctx.executed, count)
		end)
	end)

	helpers.it("runs nothing when the wrapper or an edit withdraws it", function()
		desk.run({ store = { secondary_star = "cut" } }, function(subject, ctx)
			subject.configure_star_slot(context())
			subject.start()
			local during
			ctx.on.publish = function() during = ctx.star.execute("cut", "b") end
			subject.set_action("secondary_a", "copy")
			helpers.assert_eq(during, false, "not while an assignment is being saved")
			local Logger = require("core.logger.engine.logger")
			local wrapped = Logger.callback
			Logger.callback = function(tag, label, fn)
				subject.pause()
				return wrapped(tag, label, fn)
			end
			helpers.assert_eq(ctx.star.execute("cut", "b"), false)
			Logger.callback = wrapped
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)

	helpers.it("rolls the start back when the slot's owner refuses", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			subject.configure_star_slot(context())
			ctx.star_refuses = true
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(next(ctx.live), nil)
			ctx.star_refuses = false
			helpers.assert_eq(subject.start(), true)
		end)
	end)

	helpers.it("reports an incomplete stop while the slot's owner will not release", function()
		desk.run(nil, function(subject, ctx)
			subject.configure_star_slot(context())
			subject.start()
			ctx.star_stop_refuses = true
			helpers.assert_eq(subject.stop(), false)
			helpers.assert_eq(subject.stop(), false, "still pending on the next attempt")
			ctx.star_stop_refuses = false
			helpers.assert_eq(subject.stop(), true)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 4/ Claimed layout keys =======
-- ======================================
-- ======================================

helpers.describe("keyboard shortcuts: keys claimed from the layout", function()
	helpers.it("claims every stored chord and physical key with its action", function()
		desk.run({ store = { secondary_a = "copy", [SLOT] = "cut", secondary_star = "paste" } },
			function(subject, ctx)
				helpers.assert_eq(subject.configure_star_slot(context()), true)
				subject.start()
				table.sort(ctx.claims, function(a, b) return a.binding_id < b.binding_id end)
				helpers.assert_eq(#ctx.claims, 2, "the ★ slot claims no chord")
				helpers.assert_eq(ctx.claims_owner, "shortcuts.keyboard_shortcuts")
				helpers.assert_eq(ctx.claims[1].binding_id, "keyboard__" .. SLOT)
				helpers.assert_eq(ctx.claims[1].mods, { "ctrl" })
				helpers.assert_eq(ctx.claims[1].action, "cut")
				helpers.assert_eq(math.type(ctx.claims[1].native_code), "integer")
				helpers.assert_eq(ctx.claims[2],
					{ chord = "Ctrl+A", action = "copy", binding_id = "keyboard__secondary_a" })
			end)
	end)

	helpers.it("refuses to take the gates while the claims are refused", function()
		desk.run(nil, function(subject, ctx)
			ctx.claims_refused = true
			helpers.assert_eq(subject.configure_star_slot(context()), false)
			helpers.assert_eq(ctx.star_starts, 0)
		end)
	end)
end)

return true
