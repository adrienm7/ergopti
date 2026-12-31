--- tests/unit/menu/structure/test_capability_gate.lua

--- ==============================================================================
--- MODULE: The Capability Gate on the Linux Renderer
--- DESCRIPTION:
--- Replays the shared capability gate contract through this driver's bound
--- renderer: every menu whose enable row requires a capability Linux probes is
--- greyed while the probe answers false, and left as built otherwise. On this
--- driver that is the Tap-Holds submenu and the key combinations, both on the
--- daemon's tap-hold engine, which remaps only through a grabbed capture.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu (linux): the capability gate", function()
	helpers.it("greys every menu requiring a missing capability (menu-capability-gating)", function()
		local gated = require("tests.lua.menu.capability_gate_contract").assert_every_capability_menu(helpers,
			require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n"), "linux")
		helpers.assert_eq(table.concat(gated, ","), "key_combinations_group,tap_holds_menu",
			"the tap-holds and the key combinations require the remap runtime")
	end)

	helpers.it("raises on a capability the menu does not declare", function()
		require("tests.lua.menu.capability_gate_contract").assert_undeclared_names_raise(helpers)
	end)
end)
