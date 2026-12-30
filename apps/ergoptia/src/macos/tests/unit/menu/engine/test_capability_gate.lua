--- tests/unit/menu/engine/test_capability_gate.lua

--- ==============================================================================
--- MODULE: The Capability Gate on the macOS Renderer
--- DESCRIPTION:
--- Replays the shared capability gate contract through this driver's bound
--- renderer: every menu whose enable row requires a capability macOS probes is
--- greyed but for its fix rows while the probe answers false, and left as built
--- otherwise. On this driver that is the Tap-Holds submenu and the key
--- combinations, both on Ergopti's own Karabiner runtime.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu (macOS): the capability gate", function()
	helpers.it("greys every menu requiring a missing capability but its fix rows (menu-capability-gating)", function()
		local gated = require("tests.lua.menu.capability_gate_contract").assert_every_capability_menu(helpers,
			require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n"), "hs")
		helpers.assert_eq(table.concat(gated, ","), "key_combinations_group,tap_holds_menu",
			"the tap-holds and the key combinations require the remap runtime")
	end)

	helpers.it("raises on a capability the menu does not declare", function()
		require("tests.lua.menu.capability_gate_contract").assert_undeclared_names_raise(helpers)
	end)

	helpers.it("refuses a second owner for one capability, and lets its owner register again", function()
		local Capabilities = require("menu.engine.capabilities")
		Capabilities._reset_for_test()
		Capabilities.register("remap_runtime", "owner.one", function() return true end)
		local again = pcall(Capabilities.register, "remap_runtime", "owner.one", function() return false end)
		local other = pcall(Capabilities.register, "remap_runtime", "owner.two", function() return true end)
		local answer = Capabilities.read("remap_runtime")
		Capabilities._reset_for_test()
		helpers.assert_eq(again, true, "a boot run again replaces its own probe")
		helpers.assert_eq(answer, false, "the replacing probe answers")
		helpers.assert_eq(other, false, "two owners cannot answer for one engine")
	end)

	helpers.it("reports a probe that raised or answered a non-boolean, and greys nothing for it", function()
		local Capabilities = require("menu.engine.capabilities")
		Capabilities._reset_for_test()
		Capabilities.register("remap_runtime", "owner.one", function() return "no" end)
		local value, err = Capabilities.read("remap_runtime")
		Capabilities._reset_for_test()
		helpers.assert_nil(value)
		helpers.assert_true(type(err) == "string" and err:find("string", 1, true) ~= nil, tostring(err))
	end)
end)
