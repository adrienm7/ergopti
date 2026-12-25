--- tests/unit/ai/engine/prediction/requests/test_engine_chain_lifecycle.lua

--- ==============================================================================
--- MODULE: Chained Request Lifecycle
--- DESCRIPTION:
--- After an acceptance exactly one request follows: on the F16 signal, or on the
--- fallback timer when the signal is missed. Every refusal, re-entry and
--- suspension leaves either that one path or none, never two.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local eq = helpers.assert_eq

local FETCH = "core.fetch_llm_prediction"
local SUPPRESS = "state.suppress_rescan_keep_buffer"

--- Delivers the chain signal.
--- @param world table
--- @return boolean consumed
local function signal(world) return world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN) end

--- Suspends the driver.
--- @param world table
local function suspend(world) world.engine.set_runtime_guard(function() return false end) end

helpers.describe("chain arming", function()
	World.it("arms one fallback and holds the rescan for as long", {}, function(world)
		eq(world.engine.arm_chain(), true)
		local armed = world.armed()
		eq(#armed, 1)
		eq(armed[1].delay, world.engine.CHAIN_FALLBACK_SEC)
		eq(world.calls_of(SUPPRESS)[1][1], world.engine.CHAIN_FALLBACK_SEC)
		eq(world.engine.is_chain_pending(), true)
		eq(world.engine.has_pending_work(), true)
		eq(world.level_count("error"), 0)
	end)

	World.it("disarms the typing pause", {}, function(world)
		world.engine.start_timer(3)
		eq(world.engine.arm_chain(), true)
		eq(#world.armed(), 1)
	end)

	World.it("replaces the chain before it, waiting or deferred", {}, function(world)
		world.engine.arm_chain()
		eq(world.engine.arm_chain(), true)
		eq(#world.armed(), 1)
		signal(world)
		eq(world.engine.arm_chain(), true)
		eq(#world.armed(), 1)
		eq(world.engine.is_chain_pending(), true)
		world.fire()
		eq(world.count(FETCH), 1)
	end)

	World.it("refuses while suspended or before the engine is initialised", { skip_init = true }, function(world)
		eq(world.engine.arm_chain(), false)
		eq(world.logged("error", "'arm_chain' called before M.init()"), 1)
		world.engine.init(world.state)
		suspend(world)
		eq(world.engine.arm_chain(), false)
		eq(#world.armed(), 0)
	end)
end)

helpers.describe("chain arming refusals", function()
	World.it("refuses while the typing pause cannot be disarmed", {}, function(world)
		world.engine.start_timer(3)
		world.scheduler.cancel = function() return false end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(world.count(SUPPRESS), 0)
	end)

	World.it("refuses while the chain before it cannot be disarmed", {}, function(world)
		world.engine.arm_chain()
		local cancel = world.scheduler.cancel
		world.scheduler.cancel = function() return false end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false, "a refused replacement keeps no intent")
		eq(world.count(SUPPRESS), 1)
		eq(world.logged("error", "prior chain fallback timer remains owned"), 1)
		world.scheduler.cancel = cancel
		world.fire()
		eq(world.count(FETCH), 0, "the disowned fallback asks for nothing")
	end)

	World.it("refuses while the deferred check before it cannot be disarmed", {}, function(world)
		world.engine.arm_chain()
		signal(world)
		world.scheduler.cancel = function() return false end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(world.logged("error", "prior chain dispatch timer remains owned"), 1)
		eq(world.count(SUPPRESS), 1)
	end)

	World.it("refuses without a fallback timer", {}, function(world)
		world.scheduler.after = function() return { timer = nil }, false end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(world.engine.has_pending_work(), false)
		eq(world.count(SUPPRESS), 0)
		eq(world.logged("error", "Chain fallback timer did not commit"), 1)
	end)

	for label, suppress in pairs({
		["is refused"] = function() return false end,
		["raises"] = function() error("no bridge") end,
	}) do
		World.it("rolls back when the rescan hold " .. label, {}, function(world)
			world.state.suppress_rescan_keep_buffer = suppress
			eq(world.engine.arm_chain(), false)
			eq(world.engine.is_chain_pending(), false)
			eq(#world.armed(), 0)
			eq(world.logged("error", "Chain rescan suppression did not commit"), 1)
			eq(world.level_count("error"), 1)
		end)
	end

	World.it("keeps the rolled back fallback inert when it cannot be stopped", {}, function(world)
		world.state.suppress_rescan_keep_buffer = function() return false end
		local cancel = world.scheduler.cancel
		world.scheduler.cancel = function() return false end
		eq(world.engine.arm_chain(), false)
		eq(world.logged("error", "uncommitted chain fallback timer remains owned"), 1)
		eq(signal(world), false)
		world.scheduler.cancel = cancel
		world.fire()
		eq(world.count(FETCH), 0)
	end)
end)

helpers.describe("chain arming overtaken", function()
	World.it("gives way to a reset made during the rescan hold", {}, function(world)
		world.state.suppress_rescan_keep_buffer = function() world.engine.reset(); return true end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(#world.armed(), 0)
	end)

	World.it("gives way to a reset during the rescan hold that cannot stop its timer", {}, function(world)
		local cancel = world.scheduler.cancel
		world.state.suppress_rescan_keep_buffer = function()
			world.scheduler.cancel = function() return false end
			world.engine.reset()
			return true
		end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		world.scheduler.cancel = cancel
		world.fire()
		eq(world.count(FETCH), 0)
	end)

	World.it("gives way to a reset and a chain made while its timer is acquired", {}, function(world)
		local after, inner = world.scheduler.after, nil
		world.scheduler.after = function(delay, fn)
			world.scheduler.after = after
			world.engine.reset()
			inner = world.engine.arm_chain()
			return after(delay, fn)
		end
		eq(world.engine.arm_chain(), false, "the reset revoked this attempt")
		eq(inner, false, "the slot is still being acquired")
		eq(world.engine.is_chain_pending(), false)
		eq(#world.armed(), 0)
	end)

	World.it("gives way to a reset made while its timer is acquired", {}, function(world)
		local after = world.scheduler.after
		world.scheduler.after = function(delay, fn)
			world.scheduler.after = after
			world.engine.reset()
			return after(delay, fn)
		end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(#world.armed(), 0)
	end)

	World.it("gives way to a chain armed during the rescan hold", {}, function(world)
		local inner
		world.state.suppress_rescan_keep_buffer = function()
			world.state.suppress_rescan_keep_buffer = function() return true end
			inner = world.engine.arm_chain()
			return true
		end
		eq(world.engine.arm_chain(), false)
		eq(inner, true)
		eq(world.engine.is_chain_pending(), true, "the newer chain keeps its intent")
		eq(#world.armed(), 1)
		world.fire()
		eq(world.count(FETCH), 1)
	end)

	World.it("gives way to a newer chain when its own rescan hold is refused", {}, function(world)
		world.state.suppress_rescan_keep_buffer = function()
			world.state.suppress_rescan_keep_buffer = function() return true end
			world.engine.arm_chain()
			return false
		end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), true)
		world.fire()
		eq(world.count(FETCH), 1)
	end)
end)

helpers.describe("chain fallback before its commit", function()
	World.it("does not run a fallback delivered during the rescan hold", {}, function(world)
		world.state.suppress_rescan_keep_buffer = function() world.fire(); return true end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false, "no intent survives without its fallback")
		eq(world.count(FETCH), 0)
	end)

	World.it("reports the fallback delivered too early that its native timer keeps", {}, function(world)
		world.state.suppress_rescan_keep_buffer = function()
			local timer = world.armed()[1]
			timer.stop = function() return false end
			timer:fire()
			return true
		end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(world.logged("error", "superseded chain fallback timer remains owned"), 1)
		eq(world.count(FETCH), 0)
	end)

	World.it("keeps no intent when every timer was stopped during the rescan hold", {}, function(world)
		world.state.suppress_rescan_keep_buffer = function() world.scheduler.cancelAll(); return true end
		eq(world.engine.arm_chain(), false)
		eq(world.engine.is_chain_pending(), false)
	end)
end)

helpers.describe("chain fallback", function()
	World.it("asks for the chained request when the signal is missed", {}, function(world)
		world.engine.arm_chain()
		world.fire()
		local sent = world.calls_of(FETCH)
		eq(#sent, 1)
		eq(sent[1][10], true, "a chained request is explicit")
		eq(world.logged("warn", "F16 signal was missed"), 1)
		eq(world.engine.is_chain_pending(), false)
		eq(signal(world), false, "a late signal is not the chain's any more")
	end)

	World.it("runs the check under its own authority, over once it returned", {}, function(world)
		local got
		world.engine.perform_check = function(...)
			got = table.pack(...)
			got.current = got[3]()
			got.pending = world.engine.is_chain_pending()
		end
		world.engine.arm_chain()
		world.fire()
		eq(got[1], true)
		eq(got[2], nil)
		eq(got.current, true)
		eq(got.pending, false)
		eq(got[3](), false)
	end)

	World.it("asks for nothing while suspended, nor after the resume", {}, function(world)
		world.engine.arm_chain()
		suspend(world)
		world.fire()
		world.engine.set_runtime_guard(nil)
		eq(world.count(FETCH), 0)
		eq(world.level_count("warn"), 0)
		eq(world.engine.is_chain_pending(), false)
	end)

	World.it("asks for nothing in live mode", {
		profiles = { basic = { id = "basic", label = "Basic", system_single = "Continue." } },
	}, function(world)
		world.engine.start_live_prompt("basic")
		world.engine.arm_chain()
		world.fire()
		eq(world.count(FETCH), 0)
		eq(world.logged("debug", "no chained request after an acceptance"), 1)
	end)
end)

helpers.describe("chain signal", function()
	World.it("trades the fallback for a check on the next run-loop turn", {}, function(world)
		world.engine.arm_chain()
		eq(signal(world), true)
		eq(world.engine.is_chain_pending(), false)
		eq(world.count(FETCH), 0, "nothing runs inside the event tap")
		local armed = world.armed()
		eq(#armed, 1)
		eq(armed[1].delay, 0)
		eq(world.logged("debug", "chained LLM dispatch committed"), 1)
		world.fire()
		eq(world.count(FETCH), 1)
		eq(world.calls_of(FETCH)[1][10], true)
		eq(world.level_count("warn"), 0)
		eq(world.level_count("error"), 0)
		eq(signal(world), false)
	end)

	World.it("runs the deferred check under its own authority", {}, function(world)
		local current
		world.engine.perform_check = function(_, _, guard) current = guard() end
		world.engine.arm_chain()
		signal(world)
		world.fire()
		eq(current, true)
	end)

	World.it("names the deferred check that raised", {}, function(world)
		world.engine.perform_check = function() error("no context") end
		world.engine.arm_chain()
		signal(world)
		world.fire()
		eq(world.logged("error", "dispatch timer business callback raised"), 1)
	end)

	World.it("ignores other keys, an idle chain and a suspended driver", {}, function(world)
		eq(signal(world), false)
		world.engine.arm_chain()
		eq(world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN + 1), false)
		suspend(world)
		eq(signal(world), false)
		world.engine.set_runtime_guard(nil)
		eq(world.engine.is_chain_pending(), true)
		eq(#world.armed(), 1)
	end)

	World.it("ignores a signal that comes before the chain is committed", {}, function(world)
		local consumed
		world.state.suppress_rescan_keep_buffer = function() consumed = signal(world); return true end
		eq(world.engine.arm_chain(), true)
		eq(consumed, false)
		eq(world.engine.is_chain_pending(), true)
		eq(#world.armed(), 1)
	end)

	World.it("still answers a signal whose fallback was stopped behind its back", {}, function(world)
		world.engine.arm_chain()
		world.scheduler.cancelAll()
		eq(#world.armed(), 0)
		eq(signal(world), true)
		world.fire()
		eq(world.count(FETCH), 1)
	end)
end)

helpers.describe("chain signal with a refusing scheduler", function()
	World.it("keeps the fallback when the check cannot be deferred", {}, function(world)
		world.engine.arm_chain()
		local after = world.scheduler.after
		world.scheduler.after = function() return { timer = nil }, false end
		eq(signal(world), true, "the signal never reaches the application")
		world.scheduler.after = after
		eq(world.logged("error", "F16 dispatch deferral did not commit"), 1)
		eq(world.engine.is_chain_pending(), true)
		world.fire()
		eq(world.count(FETCH), 1)
	end)

	World.it("defers nothing while a refused deferral is still owned", {}, function(world)
		world.engine.arm_chain()
		local after, cancel, asked = world.scheduler.after, world.scheduler.cancel, 0
		world.scheduler.after = function(delay, fn)
			asked = asked + 1
			return after(delay, fn), false
		end
		world.scheduler.cancel = function() return false end
		eq(signal(world), true)
		eq(signal(world), true)
		eq(asked, 1)
		eq(world.logged("error", "prior chain dispatch timer remains owned"), 1)
		world.scheduler.after, world.scheduler.cancel = after, cancel
		world.fire()
		eq(world.count(FETCH), 1, "only the fallback asks")
	end)

	World.it("asks once although the fallback cannot be stopped", {}, function(world)
		world.engine.arm_chain()
		world.scheduler.cancel = function() return false end
		eq(signal(world), true)
		eq(world.engine.is_chain_pending(), false)
		eq(world.logged("error", "superseded chain fallback timer remains owned"), 1)
		eq(world.logged("error", "Superseded chain fallback remains exact cleanup debt"), 1)
		world.fire()
		eq(world.count(FETCH), 1)
	end)

	World.it("asks for nothing when suspended before the deferred turn", {}, function(world)
		world.engine.arm_chain()
		signal(world)
		suspend(world)
		local checked = 0
		world.engine.perform_check = function() checked = checked + 1 end
		world.fire()
		eq(checked, 0)
	end)

	World.it("asks for nothing in live mode", {
		profiles = { basic = { id = "basic", label = "Basic", system_single = "Continue." } },
	}, function(world)
		world.engine.start_live_prompt("basic")
		world.engine.arm_chain()
		eq(signal(world), true)
		world.fire()
		eq(world.count(FETCH), 0)
	end)
end)
