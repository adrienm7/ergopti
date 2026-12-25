--- tests/unit/platform/input/adapters/test_keycodes.lua

--- ==============================================================================
--- MODULE: Keycode Registry Shim
--- DESCRIPTION:
--- The two lookups the shim adds to the shared keycodes: the key name of a code,
--- and the character the live input source puts on a key. The map is two-way, as
--- hs.keycodes.map is: a name gives its code and a code gives its name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

--- Runs a case over the map of one input source.
--- @param names table<integer, any> Key code to key name.
--- @param callback function Receives the shim.
local function with_map(names, callback)
	local map = {}
	for code, name in pairs(names) do
		map[code] = name
		map[name] = code
	end
	World.with_adapter("platform.input.keycodes", { hs = { keycodes = { map = map } } }, callback)
end

helpers.describe("keycodes: names", function()
	helpers.it("names the key of a code from the live map", function()
		with_map({ [105] = "f13", [49] = "space", [0] = "a" }, function(Keycodes)
			helpers.assert_eq(Keycodes.to_name(105), "f13")
			helpers.assert_eq(Keycodes.to_name(49), "space")
			helpers.assert_eq(Keycodes.to_name(0), "a")
		end)
	end)

	helpers.it("refuses a code the map does not hold and says which", function()
		with_map({ [105] = "f13" }, function(Keycodes)
			local refusal = helpers.assert_throws(function() Keycodes.to_name(113) end)
			helpers.assert_contains(tostring(refusal), "113")
		end)
	end)

	helpers.it("answers the shared constants under its own name", function()
		with_map({}, function(Keycodes)
			helpers.assert_eq(Keycodes.TAB, require("platform.input.keycodes.core").TAB)
			helpers.assert_eq(Keycodes.TAB, 48)
		end)
	end)
end)

helpers.describe("keycodes: the character a key types", function()
	for _, case in ipairs({
		{ "a", "a", "an ASCII letter" },
		{ "é", "é", "a letter of two bytes" },
		{ "★", "★", "a symbol of three bytes" },
		{ "f1", nil, "a function key's name" },
		{ "space", nil, "a named key" },
		{ "éà", nil, "two characters" },
		{ "", nil, "an empty name" },
		{ false, nil, "an entry that is no name" },
	}) do
		helpers.it("answers " .. tostring(case[2]) .. " for " .. case[3], function()
			with_map({ [12] = case[1] }, function(Keycodes)
				helpers.assert_eq(Keycodes.character_for(12), case[2])
			end)
		end)
	end

	helpers.it("answers nothing for a key the input source leaves out", function()
		with_map({ [12] = "a" }, function(Keycodes)
			helpers.assert_nil(Keycodes.character_for(13))
		end)
	end)
end)
