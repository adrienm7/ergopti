--- tests/unit/updater/engine/archive/test_artifact_reservation.lua

--- ==============================================================================
--- MODULE: Native Artifact Reservation Tests
--- DESCRIPTION:
--- A transfer is reserved for exact metadata and a live lineage. Every failed
--- allocation gives back its native transaction, and an allocation of unknown
--- outcome is never reported as released.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

--- A reservation that returns a brand but no target, and releases what it took.
local function refused(configure, released)
	World.run(configure, function(world)
		Steps.reserve(world)
		helpers.assert_not_nil(world.brand)
		helpers.assert_nil(world.target)
		world.timer.ack()
		helpers.assert_eq(world.factory.transfer_settled(world.brand), released ~= false)
		helpers.assert_eq(world.factory.artifact_settled(world.brand), released ~= false)
	end)
end

helpers.describe("Native artifact transfer reservation", function()
	helpers.it("allocates the directory and the output under the transfer deadline", function()
		World.run(nil, function(world)
			Steps.reserve(world)
			helpers.assert_eq(world.target, { "target" })
			helpers.assert_eq({ world.args.create_directory[1], world.args.create_directory[2] }, { "/tmp", 100 })
			helpers.assert_true(rawequal(world.args.allocate_output[1], world.pointer))
			helpers.assert_eq(world.args.allocate_output[2], 100)
			helpers.assert_eq(world.args.ftruncate, { 97, 0 })
			helpers.assert_nil(world.calls.open)
			helpers.assert_eq(world.factory.transfer_settled(world.brand), false)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
		end)
	end)

	helpers.it("refuses incomplete arguments without allocating", function()
		World.run(nil, function(world)
			local factory = world.Output.native_artifact(World.BASENAME)
			local function yes() return true end
			local function refuse(meta, transaction, lineage, phase, deadline)
				helpers.assert_nil((factory.reserve_transfer(meta, transaction, lineage, phase, deadline)))
			end
			refuse(nil, {}, yes, yes, 100)
			refuse("meta", {}, yes, yes, 100)
			refuse(Steps.META, nil, yes, yes, 100)
			refuse(Steps.META, {}, nil, yes, 100)
			refuse(Steps.META, {}, yes, true, 100)
			refuse(Steps.META, {}, yes, yes, nil)
			refuse(Steps.META, {}, yes, yes, math.huge)
			for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
				for _, value in ipairs({ 5, "", "a\0b", false }) do
					local meta = {}
					for name, item in pairs(Steps.META) do meta[name] = item end
					meta[key] = value or nil
					refuse(meta, {}, yes, yes, 100)
				end
			end
			helpers.assert_nil(world.calls.create_directory)
		end)
	end)

	helpers.it("belongs to the updater registry only", function()
		World.run(nil, function(world)
			Steps.reserve_pinned(world)
			helpers.assert_nil((world.factory.reserve_transfer(Steps.META, {}, function() return true end,
				function() return true end, 100)))
			local updater = world.Output.native_artifact(World.BASENAME)
			helpers.assert_nil((updater.reserve_ollama({}, function() return true end,
				function() return true end, Steps.master(world))))
		end)
	end)

	helpers.it("allocates nothing for a lineage or phase that is not exactly true", function()
		for _, spoil in ipairs({ function(w) w.phase = "true" end, function(w) w.now = 100 end,
			function(w) w.now = -1 end, function(w) w.now = 0 / 0 end }) do
			World.run(nil, function(world)
				local factory = world.Output.native_artifact(World.BASENAME)
				spoil(world)
				local brand, target = factory.reserve_transfer(Steps.META, {}, function() return true end,
					function() return world.phase end, 100)
				helpers.assert_nil(target)
				helpers.assert_nil(world.calls.create_directory)
				helpers.assert_eq(factory.transfer_settled(brand), true)
			end)
		end
		World.run(nil, function(world)
			local factory = world.Output.native_artifact(World.BASENAME)
			local _, target = factory.reserve_transfer(Steps.META, {}, function() return true end,
				function() error("phase gone") end, 100)
			helpers.assert_nil(target)
			helpers.assert_nil(world.calls.create_directory)
		end)
	end)
end)

helpers.describe("Native artifact allocation failures", function()
	helpers.it("releases a directory the library did not return", function()
		refused(function(w) w.on.create_directory = function() return 0 end end)
		refused(function(w) w.on.create_directory = function(_, _, _, out) out[0] = nil; return 0 end end)
	end)

	helpers.it("disposes a directory returned with a failure status", function()
		World.run(function(w)
			w.on.create_directory = function(world, _, _, out)
				world.pointer = {}
				out[0] = world.pointer
				return -1
			end
		end, function(world)
			Steps.reserve(world)
			helpers.assert_nil(world.target)
			helpers.assert_eq(world.calls.dispose_unpublished, 1)
			helpers.assert_true(rawequal(world.args.dispose_unpublished[1], world.pointer))
			helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
		end)
	end)

	helpers.it("never reports released an allocation that threw", function()
		refused(function(w) w.on.create_directory = function() error("allocated, then threw") end end, false)
		refused(function(w) w.on.allocate_output = function() error("allocated, then threw") end end, false)
	end)

	helpers.it("releases the transaction when the output is refused", function()
		refused(function(w) w.on.allocate_output = function() return -1 end end)
		refused(function(w) w.on.allocate_output = function(_, _, _, out) out[0] = -1; return 0 end end)
	end)

	helpers.it("releases the transaction when the file or target cannot be prepared", function()
		refused(function(w) w.on.ftruncate = function() return -1 end end)
		refused(function(w) w.on.create_target = function() return nil end end)
		refused(function(w) w.on.create_target = function() return "target" end end)
		refused(function(w) w.on.create_target = function() error("no target") end end)
	end)

end)

