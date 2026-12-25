--- tests/unit/ai/engine/local_servers/test_runtime_source_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Source Ownership Lifetime
--- DESCRIPTION:
--- What the runtime source keeps once its callers drop a ticket, a proof or a
--- lease, and what it leaves reserved after a publication it gave up.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.source_observation_world")

local eq = helpers.assert_eq

local function collect()
	if rawget(_G, "jit") then require("jit").flush() end
	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("collect")
end

--- @return table weak A table that does not keep its values alive.
local function weak() return setmetatable({}, { __mode = "v" }) end





-- =====================================
-- =====================================
-- ======= 1/ Dropped Identities =======
-- =====================================
-- =====================================

helpers.describe("runtime source: what a dropped identity leaves behind", function()
	helpers.it("frees a captured ticket its caller dropped", function()
		local world, seen = World.new(), weak()
		local function take() seen.ticket = assert(world.source.capture()) end
		take()
		collect()
		helpers.assert_nil(seen.ticket)
	end)
	helpers.it("frees a proof the acknowledgement did not keep", function()
		local world, seen = World.new(), weak()
		world.capture()
		local function publish()
			eq(world.publish(function(proof) seen.proof = proof; return true end), true)
		end
		publish()
		collect()
		helpers.assert_nil(seen.proof)
	end)
	helpers.it("frees a lease its application dropped", function()
		local world, seen = World.new(), weak()
		world.capture()
		local function publish()
			eq(world.publish(function(proof)
				seen.lease = world.source.app_capture(proof, world.handle, world.runtime, world.handle.origin)
				return seen.lease ~= nil
			end), true)
		end
		publish()
		collect()
		helpers.assert_nil(seen.lease)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Abandoned Attempts =======
-- =====================================
-- =====================================

--- Puts every observed fact back as it was when the ticket was captured: the
--- writer acknowledged, yet the source shows nothing of it.
local function as_captured(world)
	world.values[World.ENABLED], world.profile_enabled, world.native.enabled = false, false, false
	world.image, world.revision = { status = "ok", content = "original" }, 10
end

helpers.describe("runtime source: a publication given up", function()
	local cases = {
		{ "a write the source never showed", function(world)
			world.after_enable = function() as_captured(world) end
		end },
		{ "a refused native publication", function(world)
			world.publish_answer = false
			world.after_publish = function() as_captured(world) end
		end },
		{ "a publication the source never confirmed", function(world)
			world.after_publish = function() as_captured(world) end
		end },
	}
	for _, case in ipairs(cases) do
		helpers.it("releases its ticket after " .. case[1], function()
			local world = World.new()
			world.capture()
			case[2](world)
			eq(world.publish(), false)
			helpers.assert_nil(world.app)
			eq(world.source.current(world.handle), true)
		end)
	end
	helpers.it("reads nothing for a proof whose ticket was retired", function()
		local world = World.new()
		world.capture()
		local observed, lease
		world.publish(function(proof)
			world.source.retire(world.handle)
			world.reset()
			lease = world.source.app_capture(proof, world.handle, world.runtime, world.handle.origin)
			observed = world.total
			return true
		end)
		helpers.assert_nil(lease)
		eq(observed, 0)
	end)
end)
