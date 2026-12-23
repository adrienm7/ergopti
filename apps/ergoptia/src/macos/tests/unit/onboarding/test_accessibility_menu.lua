--- tests/unit/onboarding/test_accessibility_menu.lua

--- ==============================================================================
--- MODULE: Accessibility Wait Menu Tests
--- DESCRIPTION:
--- While Accessibility is missing the app had no menu-bar item: it looked gone,
--- and it closed itself after ten minutes. These check the item that replaced
--- it: what it says, that each row does its work, and that it gives way to the
--- full menu without leaving a second icon.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "onboarding.ui.accessibility_menu"

--- Builds a tray double and the dependencies of one shown menu.
--- @return table h { deps, tray, ran, menu }
local function harness()
	local h = { ran = {}, tray = {} }
	for _, name in ipairs({ "setMenu", "setIcon", "setTitle", "setTooltip" }) do
		h.tray[name] = function(value) h.tray[name .. "_value"] = value; return h.refuse ~= name end
	end
	local actions = {}
	for _, name in ipairs({ "open_settings", "show_steps", "check_updates", "bug_report", "quit" }) do
		actions[name] = function() h.ran[#h.ran + 1] = name end
	end
	h.image = { setSize = function(self, size) self.size = size end }
	h.deps = {
		tray = h.tray, actions = actions, missing_title = "!",
		text = function(key, value) return value and (key .. ":" .. value) or key end,
		load_logo = function() return h.image end,
	}
	package.loaded[MODULE] = nil
	h.menu = require(MODULE)
	return h
end

helpers.describe("accessibility wait menu (accessibility-wait-no-deadline)", function()
	helpers.it("names the missing permission first and in the tooltip", function()
		local h = harness()
		helpers.assert_eq(h.menu.show(h.deps), true)
		local first = h.tray.setMenu_value[1]
		helpers.assert_eq(first.title, "startup.permission_missing:permission_assistant.accessibility.name")
		helpers.assert_eq(first.disabled, true)
		helpers.assert_eq(h.tray.setTooltip_value, first.title)
		helpers.assert_true(h.tray.setIcon_value.imageData == h.image)
		helpers.assert_eq(h.image.size.h, h.menu.ICON_SIDE)
	end)

	helpers.it("runs each row, and a row that raises costs only itself", function()
		local h = harness()
		h.deps.actions.show_steps = function() error("no window") end
		h.menu.show(h.deps)
		for _, row in ipairs(h.tray.setMenu_value) do if row.fn then row.fn() end end
		helpers.assert_eq(table.concat(h.ran, ","), "open_settings,check_updates,bug_report,quit")
	end)

	helpers.it("draws the sign of a missing logo instead of an empty item", function()
		local h = harness()
		h.image = nil
		helpers.assert_eq(h.menu.show(h.deps), true)
		helpers.assert_eq(h.tray.setTitle_value, "!")
	end)

	helpers.it("reports an item macOS refused", function()
		for _, name in ipairs({ "setMenu", "setIcon", "setTooltip" }) do
			local h = harness()
			h.refuse = name
			helpers.assert_eq(h.menu.show(h.deps), false, name)
		end
	end)

	helpers.it("leaves one greyed row once the permission is granted, once", function()
		local h = harness()
		h.menu.starting(h.deps.text)
		helpers.assert_nil(h.tray.setMenu_value, "nothing was shown: a boot that never waited changes no menu")
		h.menu.show(h.deps)
		h.menu.starting(h.deps.text)
		helpers.assert_eq(#h.tray.setMenu_value, 1)
		helpers.assert_eq(h.tray.setMenu_value[1].disabled, true)
		h.tray.setMenu_value = nil
		h.menu.starting(h.deps.text)
		helpers.assert_nil(h.tray.setMenu_value)
	end)

	helpers.it("refuses a missing row action", function()
		local h = harness()
		h.deps.actions.quit = nil
		local ok, err = pcall(h.menu.show, h.deps)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "actions.quit must be a function")
	end)
end)
