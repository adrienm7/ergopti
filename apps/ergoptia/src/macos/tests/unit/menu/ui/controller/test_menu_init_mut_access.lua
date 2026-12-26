--- tests/unit/menu/ui/controller/test_menu_init_mut_access.lua

--- ==============================================================================
--- MODULE: Menu Controller Permission Tooltip Tests
--- DESCRIPTION:
--- What the menu-bar item says while the event taps wait for the permission, and
--- that it redraws once the permission is granted.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

local GATE = "keyboard.adapters.event_tap_gate"
local ACTIVE = "/shared/tray/data/ergopti_tray.png"

--- Boots the menu with a closed permission gate the test can open.
--- @param arrange function|nil fn(w) Run before the boot.
--- @param body function fn(w, gate)
local function with_closed_gate(arrange, body)
	World.run(function(w)
		local gate = { open = false, listeners = {} }
		gate.is_open = function() return gate.open end
		gate.on_change = function(name, callback) gate.listeners[name] = callback end
		w.mods[GATE] = gate
		package.loaded[GATE] = gate
		if arrange then arrange(w) end
		w.start()
		body(w, gate)
	end)
end

helpers.describe("menu controller while the permission is missing", function()
	helpers.it("names the permission until it is granted, then redraws by itself", function()
		with_closed_gate(nil, function(w, gate)
			helpers.assert_contains(w.last("menubar.setTooltip")[1], "startup.permission_missing")
			gate.open = true
			gate.listeners.menu(true)
			helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:accessibility.tray_tip")
		end)
	end)

	helpers.it("still says the logo file is missing", function()
		with_closed_gate(function(w) w.logo_files[ACTIVE] = false end, function(w)
			helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:accessibility.tray_tip_icon_missing")
		end)
	end)
end)
