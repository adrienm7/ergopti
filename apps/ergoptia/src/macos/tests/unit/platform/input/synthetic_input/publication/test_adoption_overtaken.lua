--- tests/unit/platform/input/synthetic_input/publication/test_adoption_overtaken.lua

--- ==============================================================================
--- MODULE: Output Canceled While A Physical Key Takes It Over
--- DESCRIPTION:
--- A physical key returns the older queued output to Quartz. Its transaction may
--- be canceled in the same turn: by its own loopback, which the key overtook,
--- by a wait for idle that ends as the key's replay is made, or by the guard of
--- another output taken over with it.
---
--- ROOT CAUSE ENCODED:
--- The output was handed over after its transaction had ended. Its marks were
--- gone, its batch was counted out twice (« transaction batch count underflow »),
--- and a key canceled in between was typed all the same. Each case is RED on
--- that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.core.synthetic_input_fixture")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local assert_eq, with_world = helpers.assert_eq, Publication.with_world

helpers.describe("output taken over by a physical key", function()
	helpers.it("is typed with its marks when its own loopback is overtaken", function()
		with_world(nil, function(world)
			local api, status = world.api, nil
			local tx = api.begin("unit.mixed", "action")
			api.on_complete(tx, function(_, ended) status = ended end)
			api.emit_key_stroke({}, "a", 0, tx)
			api.emit_loopback_key_stroke({}, "f16", 0, tx)
			api.seal(tx)
			local fence = api.claim_physical_fence(world:key("k", true, 40))
			assert_eq({ #fence.events, fence.cancelled_loopbacks }, { 2, 1 })
			for _, event in ipairs(fence.events) do
				assert_eq(api.lookup_tag(event:getProperty(Native.USER_DATA)).owner, "unit.mixed", "the key keeps its mark")
			end
			world:settle()
			assert_eq(status, "cancelled", "the overtaken loopback cancels the action")
			world:assert_quiet("a mixed action")
		end)
	end)

	helpers.it("is left out when it was canceled as the key's replay was made", function()
		with_world({ timer_stop_failures_by_call = { [1] = 1 } }, function(world)
			local api, tx = world.api, nil
			-- The waiter's timer refuses to stop once; the scheduler stops it again,
			-- and tells the waiter, as it makes the timer of the key's replay.
			api.when_idle(function() api.cancel(tx) end)
			world:tick(api.IDLE_WAITER_TICK_SEC)
			local _, canceled = world:deferred("d")
			tx = canceled
			api.defer_consumed_input_action("unit", function() end)
			local fence = api.claim_physical_fence(world:key("k", true, 40))
			assert_eq({ fence.events, #fence.batches, fence.consume_original }, { nil, 0, true })
			world:settle()
			assert_eq(world:posted(), "k:down", "the hand's key alone")
			world:assert_quiet("a canceled output, but for the refused stop said by each layer", 2)
		end)
	end)

	helpers.it("is left out when the guard of a later output canceled it", function()
		local TAKERS = {
			["a physical key"] = function(world) return world.api.claim_physical_fence(world:key("k", true, 40)).events end,
			["a callback's return"] = function(world)
				world.api.enter_callback()
				local _, events = world.api.leave_callback(true)
				return events
			end,
		}
		for name, take in pairs(TAKERS) do
			with_world(nil, function(world)
				local api = world.api
				local first, canceled = world:deferred("a")
				local authority = Publication.authority()
				authority.on_cached = function() api.cancel(canceled) end
				local second = world:deferred("b", { authority = authority })
				assert_eq(#take(world), 2, name .. ": the press and release of the later output alone")
				world:settle()
				assert_eq({ first.status, second.status, api.stats().pending }, { "cancelled", "dispatched", 0 }, name)
				world:assert_quiet(name)
			end)
		end
	end)
end)
