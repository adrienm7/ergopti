--- platform/input/synthetic_input.lua

--- ==============================================================================
--- MODULE: Synthetic Input Adapter
--- DESCRIPTION:
--- Builds explicitly tagged Quartz keyboard and mouse events. Keyboard payloads
--- are normally dispatched
--- in one eventtap callback-return batch. Terminal compatibility transfers a
--- sealed callback batch to the same process-wide FIFO, then target-posts it with
--- bounded pacing after callback return; timer/menu producers use one tagged
--- otherMouseUp broker trigger.
---
--- FEATURES & RATIONALE:
--- 1. Exact Provenance: Every emitted event carries a unique user-data tag whose
---    bounded record identifies its session, transaction, key ordinal, and phase.
--- 2. Transaction Ordering: Completion waits for seal, retained async work, and
---    timer-zero confirmation that every callback-return batch was handed off.
--- 3. Ambient Migration Layer: Existing nested injectors can emit into the active
---    callback/transaction without threading a batch through every call frame.
--- 4. Visible Async Failures: Pump, timer, and lifecycle callbacks are isolated by
---    xpcall and reported to the file logger instead of disappearing in HS Console.
--- ==============================================================================

local M = {}

local hs             = hs
local Logger         = require("core.logger.engine.logger")
local Storage        = require("core.fs.adapters.storage")
local TimerScheduler = require("core.events.timer_scheduler")
local LOG            = "platform.input.synthetic_input"

local eventtap = assert(hs and hs.eventtap,
	"platform.input.synthetic_input: hs.eventtap is unavailable")
local event_api = assert(eventtap.event,
	"platform.input.synthetic_input: hs.eventtap.event is unavailable")
local properties = assert(event_api.properties,
	"platform.input.synthetic_input: hs.eventtap.event.properties is unavailable")
local event_types = assert(event_api.types,
	"platform.input.synthetic_input: hs.eventtap.event.types is unavailable")
local USER_DATA_PROPERTY = assert(properties.eventSourceUserData,
	"platform.input.synthetic_input: eventSourceUserData is unavailable")
local SOURCE_PID_PROPERTY = assert(properties.eventSourceUnixProcessID,
	"platform.input.synthetic_input: eventSourceUnixProcessID is unavailable")
local OTHER_MOUSE_UP_EVENT_TYPE = assert(event_types.otherMouseUp,
	"platform.input.synthetic_input: otherMouseUp is unavailable")
local MOUSE_UP_EVENT_TYPES = {
	[assert(event_types.leftMouseUp,
		"platform.input.synthetic_input: leftMouseUp is unavailable")] = true,
	[assert(event_types.rightMouseUp,
		"platform.input.synthetic_input: rightMouseUp is unavailable")] = true,
	[OTHER_MOUSE_UP_EVENT_TYPE] = true,
}
local MOUSE_BUTTON_PROPERTY = assert(properties.mouseEventButtonNumber,
	"platform.input.synthetic_input: mouseEventButtonNumber is unavailable")
local new_key_event = assert(event_api.newKeyEvent,
	"platform.input.synthetic_input: hs.eventtap.event.newKeyEvent is unavailable")
local new_mouse_event = assert(event_api.newMouseEvent,
	"platform.input.synthetic_input: hs.eventtap.event.newMouseEvent is unavailable")
local new_tap = assert(eventtap.new,
	"platform.input.synthetic_input: hs.eventtap.new is unavailable")
local timer_api = assert(hs.timer,
	"platform.input.synthetic_input: hs.timer is unavailable")
local do_after = assert(timer_api.doAfter,
	"platform.input.synthetic_input: hs.timer.doAfter is unavailable")
local delayed_api = assert(timer_api.delayed,
	"platform.input.synthetic_input: hs.timer.delayed is unavailable")
local new_delayed_timer = assert(delayed_api.new,
	"platform.input.synthetic_input: hs.timer.delayed.new is unavailable")
local absolute_time = assert(timer_api.absoluteTime,
	"platform.input.synthetic_input: hs.timer.absoluteTime is unavailable")
local seconds_since_epoch = assert(timer_api.secondsSinceEpoch,
	"platform.input.synthetic_input: hs.timer.secondsSinceEpoch is unavailable")
local CURRENT_PROCESS_ID = assert(hs.processInfo and tonumber(hs.processInfo.processID),
	"platform.input.synthetic_input: hs.processInfo.processID is unavailable")
local mouse_position = assert(hs.mouse and hs.mouse.absolutePosition,
	"platform.input.synthetic_input: hs.mouse.absolutePosition is unavailable")
local application_api = assert(hs.application,
	"platform.input.synthetic_input: hs.application is unavailable")
local application_get = application_api.get

M.MAGIC = "ERGOPTI_SYNTHETIC_V1"
M.RECORD_LIMIT = 4096
M.CONSUMER_LIMIT = 16
-- Keep 64 one-million-tag reservations (more than 67 million events) so a tag
-- evicted from the enrichment ledger during a very large current-session action
-- is not mistaken for pre-reload output. Older dropped ranges fail safe as stale.
M.SESSION_BLOCK_HISTORY_LIMIT = 64
-- A stale tag can be observed by several taps. Bound the central once-only set
-- instead of letting each consumer manufacture its own action boundary.
M.STALE_CONTEXT_DEDUPE_LIMIT = M.RECORD_LIMIT
M.PUMP_DELIVERY_TIMEOUT_SEC = 0.25
-- A physical event reaching a tap this much later than the freshest recent
-- events waited behind the main thread: it is never consumed, replayed or
-- answered with output, which macOS may already have overtaken.
M.STALE_PHYSICAL_EVENT_MS = require("core.events.clock").STALE_PHYSICAL_EVENT_MS
M.PUMP_MOUSE_BUTTON = 31
M.PUMP_WATCHDOG_MAX_FAILURES = 5
M.ACTION_LISTENER_RETRY_SEC = 0.05
M.ACTION_LISTENER_RETRY_MAX_SEC = 0.8
M.ACTION_LISTENER_MAX_ATTEMPTS = 5
M.SERIAL_POST_MAX_ATTEMPTS = 5
M.PERIODIC_OWNER_TICK_SEC = 0.005
M.IDLE_WAITER_TICK_SEC = 0.01
-- After the final delete-pair turn, one turn posts the contiguous replacement
-- suffix and the next settles transaction lifecycle callbacks.
M.PACED_TRAILING_TICKS = 2

local EFFECTS = {
	action = true,
	replacement = true,
}

-- Quartz stores eventSourceUserData as int64_t and Hammerspoon reads/writes it
-- with lua_Integer. The high bits are therefore a self-describing namespace:
-- even after its enrichment record is evicted, an Ergopti event still fails
-- closed as synthetic and retains its action/replacement + loopback semantics.
local TAG_NAMESPACE = 0x455047 -- ASCII "EPG", 23 bits; bit 63 remains clear
local TAG_NAMESPACE_BITS = 23
local TAG_NAMESPACE_SHIFT = 40
local TAG_EFFECT_SHIFT = 39
local TAG_LOOPBACK_SHIFT = 38
local TAG_SEQUENCE_BITS = 38
local TAG_SEQUENCE_LIMIT = 1 << TAG_SEQUENCE_BITS
local TAG_SEQUENCE_MASK = TAG_SEQUENCE_LIMIT - 1
local TAG_BLOCK_SIZE = 1 << 20 -- reserve 1,048,576 unique values per write
local TAG_RESERVATION_KEY = "synthetic_input.next_tag_sequence_v2"
local session_tick = assert(tonumber(absolute_time()),
	"platform.input.synthetic_input: hs.timer.absoluteTime returned no number")
local epoch_microseconds = math.floor(assert(tonumber(seconds_since_epoch()),
	"platform.input.synthetic_input: hs.timer.secondsSinceEpoch returned no number") * 1000000)
local _sequence_next = nil
local _sequence_remaining = 0
local _session_block_starts = {}
local _session_block_count = 0
local _session_block_cursor = 1


--- Remembers one sequence reservation owned by this module instance.
--- The ring is intentionally bounded; ranges older than the history window are
--- treated conservatively as pre-reload if their enrichment is also gone.
--- @param first number First sequence in the reserved block.
local function remember_session_block(first)
	local slot = _session_block_cursor
	_session_block_starts[slot] = first
	_session_block_cursor = (slot % M.SESSION_BLOCK_HISTORY_LIMIT) + 1
	if _session_block_count < M.SESSION_BLOCK_HISTORY_LIMIT then
		_session_block_count = _session_block_count + 1
	end
end


--- Reserves the next globally unique sequence block before any value is used.
--- @return number first_sequence
local function reserve_sequence_block()
	local stored = math.tointeger(Storage.get(TAG_RESERVATION_KEY))
	-- Wall-clock seeding is used only when no persisted high-water exists.
	-- Thereafter the persisted ring position is authoritative, including zero
	-- after a wrap; max(wall, stored) would eventually brick at the hard ceiling.
	local wall_seed = math.floor(epoch_microseconds % (TAG_SEQUENCE_LIMIT - TAG_BLOCK_SIZE))
	local first = stored == nil and wall_seed or (stored % TAG_SEQUENCE_LIMIT)
	local next_block = (first + TAG_BLOCK_SIZE) % TAG_SEQUENCE_LIMIT
	assert(Storage.set(TAG_RESERVATION_KEY, next_block) == true,
		"platform.input.synthetic_input: cannot reserve Quartz tag block")
	remember_session_block(first)
	_sequence_next = first
	_sequence_remaining = TAG_BLOCK_SIZE
	return first
end


local first_sequence = reserve_sequence_block()
local SESSION_ID = string.format("%d:%d:%d", CURRENT_PROCESS_ID, first_sequence, session_tick)

local TRANSACTION_MARKER = {}
local RETAIN_MARKER = {}
local BATCH_MARKER = {}
local PACED_OWNER_MARKER = {}
local PHYSICAL_OWNER_MARKER = {}
local RESERVED_OWNER_MARKER = {}
local IDLE_WAITER_MARKER = {}
local ADMISSION_FENCE_MARKER = {}
local PREPARED_MOUSE_MARKER = {}
local MOUSE_HANDOFF_MARKER = {}

local _generation = 0
local _active_transactions = {}
local _active_transaction_count = 0
local _idle_callbacks = {}
local _idle_waiter_cleanup = {}
local _admission_fence = nil
local _prepared_mouse_count = 0
-- Scheduler-owned recurring handles remain lifecycle debt until cancel()
-- proves the exact native candidate stopped. A refusal keeps that capability
-- strongly owned and pause/reload admission closed while its next tick retries
-- cleanup autonomously.
local _periodic_cleanup_count = 0
local _records = {}
local _oldest_tag = nil
local _newest_tag = nil
local _record_count = 0

-- Identity, rather than a numeric counter, is the production synchronization
-- primitive. Consumers compare this token allocation-free on every event and
-- reconcile their local cursor/logging state when a successful logical action
-- handoff, or a conservatively observed pre-reload action, replaces it. The
-- count exists for diagnostics and tests only.
local _action_epoch = {}
local _action_handoff_count = 0
local _action_handoff_time_ms = nil
local _stale_context_tags = {}
local _stale_context_ring = {}
local _stale_context_count = 0
local _stale_context_cursor = 1

local _pump_tap = nil
local _pump_tap_committed = false
local _pending_by_trigger = {}
local _pending_count = 0
local _pending_loopbacks = {}
local _pending_loopback_count = 0
local _deferred_queue = {}
local _deferred_head = 1
local _deferred_tail = 0
local _broker_scheduled = false
local _broker_timer = nil
local _broker_generation = 0
local _inflight_batch = nil
local _pump_watchdog = nil
local _pump_watchdog_batch = nil
local _pump_watchdog_tag = nil
local wake_idle_waiters

local _callback_stack = {}
local _transaction_stack = {}
local _action_listeners = {}
local _action_listener_count = 0
local _action_dispatcher = nil
local _action_listener_pending = false
local _action_dispatcher_failure_epoch = nil
local _action_dispatcher_failure_count = 0
local _deferred_diagnostics = {}
local _deferred_diagnostic_timer = nil
local _lifecycle_defer_depth = 0
local _deferred_lifecycle_calls = {}
local _deferred_lifecycle_head = 1
local _deferred_lifecycle_tail = 0
local _deferred_lifecycle_dispatcher = nil
local _deferred_lifecycle_backup_dispatcher = nil
local _deferred_lifecycle_fallback_timer = nil
local _deferred_post_callback_count = 0
local _ordered_input = { count = 0, replays = {}, head = 1, tail = 0 }
-- Physical key edges the fence pairs (a key-up waits only behind its own
-- key-down). Kept on this table: the chunk is at Lua's 200-local limit.
_ordered_input.key_edges = {
	[assert(event_types.keyDown, "platform.input.synthetic_input: keyDown is unavailable")] = "down",
	[assert(event_types.keyUp, "platform.input.synthetic_input: keyUp is unavailable")] = "up",
}
local _owned_completion_depth = 0


--- Raises on programmer misuse while keeping the checks out of the event hot path.
--- @param tx table Candidate transaction.
--- @return table tx Valid transaction.
local function require_transaction(tx)
	assert(type(tx) == "table" and tx._marker == TRANSACTION_MARKER,
		"platform.input.synthetic_input: invalid transaction")
	return tx
end


--- Validates a batch handle.
--- @param batch table Candidate batch.
--- @return table batch Valid batch.
local function require_batch(batch)
	assert(type(batch) == "table" and batch._marker == BATCH_MARKER,
		"platform.input.synthetic_input: invalid batch")
	return batch
end


--- Runs user/async code without letting HS swallow the error invisibly.
--- @param label string Callback description.
--- @param fn function Callback.
--- @param ... any Callback arguments.
--- @return boolean ok
local function run_logged(label, fn, ...)
	local args = table.pack(...)
	local ok, err = xpcall(function()
		return fn(table.unpack(args, 1, args.n))
	end, debug.traceback)
	if not ok then
		pcall(Logger.error, LOG, "%s callback failed - %s.", label, tostring(err))
	end
	return ok
end


--- Queues a logger call outside CGEventTap. Error reporting must not perform the
--- logger's synchronous file open/write/flush on the callback it is protecting.
--- @param level string Logger method name.
--- @param format string Format string.
--- @param ... any Format arguments.
local function defer_diagnostic(level, format, ...)
	_deferred_diagnostics[#_deferred_diagnostics + 1] = {
		level = level, format = format, args = table.pack(...),
	}
	if _deferred_diagnostic_timer then return end
	local callback_ran = false
	local ok, timer_or_err = pcall(do_after, 0, function()
		callback_ran = true
		_deferred_diagnostic_timer = nil
		local pending = _deferred_diagnostics
		_deferred_diagnostics = {}
		for _, diagnostic in ipairs(pending) do
			local sink = Logger[diagnostic.level]
			if type(sink) == "function" then
				pcall(sink, LOG, diagnostic.format,
					table.unpack(diagnostic.args, 1, diagnostic.args.n))
			end
		end
	end)
	if ok and timer_or_err ~= nil and not callback_ran then
		_deferred_diagnostic_timer = timer_or_err
	elseif not ok or timer_or_err == nil then
		-- A diagnostic must never become a reason to block or recurse on the HID path.
		_deferred_diagnostics = {}
	end
end


--- Commits physical events that were consumed behind an ordered input action.
--- The action may enqueue synthetic output while it runs, so replay owners are
--- appended only after the last accepted action has completed.
function _ordered_input.release_replays()
	if _ordered_input.count ~= 0 then return end
	while _ordered_input.head <= _ordered_input.tail do
		local owner = _ordered_input.replays[_ordered_input.head]
		if owner and owner.status == "prepared" then
			_ordered_input.commit_replay(owner)
		end
		_ordered_input.replays[_ordered_input.head] = nil
		_ordered_input.head = _ordered_input.head + 1
	end
	_ordered_input.replays = {}
	_ordered_input.head = 1
	_ordered_input.tail = 0
end


--- Drains lifecycle callbacks only from a timer callback, never from CGEventTap.
local function drain_deferred_lifecycle()
	_deferred_lifecycle_fallback_timer = nil
	while _deferred_lifecycle_head <= _deferred_lifecycle_tail do
		local call = _deferred_lifecycle_calls[_deferred_lifecycle_head]
		_deferred_lifecycle_calls[_deferred_lifecycle_head] = nil
		_deferred_lifecycle_head = _deferred_lifecycle_head + 1
		run_logged(call.label, call.callback,
			table.unpack(call.args, 1, call.args.n))
		if call.post_callback then
			_deferred_post_callback_count = _deferred_post_callback_count - 1
			assert(_deferred_post_callback_count >= 0,
				"platform.input.synthetic_input: post-callback count underflow")
		end
		if call.ordered_input then
			_ordered_input.count = _ordered_input.count - 1
			assert(_ordered_input.count >= 0,
				"platform.input.synthetic_input: ordered-input count underflow")
			_ordered_input.release_replays()
		end
	end
	_deferred_lifecycle_head = 1
	_deferred_lifecycle_tail = 0
end


do
	local function create_lifecycle_dispatcher(role)
		local ok, dispatcher_or_err = pcall(new_delayed_timer, 0, function()
			drain_deferred_lifecycle()
		end)
		assert(ok and dispatcher_or_err ~= nil
			and type(dispatcher_or_err.start) == "function",
			"platform.input.synthetic_input: deferred lifecycle " .. role
				.. " dispatcher is unavailable: " .. tostring(dispatcher_or_err))
		return dispatcher_or_err
	end
	-- Two independently created native handles avoid stranding callbacks when a
	-- single delayed-timer start fails transiently inside a physical-input fence.
	_deferred_lifecycle_dispatcher = create_lifecycle_dispatcher("primary")
	_deferred_lifecycle_backup_dispatcher = create_lifecycle_dispatcher("backup")
end


--- Starts the strongly retained post-eventtap dispatcher.
--- @return boolean started
local function start_deferred_lifecycle_dispatcher()
	local ok, result = pcall(_deferred_lifecycle_dispatcher.start,
		_deferred_lifecycle_dispatcher, 0)
	if ok and result ~= nil and result ~= false then return true end
	local backup_ok, backup_result = pcall(_deferred_lifecycle_backup_dispatcher.start,
		_deferred_lifecycle_backup_dispatcher, 0)
	if backup_ok and backup_result ~= nil and backup_result ~= false then return true end

	-- If both retained handles fail, make one independently retained doAfter
	-- attempt without waiting for another keystroke/transaction.
	if _deferred_lifecycle_fallback_timer == nil then
		local callback_ran = false
		local fallback_ok, timer_or_err = pcall(do_after, 0, function()
			callback_ran = true
			drain_deferred_lifecycle()
		end)
		if fallback_ok and timer_or_err ~= nil then
			if not callback_ran then _deferred_lifecycle_fallback_timer = timer_or_err end
			return true
		end
		defer_diagnostic("error", "Cannot start deferred lifecycle dispatcher - %s.",
			tostring(timer_or_err or backup_result or result))
	end
	return false
end


--- Enqueues one callback on the retained post-eventtap FIFO.
--- @param label string Diagnostic label.
--- @param callback function Callback.
--- @param args table Packed arguments.
--- @param post_callback boolean Whether this is accepted feature work counted
---        against the lifecycle admission boundary.
--- @param discard_on_refusal boolean|nil Remove this exact FIFO entry if no
---        dispatcher could be armed. Callers returning false must never leave a
---        callback that a later unrelated enqueue can revive.
--- @param ordered_input boolean|nil Whether later physical input must be replayed
---        only after this accepted callback completes.
--- @return boolean scheduled
local function enqueue_deferred_call(label, callback, args, post_callback,
	discard_on_refusal, ordered_input)
	assert(ordered_input ~= true or post_callback == true,
		"platform.input.synthetic_input: ordered input must be lifecycle-owned")
	_deferred_lifecycle_tail = _deferred_lifecycle_tail + 1
	local index = _deferred_lifecycle_tail
	_deferred_lifecycle_calls[index] = {
		label = label,
		callback = callback,
		args = args,
		post_callback = post_callback == true,
		ordered_input = ordered_input == true,
	}
	if post_callback then
		_deferred_post_callback_count = _deferred_post_callback_count + 1
	end
	if ordered_input then
		_ordered_input.count = _ordered_input.count + 1
	end
	if start_deferred_lifecycle_dispatcher() then return true end
	if post_callback or discard_on_refusal == true then
		-- A caller that receives false will pass the original key through. Remove
		-- this exact action atomically so a later enqueue cannot execute a callback
		-- whose ownership was explicitly refused.
		_deferred_lifecycle_calls[index] = nil
		_deferred_lifecycle_tail = index - 1
	end
	if post_callback then
		_deferred_post_callback_count = _deferred_post_callback_count - 1
	end
	if ordered_input then
		_ordered_input.count = _ordered_input.count - 1
		_ordered_input.release_replays()
	end
	return false
end


--- Schedules isolated work on the HS run loop.
--- @param delay number Delay in seconds.
--- @param label string Callback description.
--- @param fn function Callback.
--- @return table|userdata|nil timer Retained HS timer handle, or nil on failure.
local function schedule_after(delay, label, fn)
	local ok, timer_or_err = pcall(do_after, delay, function()
		run_logged(label, fn)
	end)
	if not ok or timer_or_err == nil then
		local detail = tostring(timer_or_err or "hs.timer.doAfter returned nil")
		-- This helper is used by collectors while a CGEventTap callback is still
		-- active. Always defer the diagnostic: synchronous logger sinks open and
		-- flush files, turning an already-failing timer allocation into a tap timeout.
		defer_diagnostic("error", "Cannot schedule %s callback - %s.", label, detail)
		return nil
	end
	return timer_or_err
end


--- Schedules work after the current eventtap callback has returned.
--- @param label string Callback description.
--- @param fn function Callback.
--- @return table|userdata|nil timer
local function schedule_zero(label, fn)
	return schedule_after(0, label, fn)
