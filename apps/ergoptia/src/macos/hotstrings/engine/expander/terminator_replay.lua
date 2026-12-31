--- hotstrings/engine/expander/terminator_replay.lua

--- ==============================================================================
--- MODULE: Keymap Terminator Replay
--- DESCRIPTION:
--- Holds the terminator keystroke that ended a hotstring (Enter, Tab, or a
--- printable character such as space or a comma) until the replacement text it
--- terminates has provably reached the target application, then replays it.
---
--- WHY THIS EXISTS:
--- The expander consumes the physical terminator so the trigger and the
--- terminator can be erased together, then re-emits it after the replacement.
--- Re-emitting it inline assumed that a raw key event posted immediately after
--- a text injection is delivered after that text. It is not: the replacement
--- travels through the text-input pipeline (a unicode-string key event, or a
--- clipboard paste the target reads back asynchronously) while Enter and Tab
--- travel as raw key events that many hosts action immediately. The window
--- between the two is where the driver lost "ui" + Enter: the Enter submitted
--- the pre-expansion content — sometimes after the trigger had already been
--- erased, so the host received an empty line.
---
--- Enter and Tab are also the two terminators whose side effects are
--- irreversible: they send the message, submit the form, or move focus away.
--- Getting their ORDER wrong is not a cosmetic defect, it is data loss.
---
--- FEATURES & RATIONALE:
--- 1. Transaction-gated replay: every replacement event belongs to one tagged
---    transaction. Completion runs only after each callback-return batch has
---    been handed to Quartz, so a subsequently dispatched terminator is ordered
---    behind it without matching mutable character queues.
--- 2. Watchdog: a terminal transaction whose completion callback never arrives
---    must not cost the user their Enter. A plan-aware timer repairs that lost
---    callback, but cannot overtake a transaction that is still delivering.
--- 3. Ordering across expansions: every replay remains attached to its own
---    replacement and settle fence. Multiple pending owners follow the process
---    FIFO instead of a later expansion forcing an earlier terminator through.
--- ==============================================================================

local M = {}

local Logger         = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local TextSender     = require("platform.input.text_sender")
local TimerScheduler = require("core.events.timer_scheduler")
local SyntheticInput = require("platform.input.synthetic_input")

local LOG = "keymap.terminator_replay"




-- =========================================
-- =========================================
-- ======= 1/ Constants & State ============
-- =========================================
-- =========================================

--- Canonical margin added after the replacement's immutable dispatch plan and
--- target-settle delay. The watchdog repairs a lost completion callback only;
--- it never authorizes a terminator to overtake an unfinished transaction.
local REPLAY_WATCHDOG_MARGIN_SEC = 0.25

--- Inter-key delay handed to the send adapters. Zero mirrors every other
--- injection site in the driver; the adapter default is a BLOCKING sleep on the
--- run loop that services the typing tap, so it is never left implicit.
local REPLAY_KEY_DELAY = 0

--- Shared CoreState injected via M.init(); nil until then.
local _state = nil

--- Terminators waiting for their own delivery proof, in commit order.
--- Shape: { kind = "key"|"text", key = string|nil, chars = string,
---          transaction = table, transaction_complete = boolean,
---          min_delay = number, dispatch_budget = number,
---          settle_deadline = number|nil, watchdog_delay = number,
---          watchdog = handle|nil }
local _pending_head = nil
local _pending_tail = nil
local _pending_count = 0

--- Activated reservations retain context-revocation authority until native settlement.
local _activated = {}

--- Reservations whose cancellation refused remain owned until a retry settles.
local _cancel_cleanup = {}

--- Exact TimerScheduler handles whose native stop refused. Identity fences make
--- their queued callbacks inert, but ownership remains here until a later
--- lifecycle boundary successfully retries the same capability.
local _timer_cleanup = {}
local PREPARED_MARKER = {}


--- Reports whether one replay owner still belongs to the logical pending queue.
--- @param pending table|nil Replay owner.
--- @return boolean
local function owns_pending(pending)
	return type(pending) == "table" and pending._pending_queued == true
end


