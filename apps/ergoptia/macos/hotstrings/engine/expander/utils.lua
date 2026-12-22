--- hotstrings/engine/expander/utils.lua

--- ==============================================================================
--- MODULE: Keymap Utilities (Hammerspoon adapter)
--- DESCRIPTION:
--- Hammerspoon-specific keymap helpers layered on top of the shared pure-Lua
--- core from _shared/layouts/engine/utils.lua. Adds OS-level text emission
--- (simulated keystrokes and clipboard paste) and ignored-window detection,
--- which depend on hs.eventtap, hs.pasteboard, hs.timer, and hs.window.
---
--- FEATURES & RATIONALE:
--- 1. Safe Emission: Chooses between direct keystrokes or fast clipboard-paste
---    based on text length and unicode complexity, to handle any content reliably.
--- 2. Seamless LLM Integration: The overlap solver (re-exported from shared)
---    aligns the in-flight buffer with the AI completion to prevent ghost-text
---    duplication.
--- 3. Window Caching: Focus watchers invalidate a cached classification and an
---    off-eventtap refresh performs the expensive AX query.
--- ==============================================================================

local hs = hs
local M  = {}

local text_utils  = require("core.text.engine.utils")
local shared_utils = require("layouts.engine.utils")
local Logger      = require("core.logger.engine.logger")
local Timings     = require("core.timing.engine.timings")
local Clipboard = require("clipboard.adapters.clipboard")
local ClipboardBorrowers = require("clipboard.borrowers")
local TimerScheduler = require("core.events.timer_scheduler")
local SyntheticInput = require("platform.input.synthetic_input")
local SecureFieldDetector = require("platform.focus.secure_field_detector")
local AccessibilityPermission = require("onboarding.adapters.accessibility_permission")
local FieldRunSelftest = require("diagnostics.engine.field_run.selftest")
local PrivateWindow = require("metrics.engine.view.private_window")
local InsertionPolicy = require("hotstrings.engine.matcher.insertion_policy")
local TextSender = require("platform.input.text_sender")

local LOG = "layouts.engine.utils"

-- Re-export pure-Lua functions from the shared module so callers that require
-- this HS adapter keep working unchanged without needing to know about the split.
M.plain_text                = shared_utils.plain_text
M.resolve_prediction_overlap = shared_utils.resolve_prediction_overlap

-- The decoded send_keys.json, read the first time an output holds a token.
local _send_vocabulary = nil

--- A missing or malformed vocabulary raises: outputs would otherwise be typed as
--- the literal tokens the user asked to press.
--- @return table
local function send_vocabulary()
	if _send_vocabulary then return _send_vocabulary end
	local path = require("core.fs.engine.paths").shared("shortcuts/data/actions/send_keys.json")
	local raw = require("core.fs.adapters.file_system").read(path)
	local decoded = raw and require("core.fs.adapters.json_codec").decode(raw) or nil
	if type(decoded) ~= "table" or type(decoded.keys) ~= "table" then
		error("layouts.engine.utils: the send-input vocabulary is unreadable at " .. tostring(path))
	end
	_send_vocabulary = decoded
	return decoded
end

--- The decoded send-input vocabulary (the key names macOS plays).
--- @return table vocabulary
function M.send_vocabulary()
	return send_vocabulary()
end

--- @param repl string A hotstring output.
--- @return table The {kind, value} tokens macOS plays for it.
function M.tokens_from_repl(repl)
	return shared_utils.tokens_from_repl(repl, send_vocabulary)
end

