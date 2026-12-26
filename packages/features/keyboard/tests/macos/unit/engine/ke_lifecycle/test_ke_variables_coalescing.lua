--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_coalescing.lua

--- ==============================================================================
--- MODULE: Karabiner Writes That Wait Behind Another
--- DESCRIPTION:
--- One child runs at a time. States that arrive meanwhile share the next child,
--- newest value first, and only within one lease: a new lease ends the writes of
--- the former one and never replays them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local TOKEN_B = Fixture.TOKEN_B
local TOKEN_C = ("c"):rep(32)
local with_bridge = Fixture.with_bridge
local SPAWN = " /test/karabiner_cli --set-variables "

local function coalesced(count)
	return ("debug: Coalesced pending Karabiner state (%d value(s))."):format(count)
end

--- Keeps the lines that do not only announce a queued write.
local function without_queued(lines)
	local kept = {}
	for _, line in ipairs(lines) do
		if not line:find("^debug: Queued ") then kept[#kept + 1] = line end
	end
	return kept
end





-- ====================================
-- ====================================
-- ======= 1/ Shared Next Child =======
-- ====================================
-- ====================================

helpers.describe("karabiner variables: states waiting behind one child", function()
	helpers.it("shares the next child and settles each value once", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("on"))
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0, world.settles("off")) }, { true, 3 })
			helpers.assert_eq({ bridge.set("layer_active", 1, world.settles("layer")) }, { true, 1 })
			helpers.assert_eq({ bridge.set("capsword", 1, world.settles("again")) }, { true, 4 })
			helpers.assert_eq(world.take("effects"),
				{ "settled on false superseded r2", "settled off false superseded r3" })
			helpers.assert_eq(without_queued(world.take("lines")), { coalesced(1), coalesced(2), coalesced(2) })
			world.finish(1, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 1",
				"spawn 2" .. SPAWN .. "ergopti_capsword_A=1,ergopti_layer_active_A=1", "arm 2 for 5.00 s", "start 2" })
			world.forget()
			world.finish(2, 0)
			helpers.assert_eq(world.take("effects"),
				{ "cancel 2", "settled again true written r4", "settled layer true written r1" })
			helpers.assert_eq(world.take("lines"),
				{ "debug: Serialized Karabiner variable write completed (2 value(s))." })
		end)
	end)

	helpers.it("keeps the newer waiting value when the running child fails", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			bridge.set("capsword", 0)
			bridge.set("layer_active", 1)
			world.forget()
			world.finish(1, 9)
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "arm 2 for 0.25 s",
				"spawn 2" .. SPAWN .. "ergopti_capsword_A=0,ergopti_layer_active_A=1", "arm 3 for 5.00 s", "start 2" })
		end)
	end)

	helpers.it("adds a new state to the retry instead of racing it", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("on"))
			world.finish(1, 9)
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0) }, { true, 3 })
			helpers.assert_eq({ bridge.set("layer_active", 1) }, { true, 1 })
			helpers.assert_eq(world.take("effects"), { "settled on false superseded r2" })
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), {
				"spawn 2" .. SPAWN .. "ergopti_capsword_A=0,ergopti_layer_active_A=1", "arm 3 for 5.00 s", "start 2" })
		end)
	end)

	helpers.it("publishes the newest state before the superseded callback writes again", function()
		with_bridge(function(bridge, world)
			bridge.set("layer_active", 1)
			bridge.set("capsword", 1, world.settles("first", function() bridge.set("capsword", 5) end))
			bridge.set("capsword", 2, world.settles("second"))
			world.finish(1, 0)
			local effects = world.take("effects")
			helpers.assert_eq(effects[#effects - 2], "spawn 2" .. SPAWN .. "ergopti_capsword_A=5")
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Lease Change =======
-- ===============================
-- ===============================

--- Installs a third lease from a settlement callback, the way a reload can.
local function install_third(bridge, world, continue)
	return function()
		world.token = TOKEN_C
		bridge.set("layer_active", 7)
		if continue then continue() end
	end
end

local CHANGED = "error: set(): exact Karabiner lease generation changed during validation."

helpers.describe("karabiner variables: a new lease ends the former writes", function()
	helpers.it("retires the running and the waiting state, then starts its own", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("running"))
			bridge.set("layer_active", 1, world.settles("waiting"))
			world.forget()
			world.token = TOKEN_B
			helpers.assert_eq({ bridge.set("layer_active", 0) }, { true, 3 })
			helpers.assert_eq(world.take("effects"), { "cancel 1", "terminate 1",
				"settled running false generation-retired r2", "settled waiting false generation-retired r1",
				"spawn 2" .. SPAWN .. "ergopti_layer_active_B=0", "arm 2 for 5.00 s", "start 2" })
			helpers.assert_eq({ bridge.capsword_known_active(), bridge.capsword_revision() }, { false, 3 })
		end)
	end)

	helpers.it("cancels the retry of the former lease and starts without waiting for it", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("failed"))
			world.finish(1, 9)
			world.forget()
			world.token = TOKEN_B
			bridge.set("capsword", 0)
			helpers.assert_eq(world.take("effects"), { "settled failed false generation-retired r2", "cancel 2",
				"spawn 2" .. SPAWN .. "ergopti_capsword_B=0", "arm 3 for 5.00 s", "start 2" })
			world.deliver(2)
			helpers.assert_eq(#world.children, 2)
		end)
	end)
end)

helpers.describe("karabiner variables: a write overtaken by a third lease", function()
	helpers.it("refuses the write whose lease a retired callback replaced", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, install_third(bridge, world))
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0) }, { false, nil })
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines], CHANGED)
			helpers.assert_eq(#world.children, 2)
		end)
	end)

	helpers.it("refuses it as well when the replaced state only waited", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, install_third(bridge, world))
			world.finish(1, 9)
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0) }, { false, nil })
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines], CHANGED)
			helpers.assert_eq(#world.children, 2)
		end)
	end)

	helpers.it("refuses it when the third lease already waits for its own retry", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, install_third(bridge, world, function() world.finish(2, 9) end))
			world.finish(1, 9)
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq({ bridge.set("capsword", 0) }, { false, nil })
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines], CHANGED)
			-- The third lease keeps its retry.
			world.token = TOKEN_C
			world.deliver(#world.timers)
			helpers.assert_eq(#world.children, 3)
		end)
	end)
end)