--- Publishes one prepared replay at the tail using memory-only mutations.
--- @param pending table Replay owner.
local function enqueue_pending(pending)
	pending._pending_queued = true
	pending._pending_prev = _pending_tail
	pending._pending_next = nil
	if _pending_tail then
		_pending_tail._pending_next = pending
	else
		_pending_head = pending
	end
	_pending_tail = pending
	_pending_count = _pending_count + 1
end


--- Removes one exact replay without disturbing its queued siblings.
--- @param pending table Replay owner.
--- @return boolean removed
local function remove_pending(pending)
	if not owns_pending(pending) then return false end
	local previous = pending._pending_prev
	local following = pending._pending_next
	if previous then previous._pending_next = following else _pending_head = following end
	if following then following._pending_prev = previous else _pending_tail = previous end
	pending._pending_queued = false
	pending._pending_prev = nil
	pending._pending_next = nil
	_pending_count = _pending_count - 1
	return true
end


local function retain_timer_cleanup(handle)
	if type(handle) ~= "table" or handle.timer == nil then return end
	for _, existing in ipairs(_timer_cleanup) do
		if existing == handle then return end
	end
	_timer_cleanup[#_timer_cleanup + 1] = handle
end


local function cancel_owned_timer(handle)
	if type(handle) ~= "table" or handle.timer == nil then return true end
	local ok_cancel, settled_or_error = pcall(TimerScheduler.cancel, handle)
	if ok_cancel and settled_or_error == true then return true end
	retain_timer_cleanup(handle)
	Logger.error(LOG, "Terminator timer cleanup remains pending: %s.",
		tostring(settled_or_error))
	return false
end


local function retry_timer_cleanup()
	if #_timer_cleanup == 0 then return true end
	local remaining = {}
	for _, handle in ipairs(_timer_cleanup) do
		local ok_cancel, settled = pcall(TimerScheduler.cancel, handle)
		if not ok_cancel or settled ~= true then remaining[#remaining + 1] = handle end
	end
	_timer_cleanup = remaining
	return #remaining == 0
end


--- Acquires one recurring liveness owner. Unlike a chain of one-shot timers,
--- the already-committed native handle remains autonomous after an early tick;
--- no later lifecycle callback is required to rearm it.
--- @param interval number Seconds between liveness checks.
--- @param callback function Zero-argument callback.
--- @param label string Diagnostic timer label.
--- @return table|nil handle
--- @return boolean committed
local function acquire_recurring_timer(interval, callback, label)
	retry_timer_cleanup()
	local ok_schedule, handle_or_error, committed = pcall(
		TimerScheduler.every, interval, callback)
	if ok_schedule and committed == true
		and type(handle_or_error) == "table" and handle_or_error.timer ~= nil then
		return handle_or_error, true
	end
	if type(handle_or_error) == "table" then cancel_owned_timer(handle_or_error) end
	Logger.error(LOG, "Cannot arm %s timer: %s.", label,
		tostring(ok_schedule and "scheduler returned no committed handle" or handle_or_error))
	return nil, false
end


--- Guard: verifies M.init() ran before any public function that needs state.
--- @param func_name string Name of the calling function (for error messages).
--- @return boolean True when the dependencies are ready.
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state, func_name, "M.init()", "shared state not initialized")
end




-- =========================================
-- =========================================
-- ======= 2/ Delivery Accounting ==========
-- =========================================
-- =========================================

--- Anchors the settle gap once to observed dispatch, never the nominal plan.
--- @param pending table Exact replay owner.
local function observe_replacement_complete(pending)
	if pending.transaction_complete then return end
	if pending.min_delay > 0 then
		pending.settle_deadline = TimerScheduler.awake_time() + pending.min_delay
		Logger.debug(LOG, "Replacement dispatch observed; settle gap %.3fs ends at %.6f.",
			pending.min_delay, pending.settle_deadline)
	end
	pending.transaction_complete = true
end


--- Reports whether every tagged batch in the replacement transaction has been
--- handed to Quartz before the pending terminator is emitted.
---
--- The settle fence is part of this predicate, not an alternative to it. On the
--- paste path, dispatch proves the tagged Cmd+V was posted, never that the target
--- read the pasteboard. The emitter's settle delay therefore remains mandatory.
--- @param pending table Exact replay owner.
--- @return boolean True when replay is ordered behind the replacement dispatch.
local function replacement_is_ordered(pending)
	if not pending.transaction_complete then return false end
	if pending.min_delay > 0 and not pending.fence_open then return false end
	return true
end


--- Activates one pre-built reservation after its exact ordering proof.
--- @param pending table Exact replay owner.
--- @param reason string Why the replay fired (log context).
--- @param quiet boolean|nil Suppress synchronous diagnostics on an eventtap path.
--- @return boolean True only when the replay transaction was sealed.
local function emit_pending(pending, reason, quiet)
	if not owns_pending(pending) then return false end
	if pending.activated == true then
		remove_pending(pending)
		return true
	end
	local activated_ok, activated_or_error = pcall(
		SyntheticInput.activate_reserved_successor, pending.reservation)
	if not activated_ok or activated_or_error ~= true then
		if not quiet then
			Logger.error(LOG, "Reserved terminator activation failed (%s): %s.",
				reason, tostring(activated_or_error))
		end
		return false
	end
	pending.activated = true
	if pending.native_settled ~= true then _activated[pending] = true end
	if pending.watchdog then
		cancel_owned_timer(pending.watchdog)
		pending.watchdog = nil
	end
	if pending.fence then
		cancel_owned_timer(pending.fence)
		pending.fence = nil
	end
	-- Activation transfers delivery ownership to SyntheticInput's FIFO. The
	-- reservation remains alive there until native settlement, while the logical
	-- queue retains only owners still waiting for their own delivery proof.
	remove_pending(pending)
	if not quiet then Logger.done(LOG, "Terminator replay activated (%s).", reason) end
	return true
end




-- =========================================
-- =========================================
-- ======= 3/ Public API ===================
-- =========================================
-- =========================================

--- Initializes the module with the shared CoreState.
--- @param core_state table The shared state object from keymap/init.lua.
--- @return boolean committed True only when replay state is ready.
function M.init(core_state)
	Logger.start(LOG, "Initializing terminator replay…")
	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): core_state must be a table (got %s) — module non-functional.",
			type(core_state))
		return false
	end
	if _state then
		if _state == core_state then
			Logger.warn(LOG, "M.init() called more than once with the active state — ignoring duplicate call.")
			return true
		end
		Logger.error(LOG, "M.init(): a different state is already active — replacement refused.")
		return false
	end
	_state = core_state
	Logger.success(LOG, "Terminator replay initialized.")
	return true
