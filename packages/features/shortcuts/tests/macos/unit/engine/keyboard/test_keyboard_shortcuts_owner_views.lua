--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_owner_views.lua

--- ==============================================================================
--- MODULE: What The Keyboard Owner Shows Its Neighbors
--- DESCRIPTION:
--- The claims, the ★ slot's specification, the publication and the admission as
--- its neighbors see them across edits and refusals, and the one read each
--- shared catalogue costs.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local SLOT = "physical_ctrl_KeyJ"

local function gates()
	return { paused = function() return false end, inhibited = function() return false end }
end

local function claim_of(ctx, binding)
	for _, row in ipairs(ctx.claims or {}) do
		if row.binding_id == binding then return row end
	end
end

--- A started layer with the ★ gates and one Ctrl+B slot.
local function gated(scenario, store)
	desk.run({ store = store or { secondary_b = "paste" } }, function(subject, ctx)
		subject.configure_star_slot(gates())
		helpers.assert_eq(subject.start(), true)
		ctx.logs, ctx.consulted = {}, {}
		scenario(subject, ctx)
	end)
end





-- ========================================
-- ========================================
-- ======= 1/ Claims and the ★ slot =======
-- ========================================
-- ========================================

helpers.describe("keyboard shortcuts: neighbors across an edit", function()
	helpers.it("claims the edited slot with its new action, and leaves the ★ action alone", function()
		gated(function(subject, ctx)
			local star, generation = ctx.star.action, ctx.star.configuration_generation
			helpers.assert_eq(subject.set_action("secondary_b", "cut"), true)
			helpers.assert_eq(claim_of(ctx, "keyboard__secondary_b").action, "cut")
			helpers.assert_eq(ctx.star.action, star)
			helpers.assert_true(ctx.star.configuration_generation ~= generation, "a new configuration")
			helpers.assert_true(ctx.star.context.paused ~= nil and ctx.star.context.inhibited ~= nil)
		end)
	end)

	helpers.it("restores the claims and moves the generation when the save fails", function()
		gated(function(subject, ctx)
			local during
			ctx.on.publish = function()
				during = ctx.star.configuration_generation
				error("refused")
			end
			helpers.assert_eq(subject.set_action("secondary_b", "cut"), false)
			helpers.assert_eq(claim_of(ctx, "keyboard__secondary_b").action, "paste")
			helpers.assert_true(ctx.star.configuration_generation ~= during)
		end)
	end)

	helpers.it("claims the stored slots even for an edit made before anything was read", function()
		desk.run({ store = { secondary_b = "paste" } }, function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), true)
			helpers.assert_eq(claim_of(ctx, "keyboard__secondary_b").action, "paste")
		end)
	end)

	helpers.it("keeps a claimed action when the slot is also listed as a raw claim", function()
		desk.run(nil, function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = { secondary_a = "copy" } } },
				{ secondary_a = true, secondary_b = true }), true)
			helpers.assert_eq(claim_of(ctx, "keyboard__secondary_a").action, "copy")
			helpers.assert_eq(claim_of(ctx, "keyboard__secondary_b").action, false)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: neighbors across an edit, continued", function()
	helpers.it("gives the ★ owner a new generation after a new configuration", function()
		gated(function(subject, ctx)
			local generation = ctx.star.configuration_generation
			subject.stop()
			subject.start()
			helpers.assert_true(ctx.star.configuration_generation ~= generation)
		end)
	end)

	helpers.it("tells the ★ owner it is current while starting, not after a reset", function()
		desk.run(nil, function(subject, ctx)
			subject.configure_star_slot(gates())
			local during
			ctx.on.star_start = function() during = ctx.star.is_current() end
			subject.start()
			helpers.assert_eq(during, true)
			helpers.assert_eq(ctx.star.is_current(), true)
			subject.release_pause_admission()
			helpers.assert_eq(ctx.star.is_current(), false)
		end)
	end)

	helpers.it("does not enter the ★ action's wrapper, or ask the caller, once withdrawn", function()
		gated(function(subject, ctx)
			local execute = ctx.star.execute
			local Logger = require("core.logger.engine.logger")
			local wrapped, asked = Logger.callback, 0
			Logger.callback = function(tag, label, fn)
				subject.release_pause_admission()
				return wrapped(tag, label, fn)
			end
			helpers.assert_eq(execute("cut", "b", function() asked = asked + 1; return true end), false)
			Logger.callback = wrapped
			helpers.assert_eq(asked, 0)
			ctx.callback_labels = {}
			helpers.assert_eq(execute("cut", "b"), false)
			helpers.assert_eq(ctx.callback_labels, {})
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Physical press =======
-- =================================
-- =================================

local function armed(scenario)
	gated(function(subject, ctx)
		local spec = ctx.physical
		local admitted, receipt = spec.admitted()
		helpers.assert_eq(admitted, true)
		scenario(subject, ctx, spec, receipt)
	end, { [SLOT] = "copy" })
end

helpers.describe("keyboard shortcuts: a physical press in a moving layer", function()
	helpers.it("is refused while an assignment is being saved", function()
		armed(function(subject, ctx, spec)
			local during
			ctx.on.publish = function() during = spec.admitted() end
			subject.set_action("secondary_a", "cut")
			helpers.assert_eq(during, false)
		end)
	end)

	helpers.it("is refused with a receipt from before a lifecycle reset", function()
		armed(function(subject, _, spec, receipt)
			subject.release_pause_admission()
			helpers.assert_eq(spec.admitted(receipt), false)
		end)
	end)

	helpers.it("is refused when the catalogue captures no parameter proof", function()
		armed(function(_, _, spec)
			local catalogue = require("gestures.engine.actions")
			local capture = catalogue.capture_parameter_delivery_guard
			catalogue.capture_parameter_delivery_guard = function() return nil end
			helpers.assert_eq(spec.admitted(), false)
			catalogue.capture_parameter_delivery_guard = capture
		end)
	end)

	helpers.it("never enters the action's wrapper for a press it refuses", function()
		armed(function(_, ctx, spec, receipt)
			ctx.callback_labels = {}
			helpers.assert_eq(spec.execute(SLOT, "paste", receipt), false)
			helpers.assert_eq(ctx.callback_labels, {})
		end)
	end)

	helpers.it("is withdrawn when the disk stops agreeing inside the wrapper", function()
		armed(function(_, ctx, spec, receipt)
			local Logger = require("core.logger.engine.logger")
			local wrapped = Logger.callback
			Logger.callback = function(tag, label, fn)
				ctx.disk_answer = false
				return wrapped(tag, label, fn)
			end
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), false)
			Logger.callback = wrapped
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)

	helpers.it("reads the configuration under its declared path", function()
		gated(function(subject, ctx)
			local keys = {}
			ctx.on.config_path = function(key) keys[#keys + 1] = key end
			ctx.physical.admitted()
			subject.set_action("secondary_a", "cut")
			helpers.assert_true(#keys >= 3)
			for _, key in ipairs(keys) do helpers.assert_eq(key, "ConfigTomlPath") end
		end, { [SLOT] = "copy" })
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Catalogues and views =======
-- =======================================
-- =======================================

helpers.describe("keyboard shortcuts: catalogues", function()
	helpers.it("reads each shared catalogue once", function()
		desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
			for _ = 1, 3 do
				subject.available_slots("alt_")
				subject.physical_code(4)
			end
			helpers.assert_eq({ ctx.catalogue_reads, ctx.physical_reads }, { 1, 1 })
		end)
	end)

	helpers.it("binds a key under the chord name the catalogue gives it", function()
		desk.run({ keys = { { id = "odd", chord_key = "f13" } } }, function(subject)
			local _, key = subject.get_slot_chord("alt_odd")
			helpers.assert_eq(key, "f13")
		end)
	end)

	helpers.it("publishes no binding catalogue it could not build, and says so", function()
		desk.run(nil, function(subject, ctx)
			subject.available_slots("alt_")
			subject.physical_code(4)
			helpers.assert_true(desk.logged(ctx,
				"error: The complete keyboard source cannot publish its binding catalogue."))
			helpers.assert_nil(subject.published_binding_catalogue())
		end)
	end)

	for message, raw in pairs({ ["physical registry unavailable"] = false,
		["physical registry malformed"] = "null" }) do
		helpers.it("names the defect: " .. message, function()
			desk.run({ physical_raw = raw }, function(subject)
				local ok, detail = pcall(subject.physical_code, 4)
				helpers.assert_eq(ok, false)
				desk.contains(tostring(detail), message)
			end)
		end)
	end
end)

helpers.describe("keyboard shortcuts: catalogues, continued", function()
	helpers.it("refuses a replaced physical-key constructor", function()
		desk.run(nil, function(subject)
			local Slots = require("shortcuts.engine.physical_slots")
			local real = Slots.new
			Slots.new = function(...) return real(...) end
			local ok, detail = pcall(subject.physical_code, 4)
			Slots.new = real
			helpers.assert_eq(ok, false)
			desk.contains(tostring(detail), "physical-key constructor ownership changed")
		end)
	end)

	helpers.it("names the missing key catalogue to the edit that needs it", function()
		desk.run({ catalogue_raw = false }, function(subject, ctx)
			helpers.assert_eq(subject.set_action("alt_a", "copy"), false)
			helpers.assert_true(desk.logged(ctx, "keyboard key catalogue unavailable"))
		end)
	end)

	helpers.it("reads the assignments when first asked for them or for the intent", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject)
			helpers.assert_eq(subject.get_assignments().secondary_a, "copy")
		end)
		desk.run({ store = { secondary_a = "copy" } }, function(subject)
			local actions = subject.get_configuration_intent()
			helpers.assert_eq(actions.secondary_a, "copy")
		end)
	end)

	helpers.it("names an outdated value that is not an action, and a retired one when marking", function()
		local Outdated = require("settings.engine.migration.outdated")
		Outdated.reset_for_tests()
		desk.run({ store = { secondary_a = 4 } }, function(subject, ctx)
			subject.get_action("secondary_a")
			helpers.assert_true(desk.logged(ctx,
				"'shortcuts.keyboard.secondary_a' ignored (the value is not an action id)"))
			require("settings.engine.preferences.preferences").action_is_retired = function()
				return true, "retired for the test"
			end
			subject.mark_config_reads({ shortcuts = { keyboard = { secondary_b = "old" } } }, function() end)
			helpers.assert_true(desk.logged(ctx,
				"'shortcuts.keyboard.secondary_b' ignored (retired for the test)"))
		end)
	end)

	helpers.it("names a physical key the way this platform does", function()
		desk.run(nil, function(subject)
			local KeyNames = require("platform.input.keycodes.key_names")
			local get = require("core.i18n.engine.i18n").get
			local label = subject.get_slot_label("physical_ctrl_ArrowLeft")
			desk.contains(label, KeyNames.physical_label("ArrowLeft", "macos", get))
		end)
	end)

	helpers.it("claims nothing for a key whose code depends on the board", function()
		desk.run({ store = { physical_ctrl_Backquote = "copy", secondary_a = "cut" } }, function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(#ctx.claims, 1)
			helpers.assert_eq(ctx.claims[1].binding_id, "keyboard__secondary_a")
		end)
	end)

	helpers.it("closes the ★ label's reason", function()
		gated(function(subject, ctx)
			ctx.star_reason = "not_typed"
			helpers.assert_eq(subject.get_slot_label("secondary_star"):sub(-1), ")")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Refused requests =======
-- ===================================
-- ===================================

helpers.describe("keyboard shortcuts: requests that change nothing", function()
	helpers.it("says nothing for an edit of a slot no group offers, or a start of no table", function()
		desk.run(nil, function(subject, ctx)
			subject.available_slots("alt_")
			ctx.logs = {}
			helpers.assert_eq(subject.set_action("secondary_nothing", "copy"), false)
			helpers.assert_eq(subject.start(7), false)
			helpers.assert_eq(desk.problems(ctx), {})
		end)
	end)

	helpers.it("takes only a table of gates", function()
		desk.run(nil, function(subject)
			helpers.assert_eq(subject.configure_star_slot(nil), false)
			helpers.assert_eq(subject.configure_star_slot(7), false)
		end)
	end)

	helpers.it("stages an empty shortcuts table without a refusal line", function()
		desk.run(nil, function(subject, ctx)
			helpers.assert_eq(subject.apply_configuration({ shortcuts = {} }), true)
			helpers.assert_eq(desk.logged(ctx, "candidate was refused"), false)
		end)
	end)

	helpers.it("stages nothing over a live layer that holds no chord", function()
		desk.run(nil, function(subject)
			subject.start()
			helpers.assert_eq(subject.apply_configuration({}), false)
		end)
	end)

	helpers.it("stages and starts nothing while a save is running", function()
		desk.run(nil, function(subject, ctx)
			local staged, started
			ctx.on.publish = function()
				staged, started = subject.apply_configuration({}), subject.start()
			end
			helpers.assert_eq(subject.set_action("secondary_a", "copy"), true)
			helpers.assert_eq({ staged, started }, { false, false })
			helpers.assert_eq(#ctx.binds, 0)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: requests that change nothing, continued", function()
	helpers.it("accepts no second candidate while one is being staged", function()
		desk.run(nil, function(subject)
			local catalogue = require("gestures.engine.actions")
			local real, nested = catalogue.is_assignable, nil
			catalogue.is_assignable = function(action)
				if nested == nil then nested = subject.apply_configuration({}) end
				return real(action)
			end
			helpers.assert_eq(subject.apply_configuration({ shortcuts = { keyboard = { secondary_a = "copy" } } }),
				true)
			catalogue.is_assignable = real
			helpers.assert_eq(nested, false)
		end)
	end)

	for label, store in pairs({ ["already None"] = { secondary_a = "none" },
		["never set"] = {} }) do
		helpers.it("saves None on a slot " .. label .. " without touching a chord", function()
			desk.run({ store = store }, function(subject, ctx)
				subject.start()
				ctx.publish_raises, ctx.logs = true, {}
				helpers.assert_eq(subject.set_action("secondary_a", "none"), false)
				helpers.assert_eq(desk.logged(ctx, "rollback"), false)
				helpers.assert_eq(#ctx.binds, 0)
			end)
		end)
	end

	helpers.it("saves None again on a cleared chord that refuses every change", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			subject.start()
			subject.set_action("secondary_a", "none")
			ctx.enable_refuses = true
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
		end)
	end)

	helpers.it("touches no chord when a stopped layer's edit cannot be saved", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			subject.get_action("secondary_a")
			ctx.publish_raises = true
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), false)
			helpers.assert_eq(desk.logged(ctx, "rollback"), false)
		end)
	end)

	helpers.it("withdraws the delivery proof on a resume", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject)
			subject.start()
			local guard = subject.capture_action_delivery_guard("keyboard__secondary_a", "copy")
			subject.resume_after_pause()
			helpers.assert_true(not guard())
		end)
	end)
end)

return true
