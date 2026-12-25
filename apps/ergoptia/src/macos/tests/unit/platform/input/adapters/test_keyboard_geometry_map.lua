--- tests/unit/platform/input/adapters/test_keyboard_geometry_map.lua

--- ==============================================================================
--- MODULE: Keyboard Geometry Map Admission
--- DESCRIPTION:
--- Which native maps the adapter admits, at the edges of the model domain, and
--- what its lookup answers for every row of a map of any size.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

local LAST_MODEL = 32767
local FORMS = { "ansi", "iso", "jis", "unknown" }

--- Initializes the adapter on a decoded map, without a JSON text in between.
--- @param decoded any What the codec answers.
--- @param detail string|nil The codec's refusal.
--- @param callback function Receives the adapter, its availability and the logger.
local function with_map(decoded, detail, callback)
	World.with_adapter("platform.input.keyboard_geometry", {
		hs = { eventtap = { event = { properties = { keyboardEventKeyboardType = 10 } } } },
		modules = { ["core.fs.adapters.json_codec"] = { decode = function() return decoded, detail end } },
	}, function(Geometry, logger)
		callback(Geometry, Geometry.initialize(), logger)
	end)
end

--- Builds a map from the last model of each row; the forms follow each other.
local function map_of(ends)
	local ranges, first = {}, 0
	for index, last in ipairs(ends) do
		ranges[index] = { first = first, last = last, form = FORMS[(index - 1) % #FORMS + 1] }
		first = last + 1
	end
	return { version = 1, maximum = LAST_MODEL, ranges = ranges }
end

helpers.describe("keyboard geometry: the maps it admits", function()
	helpers.it("answers one form for a map of a single row, up to its last model", function()
		with_map(map_of({ LAST_MODEL }), nil, function(Geometry, available, logger)
			helpers.assert_eq(available, true)
			for _, model in ipairs({ 0, 1, 40, LAST_MODEL }) do helpers.assert_eq(Geometry.form(model), "ansi") end
			helpers.assert_nil(Geometry.form(LAST_MODEL + 1))
			helpers.assert_nil(Geometry.form(-1))
			helpers.assert_eq(logger.count("warn"), 0)
		end)
	end)

	helpers.it("finds both ends of every row, whatever the number of rows", function()
		for rows = 2, 9 do
			local ends = {}
			for index = 1, rows - 1 do ends[index] = index * 3 end
			ends[rows] = LAST_MODEL
			with_map(map_of(ends), nil, function(Geometry, available)
				helpers.assert_eq(available, true)
				for index, row in ipairs(map_of(ends).ranges) do
					helpers.assert_eq(Geometry.form(row.first), row.form, rows .. " rows, start of row " .. index)
					helpers.assert_eq(Geometry.form(row.last), row.form, rows .. " rows, end of row " .. index)
				end
			end)
		end
	end)

	helpers.it("admits a map with one row per model", function()
		local ends = {}
		for model = 0, LAST_MODEL do ends[model + 1] = model end
		with_map(map_of(ends), nil, function(Geometry, available)
			helpers.assert_eq(available, true)
			helpers.assert_eq(Geometry.form(LAST_MODEL), FORMS[LAST_MODEL % #FORMS + 1])
		end)
	end)
end)

helpers.describe("keyboard geometry: the maps it refuses", function()
	--- Refuses a decoded value and stays without any form.
	local function refuses(decoded, detail, promise)
		with_map(decoded, detail, function(Geometry, available, logger)
			helpers.assert_eq(available, false, promise)
			helpers.assert_nil(Geometry.form(0), promise)
			helpers.assert_eq(logger.count("warn"), 1, "the missing map is reported: " .. promise)
		end)
	end

	helpers.it("refuses a value that is no table, or a text the codec refused", function()
		refuses(nil, "no text", "no text")
		refuses("ansi", nil, "a string")
		refuses(map_of({ LAST_MODEL }), "trailing text", "a text decoded with a refusal")
	end)

	for _, case in ipairs({
		{ "rows that are no table", function(map) map.ranges = "all" end },
		{ "a row that is no table", function(map) map.ranges[2] = 7 end },
		{ "a named row", function(map) map.ranges.extra = map.ranges[1] end },
		{ "a row between two indices", function(map) map.ranges[1.5] = map.ranges[1] end },
		{ "a row before the first", function(map) map.ranges[0] = map.ranges[1] end },
		{ "a first model that is no number", function(map) map.ranges[1].first = "0" end },
		{ "a last model that is no number", function(map) map.ranges[2].last = "32767" end },
		{ "a missing form", function(map) map.ranges[2].form = nil end },
		{ "an unknown map field", function(map) map.source = "carbon" end },
		{ "a map that stops before the last model", function(map) map.ranges[2].last = LAST_MODEL - 1 end },
		{ "a map past the last model", function(map) map.ranges[2].last = LAST_MODEL + 1 end },
		{ "a row after the last model", function(map)
			map.ranges[3] = { first = LAST_MODEL + 1, last = LAST_MODEL + 1, form = "jis" }
		end },
	}) do
		helpers.it("refuses " .. case[1], function()
			local map = map_of({ 10, LAST_MODEL })
			case[2](map)
			refuses(map, nil, case[1])
		end)
	end
end)

helpers.describe("keyboard geometry: one physical key", function()
	helpers.it("keeps the code of a key without an ISO entry on every keyboard", function()
		with_map(map_of({ 0, 1, 2, LAST_MODEL }), nil, function(Geometry)
			for model = 0, 3 do helpers.assert_eq(Geometry.physical_code({ hs = 12 }, model), 12) end
			helpers.assert_eq(Geometry.physical_code({ hs = 50, macos_iso = { hs = 10 } }, 0), 50)
			helpers.assert_eq(Geometry.physical_code({ hs = 50, macos_iso = { hs = 10 } }, 1), 10)
			helpers.assert_nil(Geometry.physical_code({ hs = 50, macos_iso = { hs = 10 } }, 2))
		end)
	end)

	helpers.it("reads the first and the last model from an event", function()
		with_map(nil, "no text", function(Geometry)
			for _, model in ipairs({ 0, LAST_MODEL }) do
				local event = { getProperty = function(_, property) return property == 10 and model or nil end }
				helpers.assert_eq(Geometry.event_type(event), model)
			end
		end)
	end)
end)