end


--- Drops a consumed terminator only when replaying after replacement failure is unsafe.
--- The dedicated diagnostic prevents a replacement-side error from masking the separate
--- loss of the user's held Enter, Tab, or printable terminator.
--- @param pending table Prepared replay owner.
--- @param status any Replacement terminal status.
local function discard_after_replacement_failure(pending, status)
	if M.cancel_prepared(pending) ~= true then return end
	Logger.error(LOG,
		"Held terminator was not replayed because replacement ended with status '%s'.",
		tostring(status))
end


--- Queues a terminator to be replayed once the replacement has landed.
---
--- @param spec table { kind = "key"|"text", key?: string, mods?: string[] held with that key, chars: string,
---   transaction: table, min_delay?: number, dispatch_budget?: number }
--- @return table|nil Prepared replay owner, or nil on refusal.
function M.prepare(spec)
	if not require_state("prepare") then return nil end
	if type(spec) ~= "table" or type(spec.chars) ~= "string" or spec.chars == "" then
		Logger.error(LOG, "arm(): invalid spec — terminator NOT queued, it would be lost.")
		return nil
	end
	if spec.kind ~= "key" and spec.kind ~= "text" then
		Logger.error(LOG, "arm(): unknown kind '%s' — terminator NOT queued.", tostring(spec.kind))
		return nil
	end
	if spec.kind == "key" and type(spec.key) ~= "string" then
		Logger.error(LOG, "arm(): kind='key' requires a key name — terminator NOT queued.")
		return nil
	end

	if type(spec.transaction) ~= "table" then
		-- Returning false tells the raw callback to pass its physical terminator
		-- through. Synthesizing here as well would create a delayed duplicate.
		Logger.error(LOG, "arm(): replacement transaction missing — terminator ownership refused.")
		return nil
	end

	local min_delay = spec.min_delay == nil and 0 or tonumber(spec.min_delay)
	local dispatch_budget = spec.dispatch_budget == nil and 0 or tonumber(spec.dispatch_budget)
	if min_delay == nil or dispatch_budget == nil or min_delay < 0 or min_delay ~= min_delay
		or dispatch_budget < 0 or dispatch_budget ~= dispatch_budget
		or min_delay + dispatch_budget == math.huge then
		Logger.error(LOG, "arm(): delay plan is invalid — terminator NOT queued.")
		return nil
	end
	local watchdog_delay = dispatch_budget + min_delay + REPLAY_WATCHDOG_MARGIN_SEC
	local pending = {
		_marker     = PREPARED_MARKER,
		kind       = spec.kind,
		key        = spec.key,
		mods       = spec.mods,
		chars      = spec.chars,
		transaction = spec.transaction,
		transaction_complete = false,
		min_delay  = min_delay,
		dispatch_budget = dispatch_budget,
		settle_deadline = nil,
		watchdog_delay = watchdog_delay,
		-- Declared here rather than left implicit: replacement_has_landed() reads
		-- fence_open, and a field that only ever exists on one code path is how a
		-- predicate ends up depending on nil-versus-false by accident.
		fence_open = false,
		fence      = nil,
	}

	-- Acquire every timer before publishing the pending record or consuming the
	-- physical terminator. A refused watchdog/fence is therefore a complete
	-- rollback: the caller can pass the original key through with no hidden owner.
	local watchdog, watchdog_committed = acquire_recurring_timer(watchdog_delay, function()
		if pending.cancel_requested then
			if pending.cancel_refusal and not pending.cancel_warned then
				Logger.error(LOG, "Terminator reservation cancellation remains pending: %s.", pending.cancel_refusal)
				pending.cancel_warned = true
			end
			M.cancel_prepared(pending)
			return
		end
		if not owns_pending(pending) then return end
		-- A fixed timeout cannot prove ordering: paced target posts may legitimately
		-- retry beyond their nominal plan. The recurring owner remains live after an
		-- early tick and polls only the transaction's exact terminal truth.
		if pending.transaction.completed == true then
			if pending.transaction.completion_status == "complete" then
				observe_replacement_complete(pending)
				M.flush_if_delivered(pending)
			else
				discard_after_replacement_failure(
					pending, pending.transaction.completion_status)
			end
			return
		end
		if pending.watchdog_warned ~= true then
			pending.watchdog_warned = true
			Logger.warn(LOG,
			"Replacement remains non-terminal after %.2fs — terminator stays owned.",
				watchdog_delay)
		end
	end, "terminator replay watchdog")
	if not watchdog_committed then return nil end
	pending.watchdog = watchdog

	if pending.min_delay > 0 then
		-- Pre-acquire the polling owner: a delayed predecessor must not need a
		-- new native timer after its physical terminator has already been consumed.
		local fence, fence_committed = acquire_recurring_timer(
			SyntheticInput.PERIODIC_OWNER_TICK_SEC, function()
			if not owns_pending(pending) then return end
			if pending.fence_open then
				M.flush_if_delivered(pending)
				return
			end
			if not pending.settle_deadline
				or TimerScheduler.awake_time() < pending.settle_deadline then return end
			pending.fence_open = true
			Logger.debug(LOG, "Replacement settle deadline reached; retiring replay wait.")
			M.flush_if_delivered(pending)
		end, "terminator replay settle fence")
		if not fence_committed then
			cancel_owned_timer(pending.watchdog)
			pending.watchdog = nil
			return nil
		end
		pending.fence = fence
	end

	local reservation_ok, reservation_or_error = pcall(
		SyntheticInput.prepare_reserved_successor,
		pending.transaction,
		function()
			if pending.kind == "key" then
				return TextSender.pressKey(pending.key, pending.mods, REPLAY_KEY_DELAY)
			end
			return TextSender.send(pending.chars, { mode = "direct" })
		end,
		spec.target_app)
	if not reservation_ok or type(reservation_or_error) ~= "table" then
		cancel_owned_timer(pending.watchdog)
		if pending.fence then cancel_owned_timer(pending.fence) end
		Logger.error(LOG, "arm(): terminator reservation failed: %s.",
			tostring(reservation_or_error))
		return nil
	end
	pending.reservation = reservation_or_error

	local reserved_registered, reserved_registration_error = pcall(
		SyntheticInput.on_reserved_complete, pending.reservation,
		function(_transaction, status)
			local queued = owns_pending(pending)
			pending.native_settled = true
			_activated[pending] = nil
			_cancel_cleanup[pending] = nil
			pending.cancel_requested = false
			remove_pending(pending)
			pending._marker = nil
			if pending.watchdog then cancel_owned_timer(pending.watchdog) end
			if pending.fence then cancel_owned_timer(pending.fence) end
			if not queued then return end
			if status == "complete" then
				Logger.done(LOG, "Terminator replay completed.")
			else
				Logger.error(LOG, "Terminator replay ended with status '%s'.", tostring(status))
			end
		end)
	if not reserved_registered then
		M.cancel_prepared(pending)
		Logger.error(LOG, "arm(): reserved completion registration failed: %s.",
			tostring(reserved_registration_error))
		return nil
	end

	-- Completion is owner-bound. A delayed callback can update only its exact
	-- replay; queued siblings keep their independent transaction and settle fence.
	local registered, registration_error = pcall(SyntheticInput.on_complete,
		pending.transaction, function(_transaction, status)
		if not owns_pending(pending) then return end
		if status ~= "complete" then
			discard_after_replacement_failure(pending, status)
			return
		end
		observe_replacement_complete(pending)
		M.flush_if_delivered(pending)
	end)
	if not registered then
		M.cancel_prepared(pending)
		Logger.error(LOG, "arm(): replacement completion registration failed: %s.",
			tostring(registration_error))
		return nil
	end

	-- A paste-backed expansion has no target-delivery callback: the target
	-- reads the clipboard on its own schedule. The pre-acquired recurring fence
	-- measures the emitter's settle delay after actual dispatch completion, so a
	-- queued or retried delete prefix cannot consume the paste settle window.
	if pending.min_delay > 0 then
		return pending
	end

	-- on_complete() always dispatches after the originating eventtap has returned,
	-- including for an already-complete transaction. It performs the only release
	-- attempt; an eager flush here would either run too early or duplicate failure.
	return pending
