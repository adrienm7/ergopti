--- _shared/tests/lua/gesture_direction_boundaries_contract.lua

--- ==============================================================================
--- MODULE: Gesture Direction Boundaries Contract
--- DESCRIPTION:
--- Exact sector, travel and refusal boundaries of the shared direction rule,
--- run by the macOS lane. The shared vectors state ordinary
--- swipes; these cases sit on each limit and on each rejected input.
--- ==============================================================================

local Direction = require("gestures.engine.direction")

--- Asserts that a call raises and that its message names the fault.
local function raises(helpers, fragment, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "must raise: " .. fragment)
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		"expected '" .. fragment .. "' in: " .. tostring(err))
end

-- A slope whose arc tangent is exactly the sector boundary in both runtimes.
local function slope(degrees) return math.tan(math.rad(degrees)) end

local function sector_cases(helpers)
	local eq = helpers.assert_eq

	helpers.describe("gesture direction sectors", function()
		helpers.it("keeps both sector boundaries on the straight axis", function()
			eq(Direction.decided_axis(1, slope(25), 1, 1), "horiz")
			eq(Direction.decided_axis(1, slope(65), 1, 1), "vert")
			eq(Direction.decided_axis(1, slope(25.1), 1, 1), "diag")
			eq(Direction.decided_axis(1, slope(64.9), 1, 1), "diag")
			eq(Direction.decided_axis(1, slope(24.9), 1, 1), "horiz")
			eq(Direction.decided_axis(1, slope(65.1), 1, 1), "vert")
			eq(Direction.decided_axis(-1, -slope(45), 1, 1), "diag", "the sector is read on magnitudes")
		end)

		helpers.it("counts the travel as |dx| + |dy|, reaching each minimum included", function()
			eq(Direction.decided_axis(2, 0, 2, 3), "horiz")
			eq(Direction.decided_axis(1.9, 0, 2, 3), nil)
			eq(Direction.decided_axis(-1, -2, 3, 3), "diag")
			eq(Direction.decided_axis(1.5, 1.5, 2, 3), "diag", "a diagonal reaches its own minimum")
			eq(Direction.decided_axis(1.4, 1.5, 2, 3), nil, "below it the diagonal waits")
			eq(Direction.axis(2, 0, 2, 3), "horiz")
			eq(Direction.axis(1.9, 0, 2, 3), nil)
		end)

		helpers.it("falls back to the dominant axis below the diagonal minimum, a tie horizontal", function()
			eq(Direction.axis(1.5, 1.5, 2, 4), "horiz")
			eq(Direction.axis(1.5, 1.4, 2, 4), "horiz")
			eq(Direction.axis(1.4, 1.5, 2, 4), "vert")
			eq(Direction.axis(-1.4, 1.5, 2, 4), "vert")
			eq(Direction.axis(2, 2, 2, 4), "diag")
		end)

		helpers.it("refuses a displacement or minimum that is not a usable number", function()
			for _, fn in ipairs({ Direction.axis, Direction.decided_axis }) do
				raises(helpers, "a displacement needs numeric dx and dy", fn, "1", 0, 1, 1)
				raises(helpers, "a displacement needs numeric dx and dy", fn, 0, nil, 1, 1)
				raises(helpers, "the swipe minimum must be a positive number", fn, 1, 1, 0, 1)
				raises(helpers, "the swipe minimum must be a positive number", fn, 1, 1, -1, 1)
				raises(helpers, "the swipe minimum must be a positive number", fn, 1, 1, "1", 1)
				raises(helpers, "no smaller than the swipe minimum", fn, 1, 1, 2, 1.9)
				raises(helpers, "no smaller than the swipe minimum", fn, 1, 1, 2, "3")
				-- The minimums are refused before the travel is judged, in this order.
				raises(helpers, "no smaller than the swipe minimum", fn, 0, 0, 2, 1.9)
				raises(helpers, "the swipe minimum must be a positive number", fn, 1, 1, 0, -1)
			end
			-- A minimum below one unit is positive and accepted.
			eq(Direction.axis(0.5, 0, 0.5, 0.5), "horiz")
		end)
	end)
end

