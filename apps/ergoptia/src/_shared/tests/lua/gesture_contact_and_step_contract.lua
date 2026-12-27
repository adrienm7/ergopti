--- _shared/tests/lua/gesture_contact_and_step_contract.lua

--- ==============================================================================
--- MODULE: Gesture Contact, Step and Sensitivity Contract
--- DESCRIPTION:
--- Boundaries of the third-contact admission, the incremental step rule and the
--- sensitivity range, run by the macOS lane.
--- ==============================================================================

local ContactJoin = require("gestures.engine.contact_join")
local Incremental = require("gestures.engine.incremental")
local Sensitivity = require("gestures.engine.sensitivity")

--- Asserts that a call raises and that its message names the fault.
local function raises(helpers, fragment, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "must raise: " .. fragment)
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		"expected '" .. fragment .. "' in: " .. tostring(err))
end

local function contact(x, y, major) return { x = x, y = y, major = major } end

--- Three contacts side by side, 10 mm apart, with the given major axes.
local function hand(a, b, c)
	return { contact(0, 0, a), contact(10, 0, b), contact(20, 0, c) }
end

local function contact_cases(helpers)
	local eq = helpers.assert_eq

	helpers.describe("third contact admission limits", function()
		helpers.it("judges exactly three contacts", function()
			eq(ContactJoin.refusal(nil), nil)
			eq(ContactJoin.refusal("abc"), nil)
			eq(ContactJoin.refusal({ contact(0, 0), contact(900, 0) }), nil)
			eq(ContactJoin.refusal({ contact(0, 0), contact(900, 0), contact(1800, 0), contact(2700, 0) }), nil)
		end)

		helpers.it("raises on a position that is not a number of millimeters", function()
			raises(helpers, "contact positions must be numbers of milli", ContactJoin.refusal,
				{ { x = 1 }, contact(0, 0), contact(2, 0) })
			raises(helpers, "contact positions must be numbers of milli", ContactJoin.refusal,
				{ { y = 1 }, contact(0, 0), contact(2, 0) })
		end)

		helpers.it("admits a nearest neighbor at 35 mm and refuses it beyond, naming the measure", function()
			eq(ContactJoin.refusal({ contact(0, 0), contact(10, 0), contact(45, 0) }), nil)
			local reason, detail = ContactJoin.refusal({ contact(0, 0), contact(10, 0), contact(45.5, 0) })
			eq(reason, "far")
			eq(detail, "contact 3 is 35.5 mm from the nearest (max 35)")
			reason, detail = ContactJoin.refusal({ contact(0, 40), contact(0, 0), contact(10, 0) })
			eq(reason, "far")
			eq(detail, "contact 1 is 40.0 mm from the nearest (max 35)")
			-- The gap is Euclidean: 21 across and 28 down make 35.
			eq(ContactJoin.refusal({ contact(0, 0), contact(10, 0), contact(31, 28) }), nil)
			eq(ContactJoin.refusal({ contact(0, 0), contact(10, 0), contact(31, 29) }), "far")
		end)

		helpers.it("admits a major axis at 1.5 times the largest other and refuses beyond", function()
			eq(ContactJoin.refusal(hand(8, 8, 12)), nil)
			local reason, detail = ContactJoin.refusal(hand(6, 8, 14))
			eq(reason, "oversized")
			eq(detail, "contact 3 major axis 14.00 is 1.75 times the largest other (max 1.50)")
			eq(ContactJoin.refusal(hand(14, 6, 8)), "oversized")
			-- The ratio has no unit: small axes are judged the same way.
			eq(ContactJoin.refusal(hand(0.4, 0.4, 1)), "oversized")
		end)

		helpers.it("judges no size unless every contact reports a positive major axis", function()
			eq(ContactJoin.refusal(hand(nil, 8, 30)), nil)
			eq(ContactJoin.refusal(hand(8, "8", 30)), nil)
			eq(ContactJoin.refusal(hand(0, 8, 30)), nil)
			eq(ContactJoin.refusal(hand(-1, 8, 30)), nil)
		end)
	end)
end

local function step_cases(helpers)
	local eq = helpers.assert_eq

	helpers.describe("incremental step limits", function()
		helpers.it("publishes the shared first step and frame bound", function()
			eq(Incremental.FIRST_STEP, 1.5)
			eq(Incremental.MAX_ACTIONS_PER_FRAME, 100)
		end)

		helpers.it("counts from zero travel and fires at each threshold", function()
			eq(Incremental.steps(0, 1), 0)
			eq(Incremental.steps(1.5, 20), 1)
			eq(Incremental.steps(1.4, 20), 0)
			eq(Incremental.steps(41.5, 20), 3)
			eq(Incremental.steps(0.5, 0.25), 2, "a step under one unit counts")
		end)

		helpers.it("names each invalid input it refuses", function()
			for _, bad in ipairs({ -1, -0.5, 0 / 0, math.huge, -math.huge, "4" }) do
				raises(helpers, "incremental distance must be a finite non-negative number", Incremental.steps, bad, 5)
			end
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, -math.huge, "5" }) do
				raises(helpers, "incremental step must be a finite positive number", Incremental.steps, 5, bad)
			end
			raises(helpers, "incremental action count is not finite", Incremental.steps, 1e308, 1e-10)
		end)

		helpers.it("requires half a step back, never less than the floor", function()
			eq(Incremental.reverse_min(9, 1), 4.5)
			eq(Incremental.reverse_min(1, 3), 3)
		end)
	end)
end

local function sensitivity_cases(helpers)
	local eq = helpers.assert_eq

	helpers.describe("gesture sensitivity range", function()
		local SHIPPED = { 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 6.0,
			7.0, 8.0, 10.0, 12.0, 15.0, 20.0, 25.0, 30.0, 40.0, 50.0, 60.0 }

		helpers.it("offers the menu choices as a fresh copy", function()
			local options = Sensitivity.options()
			eq(options, SHIPPED)
			options[1], options[22] = 99, 100
			eq(Sensitivity.options(), SHIPPED)
		end)

		helpers.it("coerces a value of the range and rejects the rest", function()
			eq(Sensitivity.coerce(1), 1)
			eq(Sensitivity.coerce(60), 60)
			eq(Sensitivity.coerce("12.5"), 12.5)
			eq(Sensitivity.coerce(0.9), nil)
			eq(Sensitivity.coerce(60.1), nil)
			eq(Sensitivity.coerce("wide"), nil)
			eq(Sensitivity.coerce(nil), nil)
		end)
	end)
end

return function(helpers)
	contact_cases(helpers)
	step_cases(helpers)
	sensitivity_cases(helpers)
end
