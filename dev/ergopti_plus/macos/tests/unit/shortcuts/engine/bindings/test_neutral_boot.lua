--- tests/unit/shortcuts/engine/bindings/test_neutral_boot.lua

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcut_bindings_fixture")

helpers.describe("neutral shortcut registration", function()
	helpers.it("enabling an empty master does not import fixed child preferences or native registrations", function()
		Fixture.with_bindings(function(bindings, ctx)
			local count = 0
			for id, entry in pairs(Fixture.index(bindings)) do
				count = count + 1
				helpers.assert_eq(entry.enabled, false, id .. " must require explicit desired intent")
			end
			helpers.assert_true(count >= 2, "exercise the real registry")
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(ctx.created, 0, "no implicit child may acquire a native owner")
			helpers.assert_eq(Fixture.live_count(ctx), 0)
			helpers.assert_eq(bindings.enable("wrap_text_if_selected"), true)
			helpers.assert_eq(ctx.created, 1, "an explicit child still acquires its real native port")
			helpers.assert_eq(Fixture.live_count(ctx), 1)
			helpers.assert_eq(bindings.pause(), true)
			helpers.assert_eq(bindings.is_enabled("wrap_text_if_selected"), true, "pause must preserve desired intent")
			helpers.assert_eq(Fixture.live_count(ctx), 0)
		end)
	end)
end)

helpers.describe("tap-key dispatcher ownership", function()
	helpers.it("reconciles explicit assignments without acquiring behind pause or a stopped master", function()
		Fixture.with_bindings(function(bindings, ctx)
			local tap_keys = require("shortcuts.engine.tap_keys")
			tap_keys.set_action("number_row_left", "screen_capture")
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(ctx.created, 0, "an edit behind the stopped master owns no input")
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Fixture.live_count(ctx), 1)
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(ctx.created, 1, "reconciliation retains the same native owner")
			helpers.assert_eq(bindings.pause(), true)
			tap_keys.set_action("number_row_left", "send_text")
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(Fixture.live_count(ctx), 0)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(Fixture.live_count(ctx), 1)
			tap_keys.set_action("number_row_left", "none")
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(Fixture.live_count(ctx), 0, "clearing the last assignment releases its owner")
			helpers.assert_eq(bindings.enable("tap_keys"), true)
			helpers.assert_eq(Fixture.live_count(ctx), 0, "the dispatcher is not itself a preset")
		end)
	end)

	helpers.it("the real picker reconciles an assignment and its removal after persistence", function()
		Fixture.with_bindings(function(bindings, ctx)
			helpers.with_stub_scope({ "tap_hold.ui.menu_tap_keys", "shortcuts.ui.action_picker", "core.timing.engine.deferred_work",
				"layouts.adapters.input_source_broker", "shortcuts.ui.menu.utils", "layouts.ui.menu.keyboard_slots" }, function()
				local picked, updates
				updates = 0
				package.loaded["shortcuts.ui.action_picker"] = { open = function(_, callback) picked = callback end }
				package.loaded["core.timing.engine.deferred_work"] = { after = function(_, fn) fn() end }
				package.loaded["layouts.adapters.input_source_broker"] = { subscribe = function() return true end }
				package.loaded["shortcuts.ui.menu.utils"] = { picker_parameter_fields = function() return {} end }
				package.loaded["layouts.ui.menu.keyboard_slots"] = { build_action_items = function() return {} end }
				package.loaded["tap_hold.ui.menu_tap_keys"] = nil
				local menu = require("tap_hold.ui.menu_tap_keys")
				local menu_ctx = { gestures = {
					is_assignable = function() return true end,
					get_action_label = function(id) return id end,
					get_action_parameter_spec = function() return nil end,
				}, updateMenu = function() updates = updates + 1 end }
				helpers.assert_eq(bindings.start(), true)
				menu.provide_rows(menu_ctx)[1].action()
				helpers.assert_eq(picked("screen_capture"), true)
				helpers.assert_eq(Fixture.live_count(ctx), 1)
				ctx.refuse_persist = true
				helpers.assert_eq(picked("none"), false)
				helpers.assert_eq(Fixture.live_count(ctx), 1, "failed persistence cannot release the owner")
				ctx.refuse_persist = false
				helpers.assert_eq(picked("none"), true)
				helpers.assert_eq(Fixture.live_count(ctx), 0)
				helpers.assert_eq(updates, 2)
			end)
		end)
	end)
end)
