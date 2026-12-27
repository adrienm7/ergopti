--- tests/unit/gestures/engine/navigation/test_geometry_positions.lua

--- ==============================================================================
--- MODULE: Gesture Geometry Positions
--- DESCRIPTION:
--- What the engine reads from the contacts of one frame: whether every position
--- is usable, the centroid, the pairing order, the third-contact verdict and the
--- line logged for each contact, with missing and malformed data.
--- ==============================================================================

local helpers = require("tests.helpers")
local Geometry = require("gestures.engine.geometry")
local eq = helpers.assert_eq

local function touch(x, y, major)
	return { absoluteVector = { position = { x = x, y = y } }, majorAxis = major }
end

-- Every way a contact can carry no position table at all.
local NO_POSITION = { "touch", false, {}, { absoluteVector = "v" }, { absoluteVector = {} },
	{ absoluteVector = { position = "p" } } }

helpers.describe("gesture geometry: usable positions", function()
	helpers.it("accepts finite positions and an empty frame", function()
		eq(Geometry.validPositions({ touch(1, 2), touch(-3, 0) }), true)
		eq(Geometry.validPositions({}), true)
	end)

	helpers.it("refuses a frame where any contact has no position", function()
		for _, broken in ipairs(NO_POSITION) do
			eq(Geometry.validPositions({ touch(1, 2), broken }), false)
		end
	end)

	helpers.it("refuses a coordinate that is missing, textual or not finite", function()
		for _, bad in ipairs({ "1", 0 / 0, math.huge, -math.huge, false }) do
			eq(Geometry.validPositions({ touch(bad, 2) }), false, "x " .. tostring(bad))
			eq(Geometry.validPositions({ touch(2, bad) }), false, "y " .. tostring(bad))
		end
		eq(Geometry.validPositions({ touch(nil, 2) }), false)
		eq(Geometry.validPositions({ touch(2, nil) }), false)
	end)
end)

helpers.describe("gesture geometry: centroid", function()
	helpers.it("averages every contact, a single one being its own center", function()
		eq(Geometry.avgPos({ touch(4, 6) }), { x = 4, y = 6 })
		eq(Geometry.avgPos({ touch(1, 2), touch(3, 10) }), { x = 2, y = 6 })
	end)

	helpers.it("is the origin for no contact list", function()
		eq(Geometry.avgPos({}), { x = 0, y = 0 })
		eq(Geometry.avgPos(nil), { x = 0, y = 0 })
		eq(Geometry.avgPos("ab"), { x = 0, y = 0 })
	end)

	helpers.it("counts a missing coordinate or position as zero on every contact", function()
		eq(Geometry.avgPos({ touch(nil, 4), touch("6", nil) }), { x = 3, y = 2 })
		for _, broken in ipairs(NO_POSITION) do
			eq(Geometry.avgPos({ touch(8, 4), broken }), { x = 4, y = 2 })
		end
	end)
end)

helpers.describe("gesture geometry: pairing across the swipe axis", function()
	local frame = { touch(30, 1), touch(10, 3), touch(20, 2) }

	helpers.it("ranks a horizontal swipe by y and a vertical one by x", function()
		eq(Geometry.contactsAcross(frame, "horiz"),
			{ { x = 30, y = 1 }, { x = 20, y = 2 }, { x = 10, y = 3 } })
		eq(Geometry.contactsAcross(frame, "vert"),
			{ { x = 10, y = 3 }, { x = 20, y = 2 }, { x = 30, y = 1 } })
	end)

	helpers.it("drops a contact without a position and zeroes a missing coordinate", function()
		local frame_with_gaps = { touch(nil, 5), touch("3", nil) }
		for _, broken in ipairs(NO_POSITION) do frame_with_gaps[#frame_with_gaps + 1] = broken end
		eq(Geometry.contactsAcross(frame_with_gaps, "horiz"), { { x = 3, y = 0 }, { x = 0, y = 5 } })
	end)
end)

helpers.describe("gesture geometry: third contact verdict", function()
	helpers.it("passes each contact's position and major axis to the shared rule", function()
		local reason, detail = Geometry.joinRefusal({ touch(0, 0, 8), touch(10, 0, 8), touch("20", 0, "20") })
		eq(reason, "oversized")
		helpers.assert_true(detail:find("contact 3 major axis 20.00", 1, true) ~= nil, detail)
		reason, detail = Geometry.joinRefusal({ touch(0, 0), touch(1, 0), touch(1, 90) })
		eq(reason, "far")
		helpers.assert_true(detail:find("90.0 mm", 1, true) ~= nil, detail)
		eq(Geometry.joinRefusal({ touch(0, 0), touch(10, 0), touch(20, 0) }), nil)
	end)

	helpers.it("reads a missing coordinate as zero millimeters", function()
		local _, detail = Geometry.joinRefusal({ touch(nil, 0), touch(35.5, 0), touch(36, 0) })
		eq(detail, "contact 1 is 35.5 mm from the nearest (max 35)")
		_, detail = Geometry.joinRefusal({ touch(0, nil), touch(0, 35.5), touch(0, 36) })
		eq(detail, "contact 1 is 35.5 mm from the nearest (max 35)")
	end)

	helpers.it("does not judge a frame it cannot read whole", function()
		eq(Geometry.joinRefusal(nil), nil)
		eq(Geometry.joinRefusal("abc"), nil)
		for _, broken in ipairs(NO_POSITION) do
			eq(Geometry.joinRefusal({ touch(0, 0), touch(1, 0), touch(1, 90), broken }), nil)
		end
	end)
end)

helpers.describe("gesture geometry: contact description", function()
	helpers.it("lists the readable contacts from left to right", function()
		local frame = { touch(5, nil, "2"), touch(nil, 7) }
		for _, broken in ipairs(NO_POSITION) do frame[#frame + 1] = broken end
		eq(Geometry.describeContacts(frame), "(0.0, 7.0 major ?) (5.0, 0.0 major 2.00)")
	end)

	helpers.it("describes fingers stacked at one horizontal position", function()
		local line = Geometry.describeContacts({ touch(10, 1), touch(10, 2), touch(10, 3), touch(10, 4) })
		for y = 1, 4 do
			helpers.assert_true(line:find("(10.0, " .. y .. ".0 major ?)", 1, true) ~= nil, line)
		end
	end)

	helpers.it("says none when no contact can be described", function()
		eq(Geometry.describeContacts("abc"), "none")
		eq(Geometry.describeContacts({ "touch", {} }), "none")
	end)
end)
