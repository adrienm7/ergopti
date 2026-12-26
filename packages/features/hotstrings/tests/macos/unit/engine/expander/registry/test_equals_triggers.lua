--- tests/unit/hotstrings/engine/expander/registry/test_equals_triggers.lua

--- ==============================================================================
--- MODULE: Shipped Triggers That Hold An Equals Sign (macOS)
--- DESCRIPTION:
--- Types equals_trigger_vectors.json on the shipped files, through the real
--- registry and the keymap's eventtap: « <=>★ » gives « ⇔ », and each operator
--- roll its operator, after a space or not.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")
local Json = require("core.text.engine.json")

local CHARACTER = "[%z\1-\127\194-\244][\128-\191]*"

--- The shipped file of a group.
local function source_of(group)
	if group == "rolls" then
		local registry = require("core.text.engine.repo_paths").ids["layouts.registry"]
		return helpers.driver_root() .. require("core.text.engine.repo_root").from_tree(registry) .. "/ergopti/hotstrings/rolls.toml"
	end
	return helpers.shared("hotstrings/data/catalogue/" .. group:gsub("^french_", "french/") .. ".toml")
end

--- Types a text on one section and returns what the application shows.
local function typed(vector)
	local screen = ""
	KeymapWorld.with({}, function(w)
		helpers.assert_true(w.keymap.load_toml(vector.group, source_of(vector.group)))
		helpers.assert_true(w.keymap.enable_section(vector.group, vector.section))
		local seen = 0
		for char in vector.typed:gmatch(CHARACTER) do
			if w.press(char) ~= true then screen = screen .. char end
			for index = seen + 1, #w.effects.emitted do
				local edit = w.effects.emitted[index]
				for _ = 1, edit.deletes do screen = screen:gsub(CHARACTER .. "$", "") end
				screen = screen .. edit.text
			end
			seen = #w.effects.emitted
		end
	end)
	return screen
end

helpers.describe("shipped triggers that hold an equals sign (equals-triggers)", function()
	helpers.it("types each one as its section says", function()
		local handle = assert(io.open(helpers.shared("tests/corpus/hotstrings/equals_trigger_vectors.json"), "r"))
		local vectors = Json.decode(handle:read("*a")).vectors
		handle:close()
		helpers.assert_true(#vectors > 0)
		for _, vector in ipairs(vectors) do helpers.assert_eq(typed(vector), vector.expected, vector.typed) end
	end)
end)
