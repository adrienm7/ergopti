--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_capsword.lua

--- ==============================================================================
--- MODULE: What The Driver Knows Of CapsWord
--- DESCRIPTION:
--- The CapsWord watcher reads the newest known state and its revision, reports
--- what Karabiner did, and clears a state this driver turned on. A state of
--- another lease, a refused report and a refused write change nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local TOKEN_A, TOKEN_B = Fixture.TOKEN_A, Fixture.TOKEN_B
local TOKEN_C = ("c"):rep(32)
local with_bridge = Fixture.with_bridge

--- Reads the known state and its revision together.
local function known(bridge)
	return { bridge.capsword_known_active(), bridge.capsword_revision() }
end





-- ===========================
-- ===========================
-- ======= 1/ Revision =======
-- ===========================
-- ===========================

helpers.describe("karabiner variables: the CapsWord revision", function()
	helpers.it("starts at zero and moves once for each lease it meets", function()
		with_bridge(function(bridge, world)
			world.token = nil
			helpers.assert_eq(bridge.capsword_revision(), 0)
			world.token = TOKEN_A
			helpers.assert_eq({ bridge.capsword_revision(), bridge.capsword_revision() }, { 1, 1 })
			world.token = TOKEN_B
			helpers.assert_eq(bridge.capsword_revision(), 2)
			helpers.assert_eq(world.take("lines"), {})
		end)
	end)

	helpers.it("keeps the last revision when the status raises or has no token", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.forget()
			world.status_plan = { [3] = "throw", [4] = function() return "active", "text" end }
			helpers.assert_eq({ bridge.capsword_revision(), bridge.capsword_revision() }, { 2, 2 })
			helpers.assert_eq(world.take("lines"),
				{ "error: capsword_revision(): exact Karabiner lease status failed: status broke" })
		end)
	end)

	helpers.it("says that the lease changed while the former writes were retired", function()
		with_bridge(function(bridge, world)
			bridge.set("layer_active", 1, function()
				world.token = TOKEN_C
				bridge.set("layer_active", 2)
			end)
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq(bridge.capsword_revision(), 2)
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines],
				"error: capsword_revision(): lease generation changed during synchronization.")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Observed States =======
-- ==================================
-- ==================================