end


--- Runs one action after the current eventtap callback has returned and retains
--- its native timer until delivery. Callers may safely consume the physical
--- event only when this function returns true.
--- @param label string Diagnostic label.
--- @param fn function Callback.
--- @param ... any Callback arguments.
--- @return boolean scheduled
function M.defer_after_callback(label, fn, ...)
	assert(type(label) == "string" and label ~= "",
		"adapters.synthetic_input.defer_after_callback: label must be non-empty")
	assert(type(fn) == "function",
		"adapters.synthetic_input.defer_after_callback: fn must be a function")
	return enqueue_deferred_call(label, fn, table.pack(...), true)
end


--- Schedules one consumed physical-key action behind the eventtap return.
--- Any later physical event is copied, consumed, and replayed only after this
--- callback has completed and appended all synthetic output it owns.
--- @param label string Diagnostic label.
--- @param fn function Callback.
--- @param ... any Callback arguments.
--- @return boolean scheduled
function M.defer_consumed_input_action(label, fn, ...)
	assert(type(label) == "string" and label ~= "",
		"adapters.synthetic_input.defer_consumed_input_action: label must be non-empty")
	assert(type(fn) == "function",
		"adapters.synthetic_input.defer_consumed_input_action: fn must be a function")
	return enqueue_deferred_call(label, fn, table.pack(...), true, nil, true)
end


--- Allocates one globally unique, self-describing Quartz user-data tag.
--- @param effect string action|replacement.
--- @param loopback boolean Whether keymap must deliberately process this signal.
--- @param physical_replay boolean|nil Whether this is a delayed physical event.
--- @return integer tag
local function next_tag(effect, loopback, physical_replay)
	if _sequence_remaining == 0 then reserve_sequence_block() end
	local sequence = _sequence_next
	_sequence_next = (_sequence_next + 1) % TAG_SEQUENCE_LIMIT
	_sequence_remaining = _sequence_remaining - 1
	local flags = effect == "action" and (1 << TAG_EFFECT_SHIFT) or 0
	-- replacement+loopback is intentionally reserved for a delayed physical
	-- replay. It remains self-describing after bounded-ledger eviction, yet can
	-- never acquire the action-loopback authority used by F16.
	if loopback or physical_replay then flags = flags | (1 << TAG_LOOPBACK_SHIFT) end
	return (TAG_NAMESPACE << TAG_NAMESPACE_SHIFT) | flags | sequence
end


--- Returns whether a decoded sequence belongs to a block reserved by this
--- module instance. A block may wrap the 38-bit ring, so membership uses modular
--- distance rather than a naive first/last comparison.
--- @param sequence number Decoded tag sequence.
--- @return boolean current_session
local function sequence_is_current_session(sequence)
	for index = 1, _session_block_count do
		local first = _session_block_starts[index]
		if ((sequence - first) % TAG_SEQUENCE_LIMIT) < TAG_BLOCK_SIZE then
			return true
		end
	end
	return false
end


local discard_record


--- Adds one immutable provenance record to the bounded ledger.
--- @param fields table Record fields.
--- @return number tag
local function register_record(fields)
	while _record_count >= M.RECORD_LIMIT do
		local candidate = assert(_oldest_tag,
			"platform.input.synthetic_input: record ledger count/list mismatch")
		while candidate and _records[candidate]._loopback_pinned do
			candidate = _records[candidate]._next
		end
		assert(candidate ~= nil,
			"platform.input.synthetic_input: record ledger exhausted by live loopback events")
		discard_record(candidate)
	end
	local tag = next_tag(fields.effect, fields.loopback == true,
		fields.physical_replay == true)
	fields.tag = tag
	fields.magic = M.MAGIC
	fields.session = SESSION_ID
	fields.source_pid = CURRENT_PROCESS_ID
	fields.seen_by = {}
	fields.seen_count = 0
	fields._loopback_pinned = fields.loopback == true
		and fields.physical_replay ~= true
	fields._previous = _newest_tag
	fields._next = nil
	_records[tag] = fields
	if _newest_tag then _records[_newest_tag]._next = tag else _oldest_tag = tag end
	_newest_tag = tag
	_record_count = _record_count + 1
	return tag
end


--- Deletes a record that was built but will never be dispatched.
--- @param tag number Record tag.
discard_record = function(tag)
	local record = _records[tag]
	if record == nil then return end
	if record._previous then
		_records[record._previous]._next = record._next
	else
		_oldest_tag = record._next
	end
	if record._next then
		_records[record._next]._previous = record._previous
	else
		_newest_tag = record._previous
	end
	_records[tag] = nil
	_record_count = _record_count - 1
end


--- Validates one opaque prepared-mouse owner, including handed-off retry debt.
--- @param owner table Candidate returned by prepare_mouse_event().
--- @return table|nil prepared Exact owner, or nil.
local function prepared_mouse(owner)
	if type(owner) ~= "table" or owner._marker ~= PREPARED_MOUSE_MARKER
		or owner.event == nil or type(owner.tag) ~= "number" then
		return nil
	end
	return owner
end


--- Validates one mouse owner that has not crossed a native boundary.
--- @param owner table Candidate returned by prepare_mouse_event().
--- @return table|nil prepared Exact active owner, or nil.
local function active_prepared_mouse(owner)
	owner = prepared_mouse(owner)
	if owner == nil or owner.active ~= true or owner.attempted == true
		or owner.handoff_pending == true then return nil end
	return owner
end


--- Releases one pre-handoff lifecycle owner exactly once.
--- @param owner table Prepared mouse owner.
--- @param wake boolean|nil Whether to schedule idle waiters immediately.
local function release_prepared_mouse(owner, wake)
	if owner.lifecycle_counted ~= true then return end
	owner.lifecycle_counted = false
	_prepared_mouse_count = _prepared_mouse_count - 1
	assert(_prepared_mouse_count >= 0,
		"platform.input.synthetic_input: prepared mouse count underflow")
	if wake ~= false and _prepared_mouse_count == 0 and wake_idle_waiters ~= nil then
		wake_idle_waiters()
	end
end


--- Constructs and tags one mouse event without handing it to Quartz.
--- The opaque owner must subsequently be posted, callback-returned, or discarded.
--- Provenance-only mouse events deliberately do not publish an action epoch: the
--- owned event must not invalidate typed or LLM context merely because an
--- Ergopti gesture used a mouse button internally.
--- @param owner string Stable producer/feature owner.
--- @param event_type integer Native mouse event type.
--- @param position table Native mouse position; for a turn of the wheel, its
--- { horizontal, vertical } notches.
--- @param options table|nil { phase, modifiers, source_state_id, click_state, button_number }.
--- @param cleanup boolean Whether this is an already-owned release/compensation.
--- @return table|nil prepared Opaque prepared event owner.
--- @return string|nil detail Construction/tagging refusal detail.
local function prepare_mouse_event(owner, event_type, position, options, cleanup)
	if type(owner) ~= "string" or owner == "" then
		return nil, "owner must be a non-empty string"
	end
	if math.tointeger(event_type) == nil then return nil, "event_type must be an integer" end
	if type(position) ~= "table" then return nil, "position must be a table" end
	if options == nil then options = {} end
	if type(options) ~= "table" then return nil, "options must be a table" end
	local phase = options.phase
	if type(phase) ~= "string" or phase == "" then
		return nil, "phase must be a non-empty string"
	end
	if cleanup == true and (phase ~= "up" or MOUSE_UP_EVENT_TYPES[event_type] ~= true) then
		return nil, "cleanup mouse events must be mouseUp events in the up phase"
	end
	if _admission_fence ~= nil and cleanup ~= true then
		return nil, "lifecycle admission is fenced"
	end

	local constructed, event_or_error = xpcall(function()
		if event_type == event_types.scrollWheel then
			return event_api.newScrollEvent(position, options.modifiers, "line")
		end
		return new_mouse_event(event_type, position, options.modifiers)
	end, debug.traceback)
	if not constructed or event_or_error == nil or event_or_error == false then
		return nil, tostring(event_or_error)
	end
	local method_ok, post_method = pcall(function() return event_or_error.post end)
	if not method_ok or type(post_method) ~= "function" then
		return nil, method_ok and "event.post is unavailable" or tostring(post_method)
	end
	local property_ok, set_property = pcall(function() return event_or_error.setProperty end)
	if not property_ok or type(set_property) ~= "function" then
		return nil, property_ok and "event.setProperty is unavailable" or tostring(set_property)
	end

	if options.source_state_id ~= nil then
		local source_property = properties.eventSourceStateID
		if source_property == nil then return nil, "eventSourceStateID is unavailable" end
		local state_ok, state_result = xpcall(function()
			return set_property(event_or_error, source_property, options.source_state_id)
		end, debug.traceback)
		if not state_ok or state_result == nil or state_result == false then
			return nil, tostring(state_result)
		end
	end

	-- A click sequence's state (2 on a double-click's second down and up) and a
	-- middle button's number: without them Quartz reads two single clicks, or
	-- the default other button.
	for _, field in ipairs({ { "click_state", "mouseEventClickState", 1 }, { "button_number", "mouseEventButtonNumber", 0 } }) do
		local value = options[field[1]]
		if value ~= nil then
			if math.tointeger(value) == nil or value < field[3] then
				return nil, field[1] .. " must be an integer of at least " .. field[3]
			end
			local property = properties[field[2]]
			if property == nil then return nil, field[2] .. " is unavailable" end
			local set_ok, set_result = xpcall(function()
				return set_property(event_or_error, property, value)
			end, debug.traceback)
			if not set_ok or set_result == nil or set_result == false then
				return nil, tostring(set_result)
			end
		end
	end

	_generation = _generation + 1
	local tag = register_record({
		generation = _generation,
		owner = owner,
		effect = "action",
		batch = 0,
		ordinal = 1,
		phase = phase,
		control = false,
		loopback = false,
	})
	local tagged, tag_result = xpcall(function()
		return set_property(event_or_error, USER_DATA_PROPERTY, tag)
	end, debug.traceback)
	if not tagged or tag_result == nil or tag_result == false then
		discard_record(tag)
		return nil, tostring(tag_result)
	end
	local prepared = {
		_marker = PREPARED_MOUSE_MARKER,
		active = true,
		attempted = false,
		handed_off = false,
		handoff_pending = false,
		committed = false,
		lifecycle_counted = true,
		event = event_or_error,
		tag = tag,
	}
	_prepared_mouse_count = _prepared_mouse_count + 1
	return prepared
end


--- The native mouse event type of a name (leftMouseDown, otherMouseUp...),
--- so a producer names its events without reaching for the OS API itself.
--- @param name string An hs.eventtap.event.types name.
--- @return integer event_type
function M.mouse_event_type(name)
	return assert(event_types[name], "synthetic_input: unknown mouse event type " .. tostring(name))
end


--- Prepares one forward mouse action while lifecycle admission is open.
--- @param owner string Stable producer/feature owner.
--- @param event_type integer Native mouse event type.
--- @param position table Native mouse position.
--- @param options table|nil { phase, modifiers, source_state_id, click_state, button_number }.
--- @return table|nil prepared Opaque prepared event owner.
--- @return string|nil detail Construction/tagging refusal detail.
function M.prepare_mouse_event(owner, event_type, position, options)
	return prepare_mouse_event(owner, event_type, position, options, false)
end


--- Prepares one turn of the wheel, posted or discarded like a mouse event. It
--- carries no modifier, whatever the hand holds: Ctrl or Cmd still down from
--- the shortcut that asked for it would zoom instead of scrolling.
--- @param owner string Stable producer/feature owner.
--- @param horizontal integer Notches, positive to the left as Quartz counts them.
--- @param vertical integer Notches, positive up.
--- @return table|nil prepared Opaque prepared event owner.
--- @return string|nil detail Construction/tagging refusal detail.
function M.prepare_scroll_event(owner, horizontal, vertical)
	if math.tointeger(horizontal) == nil or math.tointeger(vertical) == nil then
		return nil, "scroll offsets must be integers"
	end
	return prepare_mouse_event(owner, event_types.scrollWheel, { horizontal, vertical },
		{ phase = "down", modifiers = {} }, false)
end


--- Prepares an already-owned mouseUp cleanup even after admission is fenced.
--- This capability cannot authorize a new down or drag action.
--- @param owner string Stable producer/feature owner.
--- @param event_type integer Native mouse-up event type.
--- @param position table Native mouse position.
--- @param options table|nil { phase="up", modifiers, source_state_id }.
--- @return table|nil prepared Opaque prepared event owner.
--- @return string|nil detail Construction/tagging refusal detail.
function M.prepare_mouse_cleanup_event(owner, event_type, position, options)
	return prepare_mouse_event(owner, event_type, position, options, true)
end


--- Discards one event that definitely never crossed a native handoff boundary.
--- @param owner table Opaque owner returned by prepare_mouse_event().
--- @return boolean discarded
function M.discard_mouse_event(owner)
	owner = active_prepared_mouse(owner)
	if owner == nil then return false end
	discard_record(owner.tag)
	owner.active = false
	owner.event = nil
	release_prepared_mouse(owner)
	return true
end


--- Posts one prepared event while retaining its provenance after uncertainty.
--- A false/throw after post() was attempted leaves the same owner retryable: the
--- first native call may already have handed Quartz the event, so its tag cannot
--- be revoked and compensating/retry logic must keep exact ownership.
--- @param owner table Opaque owner returned by prepare_mouse_event().
--- @return boolean committed
--- @return string|nil detail Native refusal detail.
function M.post_mouse_event(owner)
	owner = prepared_mouse(owner)
	if owner == nil or owner.committed == true then
		return false, "prepared mouse event is unavailable"
	end
	if owner.attempted ~= true then
		if active_prepared_mouse(owner) == nil then return false, "prepared mouse event is not active" end
		owner.active = false
		owner.attempted = true
		owner.handed_off = true
		-- Do not schedule an idle waiter between ownership transfer and the native
		-- post boundary. The waiter's periodic owner wakes after this turn.
		release_prepared_mouse(owner, false)
	elseif owner.handed_off ~= true then
		return false, "prepared mouse event was not handed off"
	end
	local posted, result_or_error = xpcall(function()
		return owner.event:post()
	end, debug.traceback)
	if not posted or result_or_error == nil or result_or_error == false then
		return false, tostring(result_or_error)
	end
	owner.committed = true
	return true
end


--- Validates and freezes prepared events for one eventtap callback handoff.
--- Lifecycle ownership remains active until commit_mouse_handoff() is called at
--- the callback's final non-reentrant boundary.
--- @param owners table Dense array of prepared mouse-event owners.
--- @return table|nil handoff Opaque validated handoff owner.
--- @return string|nil detail Validation refusal detail.
function M.prepare_mouse_handoff(owners)
	if type(owners) ~= "table" or #owners == 0 then
		return nil, "owners must be a non-empty array"
	end
	local seen = {}
	for index, owner in ipairs(owners) do
		if active_prepared_mouse(owner) == nil or owner.attempted == true then
			return nil, "prepared mouse event at index " .. tostring(index) .. " is unavailable"
		end
		if seen[owner] then return nil, "prepared mouse event is duplicated" end
		seen[owner] = true
	end
	local handoff = {
		_marker = MOUSE_HANDOFF_MARKER,
		active = true,
		owners = {},
		events = {},
	}
	for index, owner in ipairs(owners) do
		owner.handoff_pending = true
		handoff.owners[index] = owner
		handoff.events[index] = owner.event
	end
	return handoff
end


--- Commits one prepared callback handoff at the final non-reentrant boundary.
--- No native operation is performed here; the returned events must be returned
--- immediately by the owning eventtap callback.
--- @param handoff table Opaque owner returned by prepare_mouse_handoff().
--- @return table events Raw native events for the callback return value.
function M.commit_mouse_handoff(handoff)
	assert(type(handoff) == "table" and handoff._marker == MOUSE_HANDOFF_MARKER
		and handoff.active == true,
		"adapters.synthetic_input.commit_mouse_handoff: invalid handoff owner")
	-- The callback must return to Quartz without another scheduler/native
	-- boundary. Accepted idle waiters retain their periodic fallback and wake
	-- after this callback has returned.
	for _, owner in ipairs(handoff.owners) do
		assert(prepared_mouse(owner) ~= nil and owner.active == true
			and owner.attempted ~= true and owner.handoff_pending == true,
			"adapters.synthetic_input.commit_mouse_handoff: prepared owner changed")
		owner.active = false
		owner.attempted = true
		owner.handed_off = true
		owner.handoff_pending = false
		owner.committed = true
		release_prepared_mouse(owner, false)
	end
	handoff.active = false
	return handoff.events
end


--- Invokes a transaction lifecycle callback with logging isolation.
--- @param label string Callback description.
--- @param callback function Callback.
--- @param ... any Callback arguments.
local function invoke_lifecycle(label, callback, ...)
	if _owned_completion_depth > 0 then
		return run_logged(label, callback, ...)
	end
	-- Lifecycle APIs are intentionally always asynchronous. A terminal
	-- transaction or an idle adapter can be observed from a raw eventtap that did
	-- not enter an ambient collector (reload/quit is the important case). Running
	-- the callback inline there could reload Hammerspoon before Quartz receives the
	-- callback's return table.
	return enqueue_deferred_call(label, callback, table.pack(...), false)
end


--- Returns whether every accepted user producer and native cleanup owner is idle.
--- Post-eventtap work is counted from acceptance, before it has a chance to open
--- its transaction, closing the final idle-to-PAUSED admission race.
--- @return boolean idle
local function lifecycle_is_idle()
	return _active_transaction_count == 0
		and _deferred_post_callback_count == 0
		and _periodic_cleanup_count == 0
		and _prepared_mouse_count == 0
end


--- Adds an exact scheduler-owned native capability to cleanup debt once.
--- @param owner table Periodic/idle owner.
local function retain_periodic_cleanup(owner)
	if owner.cleanup_counted == true then return end
	owner.cleanup_counted = true
	_periodic_cleanup_count = _periodic_cleanup_count + 1
end


--- Removes an exact scheduler-owned native cleanup debt once.
--- @param owner table Periodic/idle owner.
local function release_periodic_cleanup(owner)
	if owner.cleanup_counted ~= true then return end
	owner.cleanup_counted = false
	_periodic_cleanup_count = _periodic_cleanup_count - 1
	assert(_periodic_cleanup_count >= 0,
		"platform.input.synthetic_input: periodic cleanup count underflow")
end


local finish_idle_waiter


--- Releases synthetic lifecycle debt only after TimerScheduler proves that its
--- exact native candidate is gone. A refused cancel stays callback-inert inside
--- the scheduler, whose next native delivery retries cleanup and settles here.
--- @param owner table Periodic/idle owner.
--- @param timer table Scheduler handle.
local function observe_periodic_settlement(owner, timer)
	local registered = TimerScheduler.onSettled(timer, function()
		if owner.timer ~= timer then return end
		owner.timer = nil
		owner.stop_error_reported = false
		release_periodic_cleanup(owner)
		if owner.on_native_settled then owner.on_native_settled() end
		if owner._marker == IDLE_WAITER_MARKER then
			_idle_waiter_cleanup[owner] = nil
			if owner.settling == true then finish_idle_waiter(owner) end
		end
	end)
	assert(registered == true,
		"platform.input.synthetic_input: periodic settlement observer rejected")
end


--- Stops one exact scheduler-owned recurring handle; refusal remains
--- autonomously retryable through TimerScheduler's retained native candidate.
--- @param owner table Periodic/idle owner.
--- @param label string Diagnostic label.
--- @return boolean settled
local function stop_periodic_handle(owner, label)
	local timer = owner.timer
	if timer == nil then
		release_periodic_cleanup(owner)
		return true
	end
	local ok, result = pcall(TimerScheduler.cancel, timer)
	if ok and result == true then
		assert(owner.timer ~= timer,
			"platform.input.synthetic_input: settled periodic timer remained published")
		return true
	end
	retain_periodic_cleanup(owner)
	if owner.stop_error_reported ~= true then
		owner.stop_error_reported = true
		defer_diagnostic("error", "%s cleanup remains pending - %s.",
			label, tostring(result))
	end
	return false
end


--- Retries release of an inert idle-waiter timer without re-running user work.
--- @param owner table Idle waiter owner.
--- @return boolean settled
local function stop_idle_waiter(owner)
	if type(owner) ~= "table" or owner._marker ~= IDLE_WAITER_MARKER then return true end
	local settled = stop_periodic_handle(owner, "Idle waiter timer")
	if settled then
		_idle_waiter_cleanup[owner] = nil
		return true
	end
	_idle_waiter_cleanup[owner] = true
	return false
end


--- Removes one waiter from the slow-path queue after its periodic owner wins.
--- @param owner table Idle waiter owner.
local function remove_queued_idle_waiter(owner)
	for index = #_idle_callbacks, 1, -1 do
		if _idle_callbacks[index] == owner then
			table.remove(_idle_callbacks, index)
			return
		end
	end
end


--- Publishes one already-stopped idle waiter exactly once.
--- @param owner table Idle waiter owner.
finish_idle_waiter = function(owner)
	if owner.callback_delivered == true then return end
	remove_queued_idle_waiter(owner)
	owner.callback_delivered = true
	owner.settling = false
	run_logged("when_idle", owner.callback)
end


--- Completes one accepted active-state waiter exactly once.
--- @param owner table Idle waiter owner.
local function settle_idle_waiter(owner)
	if owner.active ~= true or not lifecycle_is_idle() then return end
	owner.active = false
	owner.settling = true
	if stop_idle_waiter(owner) then finish_idle_waiter(owner) end
end


--- Attempts the low-latency lifecycle wake for an already-owned idle waiter.
--- The periodic owner is acquired before this entry exists, so a dispatcher
--- refusal can discard the exact entry without losing an accepted callback.
--- @param owner table Idle waiter owner.
--- @return boolean scheduled
local function invoke_when_idle(owner)
	return enqueue_deferred_call("when_idle", function()
		settle_idle_waiter(owner)
	end, table.pack(), false, true)
