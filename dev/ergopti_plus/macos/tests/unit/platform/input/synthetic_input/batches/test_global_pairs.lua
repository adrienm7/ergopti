--- tests/unit/platform/input/synthetic_input/batches/test_global_pairs.lua

--- ==============================================================================
--- MODULE: Synthetic Global Key Pairs
--- DESCRIPTION:
--- Posts loopback and selftest keys as independent Quartz events. A refused pair is
--- cancelled with its marks, a pair revoked before its press is never posted, and a
--- release that Quartz refuses is retried until the key is up.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local SELFTEST = "adapters.synthetic_input.emit_selftest_key_stroke: "


--- Asserts that a refused pair left no key, mark or timer.
--- @param world table Batches world.
--- @param case string Case name.
local function assert_nothing_left(world, case)
	world.settle()
	helpers.assert_eq(world.fixture.key_posts, 0, case .. " must post no key")
	helpers.assert_eq(world.input.stats().records, 0, case .. " must leave no mark")
	world.assert_idle(case .. " must leave nothing behind")
end


helpers.describe("synthetic input batches: global key pairs", function()
	helpers.it("waits one owner tick, then posts the press and the release", function()
		Batches.run(function(world)
			local record = world.open()
			helpers.assert_eq(world.input.emit_loopback_key_stroke({}, "f16", nil, record.tx), true, "the pair is accepted")
			helpers.assert_eq(world.input.stats().pending_loopbacks, 1, "the pair waits for its tick")
			helpers.assert_eq(world.fixture.key_posts, 0, "nothing is posted on the caller's stack")
			world.input.seal(record.tx)
			helpers.assert_eq(world.fixture.fire_next_timer(), world.input.PERIODIC_OWNER_TICK_SEC, "the owner tick is the wake")
			helpers.assert_eq(#world.fixture.key_attempts, 2, "one tick posts the whole pair")
			world.settle()
			helpers.assert_eq(record.dispatches[1] .. record.completions[1], "dispatchedcomplete", "the pair completes")
			world.assert_idle("a posted pair leaves nothing behind")
		end)
	end)

	helpers.it("never posts a pair whose transaction failed before the tick", function()
		Batches.run(function(world)
			local record = world.open()
			world.input.emit_loopback_key_stroke({}, "f16", 0, record.tx)
			world.input.fail(record.tx, "producer broke")
			world.input.seal(record.tx)
			assert_nothing_left(world, "a revoked pair")
			helpers.assert_eq(record.dispatches[1], "failed", "the pair must end failed")
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
			helpers.assert_eq(record.tx.failure, "loopback publication is no longer current", "the pair names its refusal")
		end)
	end)

	helpers.it("names the native error of a pair that Quartz refused", function()
		Batches.run(function(world)
			local record = world.open()
			world.input.emit_loopback_key_stroke({}, "f16", 0, record.tx)
			world.input.seal(record.tx)
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "an uncertain press must fail the transaction")
			helpers.assert_contains(record.tx.failure, "key post exploded", "the cause must be kept")
			world.assert_one_line("error", "key post exploded", "the cause is reported")
			helpers.assert_eq(#world.fixture.key_attempts, 2, "the release must still be posted")
		end, { key_post_throw_at = 1 })
	end)
end)


helpers.describe("synthetic input batches: global key pairs that cannot start", function()
	helpers.it("answers false and cancels when no timer can carry the pair", function()
		local emitters = {
			loopback = function(input) return input.emit_loopback_key_stroke({}, "f16", 0) end,
			selftest = function(input) return input.emit_selftest_key_stroke({}, "a") end,
		}
		for name, emit in pairs(emitters) do
			Batches.run(function(world)
				world.fixture.fail_next_timer_new = true
				helpers.assert_eq(emit(world.input), false, "a " .. name .. " pair without a timer must be refused")
				assert_nothing_left(world, "a refused " .. name .. " pair")
			end)
		end
		Batches.run(function(world)
			local record = world.open()
			world.fixture.fail_next_timer_new = true
			world.input.emit_loopback_key_stroke({}, "f16", 0, record.tx)
			world.settle()
			helpers.assert_eq(#record.completions, 1, "a refused pair must end the caller's transaction")
		end)
	end)

	helpers.it("raises, cancels and keeps the cause when the pair cannot be built", function()
		for refused_index = 1, 2 do
			Batches.run(function(world)
				local record = world.open()
				Batches.assert_refused("newKeyEvent exploded", "a pair Quartz cannot build",
					world.input.emit_loopback_key_stroke, {}, "f16", 0, record.tx)
				helpers.assert_contains(record.tx.failure, "newKeyEvent exploded", "the cause must be kept")
				assert_nothing_left(world, "a pair that cannot be built")
				helpers.assert_eq(record.completions[1], "cancelled", "the transaction must be cancelled")
			end, { new_key_event_throw_at = refused_index })
		end
	end)

	helpers.it("reports a cancellation that fails after a broken pair, under its emitter", function()
		local emitters = {
			["loopback key-stroke"] = function(input) return input.emit_loopback_key_stroke({}, "f16", 0) end,
			["selftest key-stroke"] = function(input) return input.emit_selftest_key_stroke({}, "a") end,
		}
		for label, emit in pairs(emitters) do
			Batches.run(function(world)
				world.input.cancel = function() error("cancel unavailable", 0) end
				Batches.assert_refused("newKeyEvent exploded", label, emit, world.input)
				world.settle()
				world.assert_one_line("error", "Cannot cancel failed " .. label .. " transaction", "the emitter is named")
			end, { new_key_event_throw_at = 1 })
		end
	end)
end)


helpers.describe("synthetic input batches: selftest keys", function()
	helpers.it("explains every misuse", function()
		Batches.run(function(world)
			local emit = world.input.emit_selftest_key_stroke
			for _, modifiers in ipairs({ "shift", 5 }) do
				Batches.assert_refused(SELFTEST .. "modifiers must be a table", "malformed modifiers", emit, modifiers, "a")
			end
			Batches.assert_refused(SELFTEST .. "key must be a string or number", "a missing key", emit, {}, nil)
			Batches.assert_refused(SELFTEST .. "key must be a string or number", "a malformed key", emit, {}, true)
			world.input.enter_callback()
			Batches.assert_refused(SELFTEST .. "selftest keys are posted outside every eventtap callback",
				"a key inside a callback", emit, {}, "a")
			world.input.leave_callback()
			helpers.assert_eq(world.input.stats().generation, 0, "a refused key must open no transaction")
		end)
	end)

	helpers.it("posts a named key or a key code as a replacement that is no loopback", function()
		for _, key in ipairs({ "a", 12 }) do
			Batches.run(function(world)
				helpers.assert_eq(world.input.emit_selftest_key_stroke({ "shift" }, key), true, "the key is accepted")
				world.settle()
				for index, phase in ipairs({ "down", "up" }) do
					local event = world.fixture.key_attempts[index]
					local mark = world.provenance_of(event)
					helpers.assert_eq(event.key, key, "the posted key is the requested one")
					helpers.assert_nil(event.unicode, "it is posted as a key, not as text")
					helpers.assert_eq(event.modifiers[1], "shift", "its modifiers travel with it")
					helpers.assert_eq(mark.phase, phase, "the press comes before the release")
					helpers.assert_eq(mark.selftest, true, "the selftest class must be marked")
					helpers.assert_eq(mark.loopback, false, "a selftest key is no loopback")
					helpers.assert_eq(mark.effect, "replacement", "a selftest key is no action")
					helpers.assert_eq(mark.owner, "field_run.selftest", "its producer is the field run")
				end
				helpers.assert_eq(world.input.stats().action_handoffs, 0, "no consumer may drop its typed word")
				world.assert_idle("a posted key closes its transaction")
			end)
		end
	end)
end)
