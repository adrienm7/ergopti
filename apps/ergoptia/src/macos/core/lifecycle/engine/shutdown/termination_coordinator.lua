--- core/lifecycle/engine/shutdown/termination_coordinator.lua

--- ==============================================================================
--- MODULE: Controlled Process Termination Coordinator
--- DESCRIPTION:
--- Serializes user-requested reload and exit operations behind the exact
--- Karabiner lease fence. Uncontrolled process death remains the native lease
--- guardian's responsibility; this module exists so a controlled transition
--- never dismantles Hammerspoon consumers while managed rules can still emit.
---
--- FEATURES & RATIONALE:
--- 1. Fence First: local eventtaps, hotkeys and classifiers remain live until
---    the lease owner reports an exact settled revocation.
--- 2. Single Transaction: concurrent reload/quit requests share one fence;
---    an exit request safely supersedes an earlier reload request.
--- 3. Fail Closed: a rejected or failed fence leaves the current Lua environment
---    and its consumers running, except an unowned reload whose fence is
---    refused after its request, which reloads natively (item 10). Once the
---    fence commits, a failed exit teardown exits non-zero because
---    already-stopped owners cannot be rolled back safely; a reload whose
---    sentinel is committed reloads natively instead, since the fresh Lua state
---    discards what the partial teardown left.
--- 4. Reload Truth: the reload sentinel is committed before local teardown and
---    cleared again if the native reload call itself fails.
--- 5. Drained Diagnostics: after local owners stop, terminal action waits for the
---    native logger to ACK the complete queue. Any later refusal exits non-zero;
---    rollback is impossible and an inert process is not a safe recovery state.
--- 6. Logged Async Boundary: every lease/drain completion and injected terminal
---    action is protected so Hammerspoon cannot hide a callback exception.
--- 7. Awaitable Teardown: a retained native completion pauses final drain and
---    authorizes exactly one stateful retry with the latest reload/exit intent.
--- 8. Bounded User Quit: a user-requested exit arms a hard deadline before the
---    request. A stage that never settles (lease fence, input drain, teardown,
---    logger drain) or a fence failure force-exits non-zero, naming the stuck
---    stage; native stdin EOF then lets the guardian revoke the exact lease.
--- 9. Breadcrumb: each stage is handed to the optional `record_stage` (the
---    synchronous reload breadcrumb), so a reload that loses the app names the
---    stage it was lost in although its queued log lines are gone.
--- 10. Bounded Reload: a controlled reload arms its own deadline when it is
---    accepted. A reload still unsettled then (a lease fence that never answers,
---    a stuck drain or teardown) reloads natively, naming the stage it waited
---    on, instead of leaving the app up with its Karabiner remaps revoked; the
---    previous worker's stdin EOF lets the guardian fence its exact lease. An
---    unowned reload whose fence is refused reloads natively the same way: the
---    revocation already stopped its remaps and cannot be undone in this VM.
--- 11. Pause Kept: the pause state is read when the reload is requested and handed
---    to `mark_reload`. Read later, a resume that reloads on purpose would have
---    been refused by its own fence and would start the next state paused.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local EmergencyExit = require("core.lifecycle.engine.shutdown.emergency_exit")
local ErrorDescription = require("diagnostics.engine.reports.error_description")
local NumberPolicy = require("core.text.engine.number_policy")

local LOG = "core.lifecycle.engine.shutdown.termination_coordinator"

-- Status of a user quit whose request was accepted. Fallbacks use the injected
-- non-zero fatal code instead.
local USER_EXIT_CODE = 0

local _deps = nil
local _transaction = nil
local _admission_abort = nil
local _admission_abort_active = false
local _deadline_cleanup = {}
local _deadline_cleanup_active = false

--- Confirms the documented native timer receipt; table doubles may return true.
local function stopped_deadline(timer, ok, result)
	return ok and (result == timer or (type(timer) == "table" and result == true))
end

--- Hands one stage of a transition to the reload breadcrumb. A diagnostic only:
--- neither its absence nor its failure changes the transition.
--- @param transaction table The transition.
--- @param stage string Stage name.
local function breadcrumb(transaction, stage)
	pcall(_deps.record_stage, transaction.kind, stage)
end

--- Retries exact deadline timers whose native stop did not settle. Their
--- callbacks remain inert because the owning transaction was already fenced.
--- @return boolean settled Whether every retained timer stopped.
local function retry_deadline_cleanup()
	if _deadline_cleanup_active then return false end
	_deadline_cleanup_active = true
	local settled = true
	for index = #_deadline_cleanup, 1, -1 do
		local timer = _deadline_cleanup[index]
		local ok, result = pcall(function() return timer:stop() end)
		if stopped_deadline(timer, ok, result) then
			table.remove(_deadline_cleanup, index)
		else
			settled = false
		end
	end
	_deadline_cleanup_active = false
	return settled
end

