--- tests/unit/menu/ui/keyboard_layout/test_layout_pause_switch_click_mut.lua

--- ==============================================================================
--- MODULE: Layout Pause Switch Click
--- DESCRIPTION:
--- Clicks the real "pause the layout" switch of the Layout menu: what it saves,
--- whether the menu redraws and which checkmark the next menu shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.ui.keyboard_layout.reaches_tray_fixture")

--- The switch row of a built Layout menu.
local function switch_of(rows)
	return assert(Fixture.switch_row(rows, "menu.layout.pause_layout_enabled"), "pause switch row")
end

helpers.describe("layout pause switch: clicking it", function()
	helpers.it("saves the opposite state and redraws the menu (menu-mut)", function()
		Fixture.with_switch_frame(function(build, fixture, _, ctx)
			ctx.state.layout_pause_switch_enabled = false
			local row = switch_of(build())
			helpers.assert_true(row.checked ~= true, "the switch starts unticked")
			row.fn()
			helpers.assert_eq(ctx.state.layout_pause_switch_enabled, true)
			helpers.assert_eq(fixture.saves, 1)
			helpers.assert_eq(fixture.updates, 1)
			row = switch_of(build())
			helpers.assert_eq(row.checked, true)
			row.fn()
			helpers.assert_eq(ctx.state.layout_pause_switch_enabled, false)
			helpers.assert_eq(fixture.saves, 2)
			helpers.assert_eq(fixture.updates, 2)
		end)
	end)

	helpers.it("answers a refusal and leaves the menu as it is when the save fails (menu-mut)", function()
		Fixture.with_switch_frame(function(build, fixture, _, ctx)
			ctx.state.layout_pause_switch_enabled = false
			fixture.save_result = false
			helpers.assert_eq(switch_of(build()).fn(), false)
			helpers.assert_eq(fixture.saves, 1)
			helpers.assert_eq(fixture.updates, 0)
		end)
	end)
end)
