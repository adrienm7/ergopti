--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_refusals.lua

--- ==============================================================================
--- MODULE: Karabiner Variable Writes Are Refused One Operand At A Time
--- DESCRIPTION:
--- A gesture may write one of the driver's own variables, and only while its exact
--- lease accepts input. Each refusal names what was wrong, starts no child, calls
--- no callback and allocates no revision.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local TOKEN_A, TOKEN_B = Fixture.TOKEN_A, Fixture.TOKEN_B
local with_bridge = Fixture.with_bridge
-- The messages keep the name the application had when they were written.
local FORMER_NAME = Identifiers.macos_former.bundle:gsub("%.app$", "")

--- Asserts that one write is refused with this single line and no effect.
--- @param line string The complete log line, with its level.
--- @param name any Variable name.
--- @param value any Variable value.
--- @param prepare function|nil fn(world, bridge) before the write.
--- @param callback any Settlement callback.
local function assert_refused(line, name, value, prepare, callback)
	with_bridge(function(bridge, world)
		if prepare then prepare(world, bridge) end
		world.forget()
		local results = table.pack(bridge.set(name, value, callback))
		helpers.assert_eq(results, { false, nil, n = 2 })
		helpers.assert_eq(world.take("lines"), { line })
		helpers.assert_eq(world.take("effects"), {})
	end)
end





-- ==================================
-- ==================================
-- ======= 1/ Request Refused =======
-- ==================================
-- ==================================