--- Stops a reload's deadline timer once its transaction has settled or become
--- an exit. A refused stop is retained for exact retry.
--- @param transaction table The transition.
local function disarm_reload_deadline(transaction)
	local timer = transaction.reload_deadline
	transaction.reload_deadline = nil
	-- Hammerspoon timers are userdata, while test doubles may be tables. Without
	-- a timer the call fails and nothing is retained.
	local ok, result = pcall(function() return timer:stop() end)
	if not stopped_deadline(timer, ok, result) then _deadline_cleanup[#_deadline_cleanup + 1] = timer end
end

local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _deps, func_name, "M.init()", "controlled termination unavailable")
end

local function notify_aborted(transaction, detail)
	if type(transaction.on_aborted) ~= "function" then return end
	local callback_ok, callback_err = xpcall(function()
		transaction.on_aborted(detail)
	end, debug.traceback)
	if not callback_ok then
		Logger.error(LOG, "Controlled %s abort callback failed: %s.",
			transaction.kind, ErrorDescription.describe(callback_err))
	end
end

local function admission_current(token)
	if token == nil then return true end
	local called, accepted = pcall(token.current)
	return called and accepted == true
end

--- Retains a refused pre-fence release and its caller compensation together.
--- A new terminal request may retry that exact abort; it cannot skip the debt.
local function retry_admission_abort()
	if _admission_abort == nil then return true end
	if _admission_abort_active then return false end
	local transaction = _admission_abort
	_admission_abort_active = true
	local called, released = pcall(transaction.admission.abort)
	_admission_abort_active = false
	if not called or released ~= true or _admission_abort ~= transaction then return false end
	_admission_abort = nil
	notify_aborted(transaction, transaction.abort_detail)
	return true
end

local function capture_admission(kind)
	if not retry_admission_abort() then return false end
	if _transaction and not _transaction.settled then
		return admission_current(_transaction.admission), _transaction.admission
	end
	if _deps.capture_publication_admission == nil then return true end
	local called, token = pcall(_deps.capture_publication_admission, kind)
	if not called or type(token) ~= "table" or type(token.current) ~= "function"
		or type(token.abort) ~= "function" then return false end
	-- A valid capability is retained even if its first guard refuses. Only its
	-- own exact abort can release the producer admission it may already hold.
	if admission_current(token) ~= true then
		_admission_abort = { admission = token }
		retry_admission_abort()
		return false
	end
	return true, token
end

local function abort_transaction(transaction, detail, legacy_notify)
	if transaction.settled then return false end
	disarm_reload_deadline(transaction)
	breadcrumb(transaction, "aborted")
	transaction.settled = true
	if transaction.reload_marked then pcall(_deps.clear_reload) end
	pcall(Logger.error, LOG, "Controlled %s aborted: %s.", transaction.kind, ErrorDescription.describe(detail))
	if transaction.admission ~= nil then
		transaction.abort_detail = detail
		_admission_abort = transaction
		retry_admission_abort()
	elseif legacy_notify ~= false then
		notify_aborted(transaction, detail)
	end
	return false
end

--- Ends a transaction whose native exit unexpectedly returned, or whose native
--- reload/exit action raised, after every local capability had already been
--- finalized. At this
--- boundary restart/rollback is impossible: invoke the injected non-zero native
--- exit exactly once, without logging through or restarting the drained sink.
--- @param transaction table Active terminal transaction.
--- @return boolean Always false if the injected fatal exit itself returns.
local function force_post_teardown_exit(transaction)
	if not transaction.settled then
		disarm_reload_deadline(transaction)
		breadcrumb(transaction, "fatal_exit")
		transaction.settled = true
		transaction.completion_ok = false
		if transaction.reload_marked then pcall(_deps.clear_reload) end
		-- In production this call does not return. Its protected wrapper is only a
		-- last containment boundary for an injected/native defect; there is no live
		-- logger or local consumer left to retry safely from here.
		xpcall(function()
			return _deps.fatal_exit(_deps.fatal_exit_code)
		end, debug.traceback)
	end
	return false
end

local reload_natively

--- Ends a transition whose local teardown cannot complete. Once local owners have
--- stopped there is no rollback state left, so the cause is written while the
--- logger still runs; a line written once its drain started would reopen it.
--- @param transaction table Active terminal transaction.
--- @param detail any Exact causal failure detail.
--- @return boolean Always false if the native fatal exit unexpectedly returns.
local function fail_after_teardown(transaction, detail)
	if transaction.drain_started or transaction.settled then return force_post_teardown_exit(transaction) end
	local cause = ErrorDescription.describe(detail)
	-- A reload whose local teardown failed before the log drain replaces the
	-- whole Lua state anyway: the native reload discards what the partial
	-- teardown left, exactly as the reload deadline does without any teardown.
	-- The fatal exit instead lost the app, since Hammerspoon reports status 0 and
	-- the launcher quits with it (field run 2026-10-31: both reloads lost the app,
	-- for 57 s and 170 s). A failure after the drain keeps the fatal backstop.
	if transaction.kind == "reload" and transaction.reload_marked == true then
		reload_natively(transaction, "reload_after_failed_teardown", string.format(
			"Controlled reload could not complete its teardown (%s); reloading natively, the guardian fences the lease on the worker's EOF.",
			cause))
		return false
	end
	pcall(Logger.error, LOG, "Controlled %s could not complete its teardown (%s); forcing the exit.",
		transaction.kind, cause)
	return force_post_teardown_exit(transaction)
