--- tests/unit/settings/scope/test_preferences_scope_inventory_mutation.lua

--- ==============================================================================
--- MODULE: Scoped Preferences Owner, Parameter Inventory
--- DESCRIPTION:
--- An unavailable runtime parameter inventory refuses the scope, and a
--- configuration file that does not exist yet holds no parameter.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "settings.engine.scope.preferences_scope"
local OWNED = {
	TARGET, "menu.engine.manifest_reader", "settings.engine.scope.transaction",
	"settings.engine.preferences.preferences", "core.text.engine.toml_codec.writer",
}

--- Runs one case over the inventory port the owner hands to the transaction.
--- @param parameters any What the gesture owner answers.
--- @param status string Status of the configuration read.
--- @param body function Receives the port and the recorded inventory.
local function with_inventory(parameters, status, body)
	helpers.with_fresh_modules(OWNED, function()
		local seen, ports = {}, nil
		package.loaded["menu.engine.manifest_reader"] = {
			scopes = function() return {} end,
			scope_inventory = function(_, providers)
				seen.parameters = providers.parameters()
				return {}
			end,
		}
		package.loaded["settings.engine.scope.transaction"] = { new = function(given)
			ports = given
			return {}
		end }
		package.loaded["settings.engine.preferences.preferences"] = {}
		package.loaded["core.text.engine.toml_codec.writer"] = {
			read_classified = function() return nil, status end,
		}
		local function none() end
		require(TARGET).new({
			path = "config", backup_path = "backup", files = {},
			gestures = {
				SINGLE_SLOTS = {}, AXIS_SLOTS = {}, split_action_parameter_key = none,
				get_action_parameter_spec = none, replace_action_parameters = none,
				get_all_action_parameters = function() return parameters end,
			},
			capture = none, apply = none, restore = none,
		})
		body(ports.owned_paths, seen)
	end)
end

helpers.describe("scoped preferences parameter inventory", function()
	helpers.it("refuses a gesture owner that answers no dictionary", function()
		for _, answer in ipairs({ "nothing", "text" }) do
			with_inventory(answer == "text" and "none" or nil, "absent", function(inventory)
				local ok, failure = pcall(inventory)
				helpers.assert_eq(ok, false, answer)
				helpers.assert_contains(tostring(failure), "scope parameter inventory is unavailable")
			end)
		end
	end)

	helpers.it("reads an absent configuration as holding no parameter", function()
		with_inventory({}, "absent", function(inventory, seen)
			inventory()
			helpers.assert_eq(seen.parameters, {})
		end)
	end)
end)
