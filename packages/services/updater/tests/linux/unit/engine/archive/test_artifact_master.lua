--- tests/unit/updater/engine/archive/test_artifact_master.lua

--- ==============================================================================
--- MODULE: Pinned Master Budget Tests
--- DESCRIPTION:
--- The pinned flow lives under one master budget: it can cancel at any moment,
--- is never asked again from inside its own answer, and a failure to reserve is
--- raised rather than mistaken for an empty receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

local function yes() return true end

helpers.describe("Pinned master budget", function()
	helpers.it("disposes a directory allocated while the master canceled", function()
		World.run(function(w)
			w.on.create_directory = function(world, _, _, out)
				world.master.listener()
				world.pointer = {}
				out[0] = world.pointer
				return 0
			end
		end, function(world)
			Steps.reserve_pinned(world)
			helpers.assert_nil(world.target)
			helpers.assert_eq(world.calls.dispose_unpublished, 1)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end)
	end)

	helpers.it("accepts a clock at zero and a bound under one millisecond", function()
		for _, case in ipairs({ { 0, 100 }, { 0.25, 0.5 } }) do
			World.run(function(w) w.now = case[1] end, function(world)
				Steps.master(world).limit = case[2]
				Steps.reserve_pinned(world)
				helpers.assert_not_nil(world.target)
			end)
		end
		World.run(nil, function(world)
			Steps.master(world).limit = 0
			Steps.reserve_pinned(world)
			helpers.assert_not_nil(world.brand)
			helpers.assert_nil(world.target)
		end)
	end)

	helpers.it("raises the failure of a reservation and accepts the next one", function()
		World.run(nil, function(world)
			local factory = world.Output.native_ollama_artifact(Steps.ASSET)
			local new = world.ffi.new
			world.ffi.new = function() error("no memory", 0) end
			local ok, err = pcall(factory.reserve_ollama, {}, yes, yes, Steps.master(world))
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "no memory")
			world.ffi.new = new
			local _, target = factory.reserve_ollama({}, yes, yes, Steps.master(world))
			helpers.assert_not_nil(target)
		end)
	end)

	helpers.it("never asks the master from inside its own answer", function()
		World.run(nil, function(world)
			local master = Steps.master(world)
			local depth, deepest, armed, nested = 0, 0, false, nil
			master.current = function()
				depth = depth + 1
				deepest = math.max(deepest, depth)
				if armed and depth < 3 then nested = world.lease:resume_admit(world.ticket) end
				depth = depth - 1
				return true
			end
			Steps.reserve_pinned(world)
			Steps.stream(world)
			armed = true
			Steps.seal(world, World.DIGEST)
			helpers.assert_eq(deepest, 1)
			helpers.assert_eq(nested, false, "an admission asked from inside the master is refused")
		end)
	end)
end)

helpers.describe("Output descriptor admission", function()
	helpers.it("uses no descriptor the library did not write", function()
		for _, allocate in ipairs({ function() return 0 end,
			function(_, _, _, out) out[0] = 97; return -1 end }) do
			World.run(function(w) w.on.allocate_output = allocate end, function(world)
				Steps.reserve(world)
				helpers.assert_nil(world.target)
				helpers.assert_nil(world.calls.ftruncate)
			end)
		end
	end)

	helpers.it("treats only the null pointer as no directory", function()
		World.run(function(w)
			w.on.create_directory = function(world, _, _, out) out[0] = world.NULL; return 0 end
		end, function(world)
			Steps.reserve(world)
			helpers.assert_nil(world.calls.allocate_output)
		end)
	end)
end)

helpers.describe("Pinned artifact asked during its own budget probe", function()
	helpers.it("binds no producer while the budget is being asked", function()
		World.run(nil, function(world)
			local master, nested = Steps.master(world), nil
			master.current = function()
				if world.ticket and nested == nil then
					local producer = World.owner()
					nested = world.lease:bind(world.ticket, { is_settled = producer.is_settled,
						on_settled = producer.on_settled })
				end
				return true
			end
			Steps.reserve_pinned(world)
			helpers.assert_eq(nested, false)
		end)
	end)
end)