end

--- Runs the terminal action after the drain. No log may be emitted from here: the
--- drain callback proves the native worker has acknowledged the entire queue, so
--- a failure leaves only its breadcrumb.
--- @param transaction table Active terminal transaction.
local function invoke_terminal(transaction)
	-- A stage handed to the breadcrumb can settle the transition it names.
	if transaction.settled then return end
	if not admission_current(transaction.admission) then
		force_post_teardown_exit(transaction)
		return
	end
	local finalizer_ok, finalizer_result = xpcall(_deps.finalize_teardown, debug.traceback)
	if not finalizer_ok or finalizer_result ~= true then
		force_post_teardown_exit(transaction)
		return
	end
	breadcrumb(transaction, "finalized")
	if transaction.kind == "reload" then
		breadcrumb(transaction, "hs_reload_called")
		local reload_ok = xpcall(function()
			return _deps.reload(table.unpack(transaction.arguments, 1, transaction.arguments.n))
		end, debug.traceback)
		if not reload_ok then
			breadcrumb(transaction, "hs_reload_raised")
			force_post_teardown_exit(transaction)
			return
		end
		breadcrumb(transaction, "hs_reload_returned")
		disarm_reload_deadline(transaction)

		-- hs.reload() schedules replacement of the Lua state and is allowed to
		-- return to its caller while that native transition is pending. A protected
		-- return therefore commits this transaction; the reload sentinel must stay
		-- marked so the shutdown callback can distinguish the ensuing reload.
		transaction.settled = true
		transaction.completion_ok = true
		return
	end

	xpcall(function()
		return _deps.exit(transaction.exit_code)
	end, debug.traceback)
	-- os.exit() is truly non-returning. Either a throw or a return breaks its
	-- terminal ownership contract and requires the non-zero native backstop.
	force_post_teardown_exit(transaction)
end

local function begin_drain(transaction)
	if transaction.drain_started then return true end
	transaction.drain_started = true
	breadcrumb(transaction, "log_drain_started")
	local callback_fired = false
	local function on_drained(drained)
		if callback_fired then return end
		callback_fired = true
		if transaction.settled then return end
		breadcrumb(transaction, drained == true and "log_drained" or "log_drain_failed")
		if drained == true then
			invoke_terminal(transaction)
		else
			force_post_teardown_exit(transaction)
		end
	end

	local begin_ok, accepted = xpcall(function()
		return _deps.begin_drain(on_drained)
	end, debug.traceback)
	if not begin_ok or accepted ~= true then
		if not callback_fired then return force_post_teardown_exit(transaction) end
		return transaction.completion_ok == true
	end
	if callback_fired then return transaction.completion_ok == true end
	-- True means exact callback ownership committed, not that the asynchronous
	-- drain has already completed. Synchronous test/native completions are valid.
	return true
end


local resume_after_teardown_boundary

--- Commits the terminal result of the exact local-teardown owner.
--- @param transaction table Active terminal transaction.
--- @param completed boolean Whether every local owner settled.
--- @param detail any Exact result or failure detail.
local function settle_teardown(transaction, completed, detail)
	breadcrumb(transaction, completed == true and "teardown_completed" or "teardown_failed")
	transaction.teardown_settled = true
	transaction.teardown_completed = completed == true
	transaction.teardown_result = detail
end

--- Advances to drain or the fatal backstop after teardown reaches a terminal.
--- @param transaction table Active terminal transaction.
--- @return boolean continued
local function continue_after_teardown(transaction)
	if transaction.teardown_failure_detail ~= nil then
		local failure = ErrorDescription.describe(transaction.teardown_failure_detail)
		if transaction.teardown_completed ~= true then
			failure = failure .. "; local teardown also failed: "
				.. ErrorDescription.describe(transaction.teardown_result)
		end
		return fail_after_teardown(transaction, failure)
	end
	if transaction.teardown_completed ~= true then
		return fail_after_teardown(transaction,
			"local teardown failed: " .. ErrorDescription.describe(transaction.teardown_result))
	end
	return begin_drain(transaction)
end