local function name_cases(helpers)
	local eq = helpers.assert_eq

	helpers.describe("gesture direction names and slots", function()
		helpers.it("names each axis, a zero component reading left or up", function()
			eq(Direction.name("horiz", 1, 0), "right")
			eq(Direction.name("horiz", -1, 0), "left")
			eq(Direction.name("horiz", 0, 5), "left")
			eq(Direction.name("horiz", 0.5, 0), "right")
			eq(Direction.name("vert", 0, 0.5), "down")
			eq(Direction.name("vert", 0, -1), "up")
			eq(Direction.name("vert", 5, 0), "up")
			eq(Direction.name("diag", 1, 1), "right_down")
			eq(Direction.name("diag", -1, -1), "left_up")
			eq(Direction.name("diag", 1, -1), "right_up")
			eq(Direction.name("diag", -1, 1), "left_down")
			eq(Direction.name("circle", 1, 1), nil)
			eq(Direction.name(nil, 1, 1), nil)
		end)

		helpers.it("classifies straight to a name, nil below the minimum", function()
			eq(Direction.classify(3, 3, 2, 4), "right_down")
			eq(Direction.classify(0, -3, 2, 4), "up")
			eq(Direction.classify(0.5, 0, 2, 4), nil)
		end)

		helpers.it("falls back a diagonal to its dominant straight direction", function()
			eq(Direction.dominant(3, 2), "right")
			eq(Direction.dominant(-2, -3), "up")
			eq(Direction.dominant(2, 2), "right")
			eq(Direction.dominant(-2, 2), "left")
			eq(Direction.dominant(1, 2), "down")
			raises(helpers, "a displacement needs numeric dx and dy", Direction.dominant, nil, 1)
			raises(helpers, "a displacement needs numeric dx and dy", Direction.dominant, 1, "2")
		end)

		helpers.it("signs travel along each direction's own axis", function()
			local half = 1 / math.sqrt(2)
			local cases = {
				right = 3, left = 3, down = 4, up = 4,
				right_down = 7 * half, left_up = 7 * half, right_up = -half, left_down = -half,
			}
			for name, travel in pairs(cases) do
				helpers.assert_true(math.abs(Direction.along(name, 3, 4) - travel) < 1e-12, name)
			end
			raises(helpers, "unknown swipe direction: sideways", Direction.along, "sideways", 1, 1)
		end)

		helpers.it("builds the slot of a finger count and refuses anything else", function()
			eq(Direction.slot(3, "left_up"), "swipe_3_left_up")
			raises(helpers, "a swipe slot needs fingers and a direction", Direction.slot, "3", "up")
			raises(helpers, "a swipe slot needs fingers and a direction", Direction.slot, 3, nil)
		end)
	end)
end

local function minimum_cases(helpers)
	local eq = helpers.assert_eq

	helpers.describe("gesture swipe minimums by finger count", function()
		local registry = { swipe_minimum_mm = 2, pair_swipe_minimum_mm = 3, pair_diagonal_minimum_mm = 7 }

		helpers.it("gives a pair its own minimums and the others the diagonal factor", function()
			eq({ Direction.minimums_mm(2, registry) }, { 3, 7 })
			eq({ Direction.minimums_mm(3, registry) }, { 2, 3 })
			eq({ Direction.minimums_mm(5, registry) }, { 2, 3 })
		end)

		helpers.it("refuses a finger count or registry it cannot read", function()
			for _, fingers in ipairs({ 1, 2.5, "3" }) do
				raises(helpers, "a swipe needs two fingers or more", Direction.minimums_mm, fingers, registry)
			end
			raises(helpers, "the swipe minimums are read from the timings registry", Direction.minimums_mm, 3, "registry")
			local fine = { swipe_minimum_mm = 0.5, pair_swipe_minimum_mm = 0.5, pair_diagonal_minimum_mm = 0.5 }
			helpers.assert_eq({ Direction.minimums_mm(3, fine) }, { 0.5, 0.75 }, "under one millimeter is a minimum")
			for _, key in ipairs({ "swipe_minimum_mm", "pair_swipe_minimum_mm", "pair_diagonal_minimum_mm" }) do
				for _, bad in ipairs({ 0, "4", false }) do
					local broken = {}
					for name, value in pairs(registry) do broken[name] = value end
					broken[key] = bad
					raises(helpers, "the timings registry has no " .. key, Direction.minimums_mm, 3, broken)
				end
			end
		end)
	end)
end

return function(helpers)
	sector_cases(helpers)
	name_cases(helpers)
	minimum_cases(helpers)
end
