--- tests/unit/core/lifecycle/engine/reload/test_instance_admission_identity.lua

--- ==============================================================================
--- MODULE: Driver Instance Admission Identity
--- DESCRIPTION:
--- Pins the names a refusal is reported under, the one foreign bundle that is
--- admitted, and the description of a process nothing is known about.
---
--- FEATURES & RATIONALE:
--- 1. The decision and the description are written to the user's log: a field
---    report is read by these exact names.
--- 2. The description runs on the refusal path, where nothing may raise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Admission = require("core.lifecycle.engine.reload.instance_admission")
local Identifiers = require("core.text._generated.identifiers")

helpers.describe("instance admission: identity", function()
	helpers.it("names its three decisions", function()
		helpers.assert_eq(Admission.decide("managed", true), "admit")
		helpers.assert_eq(Admission.decide("standalone", true), "stray_runtime")
		helpers.assert_eq(Admission.decide("standalone", false), "foreign_hammerspoon")
		helpers.assert_eq(Admission.LAUNCHER_BUNDLE_ID, Identifiers.bundle_ids.launcher)
	end)

	helpers.it("admits a runtime the launcher gave its authority to, whatever its bundle", function()
		for _, packaged in ipairs({ false, "unknown" }) do
			helpers.assert_eq(Admission.decide("managed", packaged), "admit")
		end
	end)

	helpers.it("neither exits nor explains an admitted driver", function()
		helpers.assert_eq(Admission.may_exit_process("admit"), false)
		helpers.assert_eq(Admission.shows_dialog("admit"), false)
	end)

	helpers.it("describes a process nothing is known about", function()
		local unknown = Admission.describe({})
		helpers.assert_contains(unknown, "pid nil, bundle nil at nil, ")
		helpers.assert_contains(unknown, " launcher running: nil")
		helpers.assert_eq(Admission.describe(nil), unknown)
		helpers.assert_eq(Admission.describe("pid 4"), unknown)
	end)
end)

return true