end


--- Schedules every accepted idle waiter after the last lifecycle owner closes.
wake_idle_waiters = function()
	if not lifecycle_is_idle() or #_idle_callbacks == 0 then return end
	local waiters = _idle_callbacks
	_idle_callbacks = {}
	for _, owner in ipairs(waiters) do
		if owner.active == true then
			-- The periodic timer remains the authoritative fallback if every
			-- one-shot dispatcher refuses this fast completion path.
			invoke_when_idle(owner)
		end
	end
end


--- Acquires an autonomous periodic wake before accepting an active-state waiter.
--- @param callback function Idle callback.
--- @return table|nil owner
local function acquire_idle_waiter(callback)
	local owner = {
		_marker = IDLE_WAITER_MARKER,
		callback = callback,
		active = false,
		settling = false,
		callback_delivered = false,
		timer = nil,
	}
	local timer, committed = TimerScheduler.every(M.IDLE_WAITER_TICK_SEC, function()
		if owner.settling == true then
			if stop_idle_waiter(owner) then finish_idle_waiter(owner) end
			return
		end
		if owner.active ~= true then
			stop_idle_waiter(owner)
			return
		end
		settle_idle_waiter(owner)
	end)
	owner.timer = timer
	observe_periodic_settlement(owner, timer)
	if committed ~= true then
		if owner.timer == timer then
			retain_periodic_cleanup(owner)
			_idle_waiter_cleanup[owner] = true
		end
		defer_diagnostic("error", "Cannot acquire autonomous idle waiter - scheduler refused ownership.")
		return nil
	end
	owner.active = true
	return owner
end


local try_complete
local schedule_broker
local fail_queued_batch
local start_paced_batch
local pump_physical_batch
local pump_reserved_batch
local start_reserved_batch
local start_unowned_fifo_head
local invalidate_paced_owner
local invalidate_periodic_owner
local run_pending_action_listeners
local start_action_dispatcher
local post_deferred_trigger
local publication_allowed


--- Stops the reusable pump watchdog only when it belongs to this batch.
--- @param batch table Deferred batch.
local function clear_pump_watchdog(batch)
	if _pump_watchdog_batch ~= batch then
		batch.watchdog = nil
		return
	end
	if _pump_watchdog and type(_pump_watchdog.stop) == "function" then
		pcall(_pump_watchdog.stop, _pump_watchdog)
	end
	_pump_watchdog_batch = nil
	_pump_watchdog_tag = nil
	batch.watchdog = nil
end


--- Tracks a globally posted loopback until it is posted or cancelled. Unlike a
--- broker batch it cannot be returned through the originating keymap tap, so a
--- physical event fence cancels it rather than allowing it to overtake input.
--- @param batch table Queued loopback batch.
local function track_pending_loopback(batch)
	assert(batch.mode == "loopback" and batch.status == "queued",
		"platform.input.synthetic_input: only a queued loopback can become pending")
	assert(not batch.loopback_pending,
		"platform.input.synthetic_input: loopback batch counted twice")
	_pending_loopbacks[batch] = true
	_pending_loopback_count = _pending_loopback_count + 1
	batch.loopback_pending = true
end


--- Removes a loopback from the physical-ordering fence exactly once.
--- @param batch table Loopback batch.
local function untrack_pending_loopback(batch)
	if not batch.loopback_pending then return end
	_pending_loopbacks[batch] = nil
	_pending_loopback_count = _pending_loopback_count - 1
	assert(_pending_loopback_count >= 0,
		"platform.input.synthetic_input: pending loopback count underflow")
	batch.loopback_pending = false
end


--- Marks one batch terminal and publishes dispatch callbacks.
--- @param batch table Batch.
--- @param status string dispatched|failed|cancelled.
local function finish_batch(batch, status)
	if batch.status == "dispatched" or batch.status == "failed"
		or batch.status == "cancelled" then return end
	untrack_pending_loopback(batch)
	batch.status = status
	local tx = batch.tx
	if status == "failed" then
		tx.failed = true
		tx.failure = tx.failure or "synthetic batch dispatch failed"
	end
	tx.pending_batches = tx.pending_batches - 1
	assert(tx.pending_batches >= 0,
		"platform.input.synthetic_input: transaction batch count underflow")
	-- The original of a physical replay is consumed once it is queued, so such a
	-- replay that ends before its post is a typed key the user never sees. One
	-- refused while it was prepared let the original through: nothing is lost.
	if batch.mode == "physical" and status ~= "dispatched"
		and batch.original_consumed == true and batch.physical_owner.ordinal == 1 then
		pcall(require("core.logger.engine.keystroke_integrity").report_drop, string.format(
			"their delayed replay ended %s before it was posted (%s)",
			status, tostring(tx.failure or "no failure detail")))
	end
	for _, callback in ipairs(tx.dispatched_callbacks) do
		invoke_lifecycle("on_dispatched", callback, tx, batch, status)
	end
	try_complete(tx)
	if batch.mode == "deferred" and schedule_broker then schedule_broker() end
end


--- Completes a transaction exactly once when every ordering gate is clear.
--- @param tx table Transaction.
try_complete = function(tx)
	if tx.completed or not tx.sealed then return end
	if tx.retain_count ~= 0 or tx.pending_batches ~= 0 then return end
	tx.completed = true
	if _active_transactions[tx] then
		_active_transactions[tx] = nil
		_active_transaction_count = _active_transaction_count - 1
		assert(_active_transaction_count >= 0,
			"platform.input.synthetic_input: active transaction count underflow")
	end
	local status = tx.cancelled and "cancelled" or (tx.failed and "failed" or "complete")
	tx.completion_status = status
	for _, callback in ipairs(tx.complete_callbacks) do
		invoke_lifecycle("on_complete", callback, tx, status)
	end
	wake_idle_waiters()
end


--- Schedules the terminal transition after Hammerspoon has consumed a return table.
--- @param batch table Handed-off batch.
local function confirm_dispatched_after_return(batch)
	local timer_handle
	local scheduled_ok, scheduled_result = pcall(schedule_zero,
		"synthetic dispatch", function()
			batch.confirm_timer = nil
			-- If listener timer allocation failed at handoff, this independent
			-- post-return timer is already outside every eventtap callback and is a
			-- safe no-next-key retry path for tooltip/keystats reconciliation.
			if _action_listener_pending and start_action_dispatcher then
				start_action_dispatcher(0)
			end
			local finished_ok, finish_err = pcall(finish_batch, batch, "dispatched")
			if not finished_ok then
				defer_diagnostic("error", "Synthetic dispatch confirmation failed - %s.",
					tostring(finish_err))
			end
		end)
	if scheduled_ok then timer_handle = scheduled_result end
	batch.confirm_timer = timer_handle
	if not timer_handle then
		batch.tx.failed = true
		batch.tx.failure = "dispatch confirmation timer could not be scheduled"
		-- A failed timer cannot establish post-return ordering. Terminate the
		-- transaction as failed instead of hanging forever; completion clients
		-- must only continue their output chain for status == "complete".
		local finished_ok, finish_err = pcall(finish_batch, batch, "failed")
		if not finished_ok then
			defer_diagnostic("error", "Cannot terminate unconfirmed synthetic batch - %s.",
				tostring(finish_err))
		end
	end
end


