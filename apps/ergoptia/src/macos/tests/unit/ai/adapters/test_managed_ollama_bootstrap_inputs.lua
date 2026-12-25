--- tests/unit/ai/adapters/test_managed_ollama_bootstrap_inputs.lua

--- ==============================================================================
--- MODULE: Native Managed Bootstrap Inputs
--- DESCRIPTION:
--- A model store of the user's own is carried through; a HOME, budget, target,
--- driver folder, architecture or native getter that is not what the header
--- admits prepares nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bootstrap = require("tests.support.ai.managed_bootstrap_fixture")
local receiving, refused = Bootstrap.receiving, Bootstrap.refused

--- Refuses one arranged world without asking for any candidate interpreter.
local function assert_refused(label, arrange, timeout, target)
	receiving(function(_, world)
		local listed = 0
		world.on_candidates = function() listed = listed + 1 end
		arrange(world)
		local owner, prepared, context = world.prepare(timeout, target, world.models)
		helpers.assert_nil(owner, label)
		helpers.assert_eq(prepared, false, label)
		helpers.assert_nil(context, label)
		helpers.assert_eq(#world.calls, 0, label)
	end)
end

helpers.describe("native bootstrap with the user's own model store", function()
	helpers.it("prepares, binds it into the task and stays current", function()
		receiving(function(_, world)
			world.models = "/my/models"
			local owner, prepared, context = world.prepare(nil, nil, "/my/models")
			helpers.assert_eq({ owner, prepared }, { "owner", true })
			local task, stored = world.task({ HOME = "/x" })
			helpers.assert_eq(context.bind_environment(task), true)
			helpers.assert_eq(stored.env, { HOME = Bootstrap.HOME, OLLAMA_MODELS = "/my/models" })
			helpers.assert_eq(context.is_current(), true)
		end)
	end)
end)

helpers.describe("native bootstrap refused inputs", function()
	helpers.it("refuses a HOME or an install folder that is not absolute", function()
		assert_refused("HOME", function(world) world.home = "relative" end)
		assert_refused("target", function(world) world.target = "relative" end, nil, "relative")
	end)

	helpers.it("refuses a budget that is no positive Int32 millisecond count", function()
		for _, budget in ipairs({ 0, -1, 1.5, 2147483648, math.huge, "1000" }) do
			assert_refused(tostring(budget), function() end, budget)
		end
	end)

	helpers.it("refuses an architecture the installer does not know", function()
		receiving(function(_, world)
			world.arch = "ppc"
			refused(world.prepare())
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("refuses consent that was never chosen", function()
		receiving(function(adapter, world)
			local decision = require("core.lifecycle.engine.core.ollama_runtime_choice").new_migration(
				Bootstrap.SOURCE, "app", Bootstrap.TARGET, nil, function() return true end)
			refused(adapter.prepare(decision, Bootstrap.SOURCE, "app", Bootstrap.TARGET, nil, 1000))
			helpers.assert_eq(#world.calls, 0)
		end)
	end)
end)

helpers.describe("native bootstrap discovery", function()
	helpers.it("asks for the hs.task metatable and reads the getter's origin", function()
		receiving(function(_, world)
			local meta = world.meta
			hs.getObjectMetatable = function(name) return name == "hs.task" and meta or nil end
			local modelled = debug.getinfo
			debug.getinfo = function(subject, what)
				if rawequal(subject, world.reader) and not what:find("S", 1, true) then return {} end
				if type(subject) == "number" then subject = subject + 1 end
				local observed = modelled(subject, what)
				return observed
			end
			local owner = world.prepare()
			debug.getinfo = modelled
			helpers.assert_eq(owner, "owner")
		end)
	end)

	helpers.it("refuses a driver folder that is not absolute", function()
		receiving(function(adapter, world)
			local decision = world.decision()
			local modelled = debug.getinfo
			local below = ("ai.adapters.managed_ollama_bootstrap"):gsub("%.", "/") .. ".lua"
			debug.getinfo = function(subject, what)
				if subject == 1 then return { source = "@relative/" .. below } end
				if type(subject) == "number" then subject = subject + 1 end
				local observed = modelled(subject, what)
				return observed
			end
			local outcome = table.pack(pcall(adapter.prepare, decision, Bootstrap.SOURCE, "app", Bootstrap.TARGET, nil, 1000))
			debug.getinfo = modelled
			helpers.assert_eq(outcome[1], true)
			refused(outcome[2], outcome[3], outcome[4])
			helpers.assert_eq(#world.calls, 0)
		end)
	end)
end)

return true
