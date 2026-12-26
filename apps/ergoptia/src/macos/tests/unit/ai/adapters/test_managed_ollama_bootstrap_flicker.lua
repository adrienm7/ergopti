--- tests/unit/ai/adapters/test_managed_ollama_bootstrap_flicker.lua

--- ==============================================================================
--- MODULE: Native Managed Bootstrap Momentary Refusals
--- DESCRIPTION:
--- A consent withdrawn for one instant, or a drift left by the consumption of the
--- choice, stops the step where it was seen: a later answer cannot repair it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bootstrap = require("tests.support.ai.managed_bootstrap_fixture")
local receiving, refused = Bootstrap.receiving, Bootstrap.refused
local continuation = Bootstrap.continuation

--- Makes the next consent question, and only that one, answer no.
--- @return function arm
local function withdraw_once(world)
	local armed = false
	world.on_current = function()
		world.current = not armed
		armed = false
	end
	return function() armed = true end
end

helpers.describe("native bootstrap momentary withdrawal", function()
	helpers.it("asks the native task nothing once consent is withdrawn", function()
		continuation(function(context, world)
			local task = world.task({ HOME = "/x" })
			local reads = 0
			world.native_read = function() reads = reads + 1; return {} end
			world.current = false
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("writes nothing when consent blinks while the environment is read", function()
		continuation(function(context, world)
			local arm = withdraw_once(world)
			local task, stored = world.task({ HOME = "/x" })
			local armed = false
			world.task_read = function()
				if not armed then armed = true; arm() end
				return { HOME = stored.env.HOME }
			end
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(stored.env, { HOME = "/x" })
		end)
	end)

	helpers.it("does not bind when consent blinks right after the write", function()
		continuation(function(context, world)
			local arm = withdraw_once(world)
			local task = world.task({ HOME = "/x" })
			local write = task.setEnvironment
			task.setEnvironment = function(self, values)
				arm()
				return write(self, values)
			end
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(context.is_current(), false)
		end)
	end)
end)

helpers.describe("native bootstrap admission refusals", function()
	helpers.it("refuses a native getter that is not a function, whatever debug says of it", function()
		receiving(function(_, world)
			hs.getObjectMetatable = function() return { environment = 1 } end
			refused(world.prepare())
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("asks no further consent once consuming the choice moved something", function()
		for _, field in ipairs({ "target", "home", "models" }) do
			receiving(function(_, world)
				local listed, later = false, 0
				world.on_candidates = function() listed = true end
				world.on_current = function()
					if not listed then return end
					if world[field] == "/moved" then later = later + 1 end
					world[field] = "/moved"
				end
				refused(world.prepare())
				helpers.assert_eq(later, 0, field)
				helpers.assert_eq(#world.calls, 0)
			end)
		end
	end)
end)

return true
