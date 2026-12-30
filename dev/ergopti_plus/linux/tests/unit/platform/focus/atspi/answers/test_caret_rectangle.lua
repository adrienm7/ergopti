--- tests/unit/platform/focus/atspi/answers/test_caret_rectangle.lua

--- ==============================================================================
--- MODULE: Caret Rectangle Tests
--- DESCRIPTION:
--- The caret is placed from the boxes of its neighbour characters on the
--- screen, never from text, and a published one is given back only for the field
--- it was read in.
--- ==============================================================================

local helpers = require("tests.helpers")
local Caret = require("platform.focus.atspi_caret")
local Library = require("tests.support.platform.atspi_answers_library")

-- Boxes of the characters at offsets 0, 4 and 5: { x, y, width, height }.
local BOXES = { [0] = { 5, 20, 9, 16 }, [4] = { 100, 20, 9, 16 }, [5] = { 110, 21, 8, 15 } }

--- The boxes after and before a caret, then how many were asked for.
--- @param caret number
--- @param prepare function|nil Receives the stand-in before the read.
local function boxes(caret, prepare)
	local answers
	Library.with_field({ text = { content = "abcdefghij", caret = caret, boxes = BOXES } }, function(reader, field, native)
		if prepare then prepare(native) end
		local after, before = reader.caret_boxes(field)
		helpers.assert_nil(native.calls.atspi_text_get_text, "geometry only, never text")
		answers = { after, before, native.calls.atspi_text_get_character_extents or 0 }
	end)
	return answers
end

helpers.describe("native boxes at the caret", function()
	local AFTER, BEFORE = { x = 110, y = 21, w = 8, h = 15 }, { x = 100, y = 20, w = 9, h = 16 }

	helpers.it("are those of the characters after and before it, on the screen", function()
		helpers.assert_eq(boxes(5), { AFTER, BEFORE, 2 })
		helpers.assert_eq(boxes(0), { { x = 5, y = 20, w = 9, h = 16 }, nil, 1 }, "nothing stands before the start")
		helpers.assert_eq(boxes(1), { nil, { x = 5, y = 20, w = 9, h = 16 }, 2 }, "no box after")
	end)

	helpers.it("are missing one by one when a character has none", function()
		local function failing(fault) return function(native) native.faults.atspi_text_get_character_extents = fault end end
		helpers.assert_eq(boxes(5, failing({ nth = 1 })), { nil, BEFORE, 2 })
		helpers.assert_eq(boxes(5, failing({ nth = 1, keep = true })), { nil, BEFORE, 2 })
		helpers.assert_eq(boxes(5, failing({ nth = 2, silent = true })), { AFTER, nil, 2 })
	end)

	helpers.it("are not asked for without a caret", function()
		local function failing(fault) return function(native) native.faults.atspi_text_get_caret_offset = fault end end
		helpers.assert_eq(boxes(-1), { nil, nil, 0 })
		helpers.assert_eq(boxes(5, failing({ keep = true })), { nil, nil, 0 })
		helpers.assert_eq(boxes(5, failing({ silent = true })), { nil, nil, 0 })
		helpers.assert_eq(boxes(5, failing({ value = -1, silent = true })), { nil, nil, 0 })
		helpers.assert_eq(boxes(5, function(native)
			native.before.atspi_text_get_caret_offset = function() error("wrong argument type") end
		end), { nil, nil, 0 })
		Library.with_field({}, function(reader, field) helpers.assert_nil((reader.caret_boxes(field)), "no text interface") end)
	end)
end)

helpers.describe("caret rectangle of the retained field", function()
	helpers.it("is the edge the caret stands at", function()
		Library.with_field({ text = { content = "abcdefghij", caret = 5, boxes = BOXES } }, function(reader, field, _, window)
			helpers.assert_eq(Caret.native_rect({ backend = reader, focus = field, window = window }), { x = 110, y = 21, w = 0, h = 15 })
			field.text.caret = 1
			helpers.assert_eq(Caret.native_rect({ backend = reader, focus = field }), { x = 14, y = 20, w = 0, h = 16 })
			field.text.caret = 9
			helpers.assert_nil(Caret.native_rect({ backend = reader, focus = field }), "no box at all")
		end)
	end)

	helpers.it("is nothing without a field or a reader of boxes", function()
		local reader = { caret_boxes = function() return { x = 1, y = 2, w = 3, h = 4 } end }
		helpers.assert_eq(Caret.native_rect({ backend = reader, focus = "field" }), { x = 1, y = 2, w = 0, h = 4 })
		helpers.assert_nil(Caret.native_rect(nil))
		for _, handles in ipairs({ {}, { backend = reader }, { focus = "field" }, { focus = "field", backend = "reader" },
			{ focus = "field", backend = {} }, { focus = "field", backend = { caret_boxes = 1 } } }) do
			helpers.assert_nil(Caret.native_rect(handles), helpers.inspect(handles))
		end
	end)
end)

helpers.describe("published caret rectangle", function()
	local FIELD = { native_bus_name = ":1.7", native_object_path = "/field" }

	helpers.it("is given back as a copy, for the field it was read in alone", function()
		local caret = { x = 1, y = 2, w = 0, h = 17, bus = ":1.7", path = "/field" }
		Caret.publish(caret)
		caret.x = 99
		local called, detail = pcall(function()
			helpers.assert_eq(Caret.cached(FIELD), { x = 1, y = 2, w = 0, h = 17 })
			Caret.cached(FIELD).x = 50
			helpers.assert_eq(Caret.cached(FIELD).x, 1)
			helpers.assert_nil(Caret.cached(nil))
			helpers.assert_nil(Caret.cached({ native_bus_name = ":1.8", native_object_path = "/field" }))
			helpers.assert_nil(Caret.cached({ native_bus_name = ":1.7", native_object_path = "/other" }))
		end)
		Caret.publish(nil)
		assert(called, detail)
		helpers.assert_nil(Caret.cached(FIELD), "cleared")
		helpers.assert_nil(Caret.cached({}), "cleared, for a field without an identity too")
	end)
end)