helpers.describe("Native artifact allocation withdrawal", function()
	helpers.it("stops once the phase is withdrawn during an allocation", function()
		for _, name in ipairs({ "create_directory", "allocate_output", "ftruncate", "create_target" }) do
			refused(function(w)
				w.on[name] = function(world, ...)
					world.phase = false
					if name == "create_directory" then
						local _, _, out = ...
						world.pointer = {}
						out[0] = world.pointer
					elseif name == "allocate_output" then
						local _, _, out = ...
						out[0] = 97
					elseif name == "create_target" then
						return {}
					end
					return 0
				end
			end)
		end
	end)

	helpers.it("allocates no output for a lineage withdrawn before the open", function()
		World.run(function(w)
			w.on.create_directory = function(world, _, _, out)
				world.pointer = {}
				out[0] = world.pointer
				world.withdraw = true
				return 0
			end
		end, function(world)
			local checks = 0
			world.factory = world.Output.native_artifact(World.BASENAME)
			local _, target = world.factory.reserve_transfer(Steps.META, {}, function() return true end,
				function()
					if not world.withdraw then return true end
					checks = checks + 1
					return checks < 3
				end, 100)
			helpers.assert_nil(target)
			helpers.assert_nil(world.calls.allocate_output)
		end)
	end)
end)

helpers.describe("Native pinned reservation", function()
	helpers.it("reserves under the master deadline and follows its cancellation", function()
		World.run(nil, function(world)
			Steps.reserve_pinned(world)
			helpers.assert_eq(world.target, { "target" })
			helpers.assert_eq(world.args.create_directory[2], 100)
			world.master.listener()
			world.timer.ack()
			helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
		end)
	end)

	helpers.it("refuses a budget that is not a live master", function()
		World.run(nil, function(world)
			local factory = world.Output.native_ollama_artifact(Steps.ASSET)
			local function yes() return true end
			local function refuse(transaction, lineage, phase, budget)
				helpers.assert_nil((factory.reserve_ollama(transaction, lineage, phase, budget)))
			end
			local good = Steps.master(world)
			refuse(nil, yes, yes, good)
			refuse({}, true, yes, good)
			refuse({}, yes, true, good)
			refuse({}, yes, yes, nil)
			refuse({}, yes, yes, "budget")
			for _, key in ipairs({ "current", "deadline_ms", "on_cancel" }) do
				local master = Steps.master(world)
				master[key] = true
				refuse({}, yes, yes, master)
			end
			for _, limit in ipairs({ -1, 0 / 0, math.huge, "100" }) do
				local master = Steps.master(world)
				master.limit = limit
				refuse({}, yes, yes, master)
			end
			local master = Steps.master(world)
			master.deadline_ms = function() error("no deadline") end
			refuse({}, yes, yes, master)
			helpers.assert_nil(world.calls.create_directory)
			local brand, target = factory.reserve_ollama({}, yes, yes, Steps.master(world))
			helpers.assert_not_nil(brand)
			helpers.assert_not_nil(target)
		end)
	end)

	helpers.it("requires the master to stay current with the same deadline", function()
		for _, spoil in ipairs({ function(m) m.current = function() return "true" end end,
			function(m) m.current = function() error("gone") end end,
			function(m)
				local calls = 0
				m.deadline_ms = function() calls = calls + 1; return calls == 1 and 100 or 101 end
			end,
			function(m) m.on_cancel = function() return "yes" end end,
			function(m) m.on_cancel = function() error("no subscription") end end }) do
			World.run(nil, function(world)
				world.master = Steps.master(world)
				spoil(world.master)
				Steps.reserve_pinned(world)
				helpers.assert_nil(world.target)
				helpers.assert_nil(world.calls.create_directory)
				helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
			end)
		end
	end)

end)

helpers.describe("Native pinned reservation reentrancy", function()
	helpers.it("refuses a reservation entered from inside another", function()
		World.run(nil, function(world)
			local factory = world.Output.native_ollama_artifact(Steps.ASSET)
			local master = Steps.master(world)
			local nested = "not asked"
			local function yes() return true end
			master.on_cancel = function()
				if nested == "not asked" then nested = factory.reserve_ollama({}, yes, yes, Steps.master(world)) end
				return true
			end
			local brand, target = factory.reserve_ollama({}, yes, yes, master)
			helpers.assert_nil(nested)
			helpers.assert_not_nil(brand)
			helpers.assert_not_nil(target)
			helpers.assert_not_nil((factory.reserve_ollama({}, yes, yes, Steps.master(world))))
		end)
	end)
end)