--- Runs one local-teardown attempt. A dependency may return `true, "pending"`
--- after retaining the supplied callback; only that exact callback authorizes
--- the coordinator to retry the stateful teardown with the latest exit/reload kind.
--- @param transaction table Active terminal transaction.
--- @return boolean|nil completed Nil while an exact callback is pending.
--- @return any detail
--- @return boolean pending
local function run_teardown_attempt(transaction)
	while true do
		local installing = true
		local callback_claimed = false
		local synchronous_settled = nil
		local synchronous_detail = nil

		local function on_teardown_ready(settled, detail)
			if callback_claimed then
				if not transaction.settled and not transaction.drain_started then
					Logger.warn(LOG, "Duplicate local teardown readiness callback ignored.")
				end
				return false
			end
			callback_claimed = true
			if installing then
				synchronous_settled = settled == true
				synchronous_detail = detail
				return synchronous_settled
			end
			local resume_ok, resume_result = xpcall(function()
				return resume_after_teardown_boundary(transaction, settled == true, detail)
			end, debug.traceback)
			if resume_ok then return resume_result end
			if not transaction.settled then
				settle_teardown(transaction, false, resume_result)
				Logger.error(LOG, "Local teardown readiness callback raised: %s.",
					ErrorDescription.describe(resume_result))
				return fail_after_teardown(transaction,
					"local teardown readiness callback raised: " .. ErrorDescription.describe(resume_result))
			end
			return false
		end

		breadcrumb(transaction, "teardown_attempt")
		local results = table.pack(xpcall(function()
			return _deps.teardown(transaction.kind, on_teardown_ready)
		end, debug.traceback))
		installing = false

		-- An exact synchronous callback outranks a later return or throw from the
		-- acquisition call, just like native task completion outranks its signal result
		if callback_claimed then
			if synchronous_settled ~= true then
				return false, synchronous_detail, false
			end
			-- The callback settled the pending boundary, not the whole stateful pass;
			-- retry immediately so the dependency can commit its remaining owners
		else
			local call_ok = results[1] == true
			local result = results[2]
			local state = results[3]
			if not call_ok then return false, result, false end
			if result == true and state == "pending" then
				breadcrumb(transaction, "teardown_pending")
				transaction.teardown_pending = true
				return nil, nil, true
			end
			return result == true, result, false
		end
	end
end

--- Resumes the coordinator only from the callback retained by a pending teardown.
--- @param transaction table Active terminal transaction.
--- @param settled boolean Whether the pending boundary settled exactly.
--- @param detail any Boundary detail.
--- @return boolean continued
resume_after_teardown_boundary = function(transaction, settled, detail)
	if transaction.settled then return false end
	if transaction.teardown_pending ~= true then
		if not transaction.drain_started then
			Logger.warn(LOG, "Late local teardown readiness callback ignored.")
		end
		return false
	end
	transaction.teardown_pending = false
	if settled ~= true then
		settle_teardown(transaction, false, detail)
	else
		local completed, result, pending = run_teardown_attempt(transaction)
		if pending then return true end
		settle_teardown(transaction, completed == true, result)
	end

	return continue_after_teardown(transaction)
end

--- Executes the primary local teardown once, except for retries authorized by
--- its retained readiness callback. Ordinary callers can observe a pending pass
--- but cannot invoke the dependency a second time themselves.
--- @param transaction table Active terminal transaction; receives the result.
--- @return boolean pending Whether an exact callback still owns the pass.
local function teardown_once(transaction)
	if transaction.teardown_attempted then return transaction.teardown_pending == true end
	transaction.teardown_attempted = true
	local completed, result, pending = run_teardown_attempt(transaction)
	if not pending then settle_teardown(transaction, completed == true, result) end
	return pending
end


--- Runs the once-only local teardown after an exact fence, then exits fatally.
--- @param transaction table Active terminal transaction.
--- @param detail any Causal failure detail.
--- @return boolean Always false if fatal_exit unexpectedly returns.
local function teardown_then_fail_after_fence(transaction, detail)
	transaction.teardown_failure_detail = ErrorDescription.describe(detail)
	if teardown_once(transaction) then return true end
	return continue_after_teardown(transaction)
end


local function begin_terminal_sequence(transaction)
	if transaction.settled then return end
	if transaction.kind == "reload" and not transaction.reload_marked then
		local marked_ok, marked_or_err = xpcall(_deps.mark_reload, debug.traceback, transaction.paused)
		if not marked_ok or marked_or_err ~= true then
			return teardown_then_fail_after_fence(transaction,
				"reload sentinel could not be committed: " .. ErrorDescription.describe(marked_or_err))
		end
		transaction.reload_marked = true
		breadcrumb(transaction, "reload_marked")
	end

	if teardown_once(transaction) then return true end
	return continue_after_teardown(transaction)
end