end


--- Publishes a fully prepared terminator owner using memory-only operations.
--- @param pending table Owner returned by prepare().
--- @return boolean authorized
function M.authorize_prepared(pending)
	assert(type(pending) == "table" and pending._marker == PREPARED_MARKER,
		"terminator_replay.authorize_prepared(): invalid owner")
	assert(SyntheticInput.authorize_reserved_successor(pending.reservation) == true,
		"terminator_replay.authorize_prepared(): reservation authorization failed")
	pending.authorized = true
	return true
end


--- Publishes an authorized terminator owner using memory-only operations.
--- @param pending table Owner authorized by authorize_prepared().
--- @return boolean committed
function M.commit_prepared(pending)
	SyntheticInput.commit_reserved_successor(pending.reservation)
	enqueue_pending(pending)
	pending.committed = true
	return true
end


--- Revokes an uncommitted/committed prepared owner without replaying it.
--- @param pending table Owner returned by prepare().
--- @return boolean cancelled
function M.cancel_prepared(pending)
	if type(pending) ~= "table" or pending._marker ~= PREPARED_MARKER then return false end
	if pending.reservation then
		local ok, cancelled = pcall(SyntheticInput.cancel_reserved_successor, pending.reservation)
		if not ok or cancelled ~= true then
			if pending.native_settled then return false end
			pending.cancel_requested = true
			_cancel_cleanup[pending] = true
			pending.cancel_refusal = tostring(cancelled)
			return false
		end
	end
	_cancel_cleanup[pending] = nil
	pending.cancel_requested = false
	remove_pending(pending)
	pending._marker = nil
	if pending.watchdog then cancel_owned_timer(pending.watchdog); pending.watchdog = nil end
	if pending.fence then cancel_owned_timer(pending.fence); pending.fence = nil end
	return true
