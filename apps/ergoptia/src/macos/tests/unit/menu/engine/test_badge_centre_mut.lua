--- tests/unit/menu/engine/test_badge_centre_mut.lua

--- ==============================================================================
--- MODULE: Badge Centring Exact Values
--- DESCRIPTION:
--- States the exact places, boundaries, signatures and stored lists of the
--- header pill's arithmetic. The expected signatures were computed outside Lua
--- from the documented identity (fields joined by line breaks, its length and
--- the digests of its four quarters), so they are not the module's own answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Centre = require("menu.engine.badge_centre")

local NAN = 0 / 0

--- Asserts a (value, error) pair.
--- @param expected any
--- @param expected_error string|nil
--- @param message string
--- @param ... any The pair the module returned.
local function assert_pair(expected, expected_error, message, ...)
	helpers.assert_eq(select("#", ...), 2, message .. ": two results")
	local value, why = ...
	helpers.assert_eq(value, expected, message .. ": value")
	helpers.assert_eq(why, expected_error, message .. ": error")
end





-- ================================
-- ================================
-- ======= 1/ Pill Geometry =======
-- ================================
-- ================================

helpers.describe("badge centre: exact places", function()
	helpers.it("publishes the version and the shared limits", function()
		helpers.assert_eq({ Centre.VERSION, Centre.MAX_ENTRIES, Centre.SAME_WIDTH_POINTS, Centre.CENTRED_POINTS },
			{ 1, 24, 0.5, 1 })
	end)

	helpers.it("places the pill, or names why it cannot", function()
		assert_pair(98, nil, "centred", Centre.pill_x(300, 22, 60, 250))
		assert_pair(0, nil, "zero is a valid measure", Centre.pill_x(0, 0, 0, 0))
		assert_pair(0, nil, "a pill as wide as its image", Centre.pill_x(100, 0, 100, 100))
		assert_pair(nil, "pill_wider_than_image", "a pill wider than its image", Centre.pill_x(300, 22, 60.5, 60))
		assert_pair(0, "clamped", "left of the image", Centre.pill_x(100, 22, 60, 250))
		assert_pair(40, "clamped", "right of the image", Centre.pill_x(300, 22, 60, 100))
		assert_pair(0, "clamped", "half a point short", Centre.pill_x(103, 22, 60, 250))
	end)

	helpers.it("sizes the image up to the right edge of the centered pill", function()
		-- 459 / 2 - 22 + 74 / 2 = 244.5 (issue 122)
		helpers.assert_eq(Centre.image_reaching(459, 22, 74), 245)
		helpers.assert_eq(Centre.image_reaching(260, 22, 74), 145)
		for _, bad in ipairs({ -1, 0, NAN, "300", 4000.5 }) do
			helpers.assert_eq(Centre.image_reaching(bad, 22, 74), 0, tostring(bad))
		end
	end)

	helpers.it("forgives a rounding error of a billionth of a point, no more", function()
		assert_pair(0, nil, "at the tolerance", Centre.pill_x(0, 1e-9, 0, 10))
		assert_pair(0, "clamped", "past the tolerance", Centre.pill_x(0, 2e-9, 0, 10))
	end)

	helpers.it("refuses each input that is no measure", function()
		for index = 1, 4 do
			for name, bad in pairs({ text = "300", negative = -1, nan = NAN }) do
				local values = { 300, 22, 60, 250 }
				values[index] = bad
				assert_pair(nil, "invalid_geometry", name .. " input " .. index,
					Centre.pill_x(values[1], values[2], values[3], values[4]))
			end
		end
		assert_pair(nil, "invalid_geometry", "a missing image width", Centre.pill_x(300, 22, 60, nil))
	end)

	helpers.it("answers no offset when any input is no number", function()
		helpers.assert_eq(Centre.offset(300, 22, 90, 60), -8)
		helpers.assert_eq(Centre.offset(300, 22, 110, 60), 12)
		for index = 1, 4 do
			for name, bad in pairs({ text = "300", nan = NAN }) do
				local values = { 300, 22, 90, 60 }
				values[index] = bad
				local offset = Centre.offset(values[1], values[2], values[3], values[4])
				helpers.assert_nil(offset, name .. " input " .. index)
			end
		end
	end)

	helpers.it("accepts a width above zero up to the widest menu", function()
		helpers.assert_eq(Centre.plausible_width(0.5), true)
		helpers.assert_eq(Centre.plausible_width(4000), true)
		helpers.assert_eq(Centre.plausible_width(4000.5), false)
		helpers.assert_eq(Centre.plausible_width(0), false)
		helpers.assert_eq(Centre.plausible_width(NAN), false)
		helpers.assert_eq(Centre.plausible_width("300"), false)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Content Signature =======
-- ====================================
-- ====================================

helpers.describe("badge centre: exact signatures", function()
	helpers.it("signs a content with a reading font, an icon and a check mark", function()
		assert_pair("42-61b23f49-c0b2cea5-289abbd7-8f8d5a2a", nil, "rich content", Centre.signature({
			os = "26.1", font = { name = "Avenir", size = 15 }, submenu = true, caption = "Ergopti \226\143\184",
			rows = { { title = "Layouts", icon = 16 }, { title = "Pause", checked = true }, { title = "-" } },
		}))
	end)

	helpers.it("signs a flat content in the system font", function()
		assert_pair("1f-2c8b9eae-30ba47ab-2761d4a4-9c8a4539", nil, "one row", Centre.signature({
			os = "15.7", submenu = false, caption = "Pill", rows = { { title = "Quit", checked = false } },
		}))
		assert_pair("18-c2ea2e9b-d5f9d11a-b7344119-0e14792f", nil, "no row", Centre.signature({
			os = "15.7", caption = "Pill", rows = {},
		}))
	end)

	helpers.it("refuses a content with any missing or mistyped part", function()
		local function refused(name, os, caption, rows)
			assert_pair(nil, "incomplete_signature", name,
				Centre.signature({ os = os, caption = caption, rows = rows }))
		end
		assert_pair(nil, "incomplete_signature", "no content", Centre.signature(nil))
		assert_pair(nil, "incomplete_signature", "a text content", Centre.signature("26.1"))
		refused("no version", nil, "Pill", {})
		refused("an empty version", "", "Pill", {})
		refused("a number version", 26, "Pill", {})
		refused("no caption", "26.1", nil, {})
		refused("a number caption", "26.1", 12, {})
		refused("no rows", "26.1", "Pill", nil)
		refused("text rows", "26.1", "Pill", "rows")
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Width Record =======
-- ===============================
-- ===============================

helpers.describe("badge centre: exact records", function()
	helpers.it("numbers each recorded width from one", function()
		local record = Centre.new_record()
		helpers.assert_eq(record, { entries = {}, seq = 0 })
		helpers.assert_eq(Centre.store(record, "a", 300, true), true)
		helpers.assert_eq(Centre.store(record, "b", 310, false), true)
		helpers.assert_eq(Centre.store(record, "c", 320, "yes"), true)
		helpers.assert_eq(record, { seq = 3, entries = {
			a = { menu_w = 300, confirmed = true, seq = 1 },
			b = { menu_w = 310, confirmed = false, seq = 2 },
			c = { menu_w = 320, confirmed = false, seq = 3 },
		} })
		helpers.assert_eq(Centre.lookup(record, "a"), { menu_w = 300, confirmed = true })
		helpers.assert_eq(Centre.lookup(record, "b"), { menu_w = 310, confirmed = false })
	end)

	helpers.it("records under any named signature and no other key", function()
		local record = Centre.new_record()
		helpers.assert_eq(Centre.store(record, "", 300, true), false)
		helpers.assert_eq(Centre.store(record, 7, 300, true), false)
		helpers.assert_eq(Centre.store(record, nil, 300, true), false)
		helpers.assert_eq(Centre.store(record, "a", 0, true), false)
		helpers.assert_eq(record, { entries = {}, seq = 0 }, "a refused width leaves no trace")
		helpers.assert_eq(Centre.store(record, "mutant", 300, true), true)
	end)

	helpers.it("keeps twenty-four contents and renews one recorded again", function()
		local record = Centre.new_record()
		for index = 1, 24 do Centre.store(record, "c" .. index, 200 + index, false) end
		helpers.assert_eq(Centre.lookup(record, "c1"), { menu_w = 201, confirmed = false }, "the bound itself is kept")
		Centre.store(record, "c1", 201, true)
		Centre.store(record, "c25", 225, false)
		helpers.assert_eq(Centre.lookup(record, "c1"), { menu_w = 201, confirmed = true }, "renewed, so kept")
		helpers.assert_nil(Centre.lookup(record, "c2"), "now the oldest, so dropped")
		helpers.assert_eq(Centre.lookup(record, "c3"), { menu_w = 203, confirmed = false })
	end)

	helpers.it("confirms at the tolerance and not past it", function()
		helpers.assert_eq(Centre.confirms({ menu_w = 300 }, 300, 300.5), true)
		helpers.assert_eq(Centre.confirms({ menu_w = 300 }, 300, 299.5), true)
		helpers.assert_eq(Centre.confirms({ menu_w = 300 }, 300, 300.75), false)
		helpers.assert_eq(Centre.confirms({ menu_w = 1e-9 }, 0, 0), true, "a billionth of a point is the same width")
		helpers.assert_eq(Centre.confirms({ menu_w = 300.25 }, 300, 300), false, "placed from another width")
		helpers.assert_eq(Centre.confirms({ menu_w = 300 }, nil, 300), false, "placed from the estimate")
		helpers.assert_eq(Centre.confirms(nil, 300, 300), false, "never measured before")
	end)

	helpers.it("stores the widths from the oldest to the newest", function()
		-- Table order depends on the keys, so many shapes of record are tried.
		for size = 1, 24 do
			local record, expected = Centre.new_record(), {}
			for index = 1, size do
				local signature = string.format("%x-%d", index * 7919 % 251, size)
				Centre.store(record, signature, 200 + index, index % 2 == 0)
				expected[index] = { sig = signature, menu_w = 200 + index, confirmed = index % 2 == 0, seq = index }
			end
			local calls = {}
			local text = Centre.encode(record, function(value)
				calls[#calls + 1] = value
				return "stored text"
			end)
			helpers.assert_eq(text, "stored text")
			helpers.assert_eq(calls, { { v = 1, entries = expected } }, size .. " content(s)")
		end
	end)
end)

helpers.describe("badge centre: exact records", function()
	helpers.it("reads each stored width back, renumbered in stored order", function()
		local asked = {}
		local record, why = Centre.decode("stored text", function(text)
			asked[#asked + 1] = text
			return { v = 1, entries = {
				{ sig = "b", menu_w = 310, confirmed = true, seq = 8 },
				{ sig = "a", menu_w = 300, confirmed = "yes", seq = 9 },
			} }
		end)
		helpers.assert_eq(asked, { "stored text" })
		helpers.assert_nil(why)
		helpers.assert_eq(record, { seq = 2, entries = {
			b = { menu_w = 310, confirmed = true, seq = 1 },
			a = { menu_w = 300, confirmed = false, seq = 2 },
		} })
	end)

	helpers.it("reads nothing stored as an empty record and refuses what is no text", function()
		local function untouched() error("nothing may be decoded", 0) end
		assert_pair({ entries = {}, seq = 0 }, nil, "nothing stored", Centre.decode(nil, untouched))
		assert_pair(nil, "not_text", "a stored number", Centre.decode(12, untouched))
	end)

	helpers.it("refuses a stored value with one malformed part", function()
		local function refused(reason, name, value)
			assert_pair(nil, reason, name, Centre.decode("stored text", function() return value end))
		end
		local good = { sig = "a", menu_w = 300, confirmed = true }
		refused("unknown_format", "a text", "1")
		refused("unknown_format", "no value", nil)
		refused("unknown_format", "another version", { v = 2, entries = { good } })
		refused("unknown_format", "no entries", { v = 1 })
		refused("malformed_entry", "a number entry", { v = 1, entries = { good, 5 } })
		refused("malformed_entry", "a number signature", { v = 1, entries = { good, { sig = 3, menu_w = 200 } } })
		refused("malformed_entry", "no width", { v = 1, entries = { good, { sig = "b" } } })
	end)
end)