--- Waits for every synthetic transaction (including paced replacement and its
--- fenced physical replay) before stopping any tap or finalizing timers.
--- @param transaction table Active terminal transaction.
--- @return boolean accepted
local function begin_input_drain(transaction)
	breadcrumb(transaction, "input_drain_started")
	local callback_fired = false
	local function on_input_drained()
		if callback_fired then return end
		callback_fired = true
		if transaction.settled then return end
		breadcrumb(transaction, "input_drained")
		transaction.input_drained = true
		begin_terminal_sequence(transaction)
	end
	local begin_ok, accepted_or_err = xpcall(function()
		return _deps.drain_input(on_input_drained)
	end, debug.traceback)
	if not begin_ok or accepted_or_err ~= true then
		if not callback_fired then
			return teardown_then_fail_after_fence(transaction,
				"synthetic input drain was not committed: " .. ErrorDescription.describe(accepted_or_err))
		end
		return transaction.completion_ok == true
	end
	-- A synchronous input-drain callback may have committed an asynchronous
	-- local teardown without completing the terminal action yet. That active
	-- transaction is accepted; only an already-settled failure is a refusal.
	return not transaction.settled or transaction.completion_ok == true
end

local function finish_transaction(transaction, fenced, detail)
	if transaction.settled then return end
	if fenced ~= true then
		breadcrumb(transaction, "lease_fence_refused")
		if transaction.kind == "reload" and type(transaction.on_aborted) ~= "function" then
			-- The revocation already stopped this VM's remaps and cannot be undone:
			-- aborting left the app up with no remaps. A fresh VM takes a new lease.
			-- An owned reload keeps its exact abort: its caller compensates.
			return reload_natively(transaction, "reload_fence_refused", string.format(
				"Controlled reload: the exact Karabiner revocation was not proven (%s); reloading natively, the guardian fences the lease on the worker's EOF.",
				ErrorDescription.describe(detail)))
		end
		abort_transaction(transaction,
			"exact Karabiner revocation was not proven: " .. ErrorDescription.describe(detail))
		return
	end
	transaction.fenced = true
	breadcrumb(transaction, "lease_fenced")
	if not admission_current(transaction.admission) then
		return teardown_then_fail_after_fence(transaction, "hotstring publication admission revoked after fence")
	end
	local logged_ok, logged_or_error = xpcall(function()
		Logger.info(LOG, "Exact Karabiner lease fenced; completing controlled %s.",
			transaction.kind)
	end, debug.traceback)
	if not logged_ok then
		return teardown_then_fail_after_fence(transaction,
			"post-fence logger failed: " .. ErrorDescription.describe(logged_or_error))
	end
	transaction.completion_ok = begin_input_drain(transaction)
end

--- Settles a reload that cannot complete under control by replacing the Lua
--- state natively, without the local teardown. The previous worker's stdin EOF
--- then lets the guardian fence the exact lease, as for any uncontrolled reload.
--- @param transaction table The reload.
--- @param stage string Breadcrumb stage naming why.
--- @param message string The error line, written while the logger still runs.
reload_natively = function(transaction, stage, message)
	disarm_reload_deadline(transaction)
	breadcrumb(transaction, stage)
	transaction.settled = true
	-- Once the drain started, a log line would reopen the synchronous sink
	if not transaction.drain_started then pcall(Logger.error, LOG, "%s", message) end
	if not transaction.reload_marked then xpcall(_deps.mark_reload, debug.traceback, transaction.paused) end
	breadcrumb(transaction, "hs_reload_called")
	local reload_ok = xpcall(function()
		return _deps.reload(table.unpack(transaction.arguments, 1, transaction.arguments.n))
	end, debug.traceback)
	transaction.native_reload_scheduled = reload_ok
	if reload_ok then return end
	breadcrumb(transaction, "hs_reload_raised")
	xpcall(function() return _deps.fatal_exit(_deps.fatal_exit_code) end, debug.traceback)
end

--- Reloads natively a controlled reload that did not settle in time, naming the
--- stage it waited on.
--- @param transaction table The reload.
local function expire_reload(transaction)
	transaction.reload_deadline = nil
	if transaction.settled or transaction.kind ~= "reload" then return end
	reload_natively(transaction, "reload_deadline", string.format(
		"Controlled reload did not settle within %.1f s (waiting on %s); reloading natively, the guardian fences the lease on the worker's EOF.",
		_deps.reload_deadline_seconds, M.pending_stage()))
end

--- Arms the deadline of a newly accepted reload.
--- @param transaction table The reload.
--- @return boolean armed
local function arm_reload_deadline(transaction)
	local armed, timer = pcall(_deps.schedule, _deps.reload_deadline_seconds, function() expire_reload(transaction) end)
	local handle_ok, stop = pcall(function() return timer and timer.stop end)
	local usable = armed and handle_ok and type(stop) == "function"
	if usable then transaction.reload_deadline = timer end
	-- A scheduler can deliver the deadline before returning its handle. The
	-- callback already replaced this transaction; retire the returned timer and
	-- never proceed to request a lease on behalf of the retired transaction.
	if transaction.settled then
		disarm_reload_deadline(transaction)
	elseif not usable then
		pcall(Logger.error, LOG, "Controlled reload deadline could not be armed: %s.", ErrorDescription.describe(timer))
	end
	return usable
