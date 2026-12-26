--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_reentrancy.lua

--- ==============================================================================
--- MODULE: Karabiner Writes Made While Another One Is Being Launched
--- DESCRIPTION:
--- A callback or a port that calls the writer back finds it half way through a
--- launch. The write under way must then yield to what happened meanwhile: a lease
--- that ended stays ended, a newer lease keeps its state, and every callback is
--- still settled once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local TOKEN_A, TOKEN_B = Fixture.TOKEN_A, Fixture.TOKEN_B
local with_bridge = Fixture.with_bridge
local SPAWN = " /test/karabiner_cli --set-variables "

--- Runs `meanwhile` while the n-th state is encoded, then answers this payload.
local function while_encoding(world, index, payload, meanwhile)
	world.encode_plan[index] = function()
		meanwhile()
		return payload
	end
end

local function holds(journal, entry)
	for _, candidate in ipairs(journal) do
		if candidate == entry then return true end
	end
	return false
end





-- ==============================
-- ==============================
-- ======= 1/ Lease Ended =======
-- ==============================
-- ==============================

--- Launches « outer » on a lease that ends meanwhile, by the timeout of another write.
--- @param payload string What the encoder answers for the outer state.
--- @param stop any Plan of the first stop.
--- @param scenario function fn(bridge, world, accepted).
local function with_lease_ended(payload, stop, scenario)
	with_bridge(function(bridge, world)
		world.stop_plan[1] = stop
		while_encoding(world, 1, payload, function()
			bridge.set("layer_active", 1, world.settles("inner"))
			world.deliver(1)
			world.forget()
		end)
		scenario(bridge, world, bridge.set("capsword", 1, world.settles("outer")))
	end)
end

helpers.describe("karabiner variables: a lease that ends during a launch", function()
	helpers.it("settles the refused state at once when its fence was already accepted", function()
		with_lease_ended("", nil, function(_, world, accepted)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(world.take("effects"), { "settled outer false writer-fenced r2" })
			helpers.assert_eq(#world.stops, 1)
		end)
	end)

	helpers.it("settles it at once when the stop completed before it answered", function()
		with_lease_ended("", function(on_done) on_done(true, "stopped") return false end, function(_, world)
			helpers.assert_eq(world.take("effects"), { "settled outer false writer-fenced r2" })
		end)
	end)

	helpers.it("holds it with the other one while the fence is still refused", function()
		with_lease_ended("", false, function(_, world)
			helpers.assert_eq(world.take("effects"), {})
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { "stop variable-writer-poison:writer-timeout",
				"settled inner false writer-fenced r1", "settled outer false writer-fenced r2" })
		end)
	end)

	helpers.it("settles it at once when the ended lease was already replaced", function()
		with_bridge(function(bridge, world)
			while_encoding(world, 1, "", function()
				bridge.set("layer_active", 1)
				world.status_plan[world.status_calls + 1] = function() return "active", { token = TOKEN_B } end
				world.deliver(1)
				world.forget()
			end)
			bridge.set("capsword", 1, world.settles("outer"))
			helpers.assert_eq(world.take("effects"), { "settled outer false writer-fenced r2" })
			helpers.assert_eq(#world.stops, 0)
		end)
	end)
end)

helpers.describe("karabiner variables: what a lease that ended leaves behind", function()
	helpers.it("does not retry the failed child of an ended lease", function()
		with_lease_ended("outer", nil, function(_, world, accepted)
			helpers.assert_eq(accepted, true)
			world.forget()
			world.finish(2, 9)
			helpers.assert_eq(world.take("effects"), { "cancel 2", "settled outer false writer-fenced r2" })
		end)
	end)

	helpers.it("forgets the state that waited behind the hung child", function()
		with_bridge(function(bridge, world)
			while_encoding(world, 1, "outer", function()
				bridge.set("layer_active", 1)
				bridge.set("nav_repeat_count", 1)
				world.deliver(1)
			end)
			bridge.set("capsword", 1)
			world.finish(2, 0)
			helpers.assert_eq(#world.children, 2)
		end)
	end)

	helpers.it("settles the running and the waiting state that a hung child held", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("running"))
			bridge.set("layer_active", 1, world.settles("waiting"))
			world.stop_plan[1] = false
			world.deliver(1)
			world.forget()
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { "stop variable-writer-poison:writer-timeout",
				"settled running false writer-fenced r2", "settled waiting false writer-fenced r1" })
		end)
	end)

	helpers.it("stops the child that runs when another state cannot be encoded", function()
		with_bridge(function(bridge, world)
			while_encoding(world, 1, "", function() bridge.set("layer_active", 1, world.settles("inner")) end)
			bridge.set("capsword", 1, world.settles("outer"))
			local effects = world.take("effects")
			helpers.assert_eq(table.move(effects, 4, #effects, 1, {}), { "cancel 1", "terminate 1",
				"recover A encode-failed", "stop variable-writer-poison:encode-failed",
				"settled outer false writer-fenced r2", "settled inner false writer-fenced r1" })
		end)
	end)
