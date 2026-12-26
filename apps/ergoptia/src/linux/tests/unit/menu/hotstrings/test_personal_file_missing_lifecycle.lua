--- tests/unit/menu/hotstrings/test_personal_file_missing_lifecycle.lua

--- ==============================================================================
--- MODULE: Regression — a personal file's switch never runs the opposite action
--- DESCRIPTION:
--- `(enabled and config.enable_group or config.disable_group)(id)` called
--- disable_group when enable_group was missing: switching a personal file on
--- switched it off and reported the change as committed.
--- ==============================================================================

local helpers = require("tests.helpers")

local PERSONAL_ID = require("hotstrings.engine.catalogue.personal_files").describe({ "custom.toml" }).id

--- @param rows table|nil Rendered rows.
--- @param title string
--- @return table|nil
local function find(rows, title)
	for _, row in ipairs(rows or {}) do
		if row.title == title then return row end
		local child = find(row.menu, title)
		if child then return child end
	end
end

--- Draws the Hotstrings menu over one switched-off personal file and returns
--- that file's own switch.
--- @param config table Catalogue operations under test.
--- @param changed function Menu redraw observer.
--- @return table row
local function personal_switch(config, changed)
	config.any_enabled = function() return true end
	config.get_groups = function() return { PERSONAL_ID } end
	config.get_category = function() return nil end
	config.is_group_enabled = function() return false end
	config.is_section_enabled = function() return false end
	config.personal_file_scope_binding = function() return { current = function() return true end } end
	local parent = require("hotstrings.ui.menu.hotstrings").build({
		config = config, on_menu_changed = changed,
		is_paused = function() return false end,
		webview = { show = function() return true end },
	})
	local title = require("core.i18n.engine.i18n").get("menu.common.enabled")
	return assert(find(parent.submenu, title), "the personal file's switch must be drawn")
end

helpers.describe("Linux personal file switch: a missing lifecycle is refused (missing-method-opposite-action)", function()
	helpers.it("never calls disable_group to switch a file on without enable_group", function()
		local disables, changes = 0, 0
		-- The tray builder publishes this translator as a global in the daemon.
		local original_translator = rawget(_G, "i18n_safe")
		_G.i18n_safe = require("core.i18n.engine.i18n").get
		local ok, detail = pcall(function()
			local row = personal_switch({
				disable_group = function() disables = disables + 1; return true end,
			}, function() changes = changes + 1 end)
			helpers.assert_eq(row.fn(), false, "switching on without enable_group is refused")
		end)
		_G.i18n_safe = original_translator
		assert(ok, detail)
		helpers.assert_eq(disables, 0)
		helpers.assert_eq(changes, 0)
	end)
end)

return true