end

--- Reads the pause state a reload must carry to the next Lua state.
--- @return boolean paused False when it cannot be read: the next state starts awake.
local function capture_pause()
	if _deps.capture_pause == nil then return false end
	local captured, paused = pcall(_deps.capture_pause)
	if captured and type(paused) == "boolean" then return paused end
	pcall(Logger.error, LOG, "The pause state could not be read before the reload: %s.", ErrorDescription.describe(paused))
	return false
end

local function request(kind, reason, arguments, exit_code, on_aborted, require_fresh, prepared_admission)
	if not require_state("request_" .. kind) then return false end
	retry_deadline_cleanup()
	if type(reason) ~= "string" or reason == "" then
		Logger.error(LOG, "Controlled %s requires a non-empty reason.", kind)
		return false
	end
	if _transaction and not _transaction.settled then
		if prepared_admission ~= nil and prepared_admission ~= _transaction.admission then return false end
		if not admission_current(_transaction.admission) then return false end
		-- An owned reload handoff must never silently join an older terminal
		-- transition. Its caller has already published reversible state that only
		-- this exact abort callback can compensate while the Lua environment is
		-- still live.
		if require_fresh == true then return false end
		if kind == "exit" and _transaction.kind == "reload" then
			if _transaction.reload_marked then
				local clear_ok, cleared = xpcall(_deps.clear_reload, debug.traceback)
				if not clear_ok or cleared ~= true then
					-- A completed teardown is already draining the logger.
					if _transaction.teardown_completed then return force_post_teardown_exit(_transaction) end
					return abort_transaction(_transaction, "reload-to-exit upgrade could not clear reload sentinel")
				end
				_transaction.reload_marked = false
			end
			_transaction.kind = "exit"
			_transaction.reason = reason
			_transaction.exit_code = exit_code
			breadcrumb(_transaction, "upgraded_to_exit")
			disarm_reload_deadline(_transaction)
			Logger.info(LOG, "Pending controlled reload upgraded to an exit request.")
			if _transaction.teardown_completed then
				-- The drain remains live and includes records emitted by this added
				-- quit-only teardown pass. TeardownTransaction runs only the new steps.
				local teardown_ok, teardown_result = xpcall(function()
					return _deps.teardown("exit")
				end, debug.traceback)
				if not teardown_ok or teardown_result ~= true then
					return force_post_teardown_exit(_transaction)
				end
			end
		end
		if kind == "exit" and type(on_aborted) == "function"
			and type(_transaction.on_aborted) ~= "function" then
			_transaction.on_aborted = on_aborted
		end
		return true
	end
	local admitted, admission = true, prepared_admission
	if admission == nil then admitted, admission = capture_admission(kind) end
	if admitted ~= true then return false end

	local transaction = {
		kind = kind,
		reason = reason,
		arguments = arguments or table.pack(),
		exit_code = exit_code,
		settled = false,
		completion_ok = nil,
		on_aborted = on_aborted,
		admission = admission,
		paused = kind == "reload" and capture_pause(),
	}
	_transaction = transaction
	breadcrumb(transaction, "accepted")
	if kind == "reload" then
		local armed = arm_reload_deadline(transaction)
		if transaction.settled then return transaction.native_reload_scheduled == true end
		if not armed then
			-- Without the deadline, a lost fence or drain can strand the driver with
			-- remaps revoked indefinitely. Refuse while rollback is still safe.
			return abort_transaction(transaction, "reload deadline unavailable", false)
		end
	end
	-- Who asked is the first question about any reload or quit in a user log, and
	-- the reason was stored on the transaction without ever being written out.
	-- Protected: a failing logger has no other sink to report to, and must never
	-- turn a quit into a refusal.
	pcall(Logger.info, LOG, "Controlled %s requested (reason: %s).", kind, reason)
	if not admission_current(admission) then
		return abort_transaction(transaction, "hotstring publication admission revoked before fence")
	end

	local callback_fired = false
	local function on_fenced(ok, detail)
		if callback_fired then
			-- Before teardown settles this diagnostic still belongs to the pending
			-- native drain. Afterwards the sink may be stopped, so logging here would
			-- resurrect the legacy synchronous file path after finalization.
			if not transaction.settled then
				Logger.warn(LOG, "Duplicate controlled %s lease callback ignored.", transaction.kind)
			end
			return
		end
		callback_fired = true
		-- Native STOPPED is an irreversible commit: every call below it, the logger
		-- included, is protected on its own and ends in the local teardown.
		finish_transaction(transaction, ok == true, detail)
	end

	breadcrumb(transaction, "lease_fence_requested")
	local call_ok, accepted_or_err = xpcall(function()
		return _deps.request_lease(reason, on_fenced)
	end, debug.traceback)
	if not call_ok then
		if transaction.fenced == true and not transaction.settled then
			return teardown_then_fail_after_fence(transaction,
				"lease request raised after exact fence: " .. ErrorDescription.describe(accepted_or_err))
		end
		-- A synchronous callback may already have completed a reload, invoked the
		-- fatal backstop, or rejected the fence. Never log through a possibly
		-- finalized sink nor orphan an already-owned transition afterwards.
		if transaction.settled then return transaction.completion_ok == true end
		return abort_transaction(transaction, "lease request raised: " .. ErrorDescription.describe(accepted_or_err), false)
	end
	if accepted_or_err ~= true and not callback_fired then
		return abort_transaction(transaction, "lease request was rejected", false)
	end
	if callback_fired then return transaction.completion_ok == true end
	return accepted_or_err == true
