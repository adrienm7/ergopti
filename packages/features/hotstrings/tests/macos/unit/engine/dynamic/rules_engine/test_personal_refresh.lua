--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_personal_refresh.lua

--- ==============================================================================
--- MODULE: Personal data refresh
--- DESCRIPTION:
--- Saving the personal file replaces the registered prefixes and publishes the
--- new values together; any refusal keeps the previous data and counts, so the
--- user never loses what was registered.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

local OLD = { phone_number = "71" }
local NEW = { phone_number = "0712345678" }

--- A started world holding OLD, with the published rows at hand.
local function refreshed(body)
	World.run(function(world, engine)
		engine.inject_data(OLD, World.MAGIC)
		World.start(world, engine)
		local rows = {}
		for _, row in ipairs(World.calls(world, "register_lua_group")[1][3]) do rows[row.name] = row end
		world.published = 0
		world.publisher = function()
			world.published = world.published + 1
			return true
		end
		world.calls = {}
		body(world, engine, rows)
	end)
end

--- The replacement registered by the post-load hook tells which data is held.
local function held_phone(world)
	world.calls = {}
	world.post_load()
	return World.calls(world, "add")[1][2]
end

helpers.describe("personal refresh: a committed refresh", function()
	helpers.it("re-enables the group inside one registry transaction, then publishes", function()
		refreshed(function(world, engine)
			helpers.assert_eq(engine.refresh_personal_data(NEW, world.publisher), true)
			helpers.assert_eq(World.calls(world, "registry_transaction")[1][1],
				"dynamic_personal_data_refresh")
			helpers.assert_eq(World.calls(world, "disable_group")[1][1], "dynamichotstrings")
			helpers.assert_eq(World.calls(world, "enable_group")[1][1], "dynamichotstrings")
			helpers.assert_eq(world.published, 1)
			helpers.assert_eq(held_phone(world), "0712345678")
		end)
	end)

	helpers.it("only updates the counts while the group is off", function()
		refreshed(function(world, engine, rows)
			world.group_on = false
			helpers.assert_eq(engine.refresh_personal_data(NEW, world.publisher), true)
			helpers.assert_eq(#World.calls(world, "disable_group"), 0)
			helpers.assert_eq(#World.calls(world, "enable_group"), 0)
			helpers.assert_eq(rows.phoneprefixes.count, 5)
			helpers.assert_eq(world.published, 1)
		end)
	end)
end)

helpers.describe("personal refresh: a refusal keeps the previous data", function()
	for _, case in ipairs({
		{ name = "the group cannot be disabled", set = function(world) world.disable_answer = nil end },
		{ name = "the group cannot be enabled", set = function(world) world.enable_answer = nil end },
		{ name = "the publication refuses", set = function(world) world.publisher = function() end end },
		{ name = "the publication raises",
			set = function(world) world.publisher = function() error("disk full", 0) end end },
		{ name = "the transaction does not commit", set = function(world)
			world.keymap.registry_transaction = function(_, mutation)
				mutation()
				return nil
			end
		end },
		{ name = "the transaction raises", set = function(world)
			world.keymap.registry_transaction = function() error("registry broke", 0) end
		end },
	}) do
		helpers.it("rolls back when " .. case.name, function()
			refreshed(function(world, engine, rows)
				world.group_on = case.name ~= "the publication refuses"
				case.set(world)
				helpers.assert_eq(engine.refresh_personal_data(NEW, world.publisher), false)
				helpers.assert_eq(rows.phoneprefixes.count, 2)
				helpers.assert_true(World.logged(world, "error", "transaction rolled back"))
				helpers.assert_eq(held_phone(world), "71")
			end)
		end)
	end

	for _, when in ipairs({ "before the mutation", "during the group change" }) do
		helpers.it("publishes nothing once the engine stopped " .. when, function()
			refreshed(function(world, engine)
				local transaction = world.keymap.registry_transaction
				if when == "before the mutation" then
					world.keymap.registry_transaction = function(label, mutation)
						engine.stop()
						return transaction(label, mutation)
					end
				else
					world.keymap.enable_group = function()
						engine.stop()
						return true
					end
				end
				helpers.assert_eq(engine.refresh_personal_data(NEW, world.publisher), false)
				helpers.assert_eq(world.published, 0)
				if when == "before the mutation" then
					helpers.assert_eq(#World.calls(world, "disable_group"), 0)
				end
			end)
		end)
	end
end)

helpers.describe("personal refresh: admission", function()
	helpers.it("needs a table and a publication callback", function()
		refreshed(function(world, engine)
			helpers.assert_eq(engine.refresh_personal_data("x", world.publisher), false)
			helpers.assert_eq(engine.refresh_personal_data(NEW, true), false)
			helpers.assert_true(World.logged(world, "error", "requires a table and publication callback"))
			helpers.assert_eq(#World.calls(world, "registry_transaction"), 0)
		end)
	end)

	helpers.it("needs a started engine", function()
		World.run(function(world, engine)
			helpers.assert_eq(engine.refresh_personal_data(NEW, function() return true end), false)
			helpers.assert_true(World.logged(world, "error", "before RulesEngine start commitment"))
		end)
	end)

	helpers.it("needs each keymap capability", function()
		for _, name in ipairs({ "disable_group", "enable_group", "is_group_enabled",
			"registry_transaction" }) do
			refreshed(function(world, engine)
				world.keymap[name] = nil
				helpers.assert_eq(engine.refresh_personal_data(NEW, world.publisher), false)
				helpers.assert_true(World.logged(world, "error", "requires keymap." .. name))
				helpers.assert_eq(world.published, 0)
			end)
		end
	end)

	helpers.it("starts nothing while a shown row cannot be revoked", function()
		refreshed(function(world, engine)
			world.revoke = false
			helpers.assert_eq(engine.refresh_personal_data(NEW, world.publisher), false)
			helpers.assert_eq(#World.calls(world, "registry_transaction"), 0)
			helpers.assert_true(World.logged(world, "error",
				"Personal-data refresh could not revoke"))
		end)
	end)
end)

return true
