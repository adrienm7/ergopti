--- tests/unit/hotstrings/engine/expander/owners/test_terminator_replay_owner.lua

--- ==============================================================================
--- MODULE: Held End Character Ownership
--- DESCRIPTION:
--- The queue of end characters waiting behind their replacement, over scripted
--- timers and native reservations: order, refusals, timer cleanup, what each
--- flush and discard answers and what is logged.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.expander.terminator_replay"

--- Fake timers: `refuse_cancel` keeps every stop pending.
local function scheduler(w)
	return {
		every = function(_, fn)
			local handle = { timer = {}, fn = fn }
			w.timers[#w.timers + 1] = handle
			if w.refuse_every == #w.timers then return handle, false end
			return handle, true
		end,
		cancel = function(handle)
			w.stops = (w.stops or 0) + 1
			if w.refuse_cancel then return false end
			handle.timer = nil
			w.cancelled[handle] = true
			return true
		end,
		awake_time = function() return w.now end,
	}
end

local function synthetic(w)
	return {
		PERIODIC_OWNER_TICK_SEC = 0.05,
		prepare_reserved_successor = function(transaction) return { of = transaction } end,
		on_reserved_complete = function(reservation, fn)
			if w.refuse_registration == "reserved" then error("closed", 0) end
			reservation.settle = fn
		end,
		on_complete = function(transaction, fn)
			if w.refuse_registration == "replacement" then error("closed", 0) end
			transaction.finish = fn
		end,
		authorize_reserved_successor = function() return true end,
		commit_reserved_successor = function() end,
		activate_reserved_successor = function(reservation)
			if w.refuse_activation then return false end
			w.sent[#w.sent + 1] = reservation.of.name
			return true
		end,
		cancel_reserved_successor = function(reservation)
			w.cancels = w.cancels + 1
			if w.on_cancel then w.on_cancel(reservation) end
			return not w.refuse_native_cancel
		end,
	}
end

--- Runs `body(Replay, world)` over a fresh initialized module.
local function with_replay(body)
	local w = { timers = {}, cancelled = {}, sent = {}, lines = {}, cancels = 0, now = 0 }
	helpers.with_fresh_modules({ NAME, "core.logger.engine.logger", "core.events.timer_scheduler",
		"platform.input.synthetic_input" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...) w.lines[#w.lines + 1] = level .. " " .. string.format(message, ...) end
		end })
		package.loaded["core.events.timer_scheduler"] = scheduler(w)
		package.loaded["platform.input.synthetic_input"] = synthetic(w)
		local Replay = require(NAME)
		--- Queues one end character named for its transaction.
		function w.arm(name, min_delay)
			local transaction = { name = name }
			local pending = Replay.prepare({ kind = "text", chars = " ", transaction = transaction, min_delay = min_delay })
			if pending then
				Replay.authorize_prepared(pending)
				Replay.commit_prepared(pending)
			end
			return pending, transaction
		end
		function w.count(text)
			local found = 0
			for _, line in ipairs(w.lines) do if line:find(text, 1, true) then found = found + 1 end end
			return found
		end
		w.replay = Replay
		assert(Replay.init({}) == true)
		body(Replay, w)
	end)
end

helpers.describe("held end characters: the queue", function()
	helpers.it("replays every ordered character, in commit order", function()
		with_replay(function(Replay, w)
			local _, a = w.arm("a")
			local _, b = w.arm("b")
			a.completed, b.completed = true, true
			helpers.assert_eq(Replay.flush_now("teardown"), false, "nothing has landed yet")
			helpers.assert_eq(Replay.flush_if_delivered(), false)
			helpers.assert_eq(w.sent, {})
			a.completion_status, b.completion_status = "complete", "complete"
			w.timers[1].fn()
			w.timers[2].fn()
			helpers.assert_eq(w.sent, { "a", "b" })
		end)
	end)

	helpers.it("flushes what has landed and says whether anything is left", function()
		with_replay(function(Replay, w)
			local pending_a = w.arm("a")
			local pending_b = w.arm("b")
			pending_a.transaction_complete, pending_b.transaction_complete = true, true
			helpers.assert_eq(Replay.flush_now("teardown"), true)
			helpers.assert_eq(w.sent, { "a", "b" })
		end)
	end)

	helpers.it("keeps the queue sound when its first entries are withdrawn", function()
		with_replay(function(Replay, w)
			local a, b, c = w.arm("a"), w.arm("b"), w.arm("c")
			Replay.cancel_prepared(a)
			Replay.cancel_prepared(b)
			c.transaction_complete = true
			helpers.assert_eq(Replay.flush_if_delivered(), true)
			helpers.assert_eq(w.sent, { "c" })
			helpers.assert_eq(Replay.is_pending(), false)
		end)
	end)

	helpers.it("answers that there was nothing to discard", function()
		with_replay(function(Replay)
			helpers.assert_eq(Replay.discard_pending("focus"), false)
		end)
	end)

	helpers.it("discards an activated character with its reservation", function()
		with_replay(function(Replay, w)
			local a = w.arm("a")
			a.transaction_complete = true
			Replay.flush_if_delivered()
			helpers.assert_eq(Replay.discard_pending("focus"), true)
			helpers.assert_eq(w.cancels, 1)
		end)
	end)

	helpers.it("says a character it cannot withdraw, and stays quiet on the tap", function()
		with_replay(function(Replay, w)
			w.arm("a")
			w.refuse_native_cancel = true
			helpers.assert_eq(Replay.discard_pending("focus"), false)
			helpers.assert_eq(w.count("already crossed its replay boundary (focus)"), 1)
			w.refuse_native_cancel = false
			helpers.assert_eq(Replay.discard_pending("focus", true), true)
			helpers.assert_eq(w.count("Pending terminator discarded"), 0)
		end)
	end)

	helpers.it("names its initializer when used too early", function()
		with_replay(function(_, w)
			package.loaded[NAME] = nil
			require(NAME).prepare({})
			helpers.assert_eq(w.count("called before M.init()"), 1)
		end)
	end)
end)

helpers.describe("held end characters: timers and refusals", function()
	helpers.it("warns once about a replacement that stays unfinished", function()
		with_replay(function(_, w)
			w.arm("a")
			w.timers[1].fn()
			w.timers[1].fn()
			helpers.assert_eq(w.count("Replacement remains non-terminal"), 1)
		end)
	end)

	helpers.it("opens the settle fence once, however often the send refuses", function()
		with_replay(function(Replay, w)
			local _, a = w.arm("a", 0.1)
			a.finish(a, "complete")
			w.now, w.refuse_activation = 1, true
			local fence = w.timers[2]
			fence.fn()
			fence.fn()
			helpers.assert_eq(w.count("Replacement settle deadline reached"), 1)
			w.refuse_activation = false
			fence.fn()
			helpers.assert_eq(w.sent, { "a" })
			helpers.assert_eq(Replay.is_pending(), false)
		end)
	end)

	helpers.it("stops the watchdog when the fence cannot be armed", function()
		with_replay(function(_, w)
			w.refuse_every = 2
			helpers.assert_nil(w.arm("a", 0.1))
			helpers.assert_eq(w.cancelled[w.timers[1]], true)
		end)
	end)

	helpers.it("stops the watchdog once the end character was delivered", function()
		with_replay(function(Replay, w)
			local a = w.arm("a")
			a.reservation.settle(a.reservation, "complete")
			helpers.assert_eq(w.cancelled[w.timers[1]], true)
			helpers.assert_eq(Replay.is_settled(), true)
		end)
	end)

	helpers.it("retries every timer whose stop was refused", function()
		with_replay(function(Replay, w)
			local a, b = w.arm("a"), w.arm("b")
			w.refuse_cancel = true
			Replay.cancel_prepared(a)
			Replay.cancel_prepared(b)
			w.refuse_cancel = false
			w.arm("c")
			helpers.assert_eq(w.cancelled[w.timers[1]], true)
			helpers.assert_eq(w.cancelled[w.timers[2]], true)
			local stops = w.stops
			w.arm("d")
			helpers.assert_eq(w.stops, stops, "a stopped timer is not stopped again")
		end)
	end)

end)

helpers.describe("held end characters: timers and refusals, part 2", function()
	helpers.it("withdraws the reservation when its completion cannot be watched", function()
		for _, which in ipairs({ "reserved", "replacement" }) do
			with_replay(function(_, w)
				w.refuse_registration = which
				helpers.assert_nil(w.arm("a"))
				helpers.assert_eq(w.cancels, 1, which)
				helpers.assert_eq(w.count("registration failed: closed"), 1, which)
			end)
		end
	end)

	helpers.it("keeps asking to cancel a refused reservation and says why once", function()
		with_replay(function(Replay, w)
			local a = w.arm("a")
			w.refuse_native_cancel = true
			helpers.assert_eq(Replay.cancel_prepared(a), false)
			w.timers[1].fn()
			w.timers[1].fn()
			helpers.assert_eq(w.count("cancellation remains pending: true"), 0)
			helpers.assert_eq(w.count("Terminator reservation cancellation remains pending: false."), 1)
			helpers.assert_eq(Replay.is_settled(), false)
		end)
	end)

	helpers.it("answers not cancelled when the reservation settled while cancelling", function()
		with_replay(function(Replay, w)
			local a = w.arm("a")
			w.refuse_native_cancel = true
			w.on_cancel = function(reservation) reservation.settle(reservation, "complete") end
			helpers.assert_eq(Replay.cancel_prepared(a), false)
			helpers.assert_eq(Replay.is_settled(), true)
		end)
	end)

	helpers.it("stops the watchdog when no reservation can be made", function()
		with_replay(function(_, w)
			package.loaded["platform.input.synthetic_input"].prepare_reserved_successor = function() error("busy") end
			helpers.assert_nil(w.arm("a"))
			helpers.assert_eq(w.cancelled[w.timers[1]], true)
		end)
	end)

	helpers.it("cancels nothing it did not prepare", function()
		with_replay(function(Replay)
			helpers.assert_eq(Replay.cancel_prepared(nil), false)
			helpers.assert_eq(Replay.cancel_prepared({}), false)
		end)
	end)
end)

helpers.describe("held end characters: a withdrawn middle entry and a refused authorization", function()
	helpers.it("still replays what stands before and after a withdrawn entry", function()
		with_replay(function(Replay, w)
			local a, b, c = w.arm("a"), w.arm("b"), w.arm("c")
			Replay.cancel_prepared(b)
			a.transaction_complete, c.transaction_complete = true, true
			helpers.assert_eq(Replay.flush_now("teardown"), true)
			helpers.assert_eq(w.sent, { "a", "c" })
		end)
	end)

	helpers.it("says why it cannot authorize", function()
		with_replay(function(Replay)
			local ok, failure = pcall(Replay.authorize_prepared, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "terminator_replay.authorize_prepared(): invalid owner")
			local pending = Replay.prepare({ kind = "text", chars = " ", transaction = { name = "a" } })
			package.loaded["platform.input.synthetic_input"].authorize_reserved_successor = function() return false end
			ok, failure = pcall(Replay.authorize_prepared, pending)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "terminator_replay.authorize_prepared(): reservation authorization failed")
		end)
	end)
end)
