--- tests/unit/menu/ui/keyboard_layout/test_layout_shortcut_layout.lua

--- ==============================================================================
--- MODULE: Layout Submenu — Shortcuts Of Another Layout
--- DESCRIPTION:
--- « Shortcut layout » is one choice of the emulation section: this layout,
--- AZERTY or QWERTY. The value lands in the saved state (config.toml [layout]
--- shortcut_layout) and the emulation reads it at its next load.
--- ==============================================================================

local helpers = require("tests.helpers")
local LayoutFixture = require("tests.support.layouts.legacy_caption_fixture")

local ROW = "menu.layout.shortcut_layout"

--- Builds the layout row and renders it the way the tray root does.
--- @param ctx table Menu context.
--- @return table rendered submenu rows
local function tray_rows(ctx)
	local layout = helpers.load_with_stubs("layouts.ui.menu.keyboard_layout")
	local ManifestMenu = LayoutFixture.install(require("core.i18n.engine.i18n"))
	local row = ManifestMenu.render_rows({ layout.build(ctx) }, "top_level")[1]
	helpers.assert_true(type(row) == "table" and type(row.menu) == "table", "the layout submenu must render")
	return row.menu
end

--- A context with live state, as ui.menu.init supplies.
--- @param choice string|nil Current choice.
--- @param save_ok boolean Whether the preference save succeeds.
--- @return table ctx, table calls
local function make_ctx(choice, save_ok)
	local calls = { saves = 0 }
	return {
		base_dir     = helpers.driver_root(),
		state        = { layout_pause_switch_enabled = false, menubar_icon = "v1", layout_shortcut_layout = choice },
		save_prefs   = function() calls.saves = calls.saves + 1; return save_ok end,
		refresh_icon = function() end,
		updateMenu   = function() end,
		do_reload    = function() end,
		keymap       = {
			is_section_enabled = function() return false end,
			is_group_enabled   = function() return false end,
			get_sections       = function() return {} end,
		},
	}, calls
end

--- The choices under the row, whose title shows the current one.
local function choices_of(rows)
	for _, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #ROW) == ROW then return row.menu end
	end
	error("the shortcut layout row must be drawn")
end

helpers.describe("layout submenu: the shortcuts of another layout are one choice (shortcut-layout)", LayoutFixture.scoped(function()
	helpers.it("offers this layout, AZERTY and QWERTY with the stored one ticked", function()
		local choices = choices_of(tray_rows((make_ctx("azerty", true))))
		helpers.assert_eq(#choices, 3)
		for index, value in ipairs({ "own", "azerty", "qwerty" }) do
			helpers.assert_eq(choices[index].title, ROW .. "_" .. value)
			helpers.assert_eq(choices[index].checked, value == "azerty", value)
		end
		helpers.assert_eq(choices_of(tray_rows((make_ctx(nil, true))))[1].checked, true, "unset reads as this layout")
	end)

	helpers.it("saves the choice, and keeps the previous one when the save is refused", function()
		local ctx, calls = make_ctx("own", true)
		choices_of(tray_rows(ctx))[3].fn()
		helpers.assert_eq(ctx.state.layout_shortcut_layout, "qwerty")
		helpers.assert_eq(calls.saves, 1)
		ctx = make_ctx("own", false)
		choices_of(tray_rows(ctx))[2].fn()
		helpers.assert_eq(ctx.state.layout_shortcut_layout, "own")
	end)
end))
