--- tests/unit/settings/test_keys_spelling_mutation.lua

--- ==============================================================================
--- MODULE: Config-Key Spelling Tests
--- DESCRIPTION:
--- A constant exists so a caller can write a key without retyping it, so each
--- one must answer the very key its name announces: a constant that answers
--- another string reads nothing, and the default silently applies.
--- ==============================================================================

local helpers = require("tests.helpers")
local ConfigKeys = require("settings._generated.keys")

--- The name a key, a leaf or a command id is published under.
local function constant_name(value) return (value:gsub("%.", "_")):upper() end

helpers.describe("config_keys: every constant answers the spelling its name announces", function()
	for _, label in ipairs({ "KEY", "LEAF", "COMMAND" }) do
		helpers.it("holds for the whole " .. label .. " table", function()
			local count = 0
			for name, value in pairs(ConfigKeys[label]) do
				helpers.assert_eq(constant_name(value), name, label .. "." .. name)
				count = count + 1
			end
			helpers.assert_true(count > 0, label .. " publishes no constant")
		end)

		helpers.it("names the " .. label .. " table and the constant in both refusals", function()
			local missing = tostring(helpers.assert_throws(function() return ConfigKeys[label].NOT_A_CONSTANT end))
			helpers.assert_true(missing:find("config_keys." .. label .. " has no constant NOT_A_CONSTANT", 1, true) ~= nil,
				missing)
			local write = tostring(helpers.assert_throws(function() ConfigKeys[label].EXTRA_CONSTANT = "extra" end))
			helpers.assert_true(write:find("config_keys." .. label .. " is read-only (EXTRA_CONSTANT)", 1, true) ~= nil,
				write)
			-- Both point at the caller's own line, where the misspelling is to be fixed.
			local here = debug.getinfo(1, "S").short_src
			helpers.assert_eq(missing:sub(1, #here), here)
			helpers.assert_eq(write:sub(1, #here), here)
		end)
	end
end)