--- Creates a transaction-owned batch.
--- @param tx table Transaction.
--- @param mode string callback|deferred (callback can commit to paced).
--- @param token table|nil Active retain token when opening after seal.
--- @return table batch
local function create_batch(tx, mode, token)
	require_transaction(tx)
	assert(not tx.cancelled and not tx.completed,
		"platform.input.synthetic_input: transaction is no longer active")
	if tx.sealed then
		assert(type(token) == "table" and token._marker == RETAIN_MARKER
			and token.tx == tx and token.active,
			"platform.input.synthetic_input: a sealed transaction needs its active retain token")
	end
	tx.next_batch_id = tx.next_batch_id + 1
	local batch = {
		_marker = BATCH_MARKER,
		tx = tx,
		id = tx.next_batch_id,
		mode = mode,
		status = "building",
		events = {},
		tags = {},
	}
	tx.pending_batches = tx.pending_batches + 1
	tx.batches[#tx.batches + 1] = batch
	return batch
end


--- Rolls back events created for a batch that will not be dispatched.
--- @param batch table Batch.
local function discard_batch_records(batch)
	if batch.collector and #batch.events > 0 then
		local discarded = {}
		for _, event in ipairs(batch.events) do discarded[event] = true end
		local kept = {}
		for _, event in ipairs(batch.collector.events) do
			if not discarded[event] then kept[#kept + 1] = event end
		end
		batch.collector.events = kept
	end
	for _, tag in ipairs(batch.tags) do discard_record(tag) end
	batch.tags = {}
	batch.events = {}
end


--- Starts the pre-created, strongly retained delayed listener dispatcher.
--- @param delay number Delay before retry.
--- @return boolean started
start_action_dispatcher = function(delay)
	if _action_dispatcher == nil then return false end
	local ok, result = pcall(_action_dispatcher.start, _action_dispatcher, delay)
	if not ok or result == nil or result == false then
		defer_diagnostic("error", "Cannot start synthetic action dispatcher - %s.",
			tostring(result))
		return false
	end
	return true
end


--- Runs the latest action epoch outside an eventtap callback.
--- Each listener acknowledges that exact token only after returning normally;
--- a transient failure is retried without blocking successful siblings.
run_pending_action_listeners = function()
	if not _action_listener_pending then return end
	local token = _action_epoch
	local handoff_time_ms = _action_handoff_time_ms
	local next_retry_sec = nil
	local listeners = {}
	for listener_id, listener in pairs(_action_listeners) do
		listeners[#listeners + 1] = {
			id = listener_id,
			callback = listener.callback,
			record = listener,
		}
	end
	table.sort(listeners, function(a, b) return a.id < b.id end)
	for _, listener in ipairs(listeners) do
		if listener.record.acknowledged_epoch ~= token then
			local record = listener.record
			if record.retry_epoch ~= token then
				record.retry_epoch = token
				record.failure_count = 0
				record.quarantined_epoch = nil
			end
			if record.quarantined_epoch ~= token then
				local ok = run_logged("action listener " .. listener.id,
					listener.callback, token, handoff_time_ms)
				if ok and _action_listeners[listener.id] == record then
					record.acknowledged_epoch = token
					record.failure_count = 0
				else
					record.failure_count = record.failure_count + 1
					if record.failure_count >= M.ACTION_LISTENER_MAX_ATTEMPTS then
						record.quarantined_epoch = token
						pcall(Logger.error, LOG,
							"Action listener '%s' failed %d times; quarantining this epoch until new input or a later action.",
							listener.id, record.failure_count)
					else
						local delay = math.min(M.ACTION_LISTENER_RETRY_SEC
							* (2 ^ (record.failure_count - 1)),
							M.ACTION_LISTENER_RETRY_MAX_SEC)
						next_retry_sec = next_retry_sec and math.min(next_retry_sec, delay) or delay
					end
				end
			end
		end
	end
	_action_listener_pending = false
	local latest_epoch = _action_epoch
	for _, listener in pairs(_action_listeners) do
		if listener.acknowledged_epoch ~= latest_epoch
			and listener.quarantined_epoch ~= latest_epoch then
			_action_listener_pending = true
			break
		end
	end
	if _action_listener_pending then
		-- A newer handoff that arrived while callbacks ran must reconcile
		-- immediately. Retries for the same epoch back off exponentially.
		start_action_dispatcher(latest_epoch ~= token and 0
			or (next_retry_sec or M.ACTION_LISTENER_RETRY_SEC))
	end
end


--- Advances the process-wide action epoch at a real or conservative handoff.
--- @return table token Newly published epoch token.
local function advance_action_epoch()
	_action_epoch = {}
	local time_ok, handoff_ticks = pcall(absolute_time)
	if time_ok and type(handoff_ticks) == "number" then
		_action_handoff_time_ms = handoff_ticks / 1000000
	else
		-- Diagnostic timing must never veto already-authorized user output.
		_action_handoff_time_ms = nil
	end
	_action_handoff_count = _action_handoff_count + 1
	if _action_listener_count > 0 then
		_action_listener_pending = true
		start_action_dispatcher(0)
	end
	return _action_epoch
end


--- Advances once for a pre-reload non-loopback tag, independently of how many
--- taps classify that same Quartz event. Both old actions and replacements can
--- move the cursor/text without updating this module instance's logical buffer.
--- The fixed-size ring bounds memory; if a tag reappears after eviction, another
--- conservative reset is safer than retaining stale state.
--- @param tag number Decoded full event tag.
--- @return boolean advanced
local function publish_stale_context_epoch(tag)
	if _stale_context_tags[tag] then return false end
	local limit = M.STALE_CONTEXT_DEDUPE_LIMIT
	assert(math.tointeger(limit) ~= nil and limit > 0,
		"platform.input.synthetic_input: stale context dedupe limit must be positive")
	if _stale_context_count >= limit then
		local oldest = _stale_context_ring[_stale_context_cursor]
		if oldest ~= nil then _stale_context_tags[oldest] = nil end
	else
		_stale_context_count = _stale_context_count + 1
	end
	_stale_context_ring[_stale_context_cursor] = tag
	_stale_context_tags[tag] = true
	_stale_context_cursor = (_stale_context_cursor % limit) + 1
	advance_action_epoch()
	return true
end


--- Advances the process-wide action epoch once at irrevocable output handoff.
--- Multiple batches may belong to one retained transaction, but consumers only
--- need one invalidation for the whole logical action. Building, queueing,
--- cancellation and failed pump startup remain reversible and never advance it.
--- @param batch table Batch being handed to Quartz.
local function publish_action_epoch(batch)
	local tx = batch.tx
	if not batch.has_observable_action or tx.action_epoch_published then return end
	advance_action_epoch()
	tx.action_epoch_published = true
end


--- Creates and tags one key-down/key-up pair atomically.
--- @param batch table Destination batch.
--- @param modifiers table Modifier names.
--- @param key string|number Key name/code or one UTF-8 character.
--- @param unicode boolean Whether key is Unicode text.
--- @param loopback boolean Whether keymap must process this synthetic signal.
--- @param selftest boolean|nil Whether this is a field-run selftest key.
--- @return table down_event
--- @return table up_event
--- @return number down_tag
--- @return number up_tag
local function build_key_pair(batch, modifiers, key, unicode, loopback, selftest)
	local tx = batch.tx
	local ordinal = tx.next_ordinal + 1
	-- Unicode text rides a carrier key the user is not holding: a key-down of a
	-- key still down is lost, and with it the replacement's first character.
	local code = unicode and require("platform.input.unicode_carrier").keycode() or key
	local down = assert(new_key_event(modifiers, code, true),
		"platform.input.synthetic_input: newKeyEvent returned nil for keyDown")
	local up = assert(new_key_event(modifiers, code, false),
		"platform.input.synthetic_input: newKeyEvent returned nil for keyUp")
	if unicode then
		assert(type(down.setUnicodeString) == "function" and type(up.setUnicodeString) == "function",
			"platform.input.synthetic_input: setUnicodeString is unavailable")
		down:setUnicodeString(key)
		up:setUnicodeString(key)
	end
	assert(type(down.setProperty) == "function" and type(up.setProperty) == "function",
		"platform.input.synthetic_input: event.setProperty is unavailable")
	local common = {
		generation = tx.generation,
		owner = tx.owner,
		effect = tx.effect,
		batch = batch.id,
		ordinal = ordinal,
		control = false,
		loopback = loopback == true,
	}
	local down_tag, up_tag
	local allocated, allocation_err = xpcall(function()
		down_tag = register_record({
			generation = common.generation, owner = common.owner, effect = common.effect,
			batch = common.batch, ordinal = common.ordinal, phase = "down", control = false,
			loopback = common.loopback, selftest = selftest == true,
		})
		up_tag = register_record({
			generation = common.generation, owner = common.owner, effect = common.effect,
			batch = common.batch, ordinal = common.ordinal, phase = "up", control = false,
			loopback = common.loopback, selftest = selftest == true,
		})
	end, debug.traceback)
	if not allocated then
		if down_tag then discard_record(down_tag) end
		if up_tag then discard_record(up_tag) end
		error("platform.input.synthetic_input: cannot allocate key-pair tags - "
			.. tostring(allocation_err), 0)
	end
	local ok, err = pcall(function()
		down:setProperty(USER_DATA_PROPERTY, down_tag)
		up:setProperty(USER_DATA_PROPERTY, up_tag)
	end)
	if not ok then
		discard_record(down_tag)
		discard_record(up_tag)
		error("platform.input.synthetic_input: cannot tag key pair - " .. tostring(err), 0)
	end
	tx.next_ordinal = ordinal
	if tx.effect == "action" and not loopback then
		batch.has_observable_action = true
		batch.first_observable_ordinal = batch.first_observable_ordinal or ordinal
	end
	return down, up, down_tag, up_tag
end


--- Appends a pair and mirrors it into an ambient collector when present.
--- @param batch table Destination batch.
--- @param modifiers table Modifiers.
--- @param key string|number Key.
--- @param unicode boolean Unicode mode.
--- @param collector table|nil Ambient callback collector.
--- @param loopback boolean|nil Whether keymap must process this signal.
--- @param selftest boolean|nil Whether this is a field-run selftest key.
local function append_pair(batch, modifiers, key, unicode, collector, loopback, selftest)
	local down, up, down_tag, up_tag = build_key_pair(batch, modifiers, key, unicode, loopback, selftest)
	batch.events[#batch.events + 1] = down
	batch.events[#batch.events + 1] = up
	batch.tags[#batch.tags + 1] = down_tag
	batch.tags[#batch.tags + 1] = up_tag
	if collector then
		collector.events[#collector.events + 1] = down
		collector.events[#collector.events + 1] = up
	end
end


--- Releases the exact pump tap only after native stop and state both settle.
--- A candidate whose start raised may already be active, so it stays retained
--- as cleanup debt and blocks successor publication until a later retry.
--- @param label string Stable cleanup context.
--- @return boolean settled True only when no native tap remains owned.
local function release_pump_tap(label)
	local tap = _pump_tap
	if tap == nil then return true end
	_pump_tap_committed = false
	local stop_ok, stopped_or_err = xpcall(function()
		return tap:stop()
	end, debug.traceback)
	local probe_ok, enabled_or_err = xpcall(function()
		return tap:isEnabled()
	end, debug.traceback)
	if stop_ok and stopped_or_err ~= false and stopped_or_err ~= nil
		and probe_ok and enabled_or_err == false then
		if _pump_tap == tap then _pump_tap = nil end
		return true
	end
	pcall(Logger.error, LOG, "%s cleanup remains pending: %s.", label,
		tostring(not stop_ok and stopped_or_err
			or (stopped_or_err == false and "stop returned false")
			or (stopped_or_err == nil and "stop returned nil")
			or (not probe_ok and enabled_or_err)
			or "tap remains enabled"))
	return false
end


--- Starts the tagged otherMouseUp pump only when deferred output is first requested.
--- @return boolean started
local function ensure_pump_started()
	if _pump_tap ~= nil then
		if _pump_tap_committed then
			local enabled_ok, enabled = false, false
			if type(_pump_tap.isEnabled) == "function" then
				enabled_ok, enabled = pcall(_pump_tap.isEnabled, _pump_tap)
			end
			if enabled_ok and enabled == true then return true end
			Logger.warn(LOG, "Synthetic batch pump was disabled; recreating it before dispatch.")
		end
		if not release_pump_tap("Synthetic batch pump") then return false end
	end
	local callback
	callback = function(event)
		local consume = false
		local events = nil
		local matched_batch = nil
		local ok, err = xpcall(function()
			if event == nil or type(event.getProperty) ~= "function" then return end
			local read_ok, tag = pcall(event.getProperty, event, USER_DATA_PROPERTY)
			if not read_ok or type(tag) ~= "number" then return end
			-- A delayed trigger may arrive after cancellation/watchdog cleanup removed
			-- its pending mapping and bounded enrichment record. Namespace + reserved
			-- event type still prove it is our broker control event, so consume it rather
			-- than leaking a phantom mouse-up into the frontmost application.
			if M.decode_tag(tag) == nil then return end
			consume = true
			-- The trigger tag mapping is stricter than re-reading the mouse button:
			-- each tag is unique and reserved by this adapter. A second native getter
			-- can fail after ownership was already proven; making it authoritative
			-- leaked the internal otherMouseUp and stranded the queued batch.
			local batch = _pending_by_trigger[tag]
			if batch == nil then return end
			matched_batch = batch
			_pending_by_trigger[tag] = nil
			batch.trigger_tag = nil
			_pending_count = _pending_count - 1
			assert(_pending_count >= 0,
				"platform.input.synthetic_input: pending pump count underflow")
			batch.pending_counted = false
			clear_pump_watchdog(batch)
			if _inflight_batch == batch then _inflight_batch = nil end
			discard_record(tag) -- control tags are never payload provenance
			if batch.status ~= "queued" then
				consume = true
				return
			end
			if not publication_allowed(batch.tx.publication, true) then
				fail_queued_batch(batch, "publication is no longer current", false, true)
				return
			end
			if batch.status ~= "queued" then return end
			publish_action_epoch(batch)
			batch.status = "handed_off"
			events = batch.events
			confirm_dispatched_after_return(batch)
		end, debug.traceback)
		if not ok then
			-- If callback processing failed, recover ownership cheaply enough to suppress
			-- a reserved trigger. An unreadable tag remains indeterminate and passes.
			if not consume and event and type(event.getProperty) == "function" then
				local tag_ok, tag = pcall(event.getProperty, event, USER_DATA_PROPERTY)
				consume = tag_ok and M.decode_tag(tag) ~= nil
				if consume then matched_batch = _pending_by_trigger[tag] end
			end
			defer_diagnostic("error", "Synthetic pump callback failed - %s.", tostring(err))
			if matched_batch and matched_batch.status == "queued" then
				fail_queued_batch(matched_batch,
					"pump callback failed - " .. tostring(err), true, true)
				return true
			end
			return consume, events
		end
		return consume, events
	end
	local ok, tap_or_err = pcall(new_tap, { OTHER_MOUSE_UP_EVENT_TYPE }, callback)
	if not ok or tap_or_err == nil or type(tap_or_err.start) ~= "function" then
		Logger.error(LOG, "Cannot create synthetic batch pump - %s.",
			tostring(tap_or_err or "eventtap.new returned no usable tap"))
		return false
	end
	_pump_tap = tap_or_err
	_pump_tap_committed = false
	local start_ok, started_or_err = pcall(tap_or_err.start, tap_or_err)
	if not start_ok or started_or_err == false or started_or_err == nil then
		Logger.error(LOG, "Cannot start synthetic batch pump - %s.",
			tostring(started_or_err))
		release_pump_tap("Rejected synthetic batch pump")
		return false
	end
	if type(tap_or_err.isEnabled) ~= "function" then
		Logger.error(LOG, "Cannot verify synthetic batch pump - isEnabled is unavailable.")
		release_pump_tap("Unverifiable synthetic batch pump")
		return false
	end
	local enabled_ok, enabled = pcall(tap_or_err.isEnabled, tap_or_err)
	if not enabled_ok or enabled ~= true then
		Logger.error(LOG, "Synthetic batch pump did not enable - %s.",
			tostring(enabled_ok and "CGEventTapCreate failed" or enabled))
		release_pump_tap("Disabled synthetic batch pump")
		return false
	end
	_pump_tap_committed = true
	Logger.success(LOG, "Synthetic batch pump started lazily.")
	return true
end


--- Removes the current broker-trigger claim while leaving its namespace as a
--- tombstone that the always-enabled pump will still consume if delivered late.
--- @param batch table Deferred batch.
local function discard_active_trigger(batch)
	local tag = batch.trigger_tag
	if tag == nil then return end
	_pending_by_trigger[tag] = nil
	batch.trigger_tag = nil
	discard_record(tag)
end


--- Terminates one queued deferred batch and optionally recreates its pump later.
--- @param batch table Queued batch.
--- @param reason string Logged failure reason.
--- @param reset_pump boolean Stop/drop the current pump before the next dispatch.
fail_queued_batch = function(batch, reason, reset_pump, quiet)
	if batch.status ~= "queued" then return end
	if batch.mode == "paced" and invalidate_paced_owner then
		invalidate_paced_owner(batch.paced_owner, "failed")
	elseif batch.mode == "physical" and batch.physical_owner then
		invalidate_periodic_owner(batch.physical_owner, "failed")
	elseif batch.mode == "reserved" and batch.reserved_owner then
		invalidate_periodic_owner(batch.reserved_owner, "failed")
	end
	clear_pump_watchdog(batch)
	if _inflight_batch == batch then _inflight_batch = nil end
	discard_active_trigger(batch)
	if batch.pending_counted then
		_pending_count = _pending_count - 1
		assert(_pending_count >= 0,
			"platform.input.synthetic_input: pending pump count underflow")
		batch.pending_counted = false
	end
	if reset_pump and _pump_tap then
		release_pump_tap("Failed synthetic batch pump")
	end
	discard_batch_records(batch)
	batch.tx.failure = reason
	if quiet then
		defer_diagnostic("error", "Synthetic batch dispatch failed - %s.", reason)
	else
		Logger.error(LOG, "Synthetic batch dispatch failed - %s.", reason)
	end
	finish_batch(batch, "failed")
end


--- Registers/replaces a non-vetoing async listener for action reconciliation.
--- @param listener_id string Stable consumer ID.
--- @param callback function function(epoch_token, handoff_time_ms).
--- @param acknowledged_epoch table|nil Last token already reconciled by caller.
function M.register_action_listener(listener_id, callback, acknowledged_epoch)
	assert(type(listener_id) == "string" and listener_id ~= "",
		"adapters.synthetic_input.register_action_listener: listener_id must be non-empty")
	assert(type(callback) == "function",
		"adapters.synthetic_input.register_action_listener: callback must be a function")
	local previous = _action_listeners[listener_id]
	local is_new = previous == nil
	if is_new then
		assert(_action_listener_count < M.CONSUMER_LIMIT,
			"platform.input.synthetic_input: action listener limit exhausted")
	end
	if _action_dispatcher == nil then
		local created_ok, dispatcher_or_err = pcall(new_delayed_timer, 0, function()
			local token = _action_epoch
			local ran_ok, ran_err = xpcall(run_pending_action_listeners, debug.traceback)
			if ran_ok then
				_action_dispatcher_failure_epoch = nil
				_action_dispatcher_failure_count = 0
			else
				if _action_dispatcher_failure_epoch ~= token then
					_action_dispatcher_failure_epoch = token
					_action_dispatcher_failure_count = 0
				end
				_action_dispatcher_failure_count = _action_dispatcher_failure_count + 1
				_action_listener_pending = true
				pcall(Logger.error, LOG, "Synthetic action dispatcher failed - %s.",
					tostring(ran_err))
				if _action_dispatcher_failure_count >= M.ACTION_LISTENER_MAX_ATTEMPTS then
					for _, record in pairs(_action_listeners) do
						if record.acknowledged_epoch ~= token then
							record.retry_epoch = token
							record.quarantined_epoch = token
						end
					end
					_action_listener_pending = false
					pcall(Logger.error, LOG,
						"Synthetic action dispatcher failed %d times; quarantining this epoch until a later action.",
						_action_dispatcher_failure_count)
				else
					local delay = math.min(M.ACTION_LISTENER_RETRY_SEC
						* (2 ^ (_action_dispatcher_failure_count - 1)),
						M.ACTION_LISTENER_RETRY_MAX_SEC)
					start_action_dispatcher(delay)
				end
			end
		end)
		assert(created_ok and dispatcher_or_err ~= nil
			and type(dispatcher_or_err.start) == "function"
			and type(dispatcher_or_err.stop) == "function",
			"platform.input.synthetic_input: cannot create retained action dispatcher - "
				.. tostring(dispatcher_or_err))
		_action_dispatcher = dispatcher_or_err
	end
	_action_listeners[listener_id] = {
		callback = callback,
		-- Most new consumers start against current state. A stopped/restarted
		-- consumer may supply its last safe token so an action that happened while
		-- it was absent is scheduled instead of falsely acknowledged.
		acknowledged_epoch = acknowledged_epoch == nil and _action_epoch
			or acknowledged_epoch,
		retry_epoch = nil,
		failure_count = 0,
		quarantined_epoch = nil,
	}
	if is_new then _action_listener_count = _action_listener_count + 1 end
	if _action_listeners[listener_id].acknowledged_epoch ~= _action_epoch then
		_action_listener_pending = true
		if not start_action_dispatcher(0) then
			-- Registration is a commitment boundary for consumers such as keymap.
			-- A listener that needs immediate catch-up but owns no scheduled native
			-- dispatcher is not registered: restore the exact previous record/count
			-- so callers can fail closed and retry without exhausting the fixed slot
			-- budget one failed start at a time.
			_action_listeners[listener_id] = previous
			if is_new then _action_listener_count = _action_listener_count - 1 end
			_action_listener_pending = false
			for _, record in pairs(_action_listeners) do
				if record.acknowledged_epoch ~= _action_epoch
					and record.quarantined_epoch ~= _action_epoch then
					_action_listener_pending = true
					break
				end
			end
			if _action_listener_count == 0 then
				pcall(_action_dispatcher.stop, _action_dispatcher)
			end
			return false
		end
	end
	return true
end


--- Removes an async action listener; repeated removal is idempotent.
--- @param listener_id string Stable consumer ID.
--- @return boolean removed
function M.unregister_action_listener(listener_id)
	assert(type(listener_id) == "string" and listener_id ~= "",
		"adapters.synthetic_input.unregister_action_listener: listener_id must be non-empty")
	if _action_listeners[listener_id] == nil then return false end
	_action_listeners[listener_id] = nil
	_action_listener_count = _action_listener_count - 1
	if _action_listener_count == 0 then
		_action_listener_pending = false
		pcall(_action_dispatcher.stop, _action_dispatcher)
	end
	return true
end


--- Returns the opaque epoch token for successful logical action handoffs.
--- The same table is returned allocation-free until the next handoff.
--- @return table token
--- @return number|nil handoff_time_ms Monotonic timestamp of this epoch.
function M.current_action_epoch()
	return _action_epoch, _action_handoff_time_ms
end


--- Closes new synthetic admission only after every active transaction settled.
--- @param owner string Lifecycle owner label.
--- @return table|nil token Exact fence token, or nil when not idle/already fenced.
function M.acquire_admission_fence(owner)
	assert(type(owner) == "string" and owner ~= "",
		"adapters.synthetic_input.acquire_admission_fence: owner must be non-empty")
	if not lifecycle_is_idle() or _admission_fence ~= nil then return nil end
	local token = { _marker = ADMISSION_FENCE_MARKER, owner = owner, active = true }
	_admission_fence = token
	return token
end


--- Reopens synthetic admission for the exact lifecycle fence owner.
--- @param token table Token returned by acquire_admission_fence().
--- @return boolean released
function M.release_admission_fence(token)
	if type(token) ~= "table" or token._marker ~= ADMISSION_FENCE_MARKER
		or token.active ~= true or _admission_fence ~= token then return false end
	token.active = false
	_admission_fence = nil
	return true
end


--- Reports whether a user producer may open a new synthetic transaction.
--- @return boolean open
function M.admission_open()
	return _admission_fence == nil
end


--- Opens one synthetic transaction.
--- @param owner string Stable producer name.
--- @param effect string replacement|action.
--- @param publication table|nil Optional full/off-hook and cached/RAM output guards.
--- @return table tx Opaque transaction.
function M.begin(owner, effect, publication)
	assert(type(owner) == "string" and owner ~= "",
		"adapters.synthetic_input.begin: owner must be a non-empty string")
	assert(EFFECTS[effect] == true,
		"adapters.synthetic_input.begin: effect must be 'replacement' or 'action'")
	assert(_admission_fence == nil,
		"adapters.synthetic_input.begin: lifecycle admission is fenced")
	if publication ~= nil then
		assert(type(publication) == "table" and type(publication.current) == "function"
			and type(publication.cached) == "function", "synthetic publication requires full and cached guards")
	end
	_generation = _generation + 1
	local tx = {
		_marker = TRANSACTION_MARKER,
		owner = owner,
		publication = publication,
		effect = effect,
		generation = _generation,
		sealed = false,
		cancelled = false,
		completed = false,
		failed = false,
		retain_count = 0,
		retains = {},
		pending_batches = 0,
		next_batch_id = 0,
		next_ordinal = 0,
		batches = {},
		dispatched_callbacks = {},
		complete_callbacks = {},
	}
	_active_transactions[tx] = true
	_active_transaction_count = _active_transaction_count + 1
	return tx
end


--- Retains a transaction across one deferred producer.
--- @param tx table Transaction.
--- @return table token Opaque retain token.
function M.retain(tx)
	tx = require_transaction(tx)
	assert(not tx.cancelled and not tx.completed and not tx.sealed,
		"adapters.synthetic_input.retain: transaction is not retainable")
	local token = { _marker = RETAIN_MARKER, tx = tx, active = true }
	tx.retains[token] = true
	tx.retain_count = tx.retain_count + 1
	return token
end


--- Releases one retain token; repeated release is an idempotent no-op.
--- @param tx table Transaction.
--- @param token table Retain token returned by retain().
--- @return boolean released True only on the first release.
function M.release(tx, token)
	tx = require_transaction(tx)
	assert(type(token) == "table" and token._marker == RETAIN_MARKER and token.tx == tx,
		"adapters.synthetic_input.release: token does not belong to transaction")
	if not token.active then return false end
	token.active = false
	tx.retains[token] = nil
	tx.retain_count = tx.retain_count - 1
	assert(tx.retain_count >= 0,
		"platform.input.synthetic_input: transaction retain count underflow")
	try_complete(tx)
	return true
end


--- Registers a callback invoked after each batch is handed off or fails.
--- @param tx table Transaction.
--- @param callback function function(tx, batch, status).
function M.on_dispatched(tx, callback)
	tx = require_transaction(tx)
	assert(type(callback) == "function",
		"adapters.synthetic_input.on_dispatched: callback must be a function")
	assert(not tx.completed,
		"adapters.synthetic_input.on_dispatched: transaction already completed")
	tx.dispatched_callbacks[#tx.dispatched_callbacks + 1] = callback
end


--- Registers a once-only completion callback.
--- Registration after completion invokes it immediately with the final status.
--- @param tx table Transaction.
--- @param callback function function(tx, status).
function M.on_complete(tx, callback)
	tx = require_transaction(tx)
	assert(type(callback) == "function",
		"adapters.synthetic_input.on_complete: callback must be a function")
	if tx.completed then
		invoke_lifecycle("on_complete", callback, tx, tx.completion_status)
		return
	end
	tx.complete_callbacks[#tx.complete_callbacks + 1] = callback
end


--- Invokes callback when every adapter-created transaction is terminal.
--- Active callbacks are retained strongly until the final transaction closes.
--- @param callback function function().
function M.when_idle(callback)
	assert(type(callback) == "function",
		"adapters.synthetic_input.when_idle: callback must be a function")
	local owner = acquire_idle_waiter(callback)
	if owner == nil then return false end
	if lifecycle_is_idle() then
		-- The retained periodic owner is the acceptance authority. This one-shot is
		-- only a latency optimization and is removed exactly if dispatch refuses.
		invoke_when_idle(owner)
	else
		_idle_callbacks[#_idle_callbacks + 1] = owner
	end
	return true
end


--- Declares that no unretained producers will be added.
--- @param tx table Transaction.
--- @return boolean changed False when already sealed.
function M.seal(tx)
	tx = require_transaction(tx)
	if tx.sealed then return false end
	tx.sealed = true
	try_complete(tx)
	return true
end


--- Cancels undispatched work. Already-handed-off batches still reach terminal state.
--- @param tx table Transaction.
--- @return boolean changed False when already cancelled/completed.
function M.cancel(tx)
	tx = require_transaction(tx)
	if tx.cancelled or tx.completed then return false end
	-- Once a paced callback batch owns the consumed physical action, cancellation
	-- cannot retract its output. Refuse the whole cancellation before mutating the
	-- transaction; the serializer or the next physical fence must finish its exact
	-- suffix so pause/reload cannot strand a partial replacement on screen.
	for _, batch in ipairs(tx.batches) do
		local owner = batch.paced_owner
		if owner and owner.guarded_pair == true and batch.status == "queued" then
			-- A pending/uncertain Down owns its release and exact timer retirement.
			owner.publication_cancelled = true
			return false
		end
		if owner and owner.committed == true and batch.status == "queued" then
			if tx.publication ~= nil then
				owner.publication_cancelled = true
				return false
			end
			defer_diagnostic("warn",
				"Cancellation deferred behind committed paced output for '%s'.",
				tostring(tx.owner))
			return false
		end
	end
	tx.cancelled = true
	tx.sealed = true
	for token in pairs(tx.retains) do token.active = false end
	tx.retains = {}
	tx.retain_count = 0
	local loopback_pending = false
	for _, batch in ipairs(tx.batches) do
		if batch.loopback_owner and (batch.status == "building" or batch.status == "queued") then
			-- Atomically cancel untouched siblings, while the exact loopback
			-- retains a possible Down's release, provenance and timer debt.
			batch.loopback_owner.cancel()
			loopback_pending = true
		elseif batch.status == "building" or batch.status == "queued" then
			if batch.paced_owner and invalidate_paced_owner then
				invalidate_paced_owner(batch.paced_owner, "cancelled")
			end
			if batch.physical_owner then
				invalidate_periodic_owner(batch.physical_owner, "cancelled")
			end
			if batch.reserved_owner then
				invalidate_periodic_owner(batch.reserved_owner, "cancelled")
			end
			clear_pump_watchdog(batch)
			if _inflight_batch == batch then _inflight_batch = nil end
			discard_active_trigger(batch)
			if batch.pending_counted then
				_pending_count = _pending_count - 1
				assert(_pending_count >= 0,
					"platform.input.synthetic_input: pending pump count underflow")
				batch.pending_counted = false
			end
			discard_batch_records(batch)
			finish_batch(batch, "cancelled")
		end
	end
	try_complete(tx)
	return not loopback_pending
end


--- Marks an active transaction failed without inventing successful completion.
--- Existing handed-off batches retain their exact settlement ownership; later
--- producers must stop their continuation before calling this boundary.
--- @param tx table Transaction.
--- @param detail any Root-cause diagnostic retained on the transaction.
--- @return boolean changed False when already terminal/cancelled/failed.
function M.fail(tx, detail)
	tx = require_transaction(tx)
	if tx.completed or tx.cancelled or tx.failed then return false end
	tx.failed = true
	tx.failure = tostring(detail or "synthetic producer failed")
	try_complete(tx)
	return true
end


--- Cancels the entire transaction after a high-level emitter fails. High-level
--- calls are atomic transaction operations: an explicit sibling must not survive
--- merely because the failure occurred in a later emitter.
--- @param tx table Transaction to cancel.
--- @param label string Diagnostic emitter label.
local function cancel_failed_emission(tx, label)
	local ok, err = pcall(M.cancel, tx)
	if not ok then
		defer_diagnostic("error", "Cannot cancel failed %s transaction - %s.",
			label, tostring(err))
	end
end


--- Opens a batch that will be returned by the originating eventtap callback.
--- @param tx table Transaction.
--- @param token table|nil Active retain token when tx is already sealed.
--- @return table batch
function M.begin_callback(tx, token)
	return create_batch(tx, "callback", token)
end


--- Opens a batch for timer/menu output through the lazy pump.
--- @param tx table Transaction.
--- @param token table|nil Active retain token when tx is already sealed.
--- @return table batch
function M.begin_batch(tx, token)
	return create_batch(tx, "deferred", token)
end


--- Discards one batch that could not be constructed before dispatch.
--- This is deliberately narrower than cancel(tx): a retained transaction may
--- already have published a prefix and still need to build an exact cleanup
--- sibling. The building batch is terminalized without cancelling that sibling.
--- @param batch table Building batch returned by begin_batch().
--- @return boolean discarded True only for the first building-state discard.
function M.discard_batch(batch)
	batch = require_batch(batch)
	if batch.status ~= "building" then return false end
	discard_batch_records(batch)
	finish_batch(batch, "cancelled")
	return true
end


--- Appends one key-down/key-up pair.
--- @param batch table Batch.
--- @param modifiers table Modifier names.
--- @param key string|number Key name/code.
--- @return boolean success
function M.keyStroke(batch, modifiers, key)
	batch = require_batch(batch)
	assert(batch.status == "building",
		"adapters.synthetic_input.keyStroke: batch is not writable")
	assert(type(modifiers) == "table",
		"adapters.synthetic_input.keyStroke: modifiers must be a table")
	assert(type(key) == "string" or type(key) == "number",
		"adapters.synthetic_input.keyStroke: key must be a string or number")
	append_pair(batch, modifiers, key, false, batch.collector)
	return true
end


--- Appends a tagged loopback pair that keymap must deliberately process.
--- @param batch table Action batch.
--- @param modifiers table Modifier names.
--- @param key string|number Key name/code.
--- @return boolean success
function M.loopbackKeyStroke(batch, modifiers, key)
	batch = require_batch(batch)
	assert(batch.status == "building",
		"adapters.synthetic_input.loopbackKeyStroke: batch is not writable")
	assert(batch.tx.effect == "action",
		"adapters.synthetic_input.loopbackKeyStroke: loopback requires an action transaction")
	assert(type(modifiers) == "table",
		"adapters.synthetic_input.loopbackKeyStroke: modifiers must be a table")
	assert(type(key) == "string" or type(key) == "number",
		"adapters.synthetic_input.loopbackKeyStroke: key must be a string or number")
	append_pair(batch, modifiers, key, false, batch.collector, true)
	return true
end


--- Reads a fresh native translation without publishing or returning the event.
--- Keeping probes here preserves the single raw keyboard-construction owner.
--- @param code number Physical keycode.
--- @param raw_flags number Native modifier mask.
--- @return string characters
function M.keyboard_characters(code, raw_flags)
	local probe = assert(new_key_event({}, code, true), "keyboard translation probe construction failed")
	probe:rawFlags(raw_flags)
	return probe:getCharacters(false)
end


--- Appends UTF-8 text as tagged key pairs, atomically for the whole string.
--- @param batch table Batch.
--- @param value string UTF-8 text.
--- @return boolean success
function M.keyStrokes(batch, value)
	batch = require_batch(batch)
	assert(batch.status == "building",
		"adapters.synthetic_input.keyStrokes: batch is not writable")
	assert(type(value) == "string",
		"adapters.synthetic_input.keyStrokes: value must be a string")
	local event_start = #batch.events
	local tag_start = #batch.tags
	local ordinal_start = batch.tx.next_ordinal
	local collector_start = batch.collector and #batch.collector.events or 0
	local observable_start = batch.has_observable_action
	local first_observable_start = batch.first_observable_ordinal
	local ok, err = xpcall(function()
		if select(2, require("platform.input.unicode_carrier").keycode()) then
			defer_diagnostic("debug",
				"Synthetic text moved off a held key (%d byte(s)); its first character would have been lost.",
				#value)
		end
		for _, codepoint in utf8.codes(value) do
			append_pair(batch, {}, utf8.char(codepoint), true, batch.collector)
		end
	end, debug.traceback)
	if ok then return true end
	for index = tag_start + 1, #batch.tags do discard_record(batch.tags[index]) end
	for index = #batch.tags, tag_start + 1, -1 do batch.tags[index] = nil end
	for index = #batch.events, event_start + 1, -1 do batch.events[index] = nil end
	if batch.collector then
		for index = #batch.collector.events, collector_start + 1, -1 do
			batch.collector.events[index] = nil
		end
	end
	batch.tx.next_ordinal = ordinal_start
	batch.has_observable_action = observable_start
	batch.first_observable_ordinal = first_observable_start
	defer_diagnostic("error", "Cannot build synthetic UTF-8 text - %s.", tostring(err))
	return false, err
end


--- Hands a direct batch to the originating callback and schedules completion.
--- @param batch table Callback batch.
--- @param consume boolean|nil Whether to suppress the original event.
--- @return boolean consume
--- @return table events
function M.finish_callback(batch, consume)
	batch = require_batch(batch)
	assert(batch.mode == "callback" and batch.collector == nil,
		"adapters.synthetic_input.finish_callback: batch is not standalone callback output")
	assert(batch.status == "building",
		"adapters.synthetic_input.finish_callback: batch already finished")
	if consume == nil then consume = #batch.events > 0 end
	assert(type(consume) == "boolean",
		"adapters.synthetic_input.finish_callback: consume must be boolean")
	-- All fallible caller-contract validation is complete before this handoff.
	publish_action_epoch(batch)
	batch.status = "handed_off"
	confirm_dispatched_after_return(batch)
	return consume, (#batch.events > 0 and batch.events or nil)
end


--- Resolves the oldest dispatchable batch without crossing a reserved successor.
--- A reservation is a barrier for every later transaction, including physical
--- input, but its own predecessor may still create deferred batches after the
--- ordinal was reserved. Those exact sibling batches are the sole legal
--- overtakers; otherwise the predecessor could never complete and open the
--- reservation.
--- @return table|nil batch
--- @return integer|nil index
local function next_dispatchable_batch()
	while _deferred_head <= _deferred_tail do
		local batch = _deferred_queue[_deferred_head]
		if not batch or batch.status ~= "queued" then
			_deferred_queue[_deferred_head] = nil
			_deferred_head = _deferred_head + 1
		elseif batch.mode == "reserved"
			and batch.reserved_owner.ready ~= true then
			local predecessor = batch.reserved_owner.predecessor
			for index = _deferred_head + 1, _deferred_tail do
				local candidate = _deferred_queue[index]
				if candidate and candidate.status == "queued"
					and candidate.mode == "deferred"
					and candidate.tx == predecessor then
					return candidate, index
				end
			end
			return nil, nil
		else
			return batch, _deferred_head
		end
	end
	_deferred_queue = {}
	_deferred_head = 1
	_deferred_tail = 0
	return nil, nil
end


--- Pops the batch selected by next_dispatchable_batch().
--- @return table|nil batch
local function pop_deferred_batch()
	local batch, index = next_dispatchable_batch()
	if batch == nil then return nil end
	_deferred_queue[index] = nil
	if index == _deferred_head then _deferred_head = _deferred_head + 1 end
	return batch
end


--- Lazily creates the single strongly retained watchdog used by the FIFO head.
--- @return boolean ready
local function ensure_pump_watchdog()
	if _pump_watchdog ~= nil then return true end
	local ok, handle_or_err = pcall(new_delayed_timer, M.PUMP_DELIVERY_TIMEOUT_SEC, function()
		local batch = _pump_watchdog_batch
		local trigger_tag = _pump_watchdog_tag
		local failure_counted = false
		_pump_watchdog_batch = nil
		_pump_watchdog_tag = nil
		if batch then batch.watchdog = nil end
		local ran_ok, ran_err = xpcall(function()
			if batch == nil or batch.status ~= "queued"
				or batch.trigger_tag ~= trigger_tag then return end
			discard_active_trigger(batch)
			batch.watchdog_failure_count = (batch.watchdog_failure_count or 0) + 1
			failure_counted = true
			if batch.watchdog_failure_count >= M.PUMP_WATCHDOG_MAX_FAILURES then
				fail_queued_batch(batch,
					"synthetic pump trigger repeatedly timed out", true)
				-- A fresh tap remains the tombstone sink for any retired button-31
				-- trigger that Quartz delivers after this payload became terminal.
				ensure_pump_started()
				return
			end
			pcall(Logger.warn, LOG,
				"Synthetic pump trigger was not observed within %.3f s; retrying without dropping output.",
				M.PUMP_DELIVERY_TIMEOUT_SEC)
			if not ensure_pump_started() then
				fail_queued_batch(batch, "synthetic pump could not restart", true)
				return
			end
			post_deferred_trigger(batch)
		end, debug.traceback)
		if not ran_ok then
			pcall(Logger.error, LOG, "Synthetic pump watchdog failed - %s.",
				tostring(ran_err))
			if batch and batch.status == "queued" then
				if not failure_counted then
					batch.watchdog_failure_count = (batch.watchdog_failure_count or 0) + 1
				end
				local recovered_ok, recovered_err = xpcall(function()
					discard_active_trigger(batch)
					if batch.watchdog_failure_count >= M.PUMP_WATCHDOG_MAX_FAILURES then
						fail_queued_batch(batch,
							"synthetic pump watchdog repeatedly failed", true)
						return
					end
					if not ensure_pump_started() then
						fail_queued_batch(batch, "synthetic pump could not recover", true)
						return
					end
					post_deferred_trigger(batch)
				end, debug.traceback)
				if not recovered_ok and batch.status == "queued" then
					pcall(Logger.error, LOG,
						"Synthetic pump watchdog recovery failed - %s.", tostring(recovered_err))
					pcall(fail_queued_batch, batch,
						"synthetic pump watchdog recovery failed", true)
				end
			end
		end
	end)
	if not ok or handle_or_err == nil
		or type(handle_or_err.start) ~= "function"
		or type(handle_or_err.stop) ~= "function" then
		Logger.error(LOG, "Cannot create retained synthetic pump watchdog - %s.",
			tostring(handle_or_err))
		return false
	end
	_pump_watchdog = handle_or_err
	return true
end


--- Arms the reusable watchdog before a trigger can become irrevocable.
--- @param batch table Deferred batch.
--- @param trigger_tag integer Trigger tag.
--- @return boolean armed
local function arm_pump_watchdog(batch, trigger_tag)
	if not ensure_pump_watchdog() then return false end
	assert(_pump_watchdog_batch == nil,
		"platform.input.synthetic_input: pump watchdog is already armed")
	_pump_watchdog_batch = batch
	_pump_watchdog_tag = trigger_tag
	batch.watchdog = _pump_watchdog
	local ok, result = pcall(_pump_watchdog.start, _pump_watchdog,
		M.PUMP_DELIVERY_TIMEOUT_SEC)
	if ok and result ~= nil and result ~= false then return true end
	clear_pump_watchdog(batch)
	_pump_watchdog = nil
	Logger.error(LOG, "Cannot arm retained synthetic pump watchdog - %s.",
		tostring(result))
	return false
end


--- Posts one retryable documented Quartz broker trigger for the FIFO head.
--- A watchdog timeout means run-loop reordering, not lost user intent: retire
--- only that trigger claim and post a fresh one. Any late retired trigger is
--- consumed by the namespace/button tombstone path in the pump callback.
--- @param batch table Deferred batch.
post_deferred_trigger = function(batch)
	if batch.status ~= "queued" then return end
	-- Both the broker and watchdog enter here from owned run-loop timers.
	if not publication_allowed(batch.tx.publication, false) then
		fail_queued_batch(batch, "publication is no longer current", false)
		return
	end
	if batch.status ~= "queued" then return end
	local trigger_tag = nil
	local post_attempted = false
	local ok, err = xpcall(function()
		local position = assert(mouse_position(),
			"hs.mouse.absolutePosition returned nil")
		local trigger = assert(new_mouse_event(OTHER_MOUSE_UP_EVENT_TYPE, position, {}),
			"newMouseEvent returned nil for pump trigger")
		assert(type(trigger.setProperty) == "function" and type(trigger.post) == "function",
			"pump trigger event contract is incomplete")
		trigger_tag = register_record({
			generation = batch.tx.generation,
			owner = batch.tx.owner,
			effect = batch.tx.effect,
			batch = batch.id,
			ordinal = 0,
			phase = "trigger",
			control = true,
			loopback = false,
		})
		batch.trigger_tag = trigger_tag
		trigger:setProperty(MOUSE_BUTTON_PROPERTY, M.PUMP_MOUSE_BUTTON)
		trigger:setProperty(USER_DATA_PROPERTY, trigger_tag)
		_pending_by_trigger[trigger_tag] = batch
		assert(arm_pump_watchdog(batch, trigger_tag),
			"pump watchdog could not be armed before trigger post")
		post_attempted = true
		trigger:post() -- sole 1 ms post is broker-side, never in an input callback
	end, debug.traceback)
	if not ok then
		-- Once post() was attempted, its side effect is uncertain on a native
		-- exception. Keep the pump as a tombstone sink even while failing payload.
		fail_queued_batch(batch, tostring(err), not post_attempted)
	end
end


--- Starts one deferred FIFO batch after the broker timer fires.
--- @param batch table Deferred batch.
local function start_deferred_batch(batch)
	_inflight_batch = batch
	if batch.mode == "paced" then
		start_paced_batch(batch)
		return
	end
	if batch.mode == "physical" then
		pump_physical_batch(batch)
		return
	end
	if batch.mode == "reserved" then
		start_reserved_batch(batch)
		return
	end
	if not ensure_pump_started() then
		fail_queued_batch(batch, "synthetic pump could not start", true)
		return
	end
	post_deferred_trigger(batch)
end


--- Schedules at most one FIFO broker timer and never starts a tap synchronously.
--- @return boolean scheduled
schedule_broker = function()
	if _broker_scheduled or _inflight_batch ~= nil then return true end
	if next_dispatchable_batch() == nil then return true end
	_broker_scheduled = true
	_broker_generation = _broker_generation + 1
	local generation = _broker_generation
	_broker_timer = schedule_zero("synthetic FIFO broker", function()
		if generation ~= _broker_generation then return end
		_broker_timer = nil
		_broker_scheduled = false
		-- The generic zero-delay broker owns only ordinary deferred batches.
		-- Paced/physical/reserved heads already own their exact periodic wake;
		-- starting one here can place a zero turn immediately beside an overdue
		-- cadence tick and post two render turns back to back.
		start_unowned_fifo_head()
	end)
	if _broker_timer then return true end
	-- With no run-loop timer there is no safe fallback from an input callback.
	-- Fail only an ordinary head terminally so completion cannot hang. An owned
	-- head retains its periodic authority, so this generic timer refusal does not
	-- reject a later ordinary batch waiting behind it.
	_broker_scheduled = false
	_broker_generation = _broker_generation + 1
	local head = next_dispatchable_batch()
	if head and head.mode ~= "deferred" then return true end
	local batch = head and pop_deferred_batch() or nil
	if batch then fail_queued_batch(batch, "FIFO broker timer could not be scheduled", false) end
	-- finish_batch normally schedules the next sibling after the flag was cleared.
	-- Keep an explicit backstop for a future finish path that does not recurse.
	if _inflight_batch == nil then schedule_broker() end
	return false
end


--- Enqueues a deferred batch in the single FIFO broker.
--- Payload events are callback-returned and never individually posted.
--- @param batch table Deferred batch.
--- @return boolean scheduled
function M.dispatch(batch)
	batch = require_batch(batch)
	assert(batch.mode == "deferred",
		"adapters.synthetic_input.dispatch: callback batch cannot use the pump")
	assert(batch.status == "building",
		"adapters.synthetic_input.dispatch: batch already dispatched")
	if #batch.events == 0 then
		batch.status = "handed_off"
		confirm_dispatched_after_return(batch)
		return true
	end
	batch.status = "queued"
	_pending_count = _pending_count + 1
	batch.pending_counted = true
	_deferred_tail = _deferred_tail + 1
	_deferred_queue[_deferred_tail] = batch
	return schedule_broker()
end


--- Begins an ambient eventtap collector before a transaction necessarily exists.
--- @return table collector Opaque collector (diagnostic/test use only).
function M.enter_callback()
	local collector = {
		events = {},
		batches = {},
		batch_by_tx = {},
		implicit_transactions = {},
		delivery_mode = "callback",
	}
	_callback_stack[#_callback_stack + 1] = collector
	return collector
end


--- Returns whether one ambient collector is active on this Lua stack.
--- @return boolean active
function M.is_collecting_callback()
	return _callback_stack[#_callback_stack] ~= nil
end


--- Opens a private collector for an action invoked after its eventtap returned.
--- It exists only to let terminal output acquire one paced batch atomically; its
--- payload is globally posted by that owner and is never returned to Quartz.
--- @return table collector
function M.enter_paced_collection()
	assert(_callback_stack[#_callback_stack] == nil,
		"adapters.synthetic_input.enter_paced_collection: nested collector is forbidden")
	local collector = M.enter_callback()
	collector.delivery_mode = "paced"
	return collector
end


--- Closes a private paced collector after every non-cancelled batch committed.
--- No native call, callback, timer start, logger, or allocation occurs here.
--- @return boolean closed
function M.leave_paced_collection()
	local collector = _callback_stack[#_callback_stack]
	assert(collector ~= nil and collector.delivery_mode == "paced",
		"adapters.synthetic_input.leave_paced_collection: no private paced collector")
	for _, batch in ipairs(collector.batches) do
		local settled = batch.status == "cancelled" or batch.status == "failed"
		local owned = batch.mode == "paced" and batch.status == "queued"
			and batch.paced_owner and batch.paced_owner.committed == true
		assert(settled or owned,
			"adapters.synthetic_input.leave_paced_collection: output lacks paced ownership")
	end
	assert(#collector.events == 0,
		"adapters.synthetic_input.leave_paced_collection: unowned events remain")
	assert(next(collector.implicit_transactions) == nil,
		"adapters.synthetic_input.leave_paced_collection: implicit transactions are forbidden")
	_callback_stack[#_callback_stack] = nil
	return true
end


--- Returns the ambient transaction bound by with_transaction(), if any.
--- @return table|nil tx
function M.current_transaction()
	return _transaction_stack[#_transaction_stack]
end


--- Runs a nested emitter under one transaction and always restores prior scope.
--- @param tx table Transaction.
--- @param fn function Function to run.
--- @param ... any Arguments.
--- @return ... any Function results.
function M.with_transaction(tx, fn, ...)
	tx = require_transaction(tx)
	assert(type(fn) == "function",
		"adapters.synthetic_input.with_transaction: fn must be a function")
	assert(not tx.cancelled and not tx.completed,
		"adapters.synthetic_input.with_transaction: transaction is inactive")
	assert(not tx.sealed or tx.retain_count > 0,
		"adapters.synthetic_input.with_transaction: sealed transaction is not retained")
	local args = table.pack(...)
	_transaction_stack[#_transaction_stack + 1] = tx
	local results = table.pack(xpcall(function()
		return fn(table.unpack(args, 1, args.n))
	end, debug.traceback))
	_transaction_stack[#_transaction_stack] = nil
	if not results[1] then error(results[2], 0) end
	return table.unpack(results, 2, results.n)
end


--- Gets or creates the ambient callback batch for a transaction.
--- @param collector table Active collector.
--- @param tx table Transaction.
--- @return table batch
local function collector_batch(collector, tx)
	local batch = collector.batch_by_tx[tx]
	if batch then return batch end
	local token = nil
	if tx.sealed then
		for candidate in pairs(tx.retains) do token = candidate break end
	end
	batch = create_batch(tx, "callback", token)
	batch.collector = collector
	collector.batch_by_tx[tx] = batch
	collector.batches[#collector.batches + 1] = batch
	return batch
end


--- Resolves an explicit/ambient/implicit transaction for an emitter.
--- @param explicit_tx table|nil Optional explicit transaction.
--- @param deferred boolean True outside an eventtap callback.
--- @return table tx
--- @return boolean implicit
local function resolve_emission_transaction(explicit_tx, deferred)
	local tx = explicit_tx or M.current_transaction()
	if tx ~= nil then return require_transaction(tx), false end
	local owner = deferred and "ambient.deferred" or "ambient.callback"
	return M.begin(owner, "action"), true
end


--- Emits one key pair into the ambient collector or through the deferred pump.
--- Delays below one microsecond match Hammerspoon's native useconds_t truncation
--- and are therefore normalized to zero; >=1 us would alter ordering and is rejected.
--- @param modifiers table Modifiers.
--- @param key string|number Key.
--- @param delay number|nil Legacy Hammerspoon delay in microseconds.
--- @param explicit_tx table|nil Transaction override.
--- @return boolean success
--- @return table batch Opaque exact batch for on_dispatched identity checks.
function M.emit_key_stroke(modifiers, key, delay, explicit_tx)
	local collector = _callback_stack[#_callback_stack]
	local tx, implicit = resolve_emission_transaction(explicit_tx, collector == nil)
	local arguments_ok, arguments_err = xpcall(function()
		delay = delay or 0
		assert(type(delay) == "number" and delay >= 0 and delay < 1,
			"adapters.synthetic_input.emit_key_stroke: delay must be in [0, 1) microseconds")
	end, debug.traceback)
	if not arguments_ok then
		cancel_failed_emission(tx, "key-stroke")
		error(arguments_err, 0)
	end
	if collector then
		local batch
		local ok, err = xpcall(function()
			batch = collector_batch(collector, tx)
			M.keyStroke(batch, modifiers, key)
		end, debug.traceback)
		if not ok then
			cancel_failed_emission(tx, "key-stroke")
			error(err, 0)
		end
		if implicit and not tx.cancelled then collector.implicit_transactions[tx] = true end
		return true, batch
	end
	local token = nil
	if tx.sealed then
		for candidate in pairs(tx.retains) do token = candidate break end
	end
	local batch
	local ok, err = xpcall(function()
		batch = M.begin_batch(tx, token)
		M.keyStroke(batch, modifiers, key)
	end, debug.traceback)
	if not ok then
		cancel_failed_emission(tx, "key-stroke")
		error(err, 0)
	end
	local dispatched_ok, scheduled = xpcall(function()
		return M.dispatch(batch)
	end, debug.traceback)
	if not dispatched_ok then
		cancel_failed_emission(tx, "key-stroke")
		error(scheduled, 0)
	end
	if not scheduled then cancel_failed_emission(tx, "key-stroke") end
	if implicit and not tx.cancelled then M.seal(tx) end
	return scheduled, batch
end


-- A block scope: the main chunk is at Lua's 200-local limit, and only the
-- two global-pair emitters need the shared poster.
do
	--- Posts one tagged key pair globally after the current callback, so every
	--- tap, the keymap's included, sees it as an independent Quartz event.
	--- @param tx table Owning transaction.
	--- @param label string Diagnostic label of the emitter.
	--- @param append function fn(batch) appending exactly one tagged pair.
	--- @return boolean accepted
	local function post_global_pair(tx, label, append)
		local token = nil
		if tx.sealed then
			for candidate in pairs(tx.retains) do token = candidate break end
		end
		local batch
		local ok, accepted = xpcall(function()
			batch = create_batch(tx, "loopback", token)
			append(batch)
			assert(not tx.cancelled and not tx.completed and batch.status == "building",
				"loopback construction lost its exact transaction")
			local LoopbackOwner = require("platform.input.synthetic_input_loopback_owner")
			local owner = LoopbackOwner.new(TimerScheduler, batch.events, {
				admit = function() return batch.status == "queued" and not tx.failed and not tx.completed end,
				withdraw = function() untrack_pending_loopback(batch) end,
				discard = function() discard_batch_records(batch) end,
				diagnostic = function(format, detail) defer_diagnostic("error", format, detail) end,
				terminal = function(status, detail)
					if detail then tx.failure = detail end
					if status == "cancelled" then tx.cancelled, tx.sealed = true, true end
					finish_batch(batch, status)
				end,
			})
			batch.loopback_owner = owner
			batch.status = "queued"
			track_pending_loopback(batch)
			-- Acquire retries before native Down: the first global pair now waits
			-- the canonical owner tick instead of a one-shot zero-delay turn.
			return owner.start(M.PERIODIC_OWNER_TICK_SEC)
		end, debug.traceback)
		if not ok then
			tx.failure = tostring(accepted)
			if batch and batch.loopback_owner == nil then
				-- A native constructor may return after reentrant cancellation.
				discard_batch_records(batch)
			end
			cancel_failed_emission(tx, label)
			error(accepted, 0)
		end
		if accepted ~= true then cancel_failed_emission(tx, label) end
		return accepted == true
	end


	--- Emits one action signal that is intentionally routed back through keymap.
	--- @param modifiers table Modifiers.
	--- @param key string|number Key.
	--- @param delay number|nil Legacy delay; only values truncated to zero are valid.
	--- @param explicit_tx table|nil Action transaction override.
	--- @return boolean success
	function M.emit_loopback_key_stroke(modifiers, key, delay, explicit_tx)
		local tx, implicit = resolve_emission_transaction(explicit_tx, true)
		local arguments_ok, arguments_err = xpcall(function()
			delay = delay or 0
			assert(type(delay) == "number" and delay >= 0 and delay < 1,
				"adapters.synthetic_input.emit_loopback_key_stroke: delay must be in [0, 1) microseconds")
			assert(tx.effect == "action",
				"adapters.synthetic_input.emit_loopback_key_stroke: transaction effect must be action")
		end, debug.traceback)
		if not arguments_ok then
			cancel_failed_emission(tx, "loopback key-stroke")
			error(arguments_err, 0)
		end
		local accepted = post_global_pair(tx, "loopback key-stroke", function(batch)
			M.loopbackKeyStroke(batch, modifiers, key)
		end)
		if implicit and not tx.cancelled then M.seal(tx) end
		return accepted
	end


	-- The one producer of the selftest class, read by tests that pin its caller.
	M.SELFTEST_OWNER = "field_run.selftest"

	--- Emits one field-run selftest key pair, posted globally like a loopback so
	--- the keymap tap sees it. The record's selftest field lets the keymap decode
	--- it as typing, but only while the field run's scratch window has the focus
	--- (hotstrings/engine/expander/selftest_gate.lua); everywhere else it is consumed. The
	--- class is a record field, not a tag bit: once its record is evicted the key
	--- is ordinary synthetic output, which no tap counts or expands. It is a
	--- replacement effect, so it publishes no action epoch that would reset the
	--- keymap's buffer between two keys of one typed word. Not loopback-pinned.
	--- @param modifiers table Modifier names.
	--- @param key string|number Key name, code or single character.
	--- @return boolean accepted
	function M.emit_selftest_key_stroke(modifiers, key)
		assert(#_callback_stack == 0,
			"adapters.synthetic_input.emit_selftest_key_stroke: selftest keys are posted outside every eventtap callback")
		assert(type(modifiers) == "table",
			"adapters.synthetic_input.emit_selftest_key_stroke: modifiers must be a table")
		assert(type(key) == "string" or type(key) == "number",
			"adapters.synthetic_input.emit_selftest_key_stroke: key must be a string or number")
		local tx = M.begin(M.SELFTEST_OWNER, "replacement")
		local accepted = post_global_pair(tx, "selftest key-stroke", function(batch)
			append_pair(batch, modifiers, key, false, nil, false, true)
		end)
		if not tx.cancelled then M.seal(tx) end
		return accepted
	end
end


--- Emits UTF-8 text into the ambient collector or through the deferred pump.
--- @param value string UTF-8 text.
--- @param explicit_tx table|nil Transaction override.
--- @return boolean success
function M.emit_key_strokes(value, explicit_tx)
	if value == "" then return true end
	local collector = _callback_stack[#_callback_stack]
	local tx, implicit = resolve_emission_transaction(explicit_tx, collector == nil)
	local arguments_ok, arguments_err = xpcall(function()
		assert(type(value) == "string",
			"adapters.synthetic_input.emit_key_strokes: value must be a string")
	end, debug.traceback)
	if not arguments_ok then
		cancel_failed_emission(tx, "key-strokes")
		error(arguments_err, 0)
	end
	if collector then
		local built_ok, emitted = xpcall(function()
			local batch = collector_batch(collector, tx)
			return M.keyStrokes(batch, value)
		end, debug.traceback)
		if not built_ok then
			cancel_failed_emission(tx, "key-strokes")
			error(emitted, 0)
		end
		if not emitted then cancel_failed_emission(tx, "key-strokes") end
		if implicit and not tx.cancelled then collector.implicit_transactions[tx] = true end
		return emitted
	end
	local token = nil
	if tx.sealed then
		for candidate in pairs(tx.retains) do token = candidate break end
	end
	local batch
	local built_ok, emitted = xpcall(function()
		batch = M.begin_batch(tx, token)
		return M.keyStrokes(batch, value)
	end, debug.traceback)
	if not built_ok then
		cancel_failed_emission(tx, "key-strokes")
		error(emitted, 0)
	end
	if not emitted then
		cancel_failed_emission(tx, "key-strokes")
		return false
	end
	local dispatched_ok, scheduled = xpcall(function()
		return M.dispatch(batch)
	end, debug.traceback)
	if not dispatched_ok then
		cancel_failed_emission(tx, "key-strokes")
		error(scheduled, 0)
	end
	if not scheduled then cancel_failed_emission(tx, "key-strokes") end
	if implicit and not tx.cancelled then M.seal(tx) end
	return scheduled
end


local pump_paced_batch


--- Reads a stable process identity without making an optional PID accessor fail.
--- @param app userdata|table Application object.
--- @return integer|nil pid
local function application_pid(app)
	if app == nil or type(app.pid) ~= "function" then return nil end
	local ok, pid = pcall(app.pid, app)
	if not ok or type(pid) ~= "number" then return nil end
	return math.tointeger(pid)
end


--- Proves that an application-targeted serializer still owns its original PID.
--- A nil/global target needs no application liveness proof.
--- @param app userdata|table|nil Target application.
--- @param pid integer|nil Captured PID.
--- @return boolean live
local function target_is_live(app, pid)
	if app == nil then return true end
	if pid ~= nil and type(application_get) == "function" then
		local ok, current = pcall(application_get, pid)
		if not ok or current == nil then return false end
		local current_pid = application_pid(current)
		-- Once a concrete PID was captured, an unreadable replacement object is
		-- not proof that the same process still owns the target.
		return current_pid == pid
	end
	if type(app.isRunning) == "function" then
		local ok, running = pcall(app.isRunning, app)
		return ok and running == true
	end
	return true
end


--- Stops one pre-acquired periodic owner and fences any late callback.
--- @param owner table Paced/physical owner.
--- @param status string Terminal owner status.
invalidate_periodic_owner = function(owner, status)
	if type(owner) ~= "table" then return end
	if owner.cleanup_requested ~= true then
		owner.cleanup_requested = true
		owner.generation = owner.generation + 1
		owner.status = status
		owner.committed = false
	end
	return stop_periodic_handle(owner, "Periodic synthetic owner")
end


--- Discards provenance only for events that never reached Quartz.
--- @param batch table Serialized batch.
--- @param ordinal integer First unposted event.
local function discard_unposted_suffix(batch, ordinal)
	for index = ordinal, #batch.tags do discard_record(batch.tags[index]) end
	for index = #batch.tags, ordinal, -1 do batch.tags[index] = nil end
end


--- Returns the owner-specific invalidator for a serialized batch.
--- @param owner table Periodic owner.
--- @param status string Terminal status.
local function invalidate_serial_owner(owner, status)
	if owner._marker == PACED_OWNER_MARKER then
		invalidate_paced_owner(owner, status)
	else
		invalidate_periodic_owner(owner, status)
	end
end


--- Finishes a serialized batch exactly once and advances the global FIFO.
--- @param batch table Serialized batch.
--- @param owner table Periodic owner.
--- @param status string dispatched|failed.
--- @param detail string|nil Failure detail.
local function finish_serial_batch(batch, owner, status, detail)
	if batch.status ~= "queued" then return end
	if detail then batch.tx.failure = detail end
	if _inflight_batch == batch then _inflight_batch = nil end
	if batch.pending_counted then
		_pending_count = _pending_count - 1
		assert(_pending_count >= 0,
			"platform.input.synthetic_input: pending serialized count underflow")
		batch.pending_counted = false
	end
	-- Establish any native stop debt before finish_batch can make the transaction
	-- appear idle and synchronously run lifecycle callbacks.
	invalidate_serial_owner(owner, status)
	_owned_completion_depth = _owned_completion_depth + 1
	local ok, err = xpcall(function() finish_batch(batch, status) end, debug.traceback)
	_owned_completion_depth = _owned_completion_depth - 1
	if not ok then
		defer_diagnostic("error", "Serialized batch settlement failed - %s.", tostring(err))
	end
	start_unowned_fifo_head()
end


--- Applies one bounded retry budget to an exact native post ordinal.
--- @param batch table Serialized batch.
--- @param owner table Periodic owner.
--- @param label string Diagnostic label.
--- @param detail any Native failure detail.
--- @return boolean retry True while the exact ordinal remains retryable.
local function retain_or_fail_post(batch, owner, label, detail)
	owner.post_failures = (owner.post_failures or 0) + 1
	owner.status = "queued"
	if owner.post_failures == 1 then
		pcall(Logger.warn, LOG, "%s refused at ordinal %d; exact suffix retained: %s.",
			label, owner.ordinal, tostring(detail))
	end
	if owner.post_failures < M.SERIAL_POST_MAX_ATTEMPTS then return true end
	local failure = string.format("%s permanently refused at ordinal %d after %d attempts: %s",
		label, owner.ordinal, owner.post_failures, tostring(detail))
	pcall(Logger.error, LOG, "%s.", failure)
	discard_unposted_suffix(batch, owner.ordinal)
	finish_serial_batch(batch, owner, "failed", failure)
	return false
end


--- Releases and invalidates one paced owner so an already-queued callback/timer
--- cannot replay its suffix after cancellation, adoption, failure, or completion.
--- @param owner table|nil Paced owner.
--- @param status string Terminal owner status.
invalidate_paced_owner = function(owner, status)
	if type(owner) ~= "table" or owner._marker ~= PACED_OWNER_MARKER then return end
	invalidate_periodic_owner(owner, status)
	local token = owner.token
	owner.token = nil
	if token and token.active then
		local released_ok, release_err = pcall(M.release, owner.tx, token)
		if not released_ok then
			defer_diagnostic("error", "Cannot release paced terminal owner - %s.",
				tostring(release_err))
		end
	end
end


--- Lets a pre-acquired periodic owner recover the global FIFO without allocating
--- anything after commit. Timer-zero normally starts the head immediately; if
--- that timer was accepted but never delivered, the first periodic tick fences
--- its generation and takes over. A late broker callback then becomes inert.
--- @param owner table Paced/physical owner.
local function wake_owned_fifo(owner)
	if owner.committed ~= true or owner.batch.status ~= "queued" then return end
	local batch = owner.batch
	if _inflight_batch == batch then
		if batch.mode == "paced" then pump_paced_batch(batch)
		elseif batch.mode == "reserved" then pump_reserved_batch(batch)
		else pump_physical_batch(batch) end
		return
	end
	if _inflight_batch ~= nil then return end
	local head = next_dispatchable_batch()
	-- A 5 ms physical/reserved owner may only wake its own ordinal. Borrowing its
	-- callback to pump a preceding 20 ms paced head shortens the Terminal render
	-- interval and makes cadence depend on unrelated FIFO siblings.
	if head ~= batch then return end
	if _broker_scheduled then
		_broker_generation = _broker_generation + 1
		_broker_scheduled = false
		if _broker_timer and type(_broker_timer.stop) == "function" then
			pcall(_broker_timer.stop, _broker_timer)
		end
		_broker_timer = nil
	end
	local next_batch = pop_deferred_batch()
	if next_batch then
		assert(next_batch == batch,
			"platform.input.synthetic_input: periodic owner popped a foreign FIFO head")
		start_deferred_batch(next_batch)
	end
end


--- Acquires and starts the retry/cadence owner before any irreversible commit.
--- Its callback is the only post-commit scheduling authority: pump code merely
--- posts one render turn and returns, so timer allocation can never collapse the
--- Terminal pacing workaround into an immediate burst.
--- @param owner table Prepared owner.
--- @param interval number Seconds between ticks.
--- @return boolean acquired
local function acquire_periodic_owner(owner, interval)
	local generation = owner.generation
	local timer, committed = TimerScheduler.every(interval, function()
		if owner.generation ~= generation or owner.cleanup_requested == true then
			stop_periodic_handle(owner, "Periodic synthetic owner")
			return
		end
		local ran, run_error = xpcall(function() wake_owned_fifo(owner) end, debug.traceback)
		if not ran then
			defer_diagnostic("error", "Periodic synthetic owner failed - %s.",
				tostring(run_error))
		end
	end)
	owner.timer = timer
	observe_periodic_settlement(owner, timer)
	if committed ~= true then
		owner.cleanup_requested = true
		owner.generation = owner.generation + 1
		if owner.timer == timer then retain_periodic_cleanup(owner) end
		defer_diagnostic("error",
			"Cannot acquire periodic synthetic owner - scheduler refused ownership.")
		return false
	end
	return true
end


--- Starts an ordinary deferred FIFO head from the already-owned run-loop turn.
--- Paced/physical siblings retain their own periodic wake and must not borrow an
--- immediate turn that would alter their cadence.
start_unowned_fifo_head = function()
	if _inflight_batch ~= nil then return end
	local candidate = next_dispatchable_batch()
	if candidate == nil or candidate.mode ~= "deferred" then return end
	local next_batch = pop_deferred_batch()
	if next_batch then start_deferred_batch(next_batch) end
end


-- Scope these helpers below Lua’s active-local limit in the main adapter chunk.
do
	--- Publishes one guarded terminal only after its periodic capability settled.
	--- @param batch table Exact guarded batch.
	--- @param owner table Exact periodic owner.
	local function finish_guarded_pair(batch, owner)
		if owner.guarded_settling ~= true or owner.timer ~= nil or batch.status ~= "queued" then return end
		if owner.publication_cancelled then batch.tx.cancelled = true end
		finish_serial_batch(batch, owner, owner.terminal_status, owner.terminal_detail)
	end


	--- Fences the exact recurring owner before requesting its native stop.
	--- The settlement callback may finish synchronously; no global state follows it.
	--- @param batch table Exact guarded batch.
	--- @param owner table Exact periodic owner.
	--- @param status string dispatched|failed.
	--- @param detail string|nil Native failure detail.
	local function settle_guarded_pair(batch, owner, status, detail)
		owner.guarded_settling = true
		owner.terminal_status, owner.terminal_detail = status, detail
		invalidate_periodic_owner(owner, status)
		finish_guarded_pair(batch, owner)
	end


	--- Posts one clipboard pair outside event taps, retaining every uncertain Up.
	--- @param batch table FIFO batch with one exact native key pair.
	--- @param owner table Guarded periodic owner.
	local function pump_guarded_pair(batch, owner)
		if owner.pumping or owner.guarded_settling then return end
		owner.pumping = true
		local ran, failure = xpcall(function()
			if owner.awaiting_settlement then
				settle_guarded_pair(batch, owner, owner.failure and "failed" or "dispatched", owner.failure)
				return
			end
			if not owner.release_due then
				-- This is the final native probe before Down. Everything between the
				-- check and post is RAM-only, including conservative release ownership.
				if owner.publication_cancelled or not publication_allowed(batch.tx.publication, false) then
					discard_batch_records(batch)
					settle_guarded_pair(batch, owner, "failed", "clipboard publication is no longer current")
					return
				end
				if owner.publication_cancelled or batch.status ~= "queued" then return end
				owner.release_due = true
				batch.native_down_attempted = true
				owner.ordinal = 2
				local posted, detail = pcall(owner.events[1].post, owner.events[1])
				if not posted then owner.failure = tostring(detail) end
				-- A throwing post may already have delivered Down. Publish a conservative
				-- epoch after its unique attempt; a purely reversible refusal has none.
				local published, epoch_error = pcall(publish_action_epoch, batch)
				if not published then owner.failure = owner.failure or tostring(epoch_error) end
			end
			-- Up compensates an attempted Down regardless of cancellation, clipboard
			-- ownership, or the ordinary five-attempt posting budget. Never replay Down.
			local released, release_error = pcall(owner.events[2].post, owner.events[2])
			if not released then
				owner.failure = owner.failure or tostring(release_error)
				if not owner.release_error_reported then
					owner.release_error_reported = true
					pcall(defer_diagnostic, "error", "Guarded key-up cleanup remains pending: %s.", tostring(release_error))
				end
				return
			end
			if owner.failure then
				pcall(defer_diagnostic, "error", "Guarded native key pair failed: %s.", owner.failure)
			end
			owner.release_due = false
			owner.ordinal = 3
			owner.awaiting_settlement = true
		end, debug.traceback)
		owner.pumping = false
		if not ran then
			owner.failure = owner.failure or tostring(failure)
			if not owner.release_due and not owner.guarded_settling then
				discard_unposted_suffix(batch, owner.ordinal)
				settle_guarded_pair(batch, owner, "failed", owner.failure)
			end
		end
	end


	--- Enqueues one guarded pair under a pre-acquired non-adoptable FIFO owner.
	--- This private macOS extension never joins the ambient callback collector.
	--- @param modifiers table Native modifiers.
	--- @param key string|number Native key.
	--- @param tx table Explicit transaction with full and cached publication guards.
	--- @return boolean accepted
	function M.emit_guarded_key_stroke(modifiers, key, tx)
		tx = require_transaction(tx)
		assert(tx.publication ~= nil, "guarded key pair requires publication authority")
		local batch = M.begin_batch(tx)
		local owner
		local ok, failure = xpcall(function()
			M.keyStroke(batch, modifiers, key)
			owner = {
				_marker = PACED_OWNER_MARKER, guarded_pair = true,
				tx = tx, batch = batch, events = batch.events, ordinal = 1,
				generation = 0, status = "prepared", committed = false,
			}
			owner.pump = function() pump_guarded_pair(batch, owner) end
			owner.on_native_settled = function() finish_guarded_pair(batch, owner) end
			owner.token = M.retain(tx)
			batch.paced_owner = owner
			assert(acquire_periodic_owner(owner, M.PERIODIC_OWNER_TICK_SEC),
				"guarded key pair periodic owner refused")
			assert(not tx.cancelled and not tx.completed and not tx.failed
				and batch.status == "building" and owner.generation == 0
				and not owner.cleanup_requested and owner.timer ~= nil,
				"guarded key pair admission changed while acquiring its owner")
			owner.committed, owner.status = true, "queued"
			batch.mode, batch.status = "paced", "queued"
			_pending_count = _pending_count + 1
			batch.pending_counted = true
			_deferred_tail = _deferred_tail + 1
			_deferred_queue[_deferred_tail] = batch
		end, debug.traceback)
		if not ok then
			if owner then invalidate_paced_owner(owner, "refused") end
			if batch.status == "building" then M.discard_batch(batch)
			else discard_batch_records(batch) end -- a native constructor may finish after reentrant cancellation
			error(failure, 0)
		end
		return true
	end


end


--- Finishes one fully target-posted paced batch and advances the global FIFO.
--- @param batch table Paced batch.
local function finish_paced_batch(batch)
	local owner = batch.paced_owner
	finish_serial_batch(batch, owner, "dispatched")
end


--- Drops a guarded suffix while releasing an already-posted key down exactly.
--- @param batch table Targeted paced publication.
--- @param owner table Exact periodic owner and next native ordinal.
local function refuse_paced_publication(batch, owner)
	if owner.ordinal % 2 == 0 and owner.ordinal <= #owner.events then
		local posted, failure = pcall(owner.events[owner.ordinal].post, owner.events[owner.ordinal], owner.app)
		if not posted then
			retain_or_fail_post(batch, owner, "Programmable cleanup key-up", failure)
			return
		end
		owner.ordinal = owner.ordinal + 1
	end
	discard_unposted_suffix(batch, owner.ordinal)
	if owner.publication_cancelled then batch.tx.cancelled = true end
	finish_serial_batch(batch, owner, "failed", require("diagnostics.engine.adapter_errors").PROGRAMMABLE_PUBLICATION_STALE)
end

--- Evaluates a retained publication; full checks run only on the timer path.
--- @param publication table|nil Optional domain owner.
--- @param cached boolean Selects the RAM-only check.
--- @return boolean current
publication_allowed = function(publication, cached)
	if publication == nil then return true end
	local check = publication.current
	if cached then check = publication.cached end
	local ok, current = pcall(check)
	return ok and current == true
end

--- Posts one complete delete pair per periodic render turn, then the replacement
--- suffix contiguously. A refusal advances no ordinal and returns to the already
--- running periodic owner; it never allocates or immediately retries post-commit.
--- @param batch table Paced batch.
pump_paced_batch = function(batch)
	if batch.status ~= "queued" then return end
	local owner = batch.paced_owner
	if owner and owner.guarded_pair == true then
		owner.pump()
		return
	end
	assert(type(owner) == "table" and owner._marker == PACED_OWNER_MARKER
		and owner.committed == true,
		"platform.input.synthetic_input: queued paced batch has no committed owner")
	if owner.awaiting_settlement == true then
		finish_paced_batch(batch)
		return
	end
	if owner.publication_cancelled or publication_allowed(batch.tx.publication, false) ~= true then
		refuse_paced_publication(batch, owner)
		return
	end
	if not target_is_live(owner.app, owner.target_pid) then
		local failure = string.format("Paced terminal target PID %s is no longer live",
			tostring(owner.target_pid or "unknown"))
		pcall(Logger.error, LOG, "%s; undispatched suffix dropped without rerouting.", failure)
		discard_unposted_suffix(batch, owner.ordinal)
		finish_serial_batch(batch, owner, "failed", failure)
		return
	end
	owner.status = "running"
	if owner.settle_ticks > 0 and owner.ordinal == owner.delete_event_count + 1 then
		owner.settle_ticks = owner.settle_ticks - 1
		return
	end
	if not owner.handoff_published then
		publish_action_epoch(batch)
		owner.handoff_published = true
	end

	local stop_index = #owner.events
	if owner.ordinal <= owner.paced_event_count then
		-- If keyDown succeeded and keyUp refused, retry only that up event on the
		-- next tick; never open a second delete pair in the same render turn.
		stop_index = owner.ordinal + (owner.ordinal % 2 == 1 and 1 or 0)
		stop_index = math.min(stop_index, owner.paced_event_count)
	end
	for index = owner.ordinal, stop_index do
		if owner.publication_cancelled or publication_allowed(batch.tx.publication, true) ~= true then
			refuse_paced_publication(batch, owner)
			return
		end
		local event = owner.events[index]
		local posted, post_error = xpcall(function()
			event:post(owner.app)
		end, debug.traceback)
		if not posted then
			retain_or_fail_post(batch, owner, "Paced terminal post", post_error)
			return
		end
		owner.post_failures = 0
		owner.irreversible = true
		owner.ordinal = index + 1
	end
	if owner.ordinal > #owner.events then
		-- Keep lifecycle effects one render turn behind the final native post. The
		-- already-running owner is the non-fallible completion capability.
		owner.awaiting_settlement = true
		owner.status = "queued"
	end
end


--- Starts the process-wide FIFO head after the originating callback returned.
--- @param batch table Paced batch.
start_paced_batch = function(batch)
	if batch.status ~= "queued" then
		if _inflight_batch == batch then _inflight_batch = nil end
		schedule_broker()
		return
	end
	pump_paced_batch(batch)
end


--- Posts a pre-built terminator only when its domain owner opens the gate.
--- The reserved FIFO position itself blocks later physical replays meanwhile.
--- @param batch table Reserved successor batch.
pump_reserved_batch = function(batch)
	if batch.status ~= "queued" then return end
	local owner = batch.reserved_owner
	assert(type(owner) == "table" and owner._marker == RESERVED_OWNER_MARKER
		and owner.committed == true,
		"platform.input.synthetic_input: queued reserved successor has no committed owner")
	if owner.awaiting_settlement == true then
		finish_serial_batch(batch, owner, "dispatched")
		return
	end
	if owner.ready ~= true then return end
	if not target_is_live(owner.target_app, owner.target_pid) then
		local failure = string.format("Reserved target PID %s is no longer live",
			tostring(owner.target_pid or "unknown"))
		pcall(Logger.error, LOG, "%s; terminator was not rerouted.", failure)
		discard_unposted_suffix(batch, owner.ordinal)
		finish_serial_batch(batch, owner, "failed", failure)
		return
	end
	owner.status = "running"
	for index = owner.ordinal, #owner.events do
		local event = owner.events[index]
		local posted, post_error = xpcall(function()
			if owner.target_app then event:post(owner.target_app) else event:post() end
		end, debug.traceback)
		if not posted then
			retain_or_fail_post(batch, owner, "Reserved terminator post", post_error)
			return
		end
		owner.post_failures = 0
		owner.ordinal = index + 1
	end
	owner.awaiting_settlement = true
	owner.status = "queued"
end


--- Starts one reserved successor from its already-owned periodic wake.
--- @param batch table Reserved successor batch.
start_reserved_batch = function(batch)
	if batch.status ~= "queued" then
		if _inflight_batch == batch then _inflight_batch = nil end
		schedule_broker()
		return
	end
	pump_reserved_batch(batch)
end


--- Posts one owned physical replay only after every older FIFO batch settled.
--- Failure leaves the exact event and target under the pre-acquired periodic
--- owner; the next tick retries without allocating or waiting for new input.
--- @param batch table Physical replay batch.
pump_physical_batch = function(batch)
	if batch.status ~= "queued" then return end
	local owner = batch.physical_owner
	assert(type(owner) == "table" and owner._marker == PHYSICAL_OWNER_MARKER
		and owner.committed == true,
		"platform.input.synthetic_input: queued physical replay has no committed owner")
	if owner.awaiting_settlement == true then
		finish_serial_batch(batch, owner, "dispatched")
		return
	end
	owner.status = "running"
	local posted, post_error = xpcall(function()
		owner.event:post()
	end, debug.traceback)
	if not posted then
		retain_or_fail_post(batch, owner, "Physical replay post", post_error)
		return
	end
	owner.post_failures = 0
	owner.ordinal = 2
	owner.awaiting_settlement = true
	owner.status = "queued"
	require("core.logger.engine.keystroke_integrity").note("replay_posted")
end


--- Prepares reversible ownership of a callback transaction for terminal pacing.
--- This function allocates, validates, and arms every fallible native artifact
--- but neither detaches nor posts an event. The caller must seal, authorize, and
--- commit its local state before passing the owner to commit_collected_paced().
--- @param tx table Active transaction represented in the ambient collector.
--- @param delete_pairs number Number of leading Backspace pairs to pace.
--- @param delay_us number Inter-pair delay in microseconds.
--- @param app userdata|table Target hs.application.
--- @param erase_settle_us number|nil Set for an application that loses fast keys:
---   every pair of the batch is paced, not the erases alone, and what follows the
---   erases waits this long for the field to finish deleting.
--- @return table|nil owner Prepared owner, or nil outside a callback batch.
function M.prepare_collected_paced(tx, delete_pairs, delay_us, app, erase_settle_us)
	tx = require_transaction(tx)
	require("platform.input.paced_batch").require_valid(delete_pairs, delay_us, erase_settle_us)
	assert(app ~= nil,
		"adapters.synthetic_input.prepare_collected_paced: target application is required")

	local collector = _callback_stack[#_callback_stack]
	if collector == nil then return nil end
	local batch = collector.batch_by_tx[tx]
	if batch == nil or batch.status ~= "building" then return nil end
	assert(batch.mode == "callback" and batch.paced_owner == nil,
		"adapters.synthetic_input.prepare_collected_paced: callback batch already has an owner")
	local delete_event_count = delete_pairs * 2
	assert(#batch.events >= delete_event_count,
		"adapters.synthetic_input.prepare_collected_paced: collected batch is shorter than its deletion prefix")
	local paced_event_count, settle_ticks = require("platform.input.paced_batch").extent(#batch.events, delete_event_count, delay_us, erase_settle_us)

	local selected = {}
	local events = {}
	for index, event in ipairs(batch.events) do
		assert((type(event) == "table" or type(event) == "userdata")
			and type(event.post) == "function",
			"adapters.synthetic_input.prepare_collected_paced: event cannot be posted")
		assert(not selected[event],
			"adapters.synthetic_input.prepare_collected_paced: duplicate event identity")
		selected[event] = true
		events[index] = event
	end
	local collector_snapshot = {}
	local remaining = {}
	local found = 0
	for index, event in ipairs(collector.events) do
		collector_snapshot[index] = event
		if selected[event] then
			found = found + 1
		else
			remaining[#remaining + 1] = event
		end
	end
	assert(found == #events,
		"adapters.synthetic_input.prepare_collected_paced: batch is not fully owned by its collector")

	local owner = {
		_marker = PACED_OWNER_MARKER,
		tx = tx,
		batch = batch,
		collector = collector,
		events = events,
		collector_snapshot = collector_snapshot,
		remaining = remaining,
		ordinal = 1,
		delete_event_count = delete_event_count,
		paced_event_count = paced_event_count,
		settle_ticks = settle_ticks,
		delay_sec = delay_us / 1000000,
		-- Worst-case owned cadence when the timer-zero wake is unavailable: one
		-- tick per paced pair, one for the contiguous suffix, and one settlement
		-- tick before transaction lifecycle callbacks may run.
		settlement_budget_sec = (paced_event_count / 2 + settle_ticks + M.PACED_TRAILING_TICKS)
			* (delay_us / 1000000),
		app = app,
		target_pid = application_pid(app),
		generation = 0,
		status = "prepared",
		committed = false,
	}
	owner.token = M.retain(tx)
	batch.paced_owner = owner
	if not acquire_periodic_owner(owner, owner.delay_sec) then
		batch.paced_owner = nil
		invalidate_paced_owner(owner, "refused")
		return nil
	end
	-- The recurring owner is deliberately the sole paced wake. A second
	-- zero-delay callback could run immediately before or after an overdue timer
	-- tick and post two delete pairs without the required render interval.
	return owner
end


--- Returns the conservative post-callback settlement budget captured by a
--- prepared paced plan. Consumers use this immutable value to place their own
--- safety timers after, never inside, the serializer's native delivery window.
--- @param owner table Owner returned by prepare_collected_paced().
--- @return number seconds
function M.paced_settlement_budget(owner)
	assert(type(owner) == "table" and owner._marker == PACED_OWNER_MARKER,
		"adapters.synthetic_input.paced_settlement_budget: invalid owner")
	assert(type(owner.settlement_budget_sec) == "number"
		and owner.settlement_budget_sec > 0,
		"adapters.synthetic_input.paced_settlement_budget: owner has no valid budget")
	return owner.settlement_budget_sec
end


--- Authorizes a sealed prepared owner before any engine-side state mutation.
--- Every assertion and mutable-snapshot check belongs here so the later commit
--- is a guaranteed in-memory ownership transfer.
--- @param owner table Owner returned by prepare_collected_paced().
--- @return boolean authorized
function M.authorize_collected_paced(owner)
	assert(type(owner) == "table" and owner._marker == PACED_OWNER_MARKER,
		"adapters.synthetic_input.authorize_collected_paced: invalid owner")
	assert(owner.status == "prepared" and owner.committed == false,
		"adapters.synthetic_input.authorize_collected_paced: owner is not prepared")
	local tx = require_transaction(owner.tx)
	local batch = require_batch(owner.batch)
	local collector = _callback_stack[#_callback_stack]
	assert(tx.sealed == true and not tx.cancelled and not tx.completed,
		"adapters.synthetic_input.authorize_collected_paced: transaction is not sealed and active")
	assert(owner.token and owner.token.active,
		"adapters.synthetic_input.authorize_collected_paced: retain token is inactive")
	assert(owner.timer ~= nil,
		"adapters.synthetic_input.authorize_collected_paced: periodic owner is not live")
	assert(collector == owner.collector and batch.collector == collector
		and batch.status == "building" and batch.mode == "callback",
		"adapters.synthetic_input.authorize_collected_paced: callback ownership changed")
	assert(#batch.events == #owner.events
		and #collector.events == #owner.collector_snapshot,
		"adapters.synthetic_input.authorize_collected_paced: prepared output changed")
	for index, event in ipairs(owner.events) do
		assert(batch.events[index] == event,
			"adapters.synthetic_input.authorize_collected_paced: batch order changed")
	end
	for index, event in ipairs(owner.collector_snapshot) do
		assert(collector.events[index] == event,
			"adapters.synthetic_input.authorize_collected_paced: collector order changed")
	end
	owner.status = "authorized"
	return true
end


--- Commits an authorized owner to the process-wide FIFO after engine state.
--- All validation and native scheduling already committed in authorize; this
--- path invokes no callback, logger, timer, assertion, or application API.
--- @param owner table Owner authorized by authorize_collected_paced().
--- @return boolean committed Always true for an authorized owner.
function M.commit_collected_paced(owner)
	local batch = owner.batch
	local collector = owner.collector
	owner.committed = true
	owner.status = "queued"
	batch.mode = "paced"
	batch.status = "queued"
	_pending_count = _pending_count + 1
	batch.pending_counted = true
	_deferred_tail = _deferred_tail + 1
	_deferred_queue[_deferred_tail] = batch
	collector.events = owner.remaining
	owner.remaining = nil
	return true
end


--- Pre-builds a synthetic successor under an isolated collector and acquires its
--- autonomous FIFO owner before the originating physical key can be consumed.
--- @param predecessor table Replacement transaction that must complete first.
--- @param build function Constructs the exact terminator events.
--- @param target_app userdata|table|nil Terminal target; nil keeps global routing.
--- @return table|nil owner Prepared successor owner.
function M.prepare_reserved_successor(predecessor, build, target_app)
	predecessor = require_transaction(predecessor)
	assert(type(build) == "function",
		"adapters.synthetic_input.prepare_reserved_successor: build must be a function")
	local owner = {
		_marker = RESERVED_OWNER_MARKER,
		predecessor = predecessor,
		target_app = target_app,
		target_pid = application_pid(target_app),
		generation = 0,
		status = "preparing",
		committed = false,
		ready = false,
		ordinal = 1,
	}
	if not acquire_periodic_owner(owner, M.PERIODIC_OWNER_TICK_SEC) then return nil end

	local collector = M.enter_callback()
	local tx = nil
	local ok, build_error = xpcall(function()
		tx = M.begin("terminator_replay", "replacement")
		M.with_transaction(tx, function()
			assert(build() ~= false, "reserved successor construction refused")
		end)
		assert(#collector.batches == 1 and collector.batch_by_tx[tx] ~= nil,
			"reserved successor must build exactly one batch")
		local batch = collector.batch_by_tx[tx]
		assert(#batch.events > 0,
			"reserved successor constructed no events")
		assert(M.seal(tx) == true,
			"reserved successor transaction could not be sealed")
		owner.tx = tx
		owner.batch = batch
		owner.events = batch.events
		batch.reserved_owner = owner
	end, debug.traceback)
	assert(_callback_stack[#_callback_stack] == collector,
		"platform.input.synthetic_input: reserved collector ownership changed")
	_callback_stack[#_callback_stack] = nil
	if not ok then
		if tx then pcall(M.cancel, tx) end
		invalidate_periodic_owner(owner, "refused")
		defer_diagnostic("error", "Cannot prepare reserved synthetic successor - %s.",
			tostring(build_error))
		return nil
	end
	owner.status = "prepared"
	return owner
end


--- Validates every reserved successor invariant before engine-state commit.
--- @param owner table Owner returned by prepare_reserved_successor().
--- @return boolean authorized
function M.authorize_reserved_successor(owner)
	assert(type(owner) == "table" and owner._marker == RESERVED_OWNER_MARKER,
		"adapters.synthetic_input.authorize_reserved_successor: invalid owner")
	assert(owner.status == "prepared" and owner.committed == false,
		"adapters.synthetic_input.authorize_reserved_successor: owner is not prepared")
	local predecessor = require_transaction(owner.predecessor)
	local tx = require_transaction(owner.tx)
	local batch = require_batch(owner.batch)
	-- Authorization is deliberately memory-only and may happen while the caller
	-- is still building the predecessor transaction.  FIFO readiness remains
	-- gated by predecessor completion, so publishing the ordinal here cannot
	-- overtake any of its later batches.
	assert(not predecessor.cancelled,
		"adapters.synthetic_input.authorize_reserved_successor: predecessor was cancelled")
	assert(tx.sealed == true and not tx.cancelled and not tx.completed,
		"adapters.synthetic_input.authorize_reserved_successor: transaction is inactive")
	assert(owner.timer ~= nil and batch.status == "building"
		and batch.mode == "callback" and #batch.events == #owner.events,
		"adapters.synthetic_input.authorize_reserved_successor: ownership changed")
	owner.status = "authorized"
	return true
end


--- Commits the already-authorized FIFO ordinal using memory-only mutations.
--- @param owner table Authorized reserved successor.
--- @return boolean committed
function M.commit_reserved_successor(owner)
	local batch = owner.batch
	owner.committed = true
	owner.status = "queued"
	batch.collector = nil
	batch.mode = "reserved"
	batch.status = "queued"
	_pending_count = _pending_count + 1
	batch.pending_counted = true
	_deferred_tail = _deferred_tail + 1
	_deferred_queue[_deferred_tail] = batch
	return true
end


--- Opens the reserved replay gate without posting on the caller's stack.
--- @param owner table Committed reserved successor.
--- @return boolean activated
function M.activate_reserved_successor(owner)
	if type(owner) ~= "table" or owner._marker ~= RESERVED_OWNER_MARKER
		or owner.committed ~= true or owner.batch.status ~= "queued" then return false end
	owner.ready = true
	return true
end


--- Registers a terminal observer for the reserved successor transaction.
--- @param owner table Prepared reserved successor.
--- @param callback function function(transaction, status).
--- @return boolean registered
function M.on_reserved_complete(owner, callback)
	assert(type(owner) == "table" and owner._marker == RESERVED_OWNER_MARKER,
		"adapters.synthetic_input.on_reserved_complete: invalid owner")
	return M.on_complete(owner.tx, callback)
end


--- Cancels a reversible reserved successor and leaves later callbacks inert.
--- @param owner table Prepared/queued reserved successor.
--- @return boolean cancelled
function M.cancel_reserved_successor(owner)
	if type(owner) ~= "table" or owner._marker ~= RESERVED_OWNER_MARKER then return false end
	if owner.ordinal > 1 then return false end
	local batch = owner.batch
	if owner.committed == true and batch.status == "queued" then
		if _inflight_batch == batch then _inflight_batch = nil end
		if batch.pending_counted then
			_pending_count = _pending_count - 1
			batch.pending_counted = false
		end
		discard_unposted_suffix(batch, 1)
		invalidate_periodic_owner(owner, "cancelled")
		-- Without the mark its observers would hear that the output was posted.
		owner.tx.cancelled = true
		_owned_completion_depth = _owned_completion_depth + 1
		pcall(finish_batch, batch, "cancelled")
		_owned_completion_depth = _owned_completion_depth - 1
		-- Cancellation can originate in an event tap. Full publication probes for
		-- the next ordinary head must wait for the broker's run-loop turn.
		schedule_broker()
		return true
	end
	invalidate_periodic_owner(owner, "cancelled")
	local ok, cancelled = pcall(M.cancel, owner.tx)
	return ok and cancelled == true
end


--- Prepares one exact global physical replay without mutating the live FIFO.
--- Every native failure rolls back its private transaction and provenance.
--- @param event userdata|table Physical event being intercepted.
--- @return table|nil owner Prepared replay owner.
local function prepare_physical_replay(event)
	assert(event ~= nil and type(event.copy) == "function",
		"platform.input.synthetic_input: physical event.copy is unavailable")
	local owner = {
		_marker = PHYSICAL_OWNER_MARKER,
		generation = 0,
		status = "preparing",
		committed = false,
		ordinal = 1,
	}
	if not acquire_periodic_owner(owner, M.PERIODIC_OWNER_TICK_SEC) then return nil end
	local tx = nil
	local batch = nil
	local ok, replay_or_error = xpcall(function()
		local replay = assert(event:copy(),
			"platform.input.synthetic_input: physical event.copy returned nil")
		assert(type(replay.setProperty) == "function" and type(replay.post) == "function",
			"platform.input.synthetic_input: copied physical event contract is incomplete")
		tx = M.begin("physical_input_fence", "replacement")
		batch = create_batch(tx, "physical")
		owner.tx = tx
		owner.batch = batch
		owner.event = replay
		batch.physical_owner = owner
		local tag = register_record({
			generation = tx.generation,
			owner = tx.owner,
			effect = "replacement",
			batch = batch.id,
			ordinal = 1,
			phase = "physical",
			control = false,
			loopback = false,
			physical_replay = true,
		})
		batch.events[1] = replay
		batch.tags[1] = tag
		replay:setProperty(USER_DATA_PROPERTY, tag)
		assert(M.seal(tx) == true,
			"platform.input.synthetic_input: physical replay transaction could not be sealed")
	end, debug.traceback)
	if not ok then
		invalidate_periodic_owner(owner, "refused")
		if tx then pcall(M.cancel, tx) end
		defer_diagnostic("error", "Cannot own physical-input replay - %s.",
			tostring(replay_or_error))
		return nil
	end
	owner.status = "prepared"
	return owner
end


--- Commits a prepared physical replay behind the already-preserved FIFO suffix.
--- @param owner table Owner returned by prepare_physical_replay().
function _ordered_input.commit_replay(owner)
	local batch = owner.batch
	batch.original_consumed = true
	batch.status = "queued"
	_pending_count = _pending_count + 1
	batch.pending_counted = true
	_deferred_tail = _deferred_tail + 1
	_deferred_queue[_deferred_tail] = batch
	owner.committed = true
	owner.status = "queued"
end


--- Retains one copied physical event until ordered callback work completes.
--- @param owner table Prepared physical replay owner.
function _ordered_input.retain_replay(owner)
	if _ordered_input.count == 0 then
		_ordered_input.commit_replay(owner)
		return
	end
	_ordered_input.tail = _ordered_input.tail + 1
	_ordered_input.replays[_ordered_input.tail] = owner
end


--- Builds an immutable adoption plan before touching the live FIFO. Allocation
--- and validation happen here so a later commit cannot destroy the only copy of
--- queued user output and then fail while assembling its return table.
--- @param excluded_collector table|nil Current collector whose paced batch must
---        remain queued until this callback returns.
--- @return table adoption { batches, events, event_groups, remaining_batches }.
local function prepare_pending_adoption(excluded_collector)
	local all_batches = {}
	local seen = {}
	if _inflight_batch and _inflight_batch.status == "queued" then
		all_batches[#all_batches + 1] = _inflight_batch
		seen[_inflight_batch] = true
	end
	for index = _deferred_head, _deferred_tail do
		local batch = _deferred_queue[index]
		if batch and batch.status == "queued" and not seen[batch] then
			all_batches[#all_batches + 1] = batch
			seen[batch] = true
		end
	end
	if #all_batches == 0 then
		return { batches = {}, events = nil, event_groups = {}, remaining_batches = {} }
	end
	assert(#all_batches == _pending_count,
		"platform.input.synthetic_input: pending FIFO count cannot be adopted atomically")
	for _, batch in ipairs(all_batches) do
		assert(batch.status == "queued" and batch.pending_counted == true
			and type(batch.events) == "table" and #batch.events > 0,
			"platform.input.synthetic_input: queued batch is not adoption-ready")
	end

	local batches = {}
	local remaining_batches = {}
	local excluded = false
	local reserved_predecessor = nil
	for _, batch in ipairs(all_batches) do
		-- An unopened reservation is a barrier for unrelated/physical input, but
		-- not for deferred batches that still belong to its own predecessor. Those
		-- batches were intentionally allowed to be created after the ordinal was
		-- reserved and must be able to complete the transaction that opens it.
		if reserved_predecessor ~= nil then
			if batch.mode == "deferred" and batch.tx == reserved_predecessor then
				batches[#batches + 1] = batch
			else
				remaining_batches[#remaining_batches + 1] = batch
			end
		elseif excluded then
			remaining_batches[#remaining_batches + 1] = batch
		else
			local owner = batch.paced_owner
			if excluded_collector ~= nil and batch.mode == "paced"
				and owner and owner.collector == excluded_collector then
				excluded = true
			end
			if not excluded and (batch.mode == "paced" or batch.mode == "physical"
				or batch.mode == "reserved") then
				-- Paced output may never be flattened into a callback-return table:
				-- doing so removes its inter-pair render turns. Physical replay must
				-- remain globally posted so every tap observes it.
				excluded = true
				if batch.mode == "reserved"
					and batch.reserved_owner.ready ~= true then
					reserved_predecessor = batch.reserved_owner.predecessor
				end
			end
			if excluded then
				remaining_batches[#remaining_batches + 1] = batch
			else
				batches[#batches + 1] = batch
			end
		end
	end

	-- The full destination probe belongs to the broker timer. Adoption happens
	-- inside HID callbacks and may consult only the retained RAM authority.
	local admitted_batches = {}
	local refused_batches = {}
	for _, batch in ipairs(batches) do
		if publication_allowed(batch.tx.publication, true) then
			admitted_batches[#admitted_batches + 1] = batch
		else
			refused_batches[#refused_batches + 1] = batch
		end
	end
	batches = admitted_batches

	local event_groups = {}
	local event_count = 0
	for index, batch in ipairs(batches) do
		local group = batch.events
		if batch.mode == "paced" then
			local owner = batch.paced_owner
			assert(owner and owner._marker == PACED_OWNER_MARKER
				and owner.committed == true and owner.ordinal <= #owner.events,
				"platform.input.synthetic_input: paced batch has no adoptable suffix")
			if owner.ordinal > 1 then
				group = {}
				for event_index = owner.ordinal, #owner.events do
					group[#group + 1] = owner.events[event_index]
				end
			end
		end
		event_groups[index] = group
		event_count = event_count + #group
	end

	local events = nil
	if #batches == 1 then
		events = event_groups[1]
	elseif #batches > 1 then
		events = {}
		for _, group in ipairs(event_groups) do
			for _, event in ipairs(group) do events[#events + 1] = event end
		end
		assert(#events == event_count,
			"platform.input.synthetic_input: adoption event count changed during preparation")
	end
	return {
		batches = batches,
		events = events,
		event_groups = event_groups,
		remaining_batches = remaining_batches,
		refused_batches = refused_batches,
	}
end


--- Commits a fully prepared FIFO adoption without allocating or invoking user code.
--- A trigger already posted for the in-flight head becomes a namespace tombstone
--- consumed by the still-enabled pump, so the payload cannot replay twice.
--- @param adoption table Result of prepare_pending_adoption().
local function commit_pending_adoption(adoption)
	local refused_batches = adoption.refused_batches or {}
	if #adoption.batches == 0 and #refused_batches == 0 then return end

	local has_remaining = #adoption.remaining_batches > 0
	if not has_remaining then
		if _broker_timer and type(_broker_timer.stop) == "function" then
			pcall(_broker_timer.stop, _broker_timer)
		end
		_broker_timer = nil
		_broker_scheduled = false
	end
	local selected = {}
	for _, batch in ipairs(adoption.batches) do selected[batch] = true end
	for _, batch in ipairs(refused_batches) do selected[batch] = true end
	if _inflight_batch and selected[_inflight_batch] then _inflight_batch = nil end
	_deferred_queue = {}
	_deferred_head = 1
	_deferred_tail = 0
	for _, batch in ipairs(adoption.remaining_batches) do
		if batch ~= _inflight_batch then
			_deferred_tail = _deferred_tail + 1
			_deferred_queue[_deferred_tail] = batch
		end
	end

	for index, batch in ipairs(adoption.batches) do
		if batch.mode == "paced" then
			batch.events = adoption.event_groups[index]
			invalidate_paced_owner(batch.paced_owner, "adopted")
			batch.paced_owner = nil
		end
		clear_pump_watchdog(batch)
		discard_active_trigger(batch)
		if batch.pending_counted then
			_pending_count = _pending_count - 1
			assert(_pending_count >= 0,
				"platform.input.synthetic_input: pending adoption count underflow")
			batch.pending_counted = false
		end
	end
	for _, batch in ipairs(refused_batches) do
		fail_queued_batch(batch, "publication is no longer current", false, true)
	end
end


--- Detaches every older deferred payload so a later callback cannot overtake it.
--- @param excluded_collector table|nil Current callback's paced owner.
--- @return table adoption Prepared and committed FIFO payload.
local function adopt_pending_deferred_batches(excluded_collector)
	local adoption = prepare_pending_adoption(excluded_collector)
	commit_pending_adoption(adoption)
	return adoption
end


--- Finalizes a batch whose event table is about to be returned to Quartz.
--- Internal diagnostics must not veto already-authorized output.
--- @param batch table Callback or adopted deferred batch.
local function handoff_returned_batch(batch)
	local ok, err = xpcall(function()
		publish_action_epoch(batch)
		batch.status = "handed_off"
		confirm_dispatched_after_return(batch)
	end, debug.traceback)
	if ok then return end
	if _lifecycle_defer_depth > 0 then
		defer_diagnostic("error", "Synthetic callback handoff bookkeeping failed - %s.",
			tostring(err))
	else
		pcall(Logger.error, LOG, "Synthetic callback handoff bookkeeping failed - %s.",
			tostring(err))
	end
	batch.status = "handed_off"
	batch.tx.failed = true
	batch.tx.failure = batch.tx.failure or tostring(err)
	pcall(finish_batch, batch, "failed")
end


--- Reads whether a physical event is a key press or release, and its key code.
--- An unreadable event is not paired: it keeps the ordinary fence.
--- @param event userdata|table Physical event.
--- @return string|nil edge "down", "up", or nil for any other event.
--- @return any code Key code of a key event.
function _ordered_input.key_edge_of(event)
	local ok_type, kind = pcall(event.getType, event)
	local edge = ok_type and _ordered_input.key_edges[kind] or nil
	if edge == nil then return nil, nil end
	local ok_code, code = pcall(event.getKeyCode, event)
	if not ok_code or code == nil then return nil, nil end
	return edge, code
end


--- Whether a consumed key-down of this key still waits in the FIFO, unposted.
--- @param code any Key code.
--- @return boolean waiting
function _ordered_input.key_down_waits(code)
	local function waits(batch)
		local owner = batch and batch.physical_owner
		return batch ~= nil and batch.mode == "physical" and batch.status == "queued"
			and owner ~= nil and owner.key_down_code == code and owner.ordinal == 1
	end
	if waits(_inflight_batch) then return true end
	for index = _deferred_head, _deferred_tail do
		if waits(_deferred_queue[index]) then return true end
	end
	for index = _ordered_input.head, _ordered_input.tail do
		local owner = _ordered_input.replays[index]
		if owner and owner.status == "prepared" and owner.key_down_code == code then return true end
	end
	return false
end


--- Claims every eligible older deferred payload at the first physical-input tap.
--- Paced output keeps its cadence and exact target. When such output remains,
--- the original event is copied into the global FIFO and the caller consumes the
--- original; the tagged replay later re-enters every tap as physical input.
--- The empty fast path is one integer comparison on every ordinary input event.
---
--- A key-up is held back only behind its own key-down: when that key-down
--- already reached the application, holding its release behind an expansion
--- that is still typing made the application see the key held for as long as
--- the expansion took, long enough for the press-and-hold accent popup on a
--- plain tap (issue #100), and a release types nothing that could overtake.
--- @param event userdata|table Physical event to fence.
--- @return table|nil fence { events, batches, consume_original }, or nil.
function M.claim_physical_fence(event)
	if _pending_count == 0 and _pending_loopback_count == 0
		and _ordered_input.count == 0 then return nil end
	-- A callback this late waited behind the main thread. macOS stops waiting
	-- for a tap that holds an event too long (kCGEventTapDisabledByTimeout) and
	-- delivers it without the tap, so the original may already be in the
	-- application and a replayed copy would type it twice. It passes untouched.
	if require("core.events.clock").is_stale(event) then return nil end
	_lifecycle_defer_depth = _lifecycle_defer_depth + 1
	local ok, adoption_or_err = xpcall(function()
		local adoption
		if _pending_count > 0 then
			adoption = prepare_pending_adoption()
		else
			adoption = { batches = {}, events = nil, remaining_batches = {} }
		end
		local physical_owner = nil
		local ordered_input_pending = _ordered_input.count > 0
		if #adoption.remaining_batches > 0 or ordered_input_pending then
			local edge, code = _ordered_input.key_edge_of(event)
			if edge ~= "up" or _ordered_input.key_down_waits(code) then
				physical_owner = prepare_physical_replay(event)
				if physical_owner == nil then return nil end
				if edge == "down" then physical_owner.key_down_code = code end
			end
		end

		-- No FIFO node, trigger claim, or transaction acknowledgement mutates until
		-- the exact physical copy, tag, and autonomous owner all exist.
		commit_pending_adoption(adoption)
		if physical_owner then
			if ordered_input_pending then
				_ordered_input.retain_replay(physical_owner)
			else
				_ordered_input.commit_replay(physical_owner)
			end
			adoption.consume_original = true
		end

		-- A loopback must re-enter the keymap tap globally; returning it from that
		-- same tap would bypass the consumer. Once real input has overtaken the
		-- timer, the only safe outcome is cancellation. Collect transactions first
		-- because M.cancel() removes every sibling loopback from this set.
		local loopback_transactions = {}
		local cancelled_loopbacks = _pending_loopback_count
		for batch in pairs(_pending_loopbacks) do
			if batch.status == "queued" then loopback_transactions[batch.tx] = true end
		end
		for tx in pairs(loopback_transactions) do M.cancel(tx) end
		assert(_pending_loopback_count == 0,
			"platform.input.synthetic_input: physical fence left a loopback pending")
		adoption.cancelled_loopbacks = cancelled_loopbacks
		for _, batch in ipairs(adoption.batches) do handoff_returned_batch(batch) end
		if #adoption.batches == 0 and cancelled_loopbacks == 0
			and adoption.consume_original ~= true then return nil end
		return adoption
	end, debug.traceback)
	_lifecycle_defer_depth = _lifecycle_defer_depth - 1
	if not ok then
		defer_diagnostic("error", "Cannot claim synthetic physical-input fence - %s.",
			tostring(adoption_or_err))
		return nil
	end
	if adoption_or_err and adoption_or_err.consume_original == true then
		require("core.logger.engine.keystroke_integrity").note("replay_queued")
	end
	return adoption_or_err
end


--- Leaves the current ambient callback and returns its ordered event table.
--- Dispatch/completion callbacks are deferred to timer zero for correct ordering.
--- @param consume boolean|nil Whether to suppress the original event.
--- @return boolean consume
--- @return table events
function M.leave_callback(consume)
	local collector = _callback_stack[#_callback_stack]
	assert(collector ~= nil,
		"adapters.synthetic_input.leave_callback: no active callback collector")
	assert(consume == nil or type(consume) == "boolean",
		"adapters.synthetic_input.leave_callback: consume must be boolean")
	-- Validate the entire collector before popping it or handing off any prefix.
	-- If validation fails, the wrapper can still call abort_callback() and roll
	-- every batch back atomically.
	for _, batch in ipairs(collector.batches) do
		local retained_paced = batch.mode == "paced" and batch.status == "queued"
			and batch.paced_owner and batch.paced_owner.collector == collector
		if batch.status ~= "building" and batch.status ~= "cancelled"
			and batch.status ~= "failed" and not retained_paced then
			error("adapters.synthetic_input.leave_callback: collector batch already handed off", 0)
		end
	end
	for _, batch in ipairs(collector.batches) do
		if batch.status == "building"
			and not publication_allowed(batch.tx.publication, true) then
			discard_batch_records(batch)
			finish_batch(batch, "failed")
		end
	end
	if consume == nil then consume = #collector.events > 0 end
	-- Eligible older FIFO work is returned before this callback's own events. A
	-- target-mismatched paced batch, the freshly committed paced batch, and every
	-- later sibling remain queued behind their retained post-return wake
	local adoption = adopt_pending_deferred_batches(collector)
	local adopted = adoption.batches
	if #adopted > 0 then
		if #collector.events == 0 then
			-- Common physical-event fence: transfer the existing array in O(1)
			-- rather than copying a potentially large selection batch in the tap.
			collector.events = adoption.events
		else
			local ordered_events = {}
			for _, event in ipairs(adoption.events) do
				ordered_events[#ordered_events + 1] = event
			end
			for _, event in ipairs(collector.events) do
				ordered_events[#ordered_events + 1] = event
			end
			collector.events = ordered_events
		end
	end
	_callback_stack[#_callback_stack] = nil
	for _, batch in ipairs(adopted) do handoff_returned_batch(batch) end
	for _, batch in ipairs(collector.batches) do
		if batch.status == "building" then
			handoff_returned_batch(batch)
		end
	end
	for tx in pairs(collector.implicit_transactions) do
		local sealed_ok, seal_err = pcall(M.seal, tx)
		if not sealed_ok then
			defer_diagnostic("error", "Cannot seal handed-off implicit transaction - %s.",
				tostring(seal_err))
		end
	end
	return consume, (#collector.events > 0 and collector.events or nil)
end


--- Cancels and removes the current collector after an enclosing callback failure.
--- A committed paced owner cannot be revoked, so the caller must still consume
--- the physical event whose output that owner represents.
--- @return boolean removed False when no collector is active.
--- @return boolean consume_original True when committed output retains ownership.
function M.abort_callback()
	local collector = _callback_stack[#_callback_stack]
	if collector == nil then return false, false end
	_callback_stack[#_callback_stack] = nil
	local consume_original = false
	for _, batch in ipairs(collector.batches) do
		local owner = batch.paced_owner
		if owner and owner.committed == true and batch.status == "queued" then
			if batch.tx.publication ~= nil then owner.publication_cancelled = true end
			consume_original = true
		elseif not batch.tx.cancelled then
			local cancelled_ok, cancelled_or_error = pcall(M.cancel, batch.tx)
			if not cancelled_ok then
				defer_diagnostic("error", "Cannot cancel aborted callback transaction - %s.",
					tostring(cancelled_or_error))
			end
		end
	end
	return true, consume_original
end


--- Decodes ownership fields that survive bounded-ledger eviction and reload.
--- @param tag number Quartz user-data value.
--- @return table|nil metadata Fresh caller-owned table.
function M.decode_tag(tag)
	local integer_tag = math.tointeger(tag)
	if integer_tag == nil or integer_tag < 0 then return nil end
	local namespace = (integer_tag >> TAG_NAMESPACE_SHIFT) & ((1 << TAG_NAMESPACE_BITS) - 1)
	if namespace ~= TAG_NAMESPACE then return nil end
	local effect = ((integer_tag >> TAG_EFFECT_SHIFT) & 1) == 1
		and "action" or "replacement"
	local encoded_loopback = ((integer_tag >> TAG_LOOPBACK_SHIFT) & 1) == 1
	local physical_replay = effect == "replacement" and encoded_loopback
	return {
		owned = true,
		magic = M.MAGIC,
		tag = integer_tag,
		effect = effect,
		loopback = effect == "action" and encoded_loopback,
		physical_replay = physical_replay,
		-- The selftest class lives only in the live record: an evicted selftest
		-- key decodes as ordinary synthetic output, which no tap treats as typing.
		selftest = false,
		sequence = integer_tag & TAG_SEQUENCE_MASK,
		enriched = false,
		stale = true,
		control = false,
	}
end


--- Copies a live ledger record without exposing dedupe/linkage tables.
--- @param record table Internal record.
--- @return table metadata Fresh caller-owned table.
local function copy_record(record)
	return {
		owned = true,
		magic = record.magic,
		tag = record.tag,
		session = record.session,
		generation = record.generation,
		owner = record.owner,
		effect = record.effect,
		batch = record.batch,
		ordinal = record.ordinal,
		phase = record.phase,
		control = record.control == true,
		loopback = record.loopback == true,
		physical_replay = record.physical_replay == true,
		selftest = record.selftest == true,
		source_pid = record.source_pid,
		sequence = record.tag & TAG_SEQUENCE_MASK,
		enriched = true,
		stale = false,
	}
end


--- Looks up enrichment when present, otherwise returns decoded fail-closed data.
--- @param tag number Quartz user-data value.
--- @return table|nil metadata Fresh caller-owned table.
function M.lookup_tag(tag)
	local decoded = M.decode_tag(tag)
	if decoded == nil then return nil end
	local record = _records[decoded.tag]
	if record == nil or record.magic ~= M.MAGIC then
		if decoded.loopback then
			decoded.encoded_loopback = true
			decoded.loopback = false
			decoded.stale_loopback = true
		end
		return decoded
	end
	return copy_record(record)
end


--- Claims one tag independently per event consumer.
--- Transaction-wide action state uses current_action_epoch(); this per-event
--- claim remains only to suppress duplicate live loopback control delivery.
--- @param tag number Quartz user-data value.
--- @param consumer_id string|nil Stable consumer name; nil performs no mutation.
--- @return table|nil metadata Fresh caller-owned table.
--- @return boolean duplicate Same event was already seen by this consumer.
function M.claim_tag(tag, consumer_id)
	if consumer_id ~= nil then
		assert(type(consumer_id) == "string" and consumer_id ~= "",
			"adapters.synthetic_input.claim_tag: consumer_id must be a non-empty string")
	end
	local decoded = M.decode_tag(tag)
	if decoded == nil then return nil, false end
	local record = _records[decoded.tag]
	if record == nil then
		-- A valid old/evicted tag must never become physical input. Without live
		-- enrichment there is no exact tx key, so action consumers invalidate
		-- conservatively; replacement consumers only suppress the echo.
		local encoded_loopback = decoded.loopback == true
		if consumer_id ~= nil and not encoded_loopback
			and not sequence_is_current_session(decoded.sequence) then
			publish_stale_context_epoch(decoded.tag)
		end
		if encoded_loopback then
			decoded.encoded_loopback = true
			decoded.loopback = false
			decoded.stale_loopback = true
		end
		-- The bounded full-tag ring above is the once-only invalidation key shared by
		-- every consumer. Current-session evictions are excluded through their
		-- reservation block, avoiding reset storms in one large live action.
		return decoded, false
	end
	local metadata = copy_record(record)
	if consumer_id == nil then return metadata, false end
	local duplicate = record.seen_by[consumer_id] == true
	if not duplicate then
		assert(record.seen_count < M.CONSUMER_LIMIT,
			"platform.input.synthetic_input: per-record consumer limit exhausted")
		record.seen_by[consumer_id] = true
		record.seen_count = record.seen_count + 1
		if record._loopback_pinned
			and ((record.phase == "down" and consumer_id == "keymap")
				or (record.phase == "up" and consumer_id == "keymap.loopback_keyup")) then
			record._loopback_pinned = false
		end
	end
	return metadata, duplicate
end


--- Returns bounded-state diagnostics without exposing mutable ledgers.
--- @return table stats
function M.stats()
	return {
		session = SESSION_ID,
		generation = _generation,
		action_handoffs = _action_handoff_count,
		active_transactions = _active_transaction_count,
		records = _record_count,
		record_limit = M.RECORD_LIMIT,
		pending = _pending_count + _pending_loopback_count,
		pending_deferred = _pending_count,
		pending_loopbacks = _pending_loopback_count,
		pending_lifecycle_callbacks = math.max(0,
			_deferred_lifecycle_tail - _deferred_lifecycle_head + 1),
		pending_post_callback_actions = _deferred_post_callback_count,
		pending_ordered_input_actions = _ordered_input.count,
		pending_ordered_physical_replays = math.max(0,
			_ordered_input.tail - _ordered_input.head + 1),
		pending_periodic_cleanup = _periodic_cleanup_count,
		prepared_mouse_events = _prepared_mouse_count,
		pump_started = _pump_tap ~= nil and _pump_tap_committed,
		stale_context_tags = _stale_context_count,
	}
end


--- Binds the complete native switcher owner once; no unowned event-tag namespace.
--- @param config table Pinned native read-only helper descriptor.
--- @param policy table Canonical native switcher timing policy.
--- @return boolean initialized
local _system_switcher = nil
function M.init_system_switcher(config, policy)
	if _system_switcher ~= nil then return false end
	local Input = require("keyboard.adapters.system_switcher_input")
	local candidate = Input.new(config, {
		acquire = function(_, admission)
			if not M.admission_open() or admission() ~= true then return nil end
			local tx = M.begin("gestures.system_switcher", "action")
			local token = M.retain(tx)
			M.seal(tx)
			return { tx = tx, token = token }
		end,
		tag = function(lease, _, down)
			local tx = require_transaction(lease.tx)
			assert(not tx.completed and lease.token.active == true, "switcher provenance retired")
			tx.next_ordinal = tx.next_ordinal + 1
			return register_record({ generation = tx.generation, owner = tx.owner,
				effect = "action", batch = 0, ordinal = tx.next_ordinal,
				phase = down and "down" or "up", control = false, loopback = false })
		end,
		release = function(lease)
			if lease.token.active ~= true then return lease.tx.completed == true end
			return M.release(lease.tx, lease.token) == true and lease.tx.completed == true
		end,
	}, policy)
	if not candidate then return false end
	_system_switcher = candidate
	return true
end

--- @return boolean ready Native prerequisites, with central producer admission.
function M.system_switcher_available()
	return _system_switcher ~= nil and M.admission_open() and _system_switcher.ready()
end

--- @param cap table Exact broker attempt.
--- @param observed function Tagged observation receiver.
--- @param admission function Current publication authority.
--- @return boolean prepared
function M.prepare_system_switcher(cap, observed, admission)
	return _system_switcher ~= nil and _system_switcher.prepare(cap, observed, admission)
end

--- @param cap table Exact broker attempt.
--- @param ordinal number Command/Tab edge ordinal.
--- @return boolean admitted
function M.post_system_switcher_edge(cap, ordinal)
	return _system_switcher ~= nil and _system_switcher.post(cap, ordinal)
end

--- @param cap table Exact broker attempt.
--- @param ordinal number Command/Tab edge ordinal.
--- @return boolean observed
function M.system_switcher_observation_current(cap, ordinal)
	return _system_switcher ~= nil and _system_switcher.observed(cap, ordinal)
end

--- @param cap table Exact broker attempt.
--- @return boolean released Fresh combined-session release receipt.
function M.system_switcher_release_current(cap)
	return _system_switcher ~= nil and _system_switcher.released(cap)
end

--- @param cap table Exact broker attempt.
--- @return boolean revoked Normal output revoked; compensation remains owned.
function M.cancel_system_switcher(cap)
	return _system_switcher ~= nil and _system_switcher.cancel(cap)
end

--- @param cap table Exact broker attempt.
--- @return boolean retired Exact native task/tap/timer/input/provenance ACK.
function M.retire_system_switcher(cap)
	return _system_switcher ~= nil and _system_switcher.retire(cap)
end

return M
