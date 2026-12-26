--- tests/unit/hotstrings/engine/expander/terminators/test_replay_ownership.lua

--- ==============================================================================
--- MODULE: Held terminator ownership
--- DESCRIPTION:
--- A held key is owned only when its timers, reservation and observers all
--- committed; a refused step gives the key back to the caller. Covers the
--- watchdog, refused cancellations and retained timer stops.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.terminator_replay_world")

local function case(name, body, options)
	helpers.it(name, function() world.with(options, body) end)
end

local function refused(w, overrides)
	local spec = { kind = "key", key = "return", chars = "\r", transaction = w.transaction() }
	for name, value in pairs(overrides) do spec[name] = value end
	helpers.assert_nil(w.replay.prepare(spec))
	helpers.assert_eq(w.replay.arm(spec), false)
	helpers.assert_eq(w.replay.is_pending(), false)
end

helpers.describe("held terminator: initialization", function()
	case("nothing is held before initialization, and the refusal names the missing call", function(w)
		refused(w, {})
		helpers.assert_true(w.logged("M.init()") >= 1)
		helpers.assert_true(w.logged("prepare") >= 1)
		helpers.assert_true(w.logged("shared state not initialized") >= 1)
		helpers.assert_eq(#w.timers, 0)
	end, { uninitialized = true })

	case("only one state owns the module", function(w)
		helpers.assert_eq(w.logged("start Initializing terminator replay"), 1)
		helpers.assert_eq(w.logged("success Terminator replay initialized."), 1)
		helpers.assert_eq(w.replay.init(nil), false)
		helpers.assert_true(w.replay.init(w.state))
		helpers.assert_eq(w.logged("warn M.init() called more than once with the active state"), 1)
		helpers.assert_eq(w.replay.init({}), false)
		helpers.assert_eq(w.logged("a different state is already active"), 1)
	end)

	case("a state that is not a table is refused and leaves the module unready", function(w)
		helpers.assert_eq(w.replay.init("state"), false)
		helpers.assert_eq(w.logged("must be a table (got string)"), 1)
		refused(w, {})
	end, { uninitialized = true })
end)

helpers.describe("held terminator: invalid descriptors", function()
	case("a key without characters, kind, name or transaction is not taken", function(w)
		refused(w, { chars = "" })
		refused(w, { chars = 13 })
		refused(w, { kind = "mouse" })
		refused(w, { key = 36 })
		refused(w, { transaction = "tx" })
		helpers.assert_nil(w.replay.prepare("return"))
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_true(w.logged("unknown kind 'mouse'") >= 1)
		helpers.assert_true(w.logged("invalid spec") >= 1)
		helpers.assert_true(w.logged("requires a key name") >= 1)
		helpers.assert_true(w.logged("replacement transaction missing") >= 1)
	end)

	case("a delay plan that is negative, infinite or not a number is not taken", function(w)
		for _, bad in ipairs({ -0.001, 0 / 0, math.huge, "soon" }) do
			refused(w, { min_delay = bad })
			refused(w, { dispatch_budget = bad })
		end
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_eq(w.logged("delay plan is invalid"), 16)
	end)

	case("the watchdog waits for the whole delivery plan plus its margin", function(w)
		helpers.assert_eq(w.hold().watchdog.delay, 0.25)
		helpers.assert_eq(w.hold({ dispatch_budget = 1 }).watchdog.delay, 1.25)
		helpers.assert_eq(w.hold({ dispatch_budget = 1, min_delay = 0.5 }).watchdog.delay, 1.75)
	end)

	case("owners that prepare() did not make are not touched", function(w)
		helpers.assert_eq(w.replay.cancel_prepared(nil), false)
		helpers.assert_eq(w.replay.cancel_prepared("owner"), false)
		helpers.assert_eq(w.replay.cancel_prepared({}), false)
		helpers.assert_throws(function() w.replay.authorize_prepared({}) end)
		local held = w.hold()
		helpers.assert_true(w.replay.cancel_prepared(held.pending))
		helpers.assert_eq(w.replay.cancel_prepared(held.pending), false)
		helpers.assert_throws(function() w.replay.authorize_prepared(held.pending) end)
		helpers.assert_true(w.replay.arm({ kind = "text", chars = " ", transaction = w.transaction() }))
		helpers.assert_true(w.replay.is_pending())
		helpers.assert_true(w.reservations[#w.reservations].committed)
	end)
end)

helpers.describe("held terminator: refused acquisitions", function()
	for _, mode in ipairs({ "throw", "uncommitted", "empty" }) do
		case("a watchdog that did not commit gives the key back (" .. mode .. ")", function(w)
			w.fail.timer = { mode }
			helpers.assert_nil(w.hold())
			helpers.assert_eq(#w.reservations, 0)
			helpers.assert_eq(w.logged("Cannot arm terminator replay watchdog timer: "
				.. (mode == "throw" and "no timer" or "scheduler returned no committed handle")), 1)
			if mode == "uncommitted" then helpers.assert_eq(w.timers[1].cancels, 1) end
		end)
	end

	case("a refused settle fence also stops the watchdog", function(w)
		w.fail.timer = { [2] = "uncommitted" }
		helpers.assert_nil(w.hold({ min_delay = 1 }))
		helpers.assert_eq(w.timers[1].cancels, 1)
		helpers.assert_eq(w.logged("settle fence timer"), 1)
		helpers.assert_eq(#w.reservations, 0)
	end)

	for _, mode in ipairs({ true, "throw" }) do
		case("a refused reservation stops both timers (" .. tostring(mode) .. ")", function(w)
			w.fail.reserve = mode
			helpers.assert_nil(w.hold({ min_delay = 1 }))
			helpers.assert_eq(w.timers[1].cancels, 1)
			helpers.assert_eq(w.timers[2].cancels, 1)
			helpers.assert_eq(w.logged("terminator reservation failed: "
				.. (mode == true and "nil" or "reserve exploded")), 1)
		end)
	end

	for step, message in pairs({ reserved_observer = "reserved completion registration failed",
		observer = "replacement completion registration failed" }) do
		case("a refused observer releases the reservation: " .. step, function(w)
			w.fail[step] = true
			helpers.assert_nil(w.hold({ min_delay = 1 }))
			helpers.assert_eq(w.reservations[1].cancels, 1)
			helpers.assert_eq(w.timers[1].cancels, 1)
			helpers.assert_eq(w.timers[2].cancels, 1)
			helpers.assert_eq(w.logged("arm(): " .. message), 1)
			helpers.assert_true(w.replay.is_settled())
		end)
	end
end)

helpers.describe("held terminator: the watchdog", function()
	case("a replacement that never ends keeps the key and warns once", function(w)
		local held = w.hold()
		held.watchdog.callback()
		held.watchdog.callback()
		helpers.assert_eq(w.logged("warn Replacement remains non-terminal after 0.25s"), 1)
		helpers.assert_true(w.replay.is_pending())
		helpers.assert_eq(#w.activated, 0)
	end)

	case("a lost completion callback is repaired from the transaction", function(w)
		local held = w.hold()
		held.tx.completed, held.tx.completion_status = true, "complete"
		held.watchdog.callback()
		helpers.assert_eq(#w.activated, 1)
		held.watchdog.callback()
		helpers.assert_eq(#w.activated, 1)
		helpers.assert_eq(w.logged("warn "), 0)
	end)

	case("a lost failure callback drops the key", function(w)
		local held = w.hold()
		held.tx.completed, held.tx.completion_status = true, "failed"
		held.watchdog.callback()
		helpers.assert_eq(w.replay.is_pending(), false)
		helpers.assert_eq(#w.activated, 0)
		helpers.assert_eq(w.logged("status 'failed'"), 1)
		helpers.assert_eq(w.logged("warn "), 0)
	end)
end)

helpers.describe("held terminator: refused cancellation", function()
	case("the watchdog retries until it succeeds and reports it once", function(w)
		local held = w.hold()
		w.fail.cancel = true
		helpers.assert_eq(w.replay.cancel_prepared(held.pending), false)
		helpers.assert_eq(w.replay.is_settled(), false)
		held.watchdog.callback()
		held.watchdog.callback()
		helpers.assert_eq(held.reservation.cancels, 3)
		helpers.assert_eq(w.logged("cancellation remains pending: false."), 1)
		helpers.assert_eq(w.logged("warn "), 0)
		w.fail.cancel = nil
		held.watchdog.callback()
		helpers.assert_eq(w.replay.is_pending(), false)
		helpers.assert_true(w.replay.is_settled())
	end)

	case("a failed replacement whose key cannot be released is not announced as dropped", function(w)
		local held = w.hold()
		w.fail.cancel = "throw"
		w.finish(held, "failed")
		helpers.assert_eq(w.logged("Held terminator was not replayed"), 0)
		helpers.assert_true(w.replay.is_pending())
		held.watchdog.callback()
		helpers.assert_eq(w.logged("cancellation remains pending: cancel exploded."), 1)
	end)

	case("an owner outside the queue is tracked until its reservation ends", function(w)
		local pending = w.replay.prepare({ kind = "text", chars = " ", transaction = w.transaction() })
		w.fail.cancel = true
		helpers.assert_eq(w.replay.cancel_prepared(pending), false)
		helpers.assert_eq(w.replay.is_pending(), false)
		helpers.assert_eq(w.replay.is_settled(), false)
		w.reservations[1].settle("cancelled")
		helpers.assert_true(w.replay.is_settled())
		helpers.assert_eq(w.logged("Terminator replay ended"), 0)
	end)

	case("a reservation that ends while refusing the cancel is not tracked", function(w)
		local held = w.hold()
		w.fail.cancel, w.settle_on_cancel = true, true
		helpers.assert_eq(w.replay.cancel_prepared(held.pending), false)
		helpers.assert_true(w.replay.is_settled())
	end)
end)

helpers.describe("held terminator: native settlement", function()
	for status, line in pairs({ complete = "done Terminator replay completed.",
		failed = "error Terminator replay ended with status 'failed'." }) do
		case("a queued key that settles natively is released: " .. status, function(w)
			local held = w.hold({ min_delay = 1 })
			held.reservation.settle(status)
			helpers.assert_eq(w.logged(line), 1)
			helpers.assert_eq(w.replay.is_pending(), false)
			helpers.assert_true(w.replay.is_settled())
			helpers.assert_eq(held.watchdog.cancels, 1)
			helpers.assert_eq(held.fence.cancels, 1)
		end)
	end

	for _, mode in ipairs({ true, "throw" }) do
		case("a refused timer stop is kept and retried until it succeeds (" .. tostring(mode) .. ")", function(w)
			local held = w.hold({ min_delay = 1 })
			w.fail.timer_cancel = mode
			w.replay.cancel_prepared(held.pending)
			helpers.assert_eq(w.logged("timer cleanup remains pending: "
				.. (mode == true and "false" or "cancel exploded")), 2)
			w.replay.discard_pending("again", true)
			w.hold()
			helpers.assert_eq(held.watchdog.cancels, 2)
			helpers.assert_eq(held.fence.cancels, 2)
			w.fail.timer_cancel = nil
			w.hold()
			helpers.assert_eq(held.watchdog.cancels, 3)
			helpers.assert_eq(held.fence.cancels, 3)
			w.hold()
			helpers.assert_eq(held.watchdog.cancels, 3)
			helpers.assert_eq(held.fence.cancels, 3)
		end)
	end
end)

helpers.describe("held terminator: timer stops", function()
	case("a normal completion leaves no timer stop pending", function(w)
		local held = w.hold({ min_delay = 1 })
		w.finish(held)
		w.now = 2
		held.fence.callback()
		helpers.assert_eq(w.logged("cleanup remains pending"), 0)
	end)

	case("a quiet revocation of a key without a fence defers its single timer", function(w)
		local held = w.hold()
		helpers.assert_eq(w.replay.discard_pending("tap", true), true)
		w.hold()
		helpers.assert_eq(held.watchdog.cancels, 1)
	end)

	case("a timer the scheduler already released is never stopped again", function(w)
		local quiet, loud = w.hold(), w.hold()
		quiet.watchdog.timer, loud.watchdog.timer = nil, nil
		helpers.assert_eq(w.replay.cancel_prepared(loud.pending), true)
		w.replay.discard_pending("tap", true)
		w.hold()
		helpers.assert_eq(quiet.watchdog.cancels, 0)
		helpers.assert_eq(loud.watchdog.cancels, 0)
	end)

	case("a stop refused twice for one timer is retried once", function(w)
		local held = w.hold()
		w.fail.timer_cancel, w.settle_on_cancel = true, true
		w.replay.cancel_prepared(held.pending)
		local tried = held.watchdog.cancels
		w.fail.timer_cancel = nil
		w.hold()
		helpers.assert_eq(held.watchdog.cancels, tried + 1)
	end)

	case("an activated key lets go of its timers even when their stop is refused", function(w)
		local held = w.hold({ min_delay = 1 })
		w.fail.timer_cancel = true
		w.finish(held)
		w.now = 2
		held.fence.callback()
		held.reservation.settle("complete")
		helpers.assert_eq(held.watchdog.cancels, 1)
		helpers.assert_eq(held.fence.cancels, 1)
	end)
end)

helpers.describe("held terminator: queued callbacks after release", function()
	case("a settled reservation cannot be cancelled or reported pending again", function(w)
		local held = w.hold()
		w.fail.cancel = true
		w.replay.cancel_prepared(held.pending)
		held.reservation.settle("cancelled")
		w.fail.cancel = nil
		w.lines = {}
		held.watchdog.callback()
		helpers.assert_eq(#w.lines, 0)
		helpers.assert_eq(w.replay.cancel_prepared(held.pending), false)
		helpers.assert_eq(held.reservation.cancels, 1)
	end)

	case("a cancellation that succeeds on retry is not reported as pending", function(w)
		local held = w.hold()
		w.fail.cancel = true
		w.replay.cancel_prepared(held.pending)
		w.fail.cancel = nil
		helpers.assert_eq(w.replay.cancel_prepared(held.pending), true)
		held.watchdog.callback()
		helpers.assert_eq(w.logged("cancellation remains pending"), 0)
	end)
end)