helpers.describe("karabiner variables: a CapsWord state the watcher reports", function()
	helpers.it("records on and off without a write", function()
		with_bridge(function(bridge, world)
			bridge.capsword_revision()
			helpers.assert_eq({ bridge.observe_capsword_state(1, TOKEN_A) }, { true, 2 })
			helpers.assert_eq(known(bridge), { true, 2 })
			helpers.assert_eq({ bridge.observe_capsword_state(0, TOKEN_A) }, { true, 3 })
			helpers.assert_eq(known(bridge), { false, 3 })
			helpers.assert_eq(world.take("effects"), {})
		end)
	end)

	helpers.it("refuses every report but on or off from the live lease", function()
		local function answers(phase, snapshot)
			return function() return phase, snapshot end
		end
		for _, case in ipairs({
			{ 2, TOKEN_A }, { "1", TOKEN_A }, { nil, TOKEN_A },
			{ 1, "short" }, { 1, TOKEN_B },
			{ 1, TOKEN_A, "throw" },
			{ 1, TOKEN_A, answers("pausing", { token = TOKEN_A }) },
			{ 1, TOKEN_A, answers("active", "text") },
			{ 1, TOKEN_A, answers("active", { token = TOKEN_B }) },
		}) do
			with_bridge(function(bridge, world)
				bridge.capsword_revision()
				world.status_plan[2] = case[3]
				helpers.assert_eq({ bridge.observe_capsword_state(case[1], case[2]) }, { false, 1 })
				helpers.assert_eq(bridge.capsword_known_active(), false)
			end)
		end
	end)

	helpers.it("refuses a report without a token before any lease was met", function()
		with_bridge(function(bridge, world)
			world.token = nil
			helpers.assert_eq({ bridge.observe_capsword_state(1, nil) }, { false, 0 })
		end)
	end)

	helpers.it("refuses the report of a poisoned lease", function()
		with_bridge(function(bridge, world)
			bridge.set("layer_active", 1)
			world.deliver(1)
			helpers.assert_eq({ bridge.observe_capsword_state(1, TOKEN_A) }, { false, 2 })
			helpers.assert_eq(bridge.capsword_known_active(), false)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Refused Write =======
-- ================================
-- ================================

helpers.describe("karabiner variables: the known state after a refused write", function()
	helpers.it("keeps the state that was known on the same lease", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.finish(1, 0)
			world.start_plan[2] = false
			helpers.assert_eq({ bridge.set("capsword", 0) }, { false, 3 })
			helpers.assert_eq(known(bridge), { true, 3 })
		end)
	end)

	helpers.it("knows nothing when the known state belonged to the former lease", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.finish(1, 0)
			world.start_plan[2] = false
			world.token = TOKEN_B
			helpers.assert_eq({ bridge.set("capsword", 1) }, { false, 4 })
			helpers.assert_eq(known(bridge), { false, 4 })
		end)
	end)

	helpers.it("keeps the newer state its own callback wrote", function()
		with_bridge(function(bridge, world)
			world.start_plan[1] = false
			helpers.assert_eq({ bridge.set("capsword", 0, function() bridge.set("capsword", 1) end) }, { false, 2 })
			helpers.assert_eq(known(bridge), { true, 3 })
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 4/ Clear =======
-- ========================
-- ========================

helpers.describe("karabiner variables: clearing a CapsWord this driver turned on", function()
	helpers.it("writes zero once and settles its callback", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.finish(1, 0)
			world.forget()
			helpers.assert_eq({ bridge.supersede_capsword_activation(world.settles("clear")) }, { true, 3 })
			helpers.assert_eq({ bridge.supersede_capsword_activation() }, { false, 3 })
			world.finish(2, 0)
			helpers.assert_eq(world.take("effects"), {
				"spawn 2 /test/karabiner_cli --set-variables ergopti_capsword_A=0", "arm 2 for 5.00 s", "start 2",
				"cancel 2", "settled clear true written r3",
			})
		end)
	end)

	helpers.it("explains the refusals the watcher cannot see and writes nothing", function()
		for _, case in ipairs({
			{ "done", nil, { "error: supersede_capsword_activation(): callback must be a function or nil." } },
			{ nil, "throw", { "error: supersede_capsword_activation(): lease status failed: status broke" } },
			{ nil, function() return "active", "text" end, {} },
			{ nil, function() return "active", { token = "short" } end, {} },
		}) do
			with_bridge(function(bridge, world)
				bridge.set("capsword", 1)
				world.forget()
				world.status_plan[3] = case[2]
				helpers.assert_eq({ bridge.supersede_capsword_activation(case[1]) }, { false, 2 })
				helpers.assert_eq(world.take("lines"), case[3])
				helpers.assert_eq(world.take("effects"), {})
			end)
		end
	end)

	helpers.it("answers the current revision when the paused lease refuses the clear", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.phase = "paused"
			helpers.assert_eq({ bridge.supersede_capsword_activation() }, { false, 2 })
		end)
	end)

	helpers.it("answers the refused clear's own revision", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.finish(1, 0)
			world.start_plan[2] = false
			helpers.assert_eq({ bridge.supersede_capsword_activation() }, { false, 3 })
		end)
	end)

	helpers.it("says that the lease changed while the former writes were retired", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, function()
				world.token = TOKEN_C
				bridge.set("capsword", 1)
			end)
			world.token = TOKEN_B
			world.forget()
			helpers.assert_eq({ bridge.supersede_capsword_activation() }, { false, 4 })
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines],
				"error: supersede_capsword_activation(): lease generation changed during synchronization.")
			helpers.assert_eq(bridge.capsword_known_active(), true)
		end)
	end)
end)