helpers.describe("karabiner variables: a request the driver cannot own", function()
	helpers.it("names the missing or empty variable name", function()
		local line = "error: set(): variable name must be a non-empty string — nothing written."
		for _, name in ipairs({ 7, false, {}, "" }) do assert_refused(line, name, 1) end
		assert_refused(line, nil, 1)
	end)

	helpers.it("names the variable whose callback cannot be called", function()
		assert_refused("error: set(): callback for 'capsword' must be a function or nil — nothing written.",
			"capsword", 1, nil, "done")
	end)

	helpers.it("tells a generation name from a personal one", function()
		assert_refused("error: set(): 'ergopti_mode_x' is already generation-scoped — logical writers cannot claim it.",
			"ergopti_mode_x", 1)
		assert_refused(
			"error: set(): 'personal_layer' is not an " .. FORMER_NAME .. " runtime variable — personal state is untouched.",
			"personal_layer", 1)
	end)

	helpers.it("names the type Karabiner cannot hold", function()
		local line = "error: set(): value for 'capsword' must be a number or string, got %s — nothing written."
		assert_refused(line:format("boolean"), "capsword", true)
		assert_refused(line:format("nil"), "capsword", nil)
		assert_refused(line:format("table"), "capsword", {})
	end)

	helpers.it("accepts a number and a string", function()
		for _, value in ipairs({ 2, "word" }) do
			with_bridge(function(bridge, world)
				helpers.assert_eq({ bridge.set("layer_active", value) }, { true, 1 })
				helpers.assert_eq(world.take("effects"), {
					"spawn 1 /test/karabiner_cli --set-variables ergopti_layer_active_A=" .. value,
					"arm 1 for 5.00 s",
					"start 1",
				})
			end)
		end
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Lease Refused =======
-- ================================
-- ================================

--- Plans one lease status for the first or the second reading of a write.
local function on_reading(index, step)
	return function(world) world.status_plan[index] = step end
end

helpers.describe("karabiner variables: a lease that takes no input", function()
	helpers.it("reports the status that raised, at each of its two readings", function()
		assert_refused("error: set(): exact Karabiner lease status failed: status broke — 'capsword' was not written.",
			"capsword", 1, on_reading(1, "throw"))
		assert_refused("error: set(): exact Karabiner lease revalidation failed: status broke",
			"capsword", 1, on_reading(2, "throw"))
	end)

	helpers.it("reports the phase that is neither active nor pausing", function()
		for _, phase in ipairs({ "paused", "idle", "" }) do
			assert_refused("error: set(): exact Karabiner lease is not accepting input (" .. phase
				.. ") — 'capsword' was not written.", "capsword", 1, function(world) world.phase = phase end)
			assert_refused("error: set(): exact Karabiner lease stopped accepting input during validation ("
				.. phase .. ").", "capsword", 1, on_reading(2, function() return phase, { token = TOKEN_A } end))
		end
	end)

	helpers.it("accepts a pause that is only under way at the second reading", function()
		with_bridge(function(bridge, world)
			world.status_plan[2] = function() return "pausing", { token = TOKEN_A } end
			helpers.assert_eq({ bridge.set("capsword", 1) }, { true, 2 })
		end)
	end)

	helpers.it("refuses a snapshot without a usable token", function()
		local line = "error: set(): exact Karabiner lease generation changed during validation."
		for _, snapshot in ipairs({ false, "text", {}, { token = "short" }, { token = TOKEN_A:upper() } }) do
			assert_refused(line, "capsword", 1, on_reading(1, function() return "active", snapshot end))
		end
	end)

	helpers.it("names both tokens when the lease changed between the readings", function()
		local line = "error: set(): exact Karabiner lease changed from A to %s during validation."
		assert_refused(line:format("B"), "capsword", 1,
			on_reading(2, function() return "active", { token = TOKEN_B } end))
		assert_refused(line:format("short"), "capsword", 1,
			on_reading(2, function() return "active", { token = "short" } end))
		assert_refused(line:format("nil"), "capsword", 1,
			on_reading(2, function() return "active", "text" end))
	end)

	helpers.it("adopts the valid token that replaced the first one", function()
		with_bridge(function(bridge, world)
			world.status_plan[2] = function() return "active", { token = TOKEN_B } end
			bridge.set("capsword", 1)
			-- One revision for A, one for B: the watcher of B is the one that may report.
			helpers.assert_eq({ bridge.observe_capsword_state(1, TOKEN_A) }, { false, 2 })
			world.token = TOKEN_B
			helpers.assert_eq({ bridge.observe_capsword_state(1, TOKEN_B) }, { true, 3 })
		end)
	end)

	helpers.it("keeps the first token when the second one is not a token", function()
		with_bridge(function(bridge, world)
			world.status_plan[2] = function() return "active", { token = "short" } end
			bridge.set("capsword", 1)
			helpers.assert_eq({ bridge.observe_capsword_state(1, TOKEN_A) }, { true, 2 })
		end)
	end)

	helpers.it("names the poisoned token", function()
		assert_refused("error: set(): exact Karabiner lease A is poisoned — 'layer_active' was not written.",
			"layer_active", 1, function(world, bridge)
				bridge.set("capsword", 1)
				world.deliver(1)
			end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Recovery Observer =======
-- ====================================
-- ====================================

helpers.describe("karabiner variables: the recovery observer", function()
	helpers.it("refuses what cannot be called and what does not own recovery", function()
		with_bridge(function(bridge, world)
			local owner, stranger = function() end, function() end
			helpers.assert_eq(bridge.set_recovery_observer("owner"), false)
			helpers.assert_eq(bridge.set_recovery_observer(owner), true)
			helpers.assert_eq(bridge.clear_recovery_observer(stranger), false)
			helpers.assert_eq(bridge.clear_recovery_observer(nil), false)
			helpers.assert_eq(bridge.clear_recovery_observer(owner), true)
			helpers.assert_eq(bridge.clear_recovery_observer(owner), false)
			-- Nothing is registered any more: an absent observer owns nothing either.
			helpers.assert_eq(bridge.clear_recovery_observer(nil), false)
			local refused = "error: clear_recovery_observer(): observer does not own recovery."
			helpers.assert_eq(world.take("lines"), {
				"error: set_recovery_observer(): observer must be a function.", refused, refused, refused, refused,
			})
		end)
	end)

	helpers.it("fences a poisoned lease without an observer and says that nobody recovers it", function()
		with_bridge(function(bridge, world)
			bridge.set_recovery_observer(error)
			bridge.clear_recovery_observer(error)
			bridge.set("capsword", 1)
			world.forget()
			world.deliver(1)
			helpers.assert_eq(world.take("lines"), {
				"error: Karabiner variable writer timed out after 5.0 s; fencing exact lease A.",
				"error: Karabiner variable writer poisoned exact lease A: writer-timeout",
				"error: Karabiner variable writer has no recovery observer for poisoned lease A.",
			})
			helpers.assert_eq(world.take("effects"),
				{ "cancel 1", "terminate 1", "stop variable-writer-poison:writer-timeout" })
		end)
	end)

	helpers.it("fences a poisoned lease whose observer raised", function()
		with_bridge(function(bridge, world)
			bridge.set_recovery_observer(function() error("observer broke", 0) end)
			bridge.set("capsword", 1)
			world.forget()
			world.deliver(1)
			helpers.assert_eq(world.take("lines")[3],
				"error: Karabiner variable-writer recovery observer threw: observer broke")
			helpers.assert_eq(#world.stops, 1)
		end)
	end)
end)