end

--- Injects the root lifecycle capabilities once all boot-time dependencies exist.
--- @param deps table Exact fence/teardown/drain/finalize/terminal/fatal functions.
--- @return boolean initialized
function M.init(deps)
	if _deps then
		Logger.warn(LOG, "M.init() called more than once — ignoring duplicate call.")
		return false
	end
	if type(deps) ~= "table" then
		Logger.error(LOG, "M.init(): dependency table is required.")
		return false
	end
	for _, name in ipairs({
		"request_lease", "drain_input", "teardown", "begin_drain", "finalize_teardown",
		"reload", "exit", "fatal_exit", "mark_reload", "clear_reload", "schedule",
	}) do
		if type(deps[name]) ~= "function" then
			Logger.error(LOG, "M.init(): dependency '%s' must be a function.", name)
			return false
		end
	end
	if type(deps.fatal_exit_code) ~= "number" or deps.fatal_exit_code % 1 ~= 0
		or deps.fatal_exit_code < 1 or deps.fatal_exit_code > 255 then
		Logger.error(LOG, "M.init(): fatal_exit_code must be an integer from 1 to 255.")
		return false
	end
	if deps.capture_publication_admission ~= nil and type(deps.capture_publication_admission) ~= "function" then
		Logger.error(LOG, "M.init(): optional publication admission must be a function.")
		return false
	end
	if deps.capture_pause ~= nil and type(deps.capture_pause) ~= "function" then
		Logger.error(LOG, "M.init(): optional capture_pause must be a function.")
		return false
	end
	if deps.record_stage ~= nil and type(deps.record_stage) ~= "function" then
		Logger.error(LOG, "M.init(): optional record_stage must be a function.")
		return false
	end
	if deps.report_update_quit ~= nil and type(deps.report_update_quit) ~= "function" then
		Logger.error(LOG, "M.init(): optional report_update_quit must be a function.")
		return false
	end
	if NumberPolicy.timer_delay_ms(deps.user_exit_deadline_seconds) == nil or deps.user_exit_deadline_seconds <= 0 then
		Logger.error(LOG, "M.init(): user_exit_deadline_seconds must be a positive number.")
		return false
	end
	if NumberPolicy.timer_delay_ms(deps.reload_deadline_seconds) == nil or deps.reload_deadline_seconds <= 0 then
		Logger.error(LOG, "M.init(): reload_deadline_seconds must be a positive number.")
		return false
	end
	_deps = deps
	Logger.success(LOG, "Controlled termination coordinator initialized.")
	return true
end

--- Reports initialization without logging, so the early hs.reload wrapper can
--- retain native recovery before any lease generation is allowed to start.
--- @return boolean initialized
function M.is_initialized()
	return _deps ~= nil
end

--- Retries retained native reload-deadline cleanup without logging.
--- @return boolean settled Whether every retained timer stopped.
function M.retry_deadline_cleanup()
	return retry_deadline_cleanup()
end

--- Requests a reload only after the exact lease fence settles.
--- @param reason string Stable diagnostic reason.
--- @param ... any Native hs.reload arguments.
--- @return boolean accepted
function M.request_reload(reason, ...)
	return request("reload", reason, table.pack(...), nil, nil, false)
end

--- Requests an exclusive reload and transfers one reversible caller owner into
--- the coordinator. The abort callback runs only while rollback is still safe;
--- a successful handoff has deliberately no completion callback because
--- hs.reload may return after the logger and local owners have been finalized.
--- @param reason string Stable diagnostic reason.
--- @param on_aborted function Exact pre-fence abort callback.
--- @param ... any Native hs.reload arguments.
--- @return boolean accepted
function M.request_reload_owned(reason, on_aborted, ...)
	if type(on_aborted) ~= "function" then
		Logger.error(LOG, "Owned controlled reload requires an abort callback.")
		return false
	end
	return request("reload", reason, table.pack(...), nil, on_aborted, true)
end

