--- tests/unit/hotstrings/engine/dynamic/rules_engine/faults/test_replaced_generation.lua

--- ==============================================================================
--- MODULE: Dynamic rules replaced generation
--- DESCRIPTION:
--- A generation that failed, or was replaced while it was being started or
--- refreshed, changes nothing afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

--- Removes the trap on one keymap method, then stops and starts again.
local function restart(world, engine, method, original)
	world.keymap[method] = original
	engine.stop()
	World.start(world, engine)
end

helpers.describe("dynamic rules: a failed generation", function()
	helpers.it("forgets the keymap of a failed start", function()
		World.run(function(world, engine)
			world.keymap.register_interceptor = function() return false end
			engine.start(world.keymap)
			helpers.assert_eq(engine.set_trigger_char("!"), true)
			helpers.assert_eq(#World.calls(world, "invalidate_preview"), 0)
			helpers.assert_true(not World.logged(world, "error", "could not clear its resolver reporter"))
		end)
	end)

	helpers.it("rolls back quietly when the shared engine takes no reporter", function()
		World.run(function(world, engine)
			world.shared.set_resolver_error_reporter = nil
			helpers.assert_eq(engine.start(world.keymap), false)
			helpers.assert_true(not World.logged(world, "error", "could not clear its resolver reporter"))
		end)
	end)

	helpers.it("keeps the reload hook of a failed generation inert after a retry", function()
		World.run(function(world, engine)
			engine.inject_data({ phone_number = "71" }, World.MAGIC)
			local reporter = world.shared.set_resolver_error_reporter
			world.shared.set_resolver_error_reporter = function() return false end
			helpers.assert_eq(engine.start(world.keymap), false)
			local stale = world.post_load
			world.shared.set_resolver_error_reporter = reporter
			World.start(world, engine)
			world.calls = {}
			helpers.assert_eq(stale(), true)
			helpers.assert_eq(#World.calls(world, "add"), 0)
		end)
	end)

	helpers.it("accepts data handed over before the rows exist", function()
		World.run(function(world, engine)
			local nested, refreshed
			local register = world.keymap.register_interceptor
			world.keymap.register_interceptor = function(fn)
				nested = engine.inject_data({ phone_number = "71" }, World.MAGIC)
				refreshed = engine.refresh_personal_data({}, function() return true end)
				register(fn)
			end
			World.start(world, engine)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(refreshed, false)
			helpers.assert_true(World.logged(world, "error", "before RulesEngine start commitment"))
		end)
	end)
end)

helpers.describe("dynamic rules: a generation replaced in flight", function()
	for _, method in ipairs({ "set_post_load_hook", "registry_transaction" }) do
		helpers.it("yields to the generation started during " .. method, function()
			World.run(function(world, engine)
				local original = world.keymap[method]
				world.keymap[method] = function(label, value)
					local result = original(label, value)
					restart(world, engine, method, original)
					return result
				end
				helpers.assert_eq(engine.start(world.keymap), false)
				helpers.assert_eq(World.press(world, "td"), "consume")
			end)
		end)
	end

	for _, method in ipairs({ "registry_transaction", "enable_group" }) do
		helpers.it("publishes no personal data across a restart during " .. method, function()
			World.run(function(world, engine)
				World.start(world, engine)
				local original = world.keymap[method]
				local published = false
				world.keymap[method] = function(label, value)
					restart(world, engine, method, original)
					return original(label, value)
				end
				helpers.assert_eq(engine.refresh_personal_data({}, function()
					published = true
					return true
				end), false)
				helpers.assert_eq(published, false)
				-- A refresh replaced before its transaction body leaves the group as it is.
				helpers.assert_eq(#World.calls(world, "disable_group"), method == "enable_group" and 1 or 0)
			end)
		end)
	end
end)

return true
