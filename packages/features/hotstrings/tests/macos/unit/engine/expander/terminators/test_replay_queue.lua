--- tests/unit/hotstrings/engine/expander/terminators/test_replay_queue.lua

--- ==============================================================================
--- MODULE: Held terminator queue
--- DESCRIPTION:
--- Which held keys are replayed, in what order and when: the replacement's
--- terminal proof, the paste settle gap, the forced flush and the revocation
--- of keys whose target window was lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.terminator_replay_world")

local function case(name, body, options)
	helpers.it(name, function() world.with(options, body) end)
end

local function reservations_of(...)
	local list = {}
	for index, held in ipairs({ ... }) do list[index] = held.reservation end
	return list
end

local function same_list(actual, expected)
	helpers.assert_eq(#actual, #expected)
	for index, value in ipairs(expected) do helpers.assert_true(actual[index] == value, "position " .. index) end
end

helpers.describe("held terminator: what is replayed", function()
	case("a held key is replayed as that key, without any inter-key delay", function(w)
		local app = {}
		local held = w.hold({ key = "tab", chars = "\t", target_app = app })
		held.reservation.build()
		helpers.assert_eq(w.sent[1].key, "tab")
		helpers.assert_eq(w.sent[1].delay, 0)
		helpers.assert_nil(w.sent[1].modifiers)
		helpers.assert_true(held.reservation.app == app)
		helpers.assert_true(held.reservation.predecessor == held.tx)
	end)

	case("a held character is replayed as text typed directly", function(w)
		local held = w.hold({ kind = "text", chars = "," })
		held.reservation.build()
		helpers.assert_eq(w.sent[1].chars, ",")
		helpers.assert_eq(w.sent[1].mode, "direct")
	end)

	case("the replacement's completion replays the held key and settles it", function(w)
		local held = w.hold()
		helpers.assert_true(w.replay.is_pending())
		helpers.assert_eq(w.replay.is_settled(), false)
		w.finish(held)
		same_list(w.activated, reservations_of(held))
		helpers.assert_eq(w.replay.is_pending(), false)
		helpers.assert_eq(w.replay.is_settled(), false)
		helpers.assert_eq(held.watchdog.cancels, 1)
		helpers.assert_eq(w.logged("done Terminator replay activated (replacement transaction complete)"), 1)
		held.reservation.settle("complete")
		helpers.assert_true(w.replay.is_settled())
		helpers.assert_eq(w.logged("done Terminator replay completed."), 0)
	end)

	case("a failed replacement drops the held key and says why", function(w)
		local held = w.hold()
		local status = "cancelled"
		w.finish(held, status)
		helpers.assert_eq(#w.activated, 0)
		helpers.assert_eq(held.reservation.cancels, 1)
		helpers.assert_eq(w.replay.is_pending(), false)
		helpers.assert_true(w.replay.is_settled())
		helpers.assert_eq(w.logged("replacement ended with status '" .. status .. "'"), 1)
	end)
end)

helpers.describe("held terminator: order of the queue", function()
	case("ready keys are flushed in the order they were consumed", function(w)
		local first, second, third = w.hold(), w.hold(), w.hold()
		w.fail.activate = true
		w.finish(first)
		w.finish(second)
		w.fail.activate = nil
		helpers.assert_true(w.replay.flush_if_delivered())
		same_list(w.activated, reservations_of(first, second))
		helpers.assert_true(w.replay.is_pending())
		w.finish(third)
		same_list(w.activated, reservations_of(first, second, third))
	end)

	case("dropping the first two held keys leaves the third one alone", function(w)
		local first, second, third = w.hold(), w.hold(), w.hold()
		helpers.assert_true(w.replay.cancel_prepared(first.pending))
		helpers.assert_true(w.replay.cancel_prepared(second.pending))
		w.finish(third)
		same_list(w.activated, reservations_of(third))
		helpers.assert_eq(w.replay.is_pending(), false)
	end)

	case("dropping a middle and then the last held key keeps the queue usable", function(w)
		local first, second, third = w.hold(), w.hold(), w.hold()
		w.replay.cancel_prepared(second.pending)
		w.replay.cancel_prepared(third.pending)
		local fourth = w.hold()
		w.fail.activate = true
		w.finish(first)
		w.finish(fourth)
		w.fail.activate = nil
		helpers.assert_true(w.replay.flush_now())
		same_list(w.activated, reservations_of(first, fourth))
		helpers.assert_eq(w.replay.is_pending(), false)
	end)
end)

helpers.describe("held terminator: the paste settle gap", function()
	case("a paste keeps the key until the gap has elapsed after the dispatch", function(w)
		local held = w.hold({ min_delay = 0.5 })
		helpers.assert_eq(held.fence.delay, 0.05)
		held.fence.callback()
		w.now = 3
		w.finish(held)
		helpers.assert_eq(#w.activated, 0)
		helpers.assert_eq(w.logged("settle gap 0.500s ends at 3.500000"), 1)
		w.now = 3.25
		held.fence.callback()
		helpers.assert_eq(#w.activated, 0)
		helpers.assert_eq(w.replay.flush_if_delivered(), false)
		helpers.assert_eq(w.replay.flush_now(), false)
		w.now = 3.5
		held.fence.callback()
		same_list(w.activated, reservations_of(held))
		helpers.assert_eq(held.fence.cancels, 1)
		helpers.assert_eq(held.watchdog.cancels, 1)
		held.fence.callback()
		helpers.assert_eq(#w.activated, 1)
	end)

	case("a refused activation is retried by the fence without a second deadline", function(w)
		local held = w.hold({ min_delay = 1 })
		w.finish(held)
		w.fail.activate = true
		w.now = 2
		held.fence.callback()
		held.fence.callback()
		helpers.assert_eq(w.logged("settle deadline reached"), 1)
		w.fail.activate = nil
		held.fence.callback()
		same_list(w.activated, reservations_of(held))
	end)

	case("a replacement observed twice keeps its first deadline", function(w)
		local held = w.hold({ min_delay = 1 })
		w.finish(held)
		w.now = 0.9
		w.finish(held)
		w.now = 1
		held.fence.callback()
		helpers.assert_eq(#w.activated, 1)
	end)

	case("a typed replacement needs no fence and announces no gap", function(w)
		local held = w.hold({ min_delay = 0 })
		helpers.assert_nil(held.fence)
		w.finish(held)
		helpers.assert_eq(w.logged("settle gap"), 0)
		helpers.assert_eq(#w.activated, 1)
	end)
end)

helpers.describe("held terminator: flushing", function()
	case("an empty queue flushes nothing", function(w)
		w.lines = {}
		helpers.assert_eq(w.replay.flush_now(), false)
		helpers.assert_eq(w.replay.flush_if_delivered(), false)
		helpers.assert_eq(#w.lines, 0)
	end)

	case("only the selected owner that is ready is replayed", function(w)
		local first, second = w.hold(), w.hold()
		helpers.assert_eq(w.replay.flush_if_delivered(second.pending), false)
		helpers.assert_eq(w.replay.flush_if_delivered({}), false)
		helpers.assert_eq(w.replay.flush_if_delivered(), false)
		w.fail.activate = true
		w.finish(second)
		w.fail.activate = nil
		helpers.assert_true(w.replay.flush_if_delivered(second.pending))
		same_list(w.activated, reservations_of(second))
		helpers.assert_eq(w.replay.flush_if_delivered(second.pending), false)
		helpers.assert_true(w.replay.is_pending())
		helpers.assert_eq(w.replay.flush_now(), false)
		same_list(w.activated, reservations_of(second))
		w.finish(first)
		same_list(w.activated, reservations_of(second, first))
	end)

	case("a refused activation keeps the key and names the reason of the flush", function(w)
		local held = w.hold()
		w.fail.activate = true
		w.finish(held)
		w.lines = {}
		helpers.assert_eq(w.replay.flush_now(), false)
		helpers.assert_eq(w.logged("Reserved terminator activation failed (flush): false"), 1)
		w.fail.activate = "throw"
		helpers.assert_eq(w.replay.flush_now("shutdown"), false)
		helpers.assert_eq(w.logged("activation failed (shutdown): activate exploded"), 1)
		helpers.assert_eq(w.replay.flush_now("tap", true), false)
		helpers.assert_eq(w.logged("activation failed"), 2)
		helpers.assert_true(w.replay.is_pending())
		w.fail.activate = nil
		helpers.assert_true(w.replay.flush_now("tap", true))
		helpers.assert_eq(w.logged("done "), 0)
		helpers.assert_eq(w.replay.is_pending(), false)
	end)
end)

helpers.describe("held terminator: revocation", function()
	case("nothing held or activated: nothing is revoked and nothing is said", function(w)
		w.lines = {}
		helpers.assert_eq(w.replay.discard_pending("focus"), false)
		helpers.assert_eq(#w.lines, 0)
	end)

	case("revoking drops every held key, stops its timers and says why", function(w)
		local first, second = w.hold({ min_delay = 1 }), w.hold()
		helpers.assert_true(w.replay.discard_pending("window changed"))
		helpers.assert_eq(w.replay.is_pending(), false)
		helpers.assert_eq(first.reservation.cancels, 1)
		helpers.assert_eq(second.reservation.cancels, 1)
		helpers.assert_eq(first.watchdog.cancels, 1)
		helpers.assert_eq(first.fence.cancels, 1)
		helpers.assert_eq(w.logged("Pending terminator discarded (window changed)."), 1)
		w.finish(first)
		helpers.assert_eq(#w.activated, 0)
	end)

	case("a revocation without a reason says the ownership changed", function(w)
		w.hold()
		w.replay.discard_pending()
		helpers.assert_eq(w.logged("discarded (ownership changed)"), 1)
		w.hold()
		w.fail.cancel = true
		helpers.assert_eq(w.replay.discard_pending(), false)
		helpers.assert_eq(w.logged("crossed its replay boundary (ownership changed)"), 1)
	end)

	case("a quiet revocation stays silent and defers its timer stops", function(w)
		local held = w.hold({ min_delay = 1 })
		helpers.assert_true(w.replay.discard_pending("tap", true))
		helpers.assert_eq(w.logged("discarded"), 0)
		helpers.assert_eq(held.watchdog.cancels, 0)
		helpers.assert_eq(held.fence.cancels, 0)
		w.hold()
		helpers.assert_eq(held.watchdog.cancels, 1)
		helpers.assert_eq(held.fence.cancels, 1)
	end)

	for _, mode in ipairs({ true, "throw" }) do
		case("a key already past its boundary stays held (" .. tostring(mode) .. ")", function(w)
			w.hold()
			w.fail.cancel = mode
			helpers.assert_eq(w.replay.discard_pending("focus"), false)
			helpers.assert_true(w.replay.is_pending())
			helpers.assert_eq(w.logged("warn Pending terminator already crossed its replay boundary (focus)."), 1)
			helpers.assert_eq(w.logged("discarded"), 0)
			helpers.assert_eq(w.replay.discard_pending("focus", true), false)
			helpers.assert_eq(w.logged("crossed its replay boundary"), 1)
		end)
	end
end)

helpers.describe("held terminator: revocation after activation", function()
	case("an activated key is still revoked until it settles", function(w)
		local held = w.hold()
		w.finish(held)
		helpers.assert_true(w.replay.discard_pending("focus"))
		helpers.assert_eq(held.reservation.cancels, 1)
		held.reservation.settle("cancelled")
		helpers.assert_eq(w.replay.discard_pending("focus"), false)
	end)

	for _, mode in ipairs({ true, "throw" }) do
		case("an activated key that cannot be revoked is reported (" .. tostring(mode) .. ")", function(w)
			local held = w.hold()
			w.finish(held)
			w.fail.cancel = mode
			helpers.assert_eq(w.replay.discard_pending("focus"), false)
			helpers.assert_eq(w.logged("discarded"), 0)
		end)
	end
end)

helpers.describe("held terminator: selection and late callbacks", function()
	case("selecting one ready key replays that key only", function(w)
		local first, second = w.hold(), w.hold()
		w.fail.activate = true
		w.finish(first)
		w.finish(second)
		helpers.assert_eq(w.replay.flush_if_delivered(), false)
		helpers.assert_eq(w.replay.flush_if_delivered(second.pending), false)
		w.fail.activate = nil
		helpers.assert_eq(w.replay.flush_if_delivered(second.pending), true)
		same_list(w.activated, reservations_of(second))
		helpers.assert_eq(w.replay.flush_if_delivered(), true)
		helpers.assert_eq(w.logged("activated (replacement transaction complete)"), 2)
	end)

	case("flushing before initialization is a silent no", function(w)
		helpers.assert_eq(w.replay.flush_if_delivered(), false)
		helpers.assert_eq(#w.lines, 0)
	end, { uninitialized = true })

	case("late timer and completion callbacks of a revoked key say nothing", function(w)
		local held = w.hold({ min_delay = 1 })
		w.replay.discard_pending("focus")
		w.lines = {}
		held.watchdog.callback()
		w.finish(held)
		w.now = 5
		held.fence.callback()
		helpers.assert_eq(#w.lines, 0)
		helpers.assert_eq(#w.activated, 0)
	end)

	case("a fence already queued stays silent after the key was revoked", function(w)
		local held = w.hold({ min_delay = 1 })
		w.finish(held)
		w.replay.discard_pending("focus")
		w.lines = {}
		w.now = 5
		held.fence.callback()
		helpers.assert_eq(#w.lines, 0)
	end)
end)
