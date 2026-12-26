--- tests/unit/hotstrings/engine/injector/test_injector_a_fields.lua

--- ==============================================================================
--- MODULE: Admissions Of A Multi-Field Output
--- DESCRIPTION:
--- Only the first field belongs to the destination the trigger was typed in;
--- every field's plan is admitted before the erase, and the one being typed is
--- the one checked at each key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")

local PLAN = "layout plan is no longer current"

--- Types two fields over one erased character.
local function fields(injector, publication)
	return injector.inject_fields(1, { "a", "b" }, false, publication)
end

helpers.describe("injector: fields reached through Tab", function()
	helpers.it("does not hold the second field to the first one's destination", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on["15:1"] = function() w.field.current, w.field.cached = false, false end
			helpers.assert_eq(fields(injector, publication).ok, true)
			helpers.assert_eq(w.events, { "14:1", "14:0", "30:1", "30:0", "15:1", "15:0", "48:1", "48:0" })
		end)
	end)

	helpers.it("erases nothing once the first field's plan retired after the preflight", function()
		World.with(nil, function(w, injector)
			injector.set_output_observer(function() end, function()
				w.on.plan_current = function(receipt, cached)
					if receipt.text == "a" and cached then return false end
				end
			end)
			helpers.assert_eq(fields(injector).error, PLAN)
			helpers.assert_eq(w.events, {})
		end)
	end)

	helpers.it("erases nothing when the second field's plan is already stale", function()
		World.with(nil, function(w, injector)
			w.on.plan_current = function(receipt, cached)
				if receipt.text == "b" and not cached then return false end
			end
			local result = fields(injector)
			helpers.assert_eq(result.error, PLAN)
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_eq(w.events, {})
		end)
	end)

	helpers.it("erases nothing when checking the second field retired the first", function()
		World.with(nil, function(w, injector)
			local retired = false
			w.on.plan_current = function(receipt, cached)
				if receipt.text == "b" then retired = true end
				if retired and receipt.text == "a" and cached then return false end
			end
			local result = fields(injector)
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_eq(w.events, {})
		end)
	end)
end)

helpers.describe("injector: a later field that went stale", function()
	helpers.it("sends no Tab towards a field whose plan retired meanwhile", function()
		World.with(nil, function(w, injector)
			w.on["30:0"] = function()
				w.on.plan_current = function(receipt, cached)
					if receipt.text == "b" and not cached then return false end
				end
			end
			helpers.assert_eq(fields(injector).error, PLAN)
			helpers.assert_eq(w.events, { "14:1", "14:0", "30:1", "30:0" })
		end)
	end)

	helpers.it("sends no Tab once the second field's plan retired right after its admission", function()
		World.with(nil, function(w, injector)
			local armed, asked = false, 0
			w.on["30:0"] = function() armed = true end
			w.on.plan_current = function(receipt, cached)
				if armed and receipt.text == "b" and cached then
					asked = asked + 1
					if asked > 1 then return false end
				end
			end
			helpers.assert_eq(fields(injector).error, PLAN)
			helpers.assert_eq(w.events, { "14:1", "14:0", "30:1", "30:0" })
		end)
	end)

	helpers.it("withholds private values from a preflight refusal", function()
		World.with(nil, function(w, injector)
			w.on.plan_current = function() return false end
			local result = injector.inject_fields(1, { "a", "b" }, true)
			helpers.assert_eq(result.error, "private replacement failed")
		end)
	end)

	helpers.it("refuses a key that is no field index without raising", function()
		World.with(nil, function(w, injector)
			local asked, result = pcall(injector.inject_fields, 0, { "a", name = "b" })
			helpers.assert_eq(asked, true)
			helpers.assert_eq(result.error, "invalid field values")
			helpers.assert_eq(w.events, {})
		end)
	end)
end)