end


--- Compatibility one-shot API for non-transactional callers and existing tests.
--- @param spec table Terminator descriptor.
--- @return boolean queued
function M.arm(spec)
	local pending = M.prepare(spec)
	if not pending then return false end
	if M.authorize_prepared(pending) ~= true then
		M.cancel_prepared(pending)
		return false
	end
	return M.commit_prepared(pending)
end


--- Replays eligible terminators when their exact replacement transaction and
--- optional clipboard settle fence have both completed.
--- @param selected table|nil Optional exact replay owner for an internal wake.
--- @return boolean True when a terminator was replayed by this call.
function M.flush_if_delivered(selected)
	if _pending_count == 0 then return false end
	if not require_state("flush_if_delivered") then return false end
	if selected ~= nil then
		if not owns_pending(selected) or not replacement_is_ordered(selected) then return false end
		return emit_pending(selected, "replacement transaction complete")
	end
	local replayed = false
	local pending = _pending_head
	while pending do
		local following = pending._pending_next
		if replacement_is_ordered(pending)
			and emit_pending(pending, "replacement transaction complete") then
			replayed = true
		end
		pending = following
	end
	return replayed
end


--- Attempts to release every ordered terminator without bypassing delivery proof.
--- Unsettled owners retain their autonomous timers and reservations; teardown
--- must refuse until they settle or the original target context is revoked.
--- @param reason string|nil Log context.
--- @param quiet boolean|nil Suppress logger sinks when called from CGEventTap.
--- @return boolean True when a terminator was replayed by this call.
function M.flush_now(reason, quiet)
	if _pending_count == 0 then return false end
	local all_replayed = true
	local pending = _pending_head
	while pending do
		local following = pending._pending_next
		if not replacement_is_ordered(pending)
			or not emit_pending(pending, reason or "flush", quiet == true) then
			all_replayed = false
		end
		pending = following
	end
	return all_replayed and _pending_count == 0