end)

helpers.describe("karabiner variables: the retries of a lease that ended", function()
	helpers.it("cancels the retry that waits when the running child hangs", function()
		with_bridge(function(bridge, world)
			while_encoding(world, 1, "outer", function()
				bridge.set("layer_active", 1)
				world.finish(1, 9)
			end)
			bridge.set("capsword", 1)
			world.forget()
			world.deliver(3)
			helpers.assert_eq(world.take("effects"), { "cancel 3", "terminate 2", "cancel 2",
				"recover A writer-timeout", "stop variable-writer-poison:writer-timeout" })
		end)
	end)

	helpers.it("drops a fence retry armed while the lease was read again", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.stop_plan[1] = false
			world.deliver(1)
			world.status_plan[world.status_calls + 1] = function()
				world.stops[1](false, "silent")
				return "active", { token = TOKEN_B }
			end
			world.cancel_plan[2] = false
			world.forget()
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { "arm 3 for 0.25 s", "cancel 3" })
			helpers.assert_eq(holds(world.take("lines"),
				"error: Could not cancel Karabiner variable fence retry timer; retaining the exact handle for retry: false"),
				true)
			world.deliver(3)
			helpers.assert_eq(#world.stops, 1)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Lease Replaced =======
-- =================================
-- =================================

--- Launches « outer » for A while B becomes the lease and runs `inner`.
local function with_replaced(payload, inner, scenario)
	with_bridge(function(bridge, world)
		while_encoding(world, 1, payload, function()
			world.token = TOKEN_B
			inner(bridge, world)
			world.forget()
		end)
		bridge.set("capsword", 1, world.settles("outer"))
		scenario(bridge, world)
	end)
end

--- Makes the state that waited fail to launch after `meanwhile` ran.
--- @return table effects, table lines What followed.
local function after_failed_launch(bridge, world, meanwhile)
	bridge.set("layer_active", 1)
	bridge.set("capsword", 1, world.settles("waiting"))
	while_encoding(world, 2, "", function()
		meanwhile()
		world.forget()
	end)
	world.finish(1, 0)
	return world.take("effects"), world.take("lines")
end

helpers.describe("karabiner variables: a lease replaced during a launch", function()
	helpers.it("leaves the running, the waiting and the known state of the new lease alone", function()
		with_replaced("", function(bridge, world)
			bridge.set("capsword", 1, world.settles("running"))
			bridge.set("layer_active", 1, world.settles("waiting"))
		end, function(bridge, world)
			helpers.assert_eq(world.take("effects"), { "recover A encode-failed", "settled outer false writer-fenced r2" })
			helpers.assert_eq({ bridge.capsword_known_active(), bridge.capsword_revision() }, { true, 4 })
			world.finish(1, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "settled running true written r4",
				"spawn 2" .. SPAWN .. "ergopti_layer_active_B=1", "arm 2 for 5.00 s", "start 2" })
		end)
	end)

	helpers.it("discards a failed state when the new lease already waits for its retry", function()
		with_replaced("outer", function(bridge, world)
			bridge.set("layer_active", 1)
			world.finish(1, 9)
		end, function(_, world)
			world.forget()
			world.finish(2, 9)
			helpers.assert_eq(world.take("effects"), { "cancel 3", "settled outer false generation-retired r2" })
			helpers.assert_eq(holds(world.take("lines"),
				"debug: Discarding failed writer state superseded by a newer lease generation."), true)
			world.deliver(2)
			helpers.assert_eq(world.take("effects")[1], "spawn 3" .. SPAWN .. "ergopti_layer_active_B=1")
		end)
	end)
end)

helpers.describe("karabiner variables: a waiting state that cannot launch any more", function()
	helpers.it("discards a waiting state that cannot launch when the new lease already writes", function()
		with_bridge(function(bridge, world)
			local effects, lines = after_failed_launch(bridge, world, function()
				world.token = TOKEN_B
				bridge.set("layer_active", 2)
			end)
			helpers.assert_eq(effects, { "settled waiting false generation-retired r2" })
			helpers.assert_eq(lines[#lines],
				"debug: Discarding failed writer state superseded by the active lease generation.")
		end)
	end)

	helpers.it("discards it when the new lease already waits for its retry", function()
		with_bridge(function(bridge, world)
			local effects, lines = after_failed_launch(bridge, world, function()
				world.token = TOKEN_B
				bridge.set("layer_active", 2)
				world.finish(2, 9)
			end)
			helpers.assert_eq(effects, { "settled waiting false generation-retired r2" })
			helpers.assert_eq(lines[#lines],
				"debug: Discarding failed writer state superseded by a newer lease generation.")
		end)
	end)

	helpers.it("says nothing more of a waiting state whose lease ended", function()
		with_bridge(function(bridge, world)
			local effects, lines = after_failed_launch(bridge, world, function()
				bridge.set("layer_active", 2)
				world.deliver(2)
			end)
			helpers.assert_eq(effects, { "settled waiting false writer-fenced r2" })
			helpers.assert_eq(lines, { "error: Could not encode Karabiner variable state: " })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Shared Retry =======
-- ===============================
-- ===============================

--- Fails « outer » behind a newer value of the same name, whose arrival settles it.
local function with_superseding_failure(on_superseded, scenario)
	with_bridge(function(bridge, world)
		while_encoding(world, 1, "outer", function()
			bridge.set("capsword", 2)
			bridge.set("capsword", 3)
		end)
		bridge.set("capsword", 1, world.settles("outer", function() on_superseded(bridge, world) end))
		world.forget()
		world.finish(2, 9)
		scenario(bridge, world)
	end)
end

helpers.describe("karabiner variables: failures that share one retry", function()
	helpers.it("writes the failed and the waiting state together", function()
		with_bridge(function(bridge, world)
			bridge.set("layer_active", 1)
			bridge.set("capsword", 1)
			world.finish(1, 9)
			world.forget()
			world.deliver(2)
			helpers.assert_eq(world.take("effects")[1],
				"spawn 2" .. SPAWN .. "ergopti_capsword_A=1,ergopti_layer_active_A=1")
		end)
	end)

	helpers.it("keeps the retry already armed for the same lease", function()
		with_bridge(function(bridge, world)
			while_encoding(world, 1, "outer", function()
				bridge.set("layer_active", 1)
				world.finish(1, 9)
			end)
			bridge.set("capsword", 1)
			world.forget()
			world.finish(2, 9)
			helpers.assert_eq(world.take("effects"), { "cancel 3" })
			world.deliver(2)
			helpers.assert_eq(world.take("effects")[1],
				"spawn 3" .. SPAWN .. "ergopti_capsword_A=1,ergopti_layer_active_A=1")
		end)
	end)

	helpers.it("ignores the watchdog of a refused start once its retry runs", function()
		with_bridge(function(bridge, world)
			world.start_plan[2] = false
			bridge.set("layer_active", 1)
			bridge.set("capsword", 1, world.settles("second"))
			world.finish(1, 0)
			world.deliver(3)
			world.forget()
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), {})
			world.finish(3, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 4", "settled second true written r2" })
		end)
	end)
end)

helpers.describe("karabiner variables: a failure that a newer value supersedes", function()
	helpers.it("adds the state its callback writes to the retry, without a second child", function()
		with_superseding_failure(function(bridge) bridge.set("layer_active", 1) end, function(_, world)
			helpers.assert_eq(world.take("effects"),
				{ "cancel 2", "settled outer false superseded r2", "arm 3 for 0.25 s" })
			world.deliver(3)
			helpers.assert_eq(world.take("effects")[1],
				"spawn 3" .. SPAWN .. "ergopti_capsword_A=3,ergopti_layer_active_A=1")
		end)
	end)

	helpers.it("arms no retry for a lease its callback replaced", function()
		for _, write in ipairs({ true, false }) do
			with_superseding_failure(function(bridge, world)
				world.token = TOKEN_B
				if write then bridge.set("layer_active", 1) else bridge.capsword_revision() end
			end, function(bridge, world)
				helpers.assert_eq(world.take("effects"), { "cancel 2", "settled outer false superseded r2" })
				bridge.set("nav_repeat_count", 1)
				helpers.assert_eq(world.take("effects")[1], "spawn 3" .. SPAWN
					.. (write and "ergopti_layer_active_B=1," or "") .. "ergopti_nav_repeat_count_B=1")
			end)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Callback Changes =======
-- ===================================
-- ===================================

helpers.describe("karabiner variables: a callback that changes the lease or the queue", function()
	helpers.it("counts no waiting state when its callback already started it", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, function() world.finish(1, 0) end)
			world.forget()
			bridge.set("capsword", 0)
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines], "debug: Coalesced pending Karabiner state (0 value(s)).")
		end)
	end)

	helpers.it("waits for the retry of the former lease when a callback returns to it", function()
		with_bridge(function(bridge, world)
			local accepted
			bridge.set("capsword", 1, function()
				world.token = TOKEN_A
				accepted = bridge.set("layer_active", 5, world.settles("returned"))
			end)
			world.finish(1, 9)
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0) }, { false, nil })
			helpers.assert_eq({ accepted, world.take("effects") }, { true, {} })
			world.deliver(2)
			world.finish(2, 0)
			local effects = world.take("effects")
			helpers.assert_eq({ effects[1], effects[#effects] },
				{ "spawn 2" .. SPAWN .. "ergopti_layer_active_A=5", "settled returned true written r1" })
		end)
	end)
end)