--- Requests process exit only after the exact lease fence settles.
--- @param reason string Stable diagnostic reason.
--- @param exit_code integer|nil Process exit status, default zero.
--- @param on_aborted function|nil Optional emergency callback invoked only when
---   the exact fence reports failure. Ordinary user quits should omit it.
--- @return boolean accepted
function M.request_exit(reason, exit_code, on_aborted)
	if exit_code == nil then exit_code = 0 end
	if type(exit_code) ~= "number" or exit_code % 1 ~= 0 or exit_code < 0 or exit_code > 255 then
		Logger.error(LOG, "Controlled exit code must be an integer from 0 to 255.")
		return false
	end
	if on_aborted ~= nil and type(on_aborted) ~= "function" then
		Logger.error(LOG, "Controlled exit abort callback must be a function when provided.")
		return false
	end
	return request("exit", reason, table.pack(), exit_code, on_aborted, false)
end

--- Reports whether one exact fence currently owns the terminal transition.
--- @return boolean pending
function M.is_pending()
	if not require_state("is_pending") then return false end
	return _admission_abort ~= nil or (_transaction ~= nil and not _transaction.settled)
end

--- Reports, without logging and without requiring initialization, whether a
--- reload or quit already owns the process. The two source watchers ask it when
--- their reload request is refused: one file burst reaches both, the first one's
--- reload is under way, and the second refusal is expected, not a failure.
--- @return boolean in_progress False before init and when nothing is pending.
function M.terminal_in_progress()
	return _admission_abort ~= nil or (_transaction ~= nil and not _transaction.settled)
end

--- Names what kind of terminal transition owns the process, so the menu's Quit can
--- tell a reload (which it abandons) from an exit (which it must not repeat).
--- Never logs.
--- @return string|nil kind "reload", "exit", "admission-abort" (a refused pre-fence
---   release still owns the admission), or nil when nothing owns the process.
function M.pending_kind()
	if _admission_abort ~= nil then return "admission-abort" end
	local transaction = _transaction
	if transaction == nil or transaction.settled then return nil end
	return transaction.kind
end

--- Names the stable reason the active terminal transition was requested with
--- ("watcher", "menu", "hammerspoon_reload"...). Never logs.
--- @return string|nil reason Nil when nothing owns the process.
function M.pending_reason()
	local transaction = _transaction
	if transaction == nil or transaction.settled then return nil end
	return transaction.reason
end

--- Names the stage the active terminal transaction is waiting on. It never logs,
--- so the quit watchdog may call it after the logger sink was finalized.
--- @return string stage
function M.pending_stage()
	if _admission_abort ~= nil then return "hotstring-publication-admission-abort" end
	local transaction = _transaction
	if transaction == nil or transaction.settled then return "none" end
	if transaction.fenced ~= true then return "karabiner-lease-fence" end
	if transaction.input_drained ~= true then return "synthetic-input-drain" end
	if transaction.teardown_pending == true then
		return "local-teardown (awaiting MLX server completion)"
	end
	if transaction.teardown_settled ~= true then return "local-teardown" end
	if transaction.drain_started == true then return "logger-drain" end
	return "terminal-action"
end

--- Requests a user exit after existing publication debt permits admission.
--- A refusal before admission keeps the live VM and never arms the watchdog.
--- The deadline is armed before the exact-fence request; a fence failure, a
--- rejection, or any stage still pending at the deadline force-exits with the
--- non-zero fatal code, and native stdin EOF lets the guardian revoke the lease.
--- @param reason string Stable diagnostic reason.
--- @return boolean accepted True when the controlled exit is under way.
function M.request_user_exit(reason)
	if not require_state("request_user_exit") then return false end
	if type(reason) ~= "string" or reason == "" then
		Logger.error(LOG, "Controlled user exit requires a non-empty reason.")
		return false
	end
	local admitted, admission = capture_admission("exit")
	if admitted ~= true then return false end
	pcall(Logger.info, LOG, "User exit '%s' requested; hard deadline %.1f s.",
		reason, _deps.user_exit_deadline_seconds)
	-- A release swap waiting for this boot keeps the update instead of opening
	-- the previous app (updater/engine/boot_ready.lua); a failure never blocks the exit.
	if _deps.report_update_quit then
		local reported, report_err = pcall(_deps.report_update_quit, reason)
		if not reported then
			pcall(Logger.error, LOG, "The release swap could not be told of the user exit: %s", tostring(report_err))
		end
	end
	return EmergencyExit.request({
		reason = reason,
		deadline_seconds = _deps.user_exit_deadline_seconds,
		exit_code = USER_EXIT_CODE,
		forced_exit_code = _deps.fatal_exit_code,
		schedule = _deps.schedule,
		request_exit = function(exit_reason, code, on_aborted)
			return request("exit", exit_reason, table.pack(), code, on_aborted, false, admission)
		end,
		exit = _deps.fatal_exit,
		describe = M.pending_stage,
	})
end

return M