end


--- Revokes a pending terminator without replaying it.
---
--- A focus/title ownership change makes the original target unknowable. Sending
--- the key late is worse than dropping it because it can submit or mutate data in
--- a different application. The pending identity is cleared before touching any
--- timer; every watchdog/fence/completion callback already compares that exact
--- object and therefore becomes inert even when native cancellation fails.
--- @param reason string|nil Log context.
--- @param quiet boolean|nil When true, perform only O(1) Lua state work (eventtap).
--- @return boolean True when a pending replay was revoked.
function M.discard_pending(reason, quiet)
	if _pending_count == 0 and next(_activated) == nil then return false end
	local all_discarded = true
	for pending in pairs(_activated) do
		local ok, cancelled = pcall(SyntheticInput.cancel_reserved_successor, pending.reservation)
		if not ok or cancelled ~= true then all_discarded = false end
	end
	local pending = _pending_head
	while pending do
		local following = pending._pending_next
		local cancelled = true
		if pending.reservation then
			local cancel_ok, cancel_result = pcall(
				SyntheticInput.cancel_reserved_successor, pending.reservation)
			cancelled = cancel_ok and cancel_result == true
		end
		if not cancelled then
			all_discarded = false
			if quiet ~= true then
				Logger.warn(LOG, "Pending terminator already crossed its replay boundary (%s).",
					reason or "ownership changed")
			end
		else
			remove_pending(pending)
			if quiet ~= true then
				if pending.watchdog then cancel_owned_timer(pending.watchdog) end
				if pending.fence then cancel_owned_timer(pending.fence) end
			else
				retain_timer_cleanup(pending.watchdog)
				retain_timer_cleanup(pending.fence)
			end
		end
		pending = following
	end
	if quiet ~= true and all_discarded then
		Logger.debug(LOG, "Pending terminator discarded (%s).", reason or "ownership changed")
	end
	return all_discarded and _pending_count == 0
end


--- Returns true while a terminator is waiting to be replayed.
--- @return boolean
function M.is_pending()
	return _pending_count > 0
end


--- Reports whether every held key has reached a terminal native outcome.
--- @return boolean
function M.is_settled()
	return _pending_count == 0 and next(_activated) == nil and next(_cancel_cleanup) == nil
end



return M