--- @param repl string A hotstring output.
--- @return string repl The output with {U+XXXX} and the brace escapes resolved
---   when it presses no key; unchanged otherwise.
--- @return boolean has_keys True when the output presses a key.
function M.resolve_output(repl)
	local has_keys = false
	local plain = {}
	for _, token in ipairs(M.tokens_from_repl(repl)) do
		if token.kind == "key" then has_keys = true else plain[#plain + 1] = token.value end
	end
	if has_keys then return repl, true end
	return table.concat(plain), false
end





-- ====================================
-- ====================================
-- ======= 1/ Constants & State =======
-- ====================================
-- ====================================

-- How long the clipboard is left with the pasted value before restoring the
-- user's previous contents. Large enough to let the target app receive the paste.
-- Shared cross-driver value ([debounce] clipboard_restore_ms).
local CLIPBOARD_RESTORE_SEC = Timings.sec("debounce", "clipboard_restore_ms")

-- Minimum gap enforced between two consecutive clipboard pastes emitted from the
-- same emit_tokens() call. CGEventPost is asynchronous, so issuing a second
-- setContents+Cmd+V pair back-to-back can overwrite the clipboard before the OS
-- has delivered the first paste to the target app, corrupting that first segment
-- (multi-segment-paste-race). Reuses the existing paste-settle value rather than
-- introducing a new duplicate constant ([debounce] clipboard_paste_settle_ms).
local CLIPBOARD_PASTE_GAP_SEC = Timings.sec("debounce", "clipboard_paste_settle_ms")

-- Safety TTL (seconds) for the ignored-window cache. The cache is normally
-- invalidated on focus-change events (hs.application.watcher + hs.window.filter),
-- so this long TTL only acts as a net in the unlikely case the watcher misses an
-- event. Keeping it large means near-zero syscalls per keystroke in steady state.
local IGNORED_WIN_TTL_SEC = 5.0

-- True while a deferred TTL refresh is already queued, so a burst of keystrokes
-- arms exactly one. Declared above the closure that clears it — a local declared
-- after a closure binds the nil global instead.
local _ignored_win_refresh_armed = false
local _ignored_win_refresh_handle = nil
local _ignored_win_ttl_handle = nil
local _ignored_win_refresh_generation = 0

-- Key tokens whose keydown carries a character through getCharacters()
-- ("return" -> CR, "tab" -> HT). The legacy physical_echo return value keeps
-- those characters for extension/telemetry compatibility; immutable event tags,
-- not this string, identify the OS callbacks. Nav/escape tokens ({Left},
-- {Delete}, {Esc}) have no character representation and remain absent.
local KEY_ECHO_CHARS = { ["return"] = "\r", ["tab"] = "\t" }





-- ==========================================
-- ==========================================
-- ======= 2/ Text Emission Utilities =======
-- ==========================================
-- ==========================================

-- Clipboard serialisation state for the paste path. Ownership is retained until
-- the exact all-type snapshot has been restored; a native false/nil result never
-- releases it. That matters after a failed restore: a later expansion must not
-- snapshot Ergopti's payload as if it were the user's clipboard.
local _paste_saved_original = nil
local _paste_pending_timer = nil
local _paste_timer_cleanup = nil
local _paste_owns_clipboard = false
ClipboardBorrowers.register("keymap_output", function() return _paste_owns_clipboard == true end)
local _paste_builtin_count = nil
local _publication_clipboards = setmetatable({}, { __mode = "k" })
local _paste_publication_lease = nil
local _paste_recovery_only = false
local _paste_generation = 0
local _paste_restore_after = nil
-- A sealed retained synthetic transaction makes clipboard restoration part of
-- the same process-wide drain used by pause/reload/quit. It owns no Quartz
-- events; its sole terminal condition is restoration of the exact all-type
-- snapshot (or an explicit lifecycle refusal while that debt remains visible).
local _paste_debt_transaction = nil
local _paste_debt_token = nil


--- Acquires drain-visible ownership before the first clipboard mutation.
--- @return boolean acquired
--- @return any error_detail
local function acquire_paste_debt()
	if _paste_debt_transaction and _paste_debt_token
		and _paste_debt_token.active == true then return true, nil end
	local tx = nil
	local token = nil
	local ok, err = xpcall(function()
		tx = SyntheticInput.begin("clipboard_restore", "replacement")
		token = SyntheticInput.retain(tx)
		assert(SyntheticInput.seal(tx) == true,
			"clipboard debt transaction could not be sealed")
	end, debug.traceback)
	if not ok then
		if tx then pcall(SyntheticInput.cancel, tx) end
		return false, err
	end
	_paste_debt_transaction = tx
	_paste_debt_token = token
	return true, nil
end


--- Releases the exact drain debt only after the user's snapshot is restored.
--- @return boolean released
local function release_paste_debt()
	local tx = _paste_debt_transaction
	local token = _paste_debt_token
	if tx == nil or token == nil then return true end
	local ok, released_or_error = pcall(SyntheticInput.release, tx, token)
	if not ok or released_or_error ~= true then
		Logger.error(LOG, "Clipboard drain debt release failed: %s.",
			tostring(released_or_error))
		return false
	end
	_paste_debt_transaction = nil
	_paste_debt_token = nil
	return true
end

--- Releases the guarded producer reservation only after its exact cleanup.
local function clear_settled_publication_lease(lease)
	if not lease or lease.debt.completed ~= true then return false end
	for handle in pairs(lease.timers) do if handle.timer ~= nil then return false end end
	if _paste_publication_lease == lease then _paste_publication_lease = nil end
	return true
end

--- Retains each native timer on the exact guarded clipboard debt.
--- @param handle table Scheduler handle, including refused native stop debt.
local function track_publication_timer(handle)
	local lease = _paste_publication_lease
	if not lease or not handle or lease.timers[handle] then return end
	lease.timers[handle] = true
	local ok, registered = pcall(TimerScheduler.onSettled, handle, function()
		clear_settled_publication_lease(lease)
		for _, callback in ipairs(lease.observers) do callback() end
	end)
	if not ok or registered ~= true then lease.observer_refused = true end
end

--- Reads the native monotonic clipboard ownership receipt.
--- @return number|nil count
local function clipboard_change_count()
	if type(hs.pasteboard.changeCount) ~= "function" then return nil end
	local ok, count = pcall(hs.pasteboard.changeCount)
	if not ok or type(count) ~= "number" or count < 0 or count % 1 ~= 0 then return nil end
	return count
end

--- Cancels one exact scheduler handle without discarding stop-failure debt.
--- @param timer table TimerScheduler handle.
--- @return boolean settled
local function cancel_paste_timer(timer)
	track_publication_timer(timer)
	local ok_cancel, settled_or_error = pcall(TimerScheduler.cancel, timer)
	if ok_cancel and settled_or_error == true then return true end
	if _paste_timer_cleanup == nil or _paste_timer_cleanup == timer then
		_paste_timer_cleanup = timer
	end
	Logger.error(LOG, "Clipboard timer cleanup remains pending: %s.",
		tostring(ok_cancel and settled_or_error or settled_or_error))
	return false
end

--- Retries the exact native timer retained after a stop refusal.
--- @return boolean settled
local function retry_paste_timer_cleanup()
	local cleanup = _paste_timer_cleanup
	if cleanup == nil then return true end
	if cancel_paste_timer(cleanup) ~= true then return false end
	if _paste_timer_cleanup == cleanup then _paste_timer_cleanup = nil end
	return true
end

--- Stops the active clipboard timer and retains any exact cleanup debt.
--- @return boolean settled
local function stop_paste_restore_timer()
	local pending = _paste_pending_timer
	_paste_pending_timer = nil
	if pending and cancel_paste_timer(pending) ~= true then return false end
	return retry_paste_timer_cleanup()
end

local function release_paste_ownership()
	local lease = _paste_publication_lease
	if lease then lease.restored = true end
	stop_paste_restore_timer()
	_paste_saved_original = nil
	_paste_owns_clipboard = false
	_paste_builtin_count = nil
	_paste_recovery_only = false
	_paste_restore_after = nil
	_paste_generation = _paste_generation + 1
	release_paste_debt()
	if lease then clear_settled_publication_lease(lease) end
end

--- Retires a builtin snapshot when a newer native owner has replaced its payload.
--- Unknown receipts retain the exact snapshot and drain debt without writing.
--- @return boolean reconciled
--- @return any error_detail
local function reconcile_builtin_clipboard()
	if not _paste_owns_clipboard or _paste_publication_lease then return true, nil end
	local count = clipboard_change_count()
	if count == nil or _paste_builtin_count == nil then
		return false, "builtin clipboard ownership unproven"
	end
	if count ~= _paste_builtin_count then release_paste_ownership() end
	return true, nil
end

--- Records one native clear, including a clear followed by false or throw.
--- A second change or an unreadable receipt cannot authorize a later restore.
--- @param before number Native count immediately before the call.
--- @param accepted boolean Native call acknowledged successful publication.
--- @return boolean proven
local function record_builtin_clipboard_change(before, accepted)
	local after = clipboard_change_count()
	if after == before + 1 or (not accepted and after == before) then
		_paste_builtin_count = after
		return true
	end
	_paste_builtin_count = nil
	return false
end

--- Restores the retained all-type snapshot without releasing it on refusal.
--- `clearContents()` has no success return in Hammerspoon, so a non-throw is its
--- complete contract; `writeAllData()` must return the literal boolean true.
--- @return boolean restored
--- @return any error_detail
local function restore_owned_clipboard()
	if not _paste_owns_clipboard then return true, nil end
	if _paste_restore_after ~= nil and TimerScheduler.awake_time() < _paste_restore_after then
		return false, "native paste is still settling"
	end
	local lease = _paste_publication_lease
	if lease and (lease.count == nil or clipboard_change_count() ~= lease.count) then
		return false, "guarded clipboard ownership changed"
	end
	local reconciled, ownership_error = reconcile_builtin_clipboard()
	if not reconciled then return false, ownership_error end
	if not _paste_owns_clipboard then return true, nil end
	local before = _paste_builtin_count
	local saved = _paste_saved_original
	local ok_restore, restore_result
	if type(saved) == "table" and next(saved) ~= nil then
		ok_restore, restore_result = pcall(hs.pasteboard.writeAllData, saved)
		if not lease and not record_builtin_clipboard_change(before, ok_restore and restore_result == true) then
			return false, "builtin clipboard restore ownership unproven"
		end
		if not ok_restore or restore_result ~= true then
			return false, ok_restore and "writeAllData returned " .. tostring(restore_result)
				or restore_result
		end
	else
		ok_restore, restore_result = pcall(hs.pasteboard.clearContents)
		if not lease and not record_builtin_clipboard_change(before, ok_restore) then
			return false, "builtin clipboard clear ownership unproven"
		end
		if not ok_restore then return false, restore_result end
	end
	release_paste_ownership()
	return true, nil
end

local queue_paste_restore_retry

--- Arms one retained restore timer for the current ownership generation.
--- @param delay number Seconds before the attempt.
--- @return boolean scheduled
--- @return any error_detail
local function schedule_paste_restore(delay)
	if _paste_pending_timer then return true, nil end
	if retry_paste_timer_cleanup() ~= true then
		return false, "prior clipboard timer cleanup remains unsettled"
	end
	local generation = _paste_generation
	local callback_ran = false
	local timer_handle = nil
	local installing = true
	local ok_timer, timer_or_error, timer_committed = pcall(TimerScheduler.after, delay, function()
			callback_ran = true
			if installing then return end
			if timer_handle and timer_handle.timer ~= nil then
				-- TimerScheduler already fenced repeat delivery before invoking us.
				-- Retain its exact native stop debt so no successor can be armed.
				_paste_timer_cleanup = timer_handle
			end
			_paste_pending_timer = nil
			if generation ~= _paste_generation or not _paste_owns_clipboard then return end
			local restored, restore_error = restore_owned_clipboard()
			if restored then return end
			_paste_recovery_only = true
			Logger.error(LOG, "Clipboard restore failed; ownership retained for retry: %s.",
				tostring(restore_error))
			queue_paste_restore_retry("native restore refusal")
	end)
	timer_handle = timer_or_error
	if type(timer_handle) == "table" then track_publication_timer(timer_handle) end
	installing = false
	if not ok_timer or timer_committed ~= true
		or type(timer_or_error) ~= "table" or timer_or_error.timer == nil or callback_ran then
		if type(timer_or_error) == "table" then cancel_paste_timer(timer_or_error) end
		return false, ok_timer and (callback_ran and "timer fired before commit"
			or "TimerScheduler.after returned no committed handle") or timer_or_error
	end
	_paste_pending_timer = timer_or_error
	return true, nil
end

--- Retains autonomous recovery after a restore failure. If native timer
--- allocation is unavailable, the synthetic-input lifecycle queue is an
--- independent fallback. When both refuse, ownership still remains closed and
--- the next paste fails closed until the original clipboard can be restored.
--- @param reason string Diagnostic context.
--- @return boolean scheduled
queue_paste_restore_retry = function(reason)
	if not _paste_owns_clipboard then return true end
	local scheduled, timer_error = schedule_paste_restore(CLIPBOARD_RESTORE_SEC)
	if scheduled then return true end
	-- Immediate lifecycle work cannot replace an unelapsed native host interval.
	-- Retain the exact snapshot for a later retry instead of spinning in its drain.
	local settling = _paste_restore_after ~= nil and TimerScheduler.awake_time() < _paste_restore_after
	if not settling and type(SyntheticInput.defer_after_callback) == "function" then
		local generation = _paste_generation
		local callback_ran = false
		local installing = true
		local ok_defer, deferred = pcall(SyntheticInput.defer_after_callback,
			"clipboard restore recovery", function()
				callback_ran = true
				if installing then return end
				if generation ~= _paste_generation or not _paste_owns_clipboard then return end
				local restored, restore_error = restore_owned_clipboard()
				if restored then return end
				_paste_recovery_only = true
				Logger.error(LOG, "Deferred clipboard restore failed; ownership retained: %s.",
					tostring(restore_error))
				queue_paste_restore_retry("deferred restore refusal")
			end)
		installing = false
		if ok_defer and deferred == true and not callback_ran then return true end
	end
	Logger.error(LOG, "Clipboard restore retry could not be armed after %s: %s.",
		tostring(reason), tostring(timer_error))
	return false
end

--- Whether another family borrows the clipboard right now. Its temporary payload
--- is not the user's clipboard, so output is typed instead of snapshotting it, as
--- Windows' SendInstant does when the shared clipboard owner is busy (MCP-002).
--- @return boolean
local function clipboard_borrowed_elsewhere()
	if _paste_owns_clipboard then return false end
	local holder = ClipboardBorrowers.foreign_holder("keymap_output")
	if holder == nil then return false end
	Logger.debug(LOG, "%s borrows the clipboard — typing the output instead of pasting it.", holder)
	return true
end

--- Whether keystrokes carry the text: an application may ignore the Unicode string
--- of a key event outside the Basic Multilingual Plane.
--- @param text string
--- @return boolean
local function typable(text)
	local ok_high, has_high = pcall(text_utils.contains_high_unicode, text)
	return not (ok_high and has_high)
end

--- The insertion rule of the application that receives typing.
--- @return table rule
local function focused_insertion_rule()
	local bundle, name = TextSender.focusedAppIdentity()
	return TextSender.insertionRule(bundle, name)
end

--- Returns true when an ordinary application gets the text by clipboard-paste
--- rather than simulated keystrokes: its length, a line break, or a character
--- keystrokes do not carry (matcher/insertion_policy.lua).
--- @param text string The text to evaluate.
--- @return boolean
function M.should_paste(text)
	if type(text) ~= "string" then return false end
	local steps = InsertionPolicy.shipped("macos").plan(nil, { { text = text } }, typable)
	return steps[1] ~= nil and steps[1].route == InsertionPolicy.PASTE
end

--- Turns policy steps into the tokens emit_tokens plays.
--- @param steps table
--- @return table tokens
local function tokens_of(steps)
	local tokens = {}
	for _, step in ipairs(steps) do
		if step.key then
			tokens[#tokens + 1] = step.key
		elseif step.line_break then
			local modifier = InsertionPolicy.BREAK_MODIFIERS[step.line_break]
			tokens[#tokens + 1] = modifier
				and { kind = "chord", modifiers = { modifier }, value = "return", line_break = true }
				or { kind = "key", value = "return" }
		else
			tokens[#tokens + 1] = {
				kind = "text", value = step.text, paste = step.route == InsertionPolicy.PASTE,
				typed = step.typed and tokens_of(step.typed) or nil,
			}
		end
	end
	return tokens
end

--- Plans tokens for the application in front: which text is pasted, and what a
--- line break presses. A token that is neither text nor a line break stays.
--- @param tokens table
--- @return table planned
local function plan_tokens(tokens)
	local parts = {}
	for _, token in ipairs(tokens) do
		if type(token) == "table" then
			if token.kind == "text" and token.paste ~= true then
				parts[#parts + 1] = { text = token.value }
			elseif token.kind == "key" and token.value == "return" and token.pressed ~= true then
				parts[#parts + 1] = { line_break = true }
			else
				parts[#parts + 1] = { key = token }
			end
		end
	end
	return tokens_of(InsertionPolicy.plan(focused_insertion_rule(), parts, typable))
end

--- Types the tokens that stand for a paste the clipboard cannot carry.
--- @param token table A planned text token.
local function type_instead(token)
	for _, typed in ipairs(token.typed or { { kind = "text", value = token.value } }) do
		if typed.kind == "text" then
			assert(SyntheticInput.emit_key_strokes(typed.value), "synthetic token text could not be dispatched")
		else
			assert(SyntheticInput.emit_key_stroke(typed.modifiers or {}, typed.value, 0),
				"synthetic line break could not be dispatched")
		end
	end
end

--- Mutates the clipboard with `value` and issues the Cmd+V keystroke, then arms
--- restoration from the exact synthetic transaction completion. Extracted so both
--- emit_tokens (which may need to defer this call — see the serialisation
--- comment in emit_tokens) share the exact same paste + restore contract.
--- @param value string The text to paste.
--- @param handoff table|nil Receives the exact paste batch handoff and settle deadline.
--- @return boolean True only after the payload and Cmd+V were both accepted.
local function perform_paste(value, handoff)
	handoff = handoff or {}
	local transaction = SyntheticInput.current_transaction()
	if _paste_publication_lease and _paste_publication_lease.producer ~= transaction then
		Logger.error(LOG, "Clipboard paste refused while another programmable producer retains ownership.")
		return false
	end
	local guarded_count = nil
	local builtin_snapshot_count = nil
	if transaction and transaction.publication then
		guarded_count = clipboard_change_count()
		if guarded_count == nil then return false end
		local ok, current = pcall(transaction.publication.current)
		if not ok or current ~= true or clipboard_change_count() ~= guarded_count then return false end
		if _paste_owns_clipboard and _paste_publication_lease == nil then
			Logger.error(LOG, "Programmable paste refused while a builtin clipboard producer retains ownership.")
			return false
		end
	end
	local reconciled, ownership_error = reconcile_builtin_clipboard()
	if not reconciled then
		queue_paste_restore_retry("new paste while ownership is unproven")
		Logger.error(LOG, "Clipboard paste refused: %s.", tostring(ownership_error))
		return false
	end
	if retry_paste_timer_cleanup() ~= true then return false end
	-- A previous failed restore owns the clipboard but has no valid user output
	-- to extend. Recover it first; if the native pasteboard still refuses, fail
	-- closed and preserve the original snapshot for the autonomous retry.
	if _paste_recovery_only then
		local recovered, recovery_error = restore_owned_clipboard()
		if not recovered then
			queue_paste_restore_retry("new paste while recovery is pending")
			Logger.error(LOG, "Clipboard paste refused while recovery is pending: %s.",
				tostring(recovery_error))
			return false
		end
	end

	-- Serialise clipboard ownership: if a restore is already pending,
	-- cancel it but keep _paste_saved_original (the user's real
	-- clipboard) — reading readAllData() now would return the first
	-- expansion's data rather than what the user had copied.
	if _paste_owns_clipboard then
		if stop_paste_restore_timer() ~= true then
			local restored, restore_error = restore_owned_clipboard()
			if not restored then queue_paste_restore_retry("prior paste timer cleanup refusal") end
			Logger.error(LOG, "Clipboard paste refused while prior timer cleanup remains pending: %s.",
				tostring(restore_error))
			return false
		end
	else
		if guarded_count == nil then
			builtin_snapshot_count = clipboard_change_count()
			if builtin_snapshot_count == nil then
				Logger.error(LOG, "Clipboard paste snapshot ownership is unavailable.")
				return false
			end
		end
		-- Preserve all clipboard types (images, RTF, etc.), not just plain text.
		local ok_snapshot, snapshot_or_error, captured, snapshot_count = pcall(Clipboard.save, true)
		if not ok_snapshot or captured ~= true then
			Logger.error(LOG, "Clipboard paste snapshot failed: %s.", tostring(snapshot_or_error))
			return false
		end
		if guarded_count ~= nil and snapshot_count ~= guarded_count then return false end
		if builtin_snapshot_count ~= nil and snapshot_count ~= builtin_snapshot_count then return false end
		if guarded_count ~= nil and clipboard_change_count() ~= guarded_count then return false end
		if builtin_snapshot_count ~= nil and clipboard_change_count() ~= builtin_snapshot_count then
			Logger.error(LOG, "Clipboard paste snapshot ownership changed during acquisition.")
			return false
		end
		_paste_saved_original = snapshot_or_error
		local debt_acquired, debt_error = acquire_paste_debt()
		if not debt_acquired then
			_paste_saved_original = nil
			Logger.error(LOG, "Clipboard paste drain ownership was refused: %s.",
				tostring(debt_error))
			return false
		end
	end

	if transaction and transaction.publication then
		local lease = { debt = _paste_debt_transaction, producer = transaction,
			count = guarded_count, timers = {}, observers = {}, observer_refused = false, mutated = false }
		_paste_publication_lease = lease
		_publication_clipboards[transaction] = lease
	end
	if guarded_count ~= nil and clipboard_change_count() ~= guarded_count then
		if not _paste_owns_clipboard and release_paste_debt() == true then
			_paste_saved_original = nil
			_paste_publication_lease = nil
		end
		return false
	end
	local builtin_before = nil
	if _paste_publication_lease == nil then
		builtin_before = clipboard_change_count()
		if builtin_before == nil or (_paste_owns_clipboard and builtin_before ~= _paste_builtin_count)
			or (builtin_snapshot_count ~= nil and builtin_before ~= builtin_snapshot_count) then
			if not _paste_owns_clipboard or builtin_before ~= nil then
				release_paste_ownership()
			else
				queue_paste_restore_retry("payload ownership receipt unavailable")
			end
			Logger.error(LOG, "Clipboard paste refused because native ownership is unproven.")
			return false
		end
	end
	_paste_generation = _paste_generation + 1
	-- Conservative ordering: a native method may mutate the pasteboard and only
	-- then return false or throw. Ownership must exist before entering it.
	_paste_owns_clipboard = true
	_paste_recovery_only = true
	if _paste_publication_lease then _paste_publication_lease.mutated = true end
	local ok_write, write_result = pcall(hs.pasteboard.setContents, value)
	-- Clipboard managers leave the expansion out of their history; the marker
	-- keeps the change count the ownership checks below compare.
	if ok_write and write_result == true then Clipboard.mark_transient() end
	local lease = _paste_publication_lease
	if lease then
		local after = clipboard_change_count()
		-- A single acknowledged native clear/write must have one monotonic change.
		-- Unexpected transitions (including mutation followed by false/throw) are
		-- unprovable ownership: retain the original without overwriting any copy.
		if ok_write and write_result == true and after == guarded_count + 1 then
			lease.count = after
		elseif after == guarded_count then
			lease.count = guarded_count
		else
			lease.count = nil
		end
		if not ok_write or write_result ~= true or lease.count == nil
			or after ~= guarded_count + 1 then
			ok_write, write_result = false, "guarded clipboard write ownership unproven"
		end
	elseif not record_builtin_clipboard_change(builtin_before, ok_write and write_result == true) then
		ok_write, write_result = false, "builtin clipboard write ownership unproven"
	end
	if not ok_write or write_result ~= true then
		local restored, restore_error = restore_owned_clipboard()
		if not restored then queue_paste_restore_retry("payload write refusal") end
		Logger.error(LOG, "Clipboard paste payload was rejected — %s (restore=%s).",
			tostring(write_result), tostring(restore_error))
		return false
	end

	local ownership_generation = _paste_generation
	local restore_armed = false
	local receipt_pending = true
	local terminal_status = nil
	local function settle_paste(status)
		if ownership_generation ~= _paste_generation or not _paste_owns_clipboard then return end
		-- Native delivery can reenter lifecycle callbacks before emission returns
		-- its exact batch. Adopt that receipt before deciding whether rollback is safe.
		if receipt_pending then terminal_status = status; return end
		if status ~= "complete" then _paste_recovery_only = true end
		if status ~= "complete" and handoff.status ~= "dispatched" then
			local restored, restore_error = restore_owned_clipboard()
			if not restored then queue_paste_restore_retry("cancelled paste transaction") end
			if not restored then
				Logger.error(LOG, "Clipboard rollback after %s transaction failed: %s.",
					tostring(status), tostring(restore_error))
			end
			return
		end
		local scheduled, timer_error = schedule_paste_restore(CLIPBOARD_RESTORE_SEC)
		if not scheduled then
			_paste_recovery_only = true
			queue_paste_restore_retry("post-handoff restore timer refusal")
			Logger.error(LOG, "Clipboard restore could not be armed after Cmd+V handoff: %s.",
				tostring(timer_error))
		end
	end
	if transaction then
		-- Completion also preserves host grace when cancellation follows Cmd+V.
		local registered, registration_error = pcall(SyntheticInput.on_complete,
			transaction, function(_, status) settle_paste(status) end)
		if not registered then
			local restored, restore_error = restore_owned_clipboard()
			if not restored then queue_paste_restore_retry("completion registration refusal") end
			Logger.error(LOG, "Clipboard completion ownership was refused — %s (restore=%s).",
				tostring(registration_error), tostring(restore_error))
			return false
		end
	else
		-- Standalone adapter callers have no enclosing transaction; retain the
		-- historical pre-armed timer contract for that explicit boundary.
		local timer_error
		restore_armed, timer_error = schedule_paste_restore(CLIPBOARD_RESTORE_SEC)
		if not restore_armed then
			local restored, restore_error = restore_owned_clipboard()
			if not restored then queue_paste_restore_retry("restore timer refusal") end
			Logger.error(LOG, "Clipboard paste restore timer was refused — %s (restore=%s).",
				tostring(timer_error), tostring(restore_error))
			return false
		end
	end


	-- One transaction may contain earlier deferred key batches. Observe before
	-- emission, then reconcile its exact returned batch, including a handoff
	-- delivered before the emitter returns. Admission alone is not a paste.
	local observed = {}
	local function record_handoff(batch, status)
		if ownership_generation ~= _paste_generation then return end
		if handoff.batch ~= nil and handoff.batch ~= batch then return end
		local now = TimerScheduler.awake_time()
		local result = { status = status, ready_at = now + CLIPBOARD_PASTE_GAP_SEC,
			restore_after = now + CLIPBOARD_PASTE_GAP_SEC }
		if handoff.batch == batch then
			handoff.status, handoff.ready_at = result.status, result.ready_at
			if status == "dispatched" then
				_paste_restore_after = result.restore_after
			end
		else
			observed[batch] = result
		end
	end
	if transaction then
		local registered, registration_error = pcall(SyntheticInput.on_dispatched,
			transaction, function(_, batch, status) record_handoff(batch, status) end)
		if not registered then
			local restored, restore_error = restore_owned_clipboard()
			if not restored then queue_paste_restore_retry("handoff registration refusal") end
			Logger.error(LOG, "Clipboard handoff ownership was refused: %s (restore=%s).",
				tostring(registration_error), tostring(restore_error))
			return false
		end
	end
	local ok_emit, emitted_or_error, batch = pcall(function()
		return SyntheticInput.emit_key_stroke({ "cmd" }, "v", 0)
	end)
	if transaction and ok_emit and emitted_or_error == true then
		if type(batch) ~= "table" then
			ok_emit, emitted_or_error = false, "clipboard paste emitter returned no batch receipt"
		else
			handoff.batch = batch
			local result = observed[batch]
			if result and ownership_generation == _paste_generation and _paste_owns_clipboard then
				handoff.status, handoff.ready_at = result.status, result.ready_at
				if result.status == "dispatched" then
					_paste_restore_after = result.restore_after
				end
			end
		end

	end
	if ok_emit and emitted_or_error == true and ownership_generation == _paste_generation then
		-- A reentrant terminal callback owns any recovery posture it publishes.
		_paste_recovery_only = false
	end
	receipt_pending = false
	if terminal_status ~= nil then settle_paste(terminal_status) end
	if not ok_emit or emitted_or_error ~= true then
		if restore_armed then stop_paste_restore_timer() end
		local restored, restore_error = restore_owned_clipboard()
		if not restored then queue_paste_restore_retry("paste dispatch refusal") end
		Logger.error(LOG, "Clipboard paste shortcut was refused — %s (restore=%s).",
			tostring(emitted_or_error), tostring(restore_error))
		return false
	end
	return true
end

--- Emits a sequence of tokens by simulating keystrokes or pasting via the clipboard.
---
--- Consecutive paste-worthy tokens (e.g. two long segments separated by a
--- literal newline, as in a signature/address block) are serialised via a
--- named inter-token delay: CGEventPost is asynchronous, so mutating the
--- clipboard again before the OS has delivered the previous Cmd+V would
--- overwrite it mid-flight and corrupt the earlier segment
--- (multi-segment-paste-race). Only the FIRST paste in the loop fires
--- synchronously; every later token is owned by one pre-acquired recurring
--- cursor, so equal deadlines cannot race. Each Cmd+V must first reach its
--- exact batch handoff, then settle for CLIPBOARD_PASTE_GAP_SEC before the next
--- setContents() call, even while Terminal is still delivering deletions.
--- @param tokens table The token list produced by tokens_from_repl().
--- @return number, string, string Total characters, the legacy physical_echo
---   metadata, and the logical text inserted. Clipboard text is absent from the
---   compatibility echo; immutable tags carry actual event provenance.
function M.emit_tokens(tokens)
	if type(tokens) ~= "table" then
		Logger.error(LOG, "emit_tokens: tokens must be a table (got %s).", type(tokens))
		return 0, "", "", 0
	end


	-- Public standalone calls need the same exact batch authority as expansions.
	-- Own the transaction here rather than treating an implicit emitter's FIFO
	-- admission as a handoff. Recursive entry observes this exact ambient owner.
	if SyntheticInput.current_transaction() == nil then
		local transaction = SyntheticInput.begin("keymap.tokens", "action")
		local results = table.pack(xpcall(function()
			return SyntheticInput.with_transaction(transaction, function() return M.emit_tokens(tokens) end)
		end, debug.traceback))
		if results[1] ~= true then
			pcall(SyntheticInput.cancel, transaction)
			error(results[2], 0)
		end
		local sealed, result = pcall(SyntheticInput.seal, transaction)
		if not sealed or result ~= true then
			pcall(SyntheticInput.cancel, transaction)
			error(sealed and "standalone token transaction could not be sealed" or result, 0)
		end
		return table.unpack(results, 2, results.n)
	end

	tokens = plan_tokens(tokens)
	Logger.trace(LOG, "Emitting %d token(s)…", #tokens)
	local count        = 0
	local emitted_str  = ""
	local logical_text = ""
	-- Chain cursor: seconds from now at which the NEXT paste in this call is
	-- allowed to mutate the clipboard. 0 means "fire immediately" (no prior
	-- paste queued yet in this emit_tokens call).
	local next_paste_delay = 0
	local planned_emissions = {}
	local pending_paste = nil

	-- When the next token of ANY kind may be emitted. Every clipboard paste moves
	-- this cursor: Cmd+V is only our last posted event; the target produces the
	-- pasted text later, so a following key must wait for that settle boundary.
	local order_delay = 0

	--- Emits inline when nothing is queued ahead, otherwise chains behind it.
	--- Declared above the loop so the closures below capture it rather than a nil
	--- global. Keys and short text reach the OS synchronously, so without this a
	--- token following a deferred paste overtakes it and the replacement arrives
	--- scrambled on screen.
	--- @param delay number Seconds to wait, or <= 0 to fire inline.
	--- @param fn function The emission to perform.
	local function emit_in_order(delay, fn)
		planned_emissions[#planned_emissions + 1] = { delay = delay, run = fn }
	end

	for _, tok in ipairs(tokens) do
		if type(tok) ~= "table" then goto continue end

		if tok.kind == "key" then
			local key_value = tok.value  -- Bound per iteration for the deferred closure
			emit_in_order(order_delay, function()
				assert(SyntheticInput.emit_key_stroke({}, key_value, 0),
					"synthetic key token could not be dispatched")
			end)
			count = count + 1

			-- Preserve character-producing key tokens in the historical physical_echo
			-- result. Their OS events are classified by immutable transaction tags.
			local echo = KEY_ECHO_CHARS[key_value]
			if echo then
				emitted_str  = emitted_str .. echo
				logical_text = logical_text .. echo
			end

		elseif tok.kind == "chord" then
			-- A key with modifiers, from a template's `{key:cmd+a}`. It follows the
			-- same ordering fence as every other token, so it never overtakes a
			-- paste that is still landing.
			local chord_modifiers, chord_key = tok.modifiers, tok.value
			emit_in_order(order_delay, function()
				assert(SyntheticInput.emit_key_stroke(chord_modifiers, chord_key, 0),
					"synthetic chord token could not be dispatched")
			end)
			count = count + 1
			if tok.line_break then
				emitted_str  = emitted_str .. KEY_ECHO_CHARS["return"]
				logical_text = logical_text .. KEY_ECHO_CHARS["return"]
			end

		elseif tok.kind == "text" then
			-- Clipboard text has no per-character OS echo but is still part of
			-- the logical replacement consumed by synthetic telemetry.
			logical_text = logical_text .. tok.value
			-- A token marked `paste` goes through the clipboard: a template's
			-- `{paste:TEXT}`, or a text the insertion policy pastes.
			if tok.paste == true and not clipboard_borrowed_elsewhere() then
				local ok_l, tok_len = pcall(text_utils.utf8_len, tok.value)
				count              = count + (ok_l and tok_len or 1)

				local paste_at    = next_paste_delay
				local paste_value = tok.value  -- Bound per iteration for the deferred closure
				if paste_at > 0 then
					Logger.debug(LOG, "Deferring paste of %d char(s) by %.2fs to avoid clipboard race.",
						ok_l and tok_len or 1, paste_at)
				end
				emit_in_order(paste_at, function()
					-- A family that borrowed the clipboard after this plan still
					-- owns it when the deferred paste comes due: type the text.
					if clipboard_borrowed_elsewhere() then
						type_instead(tok)
						return
					end
					local handoff = {}
					assert(perform_paste(paste_value, handoff) == true,
						paste_at > 0 and "deferred clipboard token paste could not be dispatched"
							or "clipboard token paste could not be dispatched")
					pending_paste = handoff
				end)
				-- Every following paste-worthy token must wait at least one more
				-- gap so two deferred pastes never collapse onto the same tick.
				next_paste_delay = paste_at + CLIPBOARD_PASTE_GAP_SEC
				-- Every later token queues behind a paste, deferred or not. The
				-- fence used to be skipped for an inline paste on the grounds that
				-- its Cmd+V had already been posted and post order is preserved.
				-- Post order is — but the pasted TEXT is not one of our events: the
				-- target produces it later, on its own schedule, after reading the
				-- pasteboard. A keystroke posted immediately behind the Cmd+V
				-- therefore reaches the host ahead of the text it is meant to
				-- follow, which is how an Enter terminator landed on an unpasted
				-- line and submitted it empty.
				order_delay = next_paste_delay
			else
				emit_in_order(order_delay, function() type_instead(tok) end)
				local ok, len = pcall(text_utils.utf8_len, tok.value)
				count       = count + (ok and len or 1)
				emitted_str = emitted_str .. tok.value
			end
		end

		::continue::
	end

	-- One pre-acquired recurring owner serializes every delayed token. Independent
	-- absolute timers at the same deadline have no ordering contract in
	-- Hammerspoon; a single cursor makes insertion order the runtime authority and
	-- gives the whole continuation one retain/failure boundary.
	local first_delayed = nil
	for index, emission in ipairs(planned_emissions) do
		if emission.delay > 0 then first_delayed = index; break end
	end
	local ordered_owner = nil
	if first_delayed then
		local tx = SyntheticInput.current_transaction()
		local retain_token = tx and SyntheticInput.retain(tx) or nil
		local owner = {
			tx = tx,
			retain_token = retain_token,
			cursor = first_delayed,
			tick = 0,
			released = false,
			finished = false,
			handle = nil,
		}

		local function release_retain()
			if owner.released then return true end
			owner.released = true
			-- Cancellation atomically retires every retain token itself.
			if not tx or tx.cancelled then return true end
			local ok_release, released_or_error = pcall(
				SyntheticInput.release, tx, retain_token)
			if not ok_release or released_or_error ~= true then
				Logger.error(LOG, "Ordered synthetic transaction release failed: %s.",
					tostring(released_or_error))
				return false
			end
			return true
		end

		local function stop_owner()
			owner.finished = true
			local handle = owner.handle
			owner.handle = nil
			if handle then
				local ok_cancel, settled_or_error = pcall(TimerScheduler.cancel, handle)
				if not ok_cancel or settled_or_error ~= true then
					Logger.error(LOG, "Ordered emission timer cleanup remains pending: %s.",
						tostring(settled_or_error))
				end
			end
			release_retain()
		end

		local function fail_owner(detail)
			if tx then
				local ok_fail, failed_or_error = pcall(SyntheticInput.fail, tx, detail)
				if not ok_fail or failed_or_error ~= true then
					Logger.error(LOG, "Deferred transaction failure publication failed: %s.",
						tostring(failed_or_error))
				end
			end
			stop_owner()
			Logger.error(LOG, "Deferred synthetic emission failed: %s.", tostring(detail))
		end

		local installing = true
		local callback_ran = false
		local ok_timer, timer_or_error, timer_committed = pcall(
			TimerScheduler.every, CLIPBOARD_PASTE_GAP_SEC, function()
				callback_ran = true
				if installing or owner.finished then return end
				owner.tick = owner.tick + 1
				local deadline = owner.tick * CLIPBOARD_PASTE_GAP_SEC
				while owner.cursor <= #planned_emissions do
					if tx and (tx.cancelled or tx.failed or tx.completed) then
						stop_owner()
						return
					end
					if pending_paste then
						if pending_paste.status == nil then break end
						if pending_paste.status ~= "dispatched" then
							fail_owner("preceding clipboard paste was not handed off")
							return
						end
						if TimerScheduler.awake_time() < pending_paste.ready_at then break end
						pending_paste = nil
					end
					local emission = planned_emissions[owner.cursor]
					if emission.delay > deadline + 0.0000001 then break end
					local run_ok, run_error = xpcall(function()
						if tx then
							SyntheticInput.with_transaction(tx, emission.run)
						else
							emission.run()
						end
					end, debug.traceback)
					if not run_ok then
						fail_owner(run_error)
						return
					end
					owner.cursor = owner.cursor + 1
				end
				if owner.cursor > #planned_emissions then
					Logger.done(LOG, "%d token(s) emitted (%d char(s)).", #tokens, count)
					stop_owner()
				end
			end)
		installing = false
		if not ok_timer or timer_committed ~= true
			or type(timer_or_error) ~= "table" or timer_or_error.timer == nil
			or callback_ran then
			if type(timer_or_error) == "table" then
				pcall(TimerScheduler.cancel, timer_or_error)
			end
			release_retain()
			error(ok_timer and (callback_ran and "ordered timer fired before commit"
				or "timer scheduler returned no live ordered synthetic timer")
				or timer_or_error, 0)
		end
		owner.handle = timer_or_error
		ordered_owner = owner
	end

	local ok_inline, inline_error = xpcall(function()
		for _, emission in ipairs(planned_emissions) do
			if emission.delay <= 0 then emission.run() end
		end
	end, debug.traceback)
	if not ok_inline then
		if ordered_owner and not ordered_owner.finished then
			ordered_owner.finished = true
			if ordered_owner.handle then pcall(TimerScheduler.cancel, ordered_owner.handle) end
			if ordered_owner.tx and not ordered_owner.released then
				ordered_owner.released = true
				pcall(SyntheticInput.release, ordered_owner.tx, ordered_owner.retain_token)
			end
		end
		error(inline_error, 0)
	end

	if ordered_owner == nil then
		Logger.done(LOG, "%d token(s) emitted (%d char(s)).", #tokens, count)
	end
	-- The fence is returned, not just applied internally. A caller that emits
	-- anything MORE after this call — the terminator re-type does — has the same
	-- ordering hazard as the tokens themselves, and no way to know about it
	-- otherwise: everything here already looks finished from the outside while a
	-- paste is still queued on a timer.
	return count, emitted_str, logical_text, order_delay
end

--- Returns strict cleanup posture for one programmable clipboard publication.
--- @param transaction table Exact synthetic producer.
--- @return boolean settled
function M.publication_clipboard_settled(transaction)
	local owned = _publication_clipboards[transaction]
	if owned == nil then return true end
	if owned.debt.completed ~= true then return false end
	for handle in pairs(owned.timers) do if handle.timer ~= nil then return false end end
	clear_settled_publication_lease(owned)
	return true
end

--- Observes only the retained clipboard debt and exact refused timer handles.
--- @param transaction table Exact synthetic producer.
--- @param callback function Cleanup observer; callers recheck strict posture.
--- @return boolean registered
function M.observe_publication_clipboard(transaction, callback)
	local owned = _publication_clipboards[transaction]
	if not owned then return true end
	owned.observers[#owned.observers + 1] = callback
	local ok = pcall(SyntheticInput.on_complete, owned.debt, callback)
	return ok and owned.observer_refused ~= true
end

--- Restores only the clipboard snapshot retained by this exact publication.
--- @param transaction table Exact synthetic producer.
--- @return boolean settled
function M.cancel_publication_clipboard(transaction)
	local owned = _publication_clipboards[transaction]
	if not owned then return true end
	if owned.restored == true and _paste_publication_lease == owned then
		retry_paste_timer_cleanup()
		clear_settled_publication_lease(owned)
	end
	if owned.debt.completed ~= true and _paste_debt_transaction == owned.debt then
		if owned.mutated == false or owned.restored == true then
			retry_paste_timer_cleanup()
			if release_paste_debt() == true then _paste_saved_original = nil end
			clear_settled_publication_lease(owned)
			return M.publication_clipboard_settled(transaction)
		end
		local restored = restore_owned_clipboard()
		if not restored then queue_paste_restore_retry("programmable publication cancellation") end
	end
	return M.publication_clipboard_settled(transaction)
end

--- Emits a raw string directly, choosing between keystrokes and clipboard-paste.
--- @param text string The text to emit.
--- @return number, string, string Characters emitted, legacy physical_echo
---   metadata (empty on paste), and the logical text inserted.
function M.emit_text(text)
	if type(text) ~= "string" then
		Logger.error(LOG, "emit_text: text must be a string (got %s).", type(text))
		return 0, "", "", 0
	end

	-- Log the payload's SIZE, never the payload. Every expansion funnels through
	-- here — including personal_info's SSN / IBAN / phone expansions and LLM
	-- completions — and DEBUG is the driver's default level, so echoing `text`
	-- copied user secrets into a log retained 14 days. #text is a byte count
	-- (free); a codepoint count would cost a utf8 scan on the hot path
	Logger.trace(LOG, "Emitting text (%d byte(s))…", #text)

	-- A terminal keeps its own route for a text with line breaks: no text that the
	-- user did not write as an output presses Enter there.
	local steps = InsertionPolicy.plan_text(focused_insertion_rule(), text, typable)
	local pasted = steps and steps[1] and steps[1].route == InsertionPolicy.PASTE
	if not steps then pasted = M.should_paste(text) end
	if steps and #steps > 0 and not pasted and steps[1].line_break then return M.emit_tokens(tokens_of(steps)) end

	if pasted and not clipboard_borrowed_elsewhere() then
		assert(perform_paste(text) == true,
			"clipboard text paste could not be dispatched")
		Logger.done(LOG, "Text pasted via clipboard.")
		-- physical_echo stays empty: Cmd+V emits one tagged key pair, not one
		-- keydown per pasted character. Immutable transaction provenance owns its
		-- classification, so no mutable compatibility counter is maintained.
		local ok_l, l = pcall(text_utils.utf8_len, text)
		-- The fence is NOT zero just because this paste fired inline. Cmd+V is our
		-- last event; the text itself is produced by the target when it gets around
		-- to reading the pasteboard. Anything the caller emits after this — the
		-- terminator re-type above all — must wait out that settle window or it
		-- arrives ahead of the replacement it terminates.
		return (ok_l and l or 1), "", text, CLIPBOARD_PASTE_GAP_SEC
	end

	if pasted and steps then type_instead(tokens_of(steps)[1])
	else assert(SyntheticInput.emit_key_strokes(text), "synthetic text could not be dispatched") end
	local ok, len = pcall(text_utils.utf8_len, text)
	Logger.done(LOG, "Text emitted as keystrokes (%d char(s)).", ok and len or 1)
	return (ok and len or 1), text, text, 0
end





-- =================================
-- =================================
-- ======= 3/ Window Ignorer =======
-- =================================
-- =================================

local _ignored_win_cache_time  = 0
local _ignored_win_cache_value = nil
-- Cache dirty flag: true when the cached value can no longer be trusted
-- (focus change, first call, or TTL elapsed). Watchers set this to true
-- synchronously whenever the focused window/app is known to have changed.
local _ignored_win_cache_dirty = true
-- The field run's published scratch window when the cache was filled: a
-- publication or retraction changes what a Hammerspoon window classifies as.
local _ignored_win_cache_selftest_window = nil
-- One cheap NSWorkspace watcher plus three narrowly scoped AX watchers. Never use
-- hs.window.filter here: its first access enumerates every application's windows
-- and has already stalled the Hammerspoon runloop for multiple seconds.
local _ignored_win_app_watcher = nil
local _ignored_win_focus_watcher = nil
local _ignored_win_title_watcher = nil
local _secure_field_focus_watcher = nil
local _ignored_win_app_watcher_committed = false
local _ignored_win_focus_watcher_committed = false
local _ignored_win_title_watcher_committed = false
local _secure_field_focus_watcher_committed = false
local _ignored_win_focus_owner = nil
local _ignored_win_title_owner = nil
local _secure_field_focus_owner = nil
local _ignored_win_titles_ref   = nil
local _ignored_win_patterns_ref = nil
local _ignored_win_context_generation = 0
-- The context generation of the last advance that moved the focus to another
-- application or window. Every other advance (a title, a focused element, the
-- cache's TTL, an unreadable AX answer, the ignore rules) keeps the caret where
-- it may be mid-word: in a browser's address bar these fire while a word is
-- typed, and a word start declared there let « ab », reset, « c★ » expand.
local _ignored_win_focus_generation = 0
-- The context generation of the last advance that may have left the focused
-- field: every advance but a title change of the same window and element. A
-- browser retitles its window while its address bar is typed in, and emptying
-- the buffer there lost « ab » of « abc★ » (maintainer report of 2026-12-09).
local _ignored_win_field_generation = 0
-- Tracking is opened explicitly by keymap.start(). Keeping the module closed
-- before that lifecycle edge prevents a stray caller from arming AX callbacks
-- before the owning event taps exist.
local _ignored_win_stopped = true
local _ignored_win_last_identity = nil
-- The window and application half of the last identity, and whether its title
-- half is still the window's: a title-only change advances the context without
-- reading the new title, so the next probe compares the window half only.
local _ignored_win_last_window_key = nil
local _ignored_win_last_title_known = true
-- What woke the classification since the module loaded: the idle field check
-- names the source of every Accessibility probe a quiet window paid for.
local _ignored_win_activity = { probes = 0, retitle = 0, invalidations = {} }
local _secure_field_cache_value = nil
local _text_destination = nil
-- The text automation mode the last probe concluded, as on Linux
-- (modules/keystats/focus_guard.lua INVARIANTS 6): "field" when the focused
-- field was classified ordinary, "window" (reason focus_unreadable) when
-- AXFocusedUIElement could not be read in an ordinary window, "closed"
-- otherwise (secure_field, password_app, password_field_latched,
-- private_window, ignored_window, unclassified, stopped). Only plain hotstrings follow the window mode; metrics, AI and the
-- receipt-bound actions keep needing a field verdict (maintainer, 2026-11-25:
-- « Oui, comme Linux »).
local _automation_mode, _automation_reason, _automation_since_ns = "closed", "stopped", nil
-- A password field seen and not yet left for an ordinary field: it closes even
-- the window mode, whatever unreadable focus follows it.
local _password_field_latched = false
-- Reasons already logged once this session when the window mode admitted text.
local _automation_logged = {}
local schedule_ignored_win_refresh
local arm_ignored_win_ttl_refresh

--- Stops one exact native watcher without treating an explicit refusal as success.
--- @param watcher any Exact watcher capability.
--- @param label string Diagnostic label.
--- @return boolean settled
local function stop_exact_native_watcher(watcher, label)
	local stopped, stop_result = xpcall(function() return watcher:stop() end, debug.traceback)
	if not stopped or stop_result == false then
		Logger.error(LOG, "Ignored-window %s watcher stop failed: %s.", label, tostring(stop_result))
		return false
	end
	return true
end

--- Logically revokes and then releases the application watcher.
--- @param label string Diagnostic label.
--- @return boolean settled
local function stop_application_watcher(label)
	local watcher = _ignored_win_app_watcher
	_ignored_win_app_watcher_committed = false
	if not watcher then return true end
	if not stop_exact_native_watcher(watcher, label) then return false end
	if _ignored_win_app_watcher == watcher then _ignored_win_app_watcher = nil end
	return true
end

-- Told when the frontmost application or its focused window changes, so a
-- pending prediction stops with the context it was asked for. Title and
-- focused-field edges are left out: an editor retitles its window while the
-- user types.
local _context_change_listener = nil

--- Registers the single listener of application and window switches.
--- @param fn function|nil Zero-argument callback; nil unregisters it.
function M.set_context_change_listener(fn)
	if fn ~= nil and type(fn) ~= "function" then
		error("context change listener must be a function or nil", 2)
	end
	_context_change_listener = fn
end

--- Tells the registered listener that the user switched application or window.
local function notify_context_change()
	local listener = _context_change_listener
	if listener == nil then return end
	local ok, err = xpcall(listener, debug.traceback)
	if not ok then Logger.error(LOG, "Context change listener raised: %s.", tostring(err)) end
end

--- Invalidates the ignored-window cache. Called from focus-change watchers;
--- also safe to call from anywhere else (tests, manual overrides).
--- @param source string What changed (app, window, title,
---   element, rules, selftest, ttl).
local function invalidate_ignored_win_cache(source)
	if _ignored_win_stopped then return end
	local counts = _ignored_win_activity.invalidations
	counts[source] = (counts[source] or 0) + 1
	_ignored_win_cache_dirty = true
	_ignored_win_cache_value = nil
	_secure_field_cache_value = nil
	_text_destination = nil
	_ignored_win_context_generation = _ignored_win_context_generation + 1
	if source == "app" or source == "window" then
		_ignored_win_focus_generation = _ignored_win_context_generation
	end
	if source ~= "title" then
		_ignored_win_field_generation = _ignored_win_context_generation
	end
	-- Every scheduled refresh carries this epoch. If native timer cancellation
	-- fails, the old callback can still run but may not publish its stale probe.
	_ignored_win_refresh_generation = _ignored_win_refresh_generation + 1
	if _ignored_win_ttl_handle then
		if TimerScheduler.cancel(_ignored_win_ttl_handle) == true then
			_ignored_win_ttl_handle = nil
		end
	end
	if schedule_ignored_win_refresh and _ignored_win_titles_ref then
		schedule_ignored_win_refresh()
	end
end

--- Whether a title can change the classification: only an ignored-title rule
--- reads the title. Unknown rules count as present.
--- @return boolean present
local function ignored_win_title_rules_present()
	local titles, patterns = _ignored_win_titles_ref, _ignored_win_patterns_ref
	if type(titles) ~= "table" or type(patterns) ~= "table" then return true end
	return next(titles) ~= nil or next(patterns) ~= nil
end

--- Answers a title change of the watched window. The title is part of the
--- typing context (a browser tab switch keeps the window), so the context
--- always advances; but with no title rule the title cannot change whether the
--- window is ignored nor which field is focused. A full Accessibility probe
--- per change is the likeliest source of the largest idle cost the field run
--- measured (report 2026-11-15: 14 refreshes, 252 ms in 30 s, about 18 ms
--- each): a terminal names its running process in its title, so the collector
--- polling in it retitles it every few seconds while nobody types.
local function on_ignored_win_title_changed()
	if _ignored_win_stopped then return end
	if ignored_win_title_rules_present() or _ignored_win_cache_dirty
		or _ignored_win_cache_value == nil or _secure_field_cache_value == nil then
		invalidate_ignored_win_cache("title")
		return
	end
	_ignored_win_activity.retitle = _ignored_win_activity.retitle + 1
	_ignored_win_context_generation = _ignored_win_context_generation + 1
	_ignored_win_last_title_known = false
	-- A receipt taken before the change stays bound to the old context; one
	-- taken after it carries the new generation. Copy, never mutate: an
	-- outstanding receipt is this same table.
	local destination = _text_destination
	if destination ~= nil then
		_text_destination = { pid = destination.pid, app = destination.app,
			window_id = destination.window_id, element = destination.element,
			generation = _ignored_win_context_generation }
	end
end

--- Answers a focused-element change reported by the secure-field adapter.
local function on_ignored_win_focused_element_changed()
	invalidate_ignored_win_cache("element")
end

--- Starts the cheap global application watcher. Context-specific AX watchers
--- are bound by probe_ignored_window(), which already runs outside CGEventTap.
local function ensure_ignored_win_watchers()
	if _ignored_win_app_watcher then return _ignored_win_app_watcher_committed == true end

	-- Application-level: fires when a different app becomes/leaves frontmost.
	if not _ignored_win_app_watcher then
		local candidate = nil
		local ok, watcher = xpcall(function()
			candidate = hs.application.watcher.new(function(_name, event, _app)
				if _ignored_win_app_watcher ~= candidate
					or _ignored_win_app_watcher_committed ~= true then return end
				if event == hs.application.watcher.activated
					or event == hs.application.watcher.deactivated then
					invalidate_ignored_win_cache("app")
					notify_context_change()
				end
			end)
			if not candidate then error("application watcher construction returned nil", 0) end
			_ignored_win_app_watcher = candidate
			_ignored_win_app_watcher_committed = false
			if candidate:start() == false then error("application watcher start refused", 0) end
			return candidate
		end, debug.traceback)
		if ok and watcher then
			_ignored_win_app_watcher_committed = true
			Logger.debug(LOG, "Ignored-window cache: application watcher started.")
		else
			if candidate and _ignored_win_app_watcher == candidate then
				stop_application_watcher("application setup rollback")
			end
			Logger.warn(LOG, "Ignored-window cache: application watcher setup failed — relying on TTL.")
		end
	end

	return _ignored_win_app_watcher ~= nil and _ignored_win_app_watcher_committed == true
end


local function ui_watcher_event(name, fallback)
	local watcher = hs.uielement and hs.uielement.watcher
	return type(watcher) == "table" and watcher[name] or fallback
end


--- Stops one retained contextual watcher without dropping a failed capability.
--- @param field string Module-local watcher selector.
--- @param label string Diagnostic label.
--- @return boolean settled
local function stop_context_watcher(field, label)
	local watcher
	if field == "focus" then
		watcher = _ignored_win_focus_watcher
		_ignored_win_focus_watcher_committed = false
	elseif field == "title" then
		watcher = _ignored_win_title_watcher
		_ignored_win_title_watcher_committed = false
	else
		watcher = _secure_field_focus_watcher
		_secure_field_focus_watcher_committed = false
	end
	if not watcher then return true end
	if not stop_exact_native_watcher(watcher, label) then return false end
	if field == "focus" then
		_ignored_win_focus_watcher = nil
		_ignored_win_focus_owner = nil
	elseif field == "title" then
		_ignored_win_title_watcher = nil
		_ignored_win_title_owner = nil
	else
		_secure_field_focus_watcher = nil
		_secure_field_focus_owner = nil
	end
	return true
end


local function app_owner_key(app)
	local ok, pid = pcall(function() return app:pid() end)
	return ok and pid ~= nil and tostring(pid) or tostring(app)
end


local function window_owner_key(win)
	local ok, window_id = pcall(function() return win:id() end)
	return ok and window_id ~= nil and tostring(window_id) or tostring(win)
end


--- Binds AX watchers only to the current app/window; no global enumeration.
--- @param app table Current focused-window application.
--- @param win table Current focused window.
--- @param watch_title boolean False only when every title is ignored (HS console).
--- @return boolean ready True only when every required invalidation edge is live.
local function ensure_ignored_win_context_watchers(app, win, watch_title)
	local app_key = app_owner_key(app)
	local win_key = window_owner_key(win)
	if _secure_field_focus_owner ~= app_key
		and not stop_context_watcher("secure", "secure-field focus")
	then
		return false
	end
	if _ignored_win_title_owner ~= win_key and not stop_context_watcher("title", "title") then
		return false
	end
	if _ignored_win_focus_owner ~= app_key and not stop_context_watcher("focus", "focus") then
		return false
	end
	if _ignored_win_focus_watcher and _ignored_win_focus_watcher_committed ~= true then
		return false
	end

	if not _ignored_win_focus_watcher then
		local candidate = nil
		local ok, watcher = xpcall(function()
			candidate = app:newWatcher(function()
				if _ignored_win_focus_watcher ~= candidate
					or _ignored_win_focus_watcher_committed ~= true then return end
				invalidate_ignored_win_cache("window")
				notify_context_change()
			end)
			if not candidate then error("focused-window watcher construction returned nil", 0) end
			_ignored_win_focus_watcher = candidate
			_ignored_win_focus_owner = app_key
			_ignored_win_focus_watcher_committed = false
			if candidate:start({ ui_watcher_event("focusedWindowChanged", "AXFocusedWindowChanged") })
				== false then error("focused-window watcher start refused", 0) end
			return candidate
		end, debug.traceback)
		if not ok or not watcher then
			if candidate and _ignored_win_focus_watcher == candidate then
				stop_context_watcher("focus", "focus setup rollback")
			end
			Logger.warn(LOG, "Ignored-window focused-window watcher setup failed.")
			return false
		end
		_ignored_win_focus_watcher_committed = true
	end

	if _secure_field_focus_watcher and _secure_field_focus_watcher_committed ~= true then
		return false
	end
	if not _secure_field_focus_watcher then
		local watcher, detail, committed = SecureFieldDetector.watchFocusedElementChanges(
			app, on_ignored_win_focused_element_changed)
		if not watcher then
			Logger.warn(LOG, "Secure-field focus watcher setup failed: %s.", tostring(detail))
			return false
		end
		_secure_field_focus_watcher = watcher
		_secure_field_focus_owner = app_key
		_secure_field_focus_watcher_committed = committed ~= false
		if committed == false then
			Logger.warn(LOG, "Secure-field focus watcher cleanup remains pending: %s.",
				tostring(detail))
			return false
		end
	end

	if watch_title ~= true then
		if _ignored_win_title_watcher and not stop_context_watcher("title", "title") then
			return false
		end
		return true
	end
	if _ignored_win_title_watcher and _ignored_win_title_watcher_committed ~= true then
		return false
	end
	if not _ignored_win_title_watcher then
		local candidate = nil
		local ok, watcher = xpcall(function()
			candidate = win:newWatcher(function()
				if _ignored_win_title_watcher ~= candidate
					or _ignored_win_title_watcher_committed ~= true then return end
				on_ignored_win_title_changed()
			end)
			if not candidate then error("title watcher construction returned nil", 0) end
			_ignored_win_title_watcher = candidate
			_ignored_win_title_owner = win_key
			_ignored_win_title_watcher_committed = false
			if candidate:start({ ui_watcher_event("titleChanged", "AXTitleChanged") })
				== false then error("title watcher start refused", 0) end
			return candidate
		end, debug.traceback)
		if not ok or not watcher then
			if candidate and _ignored_win_title_watcher == candidate then
				stop_context_watcher("title", "title setup rollback")
			end
			Logger.warn(LOG, "Ignored-window title watcher setup failed.")
			return false
		end
		_ignored_win_title_watcher_committed = true
	end
	return true
end

--- Records the text automation mode a probe concluded; a repeat keeps its age.
--- @param mode string "field", "window" or "closed".
--- @param reason string Why, from the closed list above.
local function publish_automation_mode(mode, reason)
	if mode == _automation_mode and reason == _automation_reason then return end
	_automation_mode, _automation_reason = mode, reason
	_automation_since_ns = TimerScheduler.now_ns()
	if mode == "window" and not _automation_logged[reason] then
		_automation_logged[reason] = true
		-- Expected wherever an application keeps its focused element from
		-- Accessibility; the Hotstrings title's red dot is the user's signal, so
		-- the log names it once at INFO instead of filling the errors log.
		Logger.info(LOG, "Hotstrings expand without a password-field check: macOS Accessibility does not say "
			.. "which field has focus (%s). Password managers and private windows still withhold them; "
			.. "metrics and AI stay closed there.", reason)
	end
end

--- Marks the cached classification unknown after an AX read failure.
--- @return nil
local function mark_ignored_win_unknown()
	_ignored_win_cache_dirty = true
	_ignored_win_cache_value = nil
	_secure_field_cache_value = nil
	_ignored_win_context_generation = _ignored_win_context_generation + 1
	_ignored_win_field_generation = _ignored_win_context_generation
	_ignored_win_last_identity = nil
	_ignored_win_last_window_key = nil
	_ignored_win_last_title_known = true
	publish_automation_mode("closed", "unclassified")
	return nil
end

--- Advances the text-context generation when an off-tap probe observes a
--- different focused window even if the native watcher missed the transition.
local function observe_ignored_win_identity(win, app_name, title)
	local ok_id, window_id = pcall(function() return win:id() end)
	-- A browser/editor can reuse one native window while its title crosses an
	-- ignored rule. Window id alone therefore is not text-context identity.
	local window_key = tostring(ok_id and window_id or "<no-id>") .. "\0" .. tostring(app_name)
	local identity = window_key .. "\0" .. tostring(title)
	-- After a title-only change the context already advanced for the new title:
	-- only another window or application is a transition the watchers missed.
	local changed
	if _ignored_win_last_title_known then
		changed = _ignored_win_last_identity ~= nil and identity ~= _ignored_win_last_identity
	else
		changed = _ignored_win_last_window_key ~= nil and window_key ~= _ignored_win_last_window_key
	end
	if changed then
		_ignored_win_context_generation = _ignored_win_context_generation + 1
		-- Another window or application, unless only the title moved on.
		if _ignored_win_last_window_key ~= nil and window_key ~= _ignored_win_last_window_key then
			_ignored_win_focus_generation = _ignored_win_context_generation
			_ignored_win_field_generation = _ignored_win_context_generation
		end
	end
	_ignored_win_last_identity = identity
	_ignored_win_last_window_key = window_key
	_ignored_win_last_title_known = true
end

--- A probe slower than this names its stages; the Mac field log showed 1 s
--- holds from the refresh and TTL timers without saying which AX read waited.
local IGNORED_WIN_SLOW_PROBE_MS = 250
--- Stage at which the last probe failed, for the prewarm warning (L23).
local _probe_failed_stage = nil

--- Logs one line naming every probe stage's milliseconds when the probe was slow.
--- @param started number Monotonic nanoseconds at the probe start.
--- @param stage_ms table Ordered "<stage>=<ms>" parts.
local function report_slow_probe(started, stage_ms)
	local total_ms = (TimerScheduler.now_ns() - started) / 1e6
	if total_ms < IGNORED_WIN_SLOW_PROBE_MS then return end
	Logger.warn(LOG, "Slow ignored-window probe %d ms (%s ms).", math.floor(total_ms), table.concat(stage_ms, " "))
end

--- Performs the expensive focused-window AX probe. Never call from CGEventTap.
--- @param ignored_titles table Hash map of exact window titles to ignore.
--- @param ignored_patterns table Array of Lua patterns matched against window titles.
--- @param now number|nil Current epoch timestamp.
--- @return boolean|nil ignored Nil means the classification could not be read.
local function probe_ignored_window(ignored_titles, ignored_patterns, now)
	if not now then now = hs.timer.secondsSinceEpoch() end
	_ignored_win_activity.probes = _ignored_win_activity.probes + 1
	_ignored_win_cache_time  = now
	_ignored_win_cache_dirty = false
	_ignored_win_cache_value = false
	_ignored_win_cache_selftest_window = FieldRunSelftest.window_id()
	_secure_field_cache_value = nil
	_text_destination = nil
	_probe_failed_stage = nil
	local probe_started = TimerScheduler.now_ns()
	local stage_ms, stage_last = {}, probe_started
	-- Charges the time since the previous stage; a failing stage is retained so
	-- an incomplete prewarm names it (L23).
	local function stage(name, failed)
		local now = TimerScheduler.now_ns()
		stage_ms[#stage_ms + 1] = string.format("%s=%d", name, math.floor((now - stage_last) / 1e6))
		stage_last = now
		if failed then
			_probe_failed_stage = name
			report_slow_probe(probe_started, stage_ms)
			return mark_ignored_win_unknown()
		end
	end
	if not ensure_ignored_win_watchers() then return stage("watchers", true) end
	stage("watchers")

	-- Use the focused window directly rather than frontmostApplication() so that
	-- floating-panel apps (e.g. Raycast) that accept keystrokes without becoming
	-- the NSWorkspace frontmost app are evaluated against their own window title,
	-- not the title of the previously active app.
	-- The front application comes from NSWorkspace, without Accessibility: an
	-- application that just let a focused-window read time out is not asked
	-- again while it stays in front, since each read holds the main thread for
	-- the whole messaging timeout. The classification stays fail-closed.
	local ok_front, front = pcall(hs.application.frontmostApplication)
	local ok_pid, front_pid = false, nil
	if ok_front and front then ok_pid, front_pid = pcall(function() return front:pid() end) end
	if not ok_pid then front_pid = nil end
	-- The cooldown is shared with every Accessibility reader of the driver, so
	-- an application the tooltip or the context capture found unanswering is
	-- not asked here either. This process's own windows stay asked: the field
	-- run's selftest types into one.
	if AccessibilityPermission.is_unanswering(front_pid, now) then
		_probe_failed_stage = "focused_window"
		return mark_ignored_win_unknown()
	end
	local window_started = TimerScheduler.now_ns()
	local ok_win, win = pcall(hs.window.focusedWindow)
	if not ok_win or not win then
		AccessibilityPermission.note_read(front_pid, (TimerScheduler.now_ns() - window_started) / 1e9, now)
		return stage("focused_window", true)
	end
	stage("focused_window")

	local ok_app, app = pcall(function() return win:application() end)
	if not ok_app or not app then return stage("application", true) end
	stage("application")

	-- Always ignore the engine's own windows and the Hammerspoon console to
	-- prevent feedback loops; folded here so it benefits from the event-driven
	-- cache as the rest.
	local ok_app_name, app_name = pcall(function() return app:name() end)
	if not ok_app_name or type(app_name) ~= "string" then
		return stage("app_name", true)
	end
	stage("app_name")
	-- This process is known by its pid: the name macOS gives it follows its
	-- bundle, which carries the application's name. The literal name is a stock
	-- Hammerspoon the user runs beside it.
	local ok_own, own = pcall(function()
		local pid = app:pid()
		return pid ~= nil and pid == require("platform.focus.window_manager").own_pid()
	end)
	local engine_window = app_name == "Hammerspoon" or (ok_own and own)
	-- The field run's scratch window is the one Hammerspoon window that is a
	-- typing destination: its hotstring check types into it (field run
	-- 2026-10-31 saw its trigger left unexpanded there).
	local scratch = false
	if engine_window and _ignored_win_cache_selftest_window ~= nil then
		local ok_id, win_id = pcall(function() return win:id() end)
		scratch = ok_id and win_id == _ignored_win_cache_selftest_window
	end
	if engine_window and not scratch then
		if not ensure_ignored_win_context_watchers(app, win, false) then
			return stage("context_watchers", true)
		end
		stage("context_watchers")
		report_slow_probe(probe_started, stage_ms)
		observe_ignored_win_identity(win, app_name, "<hammerspoon>")
		_ignored_win_cache_value = true
		_secure_field_cache_value = false
		publish_automation_mode("closed", "ignored_window")
		return true
	end

	local ok_title, title = pcall(function() return win:title() end)
	if not ok_title or type(title) ~= "string" then return stage("title", true) end
	stage("title")
	if not ensure_ignored_win_context_watchers(app, win, true) then
		return stage("context_watchers", true)
	end
	stage("context_watchers")
	observe_ignored_win_identity(win, app_name, title)
	local secure, detail, element
	if SecureFieldDetector.isSecureApp(app_name) == true then
		secure = true
		publish_automation_mode("closed", "password_app")
	else
		secure, detail, element = SecureFieldDetector.inspectFocusedElementWithReceipt(app)
		if secure == true then
			_password_field_latched = true
			publish_automation_mode("closed", "secure_field")
		elseif secure == false then
			_password_field_latched = false
			publish_automation_mode("field", "field")
		elseif _password_field_latched then
			publish_automation_mode("closed", "password_field_latched")
		elseif PrivateWindow.matches(title) then
			publish_automation_mode("closed", "private_window")
		else
			-- An unreadable focused element leaves the window classified: the
			-- title rules still judge it, and plain hotstrings follow the window
			-- mode instead of being withheld in silence (TODO.md, 2026-11-25).
			Logger.debug(LOG, "Focused element unreadable: %s.", tostring(detail))
			publish_automation_mode("window", "focus_unreadable")
		end
	end
	stage("secure_field")
	-- Not « and secure or nil »: a false verdict must stay false.
	if type(secure) == "boolean" then _secure_field_cache_value = secure else _secure_field_cache_value = nil end
	-- Bind the receipt to the exact AX element whose privacy was classified.
	-- A second focused-element read could select another field between calls.
	if not secure and element then
		local captured, destination = pcall(function()
			return { pid = app:pid(), app = app, window_id = win:id(), element = element,
				generation = _ignored_win_context_generation }
		end)
		if captured then _text_destination = destination end
	end
	stage("destination")
	report_slow_probe(probe_started, stage_ms)

	-- Exact-title match.
	if type(ignored_titles) == "table" and ignored_titles[title] then
		Logger.debug(LOG, "Window '%s' ignored (exact match).", title)
		_ignored_win_cache_value = true
		publish_automation_mode("closed", "ignored_window")
		return true
	end

	-- Pattern match.
	if type(ignored_patterns) == "table" then
		for _, pat in ipairs(ignored_patterns) do
			local ok_match, matched = pcall(string.match, title, pat)
			if type(pat) == "string" and ok_match and matched then
				Logger.debug(LOG, "Window '%s' ignored (pattern '%s').", title, pat)
				_ignored_win_cache_value = true
				publish_automation_mode("closed", "ignored_window")
				return true
			end
			if type(pat) == "string" and not ok_match then
				Logger.warn(LOG, "Invalid ignored-window pattern '%s' — skipped.", pat)
			end
		end
	end

	return false
end

--- Arms one off-eventtap AX refresh. The callback probes directly instead of
--- recursively re-entering the cache state machine; recursive refreshes could
--- alternate dirty/clean flags forever without ever reading the focused window.
--- @return boolean committed True when a refresh is armed or already pending.
schedule_ignored_win_refresh = function()
	if _ignored_win_stopped then return false end
	if _ignored_win_refresh_armed then return true end
	_ignored_win_refresh_armed = true
	local generation = _ignored_win_refresh_generation
	local callback_ran = false
	local handle, committed = TimerScheduler.after(0, function()
		callback_ran = true
		_ignored_win_refresh_armed = false
		_ignored_win_refresh_handle = nil
		if _ignored_win_stopped then return end
		if generation ~= _ignored_win_refresh_generation then
			-- An invalidation overtook this callback. Re-arm the newest epoch now
			-- that the one-slot scheduler is free rather than leaving dirty state
			-- permanently fail-closed.
			if _ignored_win_cache_dirty then schedule_ignored_win_refresh() end
			return
		end
		local ok, result = xpcall(function()
			return probe_ignored_window(
				_ignored_win_titles_ref or {},
				_ignored_win_patterns_ref or {},
				hs.timer.secondsSinceEpoch())
		end, debug.traceback)
		if not ok then
			mark_ignored_win_unknown()
			Logger.error(LOG, "Ignored-window refresh failed: %s.", tostring(result))
		end
		arm_ignored_win_ttl_refresh()
	end)
	if committed ~= true then
		_ignored_win_refresh_armed = false
		_ignored_win_refresh_handle = nil
		return false
	end
	if not callback_ran then _ignored_win_refresh_handle = handle end
	return true
end


--- Keeps the cache fresh while no watcher event arrives. The timer itself does
--- the AX probe off CGEventTap; a normal key therefore consumes a fresh boolean
--- instead of paying one deliberately dropped classification every TTL period.
--- @return boolean committed True when the next refresh is armed/already live.
arm_ignored_win_ttl_refresh = function()
	if _ignored_win_stopped then return false end
	if _ignored_win_ttl_handle then
		if _ignored_win_ttl_handle.fired ~= true then return true end
		_ignored_win_ttl_handle = nil
	end
	local generation = _ignored_win_refresh_generation
	local callback_ran = false
	local handle, committed = TimerScheduler.after(IGNORED_WIN_TTL_SEC, function()
		callback_ran = true
		_ignored_win_ttl_handle = nil
		if _ignored_win_stopped then return end
		if generation ~= _ignored_win_refresh_generation then
			if _ignored_win_cache_dirty then schedule_ignored_win_refresh()
			else arm_ignored_win_ttl_refresh() end
			return
		end
		local ok, result = xpcall(function()
			return probe_ignored_window(
				_ignored_win_titles_ref or {},
				_ignored_win_patterns_ref or {},
				hs.timer.secondsSinceEpoch())
		end, debug.traceback)
		if not ok then
			mark_ignored_win_unknown()
			Logger.error(LOG, "Ignored-window TTL probe failed: %s.", tostring(result))
		end
		arm_ignored_win_ttl_refresh()
	end)
	if committed ~= true then
		_ignored_win_ttl_handle = nil
		return false
	end
	if not callback_ran then _ignored_win_ttl_handle = handle end
	return true
end

--- Returns the cached ignored-window classification without performing AX work.
--- A dirty cache is unknown, not the previous window's answer: callers must pass
--- the physical key through without transforming it until the timer refreshes.
--- @param ignored_titles table Hash map of exact window titles to ignore.
--- @param ignored_patterns table Array of Lua patterns matched against window titles.
--- @param now number|nil Current epoch timestamp (seconds) from the caller.
--- @return boolean|nil ignored Nil means the focused window is not yet classified.
--- @return integer context_generation Increments on every focus/title invalidation.
function M.is_ignored_window(ignored_titles, ignored_patterns, now)
	if not now then now = hs.timer.secondsSinceEpoch() end
	_ignored_win_titles_ref = type(ignored_titles) == "table" and ignored_titles or {}
	_ignored_win_patterns_ref = type(ignored_patterns) == "table" and ignored_patterns or {}
	if _ignored_win_stopped then return nil, _ignored_win_context_generation end

	if _ignored_win_cache_dirty or _ignored_win_cache_value == nil then
		schedule_ignored_win_refresh()
		return nil, _ignored_win_context_generation
	end

	if FieldRunSelftest.window_id() ~= _ignored_win_cache_selftest_window then
		invalidate_ignored_win_cache("selftest")
		return nil, _ignored_win_context_generation
	end

	if now < _ignored_win_cache_time or (now - _ignored_win_cache_time) >= IGNORED_WIN_TTL_SEC then
		-- The periodic timer should normally have refreshed first. If the main
		-- runloop delayed it, never authorize the previous window's answer.
		invalidate_ignored_win_cache("ttl")
		return nil, _ignored_win_context_generation
	end
	return _ignored_win_cache_value, _ignored_win_context_generation
end


--- Classifies the window the field run published before its first selftest key,
--- without replacing the ignored-title rules the keymap passed last. Typing
--- into a window still unclassified dropped the leading space and cleared the
--- buffer again on the next key, so no hotstring could see its word start
--- (field report 2026-11-05).
--- @return boolean|nil ignored Nil until the published window is classified.
--- @return integer context_generation Increments on every focus/title invalidation.
function M.selftest_window_context()
	if _ignored_win_stopped then return nil, _ignored_win_context_generation end
	if FieldRunSelftest.window_id() ~= _ignored_win_cache_selftest_window then
		invalidate_ignored_win_cache("selftest")
		return nil, _ignored_win_context_generation
	end
	if _ignored_win_cache_dirty or _ignored_win_cache_value == nil then
		schedule_ignored_win_refresh()
		return nil, _ignored_win_context_generation
	end
	return _ignored_win_cache_value, _ignored_win_context_generation
end


--- The caller's civil-clock read, or a fresh one when it passed none.
--- @param now number|nil Current epoch timestamp (seconds) from the caller.
--- @return number now
local function epoch_seconds(now)
	if now then return now end
	return hs.timer.secondsSinceEpoch()
end

--- Returns the cached secure-field classification without performing AX work.
--- The cache shares focus identity, TTL, invalidation, and refresh ownership with
--- is_ignored_window(); nil means the current field is not yet classified.
--- @param now number|nil Current epoch timestamp (seconds) from the caller.
--- @return boolean|nil secure
--- @return integer context_generation
function M.is_secure_field(now)
	now = epoch_seconds(now)
	if _ignored_win_stopped then return nil, _ignored_win_context_generation end
	if _ignored_win_cache_dirty or _secure_field_cache_value == nil then
		schedule_ignored_win_refresh()
		return nil, _ignored_win_context_generation
	end
	if now < _ignored_win_cache_time or (now - _ignored_win_cache_time) >= IGNORED_WIN_TTL_SEC then
		invalidate_ignored_win_cache("ttl")
		return nil, _ignored_win_context_generation
	end
	return _secure_field_cache_value, _ignored_win_context_generation
end

--- Whether plain hotstrings may expand without a field verdict (the window
--- mode): the focused element could not be read in a window that is neither a
--- password manager's nor private, and no password field was seen since the
--- last ordinary one. Read after is_secure_field(), which arms the refresh.
--- @param now number|nil Current epoch timestamp (seconds) from the caller.
--- @return boolean admitted
function M.window_mode_admits(now)
	now = epoch_seconds(now)
	if _ignored_win_stopped or _ignored_win_cache_dirty or _ignored_win_cache_value ~= false
		or _secure_field_cache_value ~= nil or _automation_mode ~= "window" then return false end
	return now >= _ignored_win_cache_time and (now - _ignored_win_cache_time) < IGNORED_WIN_TTL_SEC
end

--- The text automation mode the last probe concluded, for the Hotstrings
--- title's status (hotstrings/ui/menu/status.lua). An in-memory read.
--- @return string mode "field", "window" or "closed".
--- @return string reason
--- @return number|nil since_ns Monotonic nanoseconds since the mode began.
function M.text_automation_state()
	return _automation_mode, _automation_reason, _automation_since_ns
end

--- Captures a classified destination without native calls on the input thread.
--- @return table|nil destination Opaque retained native receipt.
function M.capture_text_destination()
	if _ignored_win_stopped or _ignored_win_cache_dirty
		or _secure_field_cache_value ~= false or _ignored_win_cache_value ~= false then return nil end
	return _text_destination
end

--- Rechecks actual AX focus outside the input callback before deferred output.
--- @param receipt table Opaque destination from capture_text_destination().
--- @return boolean current
function M.owns_text_destination(receipt)
	if type(receipt) ~= "table" or _ignored_win_stopped then return false end
	if probe_ignored_window(_ignored_win_titles_ref, _ignored_win_patterns_ref) ~= false
		or _secure_field_cache_value ~= false then return false end
	local current = _text_destination
	return current ~= nil and current.generation == receipt.generation
		and current.pid == receipt.pid and current.window_id == receipt.window_id
		and current.element == receipt.element
end

--- Reopens ignored-window tracking before the keymap taps start.
--- Watchers and AX reads remain deferred; this method only publishes live refs.
--- @param ignored_titles table Exact ignored-window titles.
--- @param ignored_patterns table Ignored-window title patterns.
function M.start_ignored_win_tracking(ignored_titles, ignored_patterns)
	local next_titles = type(ignored_titles) == "table" and ignored_titles or {}
	local next_patterns = type(ignored_patterns) == "table" and ignored_patterns or {}
	if not _ignored_win_stopped then
		_ignored_win_titles_ref = next_titles
		_ignored_win_patterns_ref = next_patterns
		return _ignored_win_context_generation
	end
	-- A failed native cancellation deliberately retains the exact capability for
	-- retry. Do not reopen while such a callback can still publish old lifecycle
	-- state; a second stop/start may settle the same handle.
	if _ignored_win_refresh_handle then
		if TimerScheduler.cancel(_ignored_win_refresh_handle) ~= true then return nil end
		_ignored_win_refresh_handle = nil
	end
	if _ignored_win_ttl_handle then
		if TimerScheduler.cancel(_ignored_win_ttl_handle) ~= true then return nil end
		_ignored_win_ttl_handle = nil
	end
	if _ignored_win_app_watcher or _ignored_win_focus_watcher or _ignored_win_title_watcher
		or _secure_field_focus_watcher
	then
		-- A previous teardown retained an exact watcher capability because its
		-- stop/unsubscribe raised. Reopening would mistake a half-dead object for
		-- valid coverage; require the caller to retry stop() first.
		return nil
	end
	_ignored_win_refresh_armed = false
	_ignored_win_stopped = false
	_ignored_win_context_generation = _ignored_win_context_generation + 1
	_ignored_win_field_generation = _ignored_win_context_generation
	_ignored_win_titles_ref = next_titles
	_ignored_win_patterns_ref = next_patterns
	_ignored_win_cache_dirty = true
	_ignored_win_cache_value = nil
	_secure_field_cache_value = nil
	return _ignored_win_context_generation
end

--- Counts what woke the classification since the module loaded, for the idle
--- field check: probes paid, title changes answered without a probe, and
--- invalidations by source.
--- @return table snapshot { probes, retitle, invalidations = { [source] = n } }
function M.ignored_window_activity()
	local invalidations = {}
	for source, count in pairs(_ignored_win_activity.invalidations) do invalidations[source] = count end
	return { probes = _ignored_win_activity.probes, retitle = _ignored_win_activity.retitle,
		invalidations = invalidations }
end

--- Whether the focus moved to another application or window after the context
--- generation `since`: only such a move puts the caret at a known word start.
--- @param since integer A context generation the caller already handled.
--- @return boolean moved
function M.focus_moved_since(since)
	assert(type(since) == "number", "focus_moved_since needs a context generation")
	return _ignored_win_focus_generation > since
end

--- Whether the focus may have left the focused field after the context
--- generation `since`: every change but a title change of the same window and
--- element. Only such a change empties the typed buffer, which a retitle keeps.
--- @param since integer A context generation the caller already handled.
--- @return boolean changed
function M.field_changed_since(since)
	assert(type(since) == "number", "field_changed_since needs a context generation")
	return _ignored_win_field_generation > since
end

--- Invalidates a clean classification after the runtime ignore rules mutate.
function M.ignored_window_rules_changed()
	invalidate_ignored_win_cache("rules")
end

--- Prepares the narrow app/window AX watchers before the keyDown tap is armed.
--- This intentionally avoids hs.window.filter.default: its cold global-window
--- enumeration blocks the shared Hammerspoon runloop even when moved to a timer.
--- Safe to call repeatedly: unchanged current owners reuse their exact watchers.
--- @param ignored_titles table|nil Exact ignored-window titles.
--- @param ignored_patterns table|nil Ignored-window title patterns.
function M.prewarm_ignored_win_watchers(ignored_titles, ignored_patterns)
	if _ignored_win_stopped then return false end
	Logger.start(LOG, "Preparing ignored-window watchers before key capture…")
	local t0 = hs.timer.absoluteTime()
	if type(ignored_titles) == "table" then _ignored_win_titles_ref = ignored_titles end
	if type(ignored_patterns) == "table" then _ignored_win_patterns_ref = ignored_patterns end
	local classification = probe_ignored_window(
		_ignored_win_titles_ref or {},
		_ignored_win_patterns_ref or {},
		hs.timer.secondsSinceEpoch())
	local ttl_ready = arm_ignored_win_ttl_refresh()
	if classification == nil or not ttl_ready then
		Logger.warn(LOG, "Ignored-window prewarm incomplete (probe stage %s, TTL refresh %s); tracking remains fail-closed.",
			classification == nil and tostring(_probe_failed_stage or "unknown") or "passed",
			ttl_ready and "armed" or "not armed")
		return false
	end
	Logger.success(LOG, "Ignored-window watchers ready (%.1f ms).",
		(hs.timer.absoluteTime() - t0) / 1e6)
	return true
end

--- Stops every ignored-window watcher.
--- Must be called from keymap/init.lua M.stop() to prevent callbacks from firing
--- after the module is unloaded (watcher-leak-on-reload).
function M.stop()
	_ignored_win_stopped = true
	_ignored_win_refresh_generation = _ignored_win_refresh_generation + 1
	local settled = true
	if _ignored_win_refresh_handle then
		local cancelled = TimerScheduler.cancel(_ignored_win_refresh_handle)
		if cancelled ~= true then
			Logger.error(LOG, "Ignored-window refresh timer could not be cancelled during stop.")
			settled = false
		else
			_ignored_win_refresh_handle = nil
		end
	end
	_ignored_win_refresh_armed = _ignored_win_refresh_handle ~= nil
	if _ignored_win_ttl_handle then
		local cancelled = TimerScheduler.cancel(_ignored_win_ttl_handle)
		if cancelled ~= true then
			Logger.error(LOG, "Ignored-window TTL timer could not be cancelled during stop.")
			settled = false
		else
			_ignored_win_ttl_handle = nil
		end
	end
	if not stop_application_watcher("application") then settled = false end
	if not stop_context_watcher("title", "title") then settled = false end
	if not stop_context_watcher("focus", "focus") then settled = false end
	if not stop_context_watcher("secure", "secure-field focus") then settled = false end
	_ignored_win_cache_dirty = true
	_ignored_win_cache_value = nil
	_secure_field_cache_value = nil
	_ignored_win_last_identity = nil
	_ignored_win_titles_ref = nil
	_ignored_win_patterns_ref = nil
	_password_field_latched = false
	publish_automation_mode("closed", "stopped")
	return settled
end

return M
