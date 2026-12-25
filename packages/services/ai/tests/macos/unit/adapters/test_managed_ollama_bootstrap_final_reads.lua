--- tests/unit/ai/adapters/test_managed_ollama_bootstrap_final_reads.lua

--- ==============================================================================
--- MODULE: Native Managed Bootstrap Last Readback
--- DESCRIPTION:
--- A bound context stays current only while the last native read of the task
--- agrees with what was written and nothing moved during it; a consent or a
--- method that changed stops it before the task is read at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bootstrap = require("tests.support.ai.managed_bootstrap_fixture")
local continuation = Bootstrap.continuation

--- Binds one task, then lets `change` script what follows.
--- @param change function fn(world, task, stored, context)
--- @return boolean current
--- @return number reads Task-facing reads made by the last check.
local function after_binding(change)
	local current, reads = nil, 0
	continuation(function(context, world)
		local task, stored = world.task({ HOME = "/x" })
		helpers.assert_eq(context.bind_environment(task), true)
		world.task_read = function()
			reads = reads + 1
			local copy = {}
			for key, value in pairs(stored.env) do copy[key] = value end
			return copy
		end
		change(world, task, stored, context)
		current = context.is_current()
	end)
	return current, reads
end

helpers.describe("native bootstrap bound context", function()
	helpers.it("reads no task once consent is withdrawn or a method replaced", function()
		helpers.assert_eq({ after_binding(function(world) world.current = false end) }, { false, 0 })
		helpers.assert_eq({ after_binding(function(_, task) task.setEnvironment = function() end end) }, { false, 0 })
	end)

	helpers.it("refuses a last native read that disagrees or is not plain", function()
		for label, answer in pairs({
			["other values"] = function() return { HOME = "/x" } end,
			["a metatable"] = function() return setmetatable({ HOME = Bootstrap.HOME }, {}) end,
		}) do
			helpers.assert_eq((after_binding(function(world) world.native_read = answer end)), false, label)
		end
	end)

	helpers.it("refuses what moves during the last native read", function()
		for label, move in pairs({
			HOME = function(world) world.home = "/moved" end,
			method = function(_, task) task.setEnvironment = function() end end,
		}) do
			helpers.assert_eq((after_binding(function(world, task)
				world.native_read = function()
					move(world, task)
					return { HOME = Bootstrap.HOME }
				end
			end)), false, label)
		end
	end)
end)

helpers.describe("native bootstrap binding refusals", function()
	helpers.it("reads nothing from a task whose setter is unusable", function()
		continuation(function(context, world)
			local task = world.task({ HOME = "/x" })
			local reads = 0
			world.task_read = function() reads = reads + 1; return { HOME = "/x" } end
			task.setEnvironment = "x"
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("refuses an inherited environment that is not plain, though later reads are", function()
		continuation(function(context, world)
			local task, stored = world.task({ HOME = "/x" })
			local reads = 0
			world.task_read = function()
				reads = reads + 1
				local copy = {}
				for key, value in pairs(stored.env) do copy[key] = value end
				return reads == 1 and setmetatable(copy, {}) or copy
			end
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(stored.env, { HOME = "/x" })
		end)
	end)

	helpers.it("refuses a setter that answers another object", function()
		continuation(function(context, world)
			local task = world.task({ HOME = "/x" })
			local setter = task.setEnvironment
			task.setEnvironment = function(self, values) setter(self, values) end
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(context.is_current(), false)
		end)
	end)
end)

return true
