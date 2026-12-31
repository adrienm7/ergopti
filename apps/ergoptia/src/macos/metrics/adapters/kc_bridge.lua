--- metrics/adapters/kc_bridge.lua

--- ==============================================================================
--- MODULE: Karabiner Physical Keycode Bridge
--- DESCRIPTION:
--- Drains the append-only log file written by Karabiner-Elements shell_command
--- actions and feeds physical key press events into the keystats's kc dict,
--- so the heatmap and Keycodes tab reflect the TRUE physical keys the user
--- pressed — not the remapped outputs that the Hammerspoon event tap observes.
---
--- FEATURES & RATIONALE:
--- 1. Correct Heatmap: Karabiner rewrites keycodes before macOS delivers them
---    to any application, making it impossible for the HS event tap to see the
---    original physical key. A shell_command in each tap/hold manipulator appends
---    the physical key_code name to a log file; this module reads that file.
--- 2. Managed Output Set: Builds the set of output keycodes produced by remapped
---    tap/hold keys. The keystats does NOT use it to suppress credits: a managed
---    output keycode is also a real key (a passthrough Space shares 49 with a
---    remapped Escape), so suppression loses presses (HS-274). The exclusive
---    source policy lives in ../engine/capture/physical_accounting_mode.lua; this set and the
---    ledger retire together once the producer stream is the default.
--- 3. File Watcher: Uses hs.pathwatcher so draining is event-driven — no timer
---    polling. Every Karabiner append raises an FSEvents callback; coalesced or
---    dropped-event callbacks still arrive and each drain reads to EOF, so no
---    periodic reread of a ledger that may sit on a network share is needed.
---    A drain that reaches MAX_DRAIN_LINES schedules its own continuation.
--- 4. Atomic Read: Each drain pass records the byte offset reached so partial
---    lines (from a shell_command still running) are not consumed prematurely.
--- ==============================================================================

local M = {}

local hs      = hs
local Logger  = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local NativePath = require("core.fs.engine.native_path")
local TimerScheduler = require("core.events.timer_scheduler")
local TextUtils = require("core.text.engine.utils_core")
local KeyBinding = require("keyboard.engine.runtime.key_binding")
local TableUtil = require("core.text.engine.table_util")
local LOG     = "keystats.kc_bridge"

-- Absolute path to the hand-off log file written by KE shell_command actions.
-- Must match the KE_PHYSICAL_KC_LOG constant in keyboard/engine/runtime/generator.lua.
-- Resolved via the central menu_paths module — no local fallback.
local KC_LOG_PATH
do
	local mp = require("settings.engine.paths")
	KC_LOG_PATH = NativePath.with_trailing_separator(mp.get_config_dir()) .. "metrics/karabiner_kc.log"
end

-- Maximum lines drained per watcher callback to avoid monopolising the run loop
-- when a burst of key presses writes many lines before the watcher fires.
local MAX_DRAIN_LINES = 200

-- ENOENT: Karabiner has not written the ledger yet
local NO_SUCH_FILE = 2

-- The physical ledger remains append-only while this reader is active. A
-- consumer cannot safely compact a file that Karabiner appends independently.


local _state      = nil   -- injected by M.init()
local _log_manager = nil  -- injected by M.init()
local _init_tap_hold_config = nil
local _init_available_actions = nil
local _may_persist = nil

-- Set of numeric HS keycodes that KE remap outputs can produce. Populated by
-- build_managed_output_set() at init time and read only by the diagnostic
-- M.is_ke_managed_output_kc(): the same keycodes are also real physical keys.
local _managed_output_kcs = {}

-- Watcher that fires whenever KC_LOG_PATH is written to.
local _watcher = nil

-- One-shot continuation of a drain that stopped at MAX_DRAIN_LINES.
local _continuation_timer = nil
local _watchers_active = false
local _watcher_generation = 0

-- Byte offset into KC_LOG_PATH: we only read lines written since the last drain.
local _file_offset = 0
local _cursor_trusted = false

-- Cumulative count of physical kc events drained — surfaced via M.get_stats()
-- so the user can verify in the console that the bridge is actually receiving
-- events from Karabiner without manually inspecting the log file.
local _drained_total = 0

-- kc_num → ms timestamp of the most recent "press" line drained for that key.
-- Closed (and cleared) when the matching "U:" release line is read; the delta
-- becomes the hold duration. Per-physical-keycode so multiple modifiers held
-- simultaneously don't clobber each other's down timestamp.
local _pending_down = {}





-- ======================================================
-- ======================================================
-- ======= 1/ Output Suppression Set Construction =======
-- ======================================================
-- ======================================================


-- Karabiner key_code → Hammerspoon hs.keycodes.map alias table.
-- Karabiner uses verbose names ("left_command") while HS uses condensed ones
-- ("cmd"/"rightcmd"). Without this table, every tap-hold press on a modifier
-- resolves to nil via hs.keycodes.map, gets dropped by the bridge, and the
-- heatmap stays empty for keys like left_cmd / right_cmd that the user uses
-- intensively as tap-hold triggers.
local KE_TO_HS_KEYCODE_NAME = {
	-- Modifiers (Karabiner distinguishes left/right; HS too but with different names)
	left_command   = "cmd",        -- macOS keycode 55
	right_command  = "rightcmd",   -- macOS keycode 54
	left_shift     = "shift",      -- 56
	right_shift    = "rightshift", -- 60
	left_option    = "alt",        -- 58
	right_option   = "rightalt",   -- 61
	left_control   = "ctrl",       -- 59
	right_control  = "rightctrl",  -- 62
	-- Common KE-named special keys
	delete_or_backspace = "delete",
	delete_forward      = "forwarddelete",
	return_or_enter     = "return",
	spacebar            = "space",
	caps_lock           = "capslock",
	left_arrow          = "left",
	right_arrow         = "right",
	up_arrow            = "up",
	down_arrow          = "down",
	page_up             = "pageup",
	page_down           = "pagedown",
}

--- Resolves a Karabiner key_code string to a macOS virtual keycode number.
--- Returns nil when the name is unknown or not a string.
--- @param kc_name string Karabiner key_code string (e.g. "delete_or_backspace").
--- @return number|nil
local function ke_name_to_num(kc_name)
	if type(kc_name) ~= "string" then return nil end
	-- Translate KE naming to HS naming first; fall back to direct lookup for
	-- key_codes that already match (letters, digits, fn-keys, etc.)
	local hs_name = KE_TO_HS_KEYCODE_NAME[kc_name] or kc_name
	local num = hs.keycodes.map[hs_name]
	if type(num) == "number" then return num end
	return nil
end

--- Walks a karabiner_to array and collects every key_code that would be emitted.
--- @param to_array table|nil List of KE event objects.
--- @param out table Set (kc_num → true) mutated in place.
local function collect_output_kcs(to_array, out)
	if type(to_array) ~= "table" then return end
	for _, ev in ipairs(to_array) do
		if type(ev) == "table" and type(ev.key_code) == "string" then
			local num = ke_name_to_num(ev.key_code)
			if num then out[num] = true end
		end
	end
end

--- Builds _managed_output_kcs from the current tap_hold_config and actions.
--- Called once at init; re-called after KE regeneration when the config changes.
--- @param tap_hold_config table Map of key_id → binding (keyboard/engine/runtime/key_binding.lua).
--- @param available_actions table List of action definitions from actions.json.
local function build_managed_output_set(tap_hold_config, available_actions)
	local action_index = {}
	for _, act in ipairs(available_actions) do
		action_index[act.id] = act
	end

	local new_set  = {}

	for _key_id, cfg in pairs(tap_hold_config) do
		for _, field in ipairs(KeyBinding.action_fields()) do
			local slot_id = KeyBinding.action(cfg, field)
			if slot_id ~= "none" then
				local act = action_index[slot_id]
				if act then
					collect_output_kcs(act.karabiner_to, new_set)
				end
			end
		end
	end

	local count = TableUtil.count(new_set)
	_managed_output_kcs = new_set
	Logger.info(LOG, "Managed output kc set rebuilt: %d unique kc(s) claimed.", count)
end





-- ====================================
-- ====================================
-- ======= 2/ Log File Draining =======
-- ====================================
-- ====================================

--- Reports whether this bridge may persist an event right now.
---
--- kc_bridge is a FOURTH keystats writer, and it carried neither guard: no
--- pause predicate and no privacy predicate anywhere in the file. Its drain
--- triggers are torn down only by M.stop(), which pause never calls and focusing
--- a secure field never calls — so physical key press/release kept reaching
--- today.log while a password field had focus.
---
--- Returning false must NOT stop the surrounding bookkeeping: the file offset and
--- the pending-down table still advance, exactly as the existing "no log manager"
--- path does, so nothing is replayed as a backlog when logging resumes.
--- @return boolean
local function may_persist()
	if type(_may_persist) ~= "function" then
		Logger.error(LOG, "Persistence gate is unavailable — physical event discarded.")
		return false
	end
	local ok, allowed_or_err = xpcall(_may_persist, debug.traceback)
	if not ok then
		Logger.error(LOG, "Persistence gate raised — physical event discarded: %s.",
			tostring(allowed_or_err))
		return false
	end
	return allowed_or_err == true
end

--- Credits one ledger line: a bare key_code is a press, "U:" before it a release.
--- @param raw string The trimmed line, never empty.
--- @param app_name string The application the event belongs to.
--- @return boolean credited False for a name that is no key.
local function credit_line(raw, app_name)
	-- On release, compute hold duration vs the matching pending press timestamp
	-- and feed log_karabiner_release.
	local released = raw:match("^U:(.+)$")
	local kc_num = ke_name_to_num(released or raw)
	if not kc_num then
		Logger.warn(LOG, "Unknown KE key_code name '%s' — skipped.", released or raw)
		return false
	end
	local now_ms = hs.timer.absoluteTime() / 1000000
	if released then
		local down_at = _pending_down[kc_num]
		_pending_down[kc_num] = nil
		local hold_ms = down_at and math.floor(now_ms - down_at) or 0
		-- LogManager is nil while the keystats feature is off (F-MED-26):
		-- keep advancing the offset/pending_down bookkeeping, but there is no
		-- consumer for the event, so skip only the log call.
		if _log_manager and type(_log_manager.log_karabiner_release) == "function"
			and may_persist() then
			_log_manager.log_karabiner_release(kc_num, app_name, hold_ms)
		end
	else
		_pending_down[kc_num] = now_ms
		if _log_manager and may_persist() then
			_log_manager.log_karabiner_press(kc_num, app_name)
		end
	end
	return true
end

--- Reads the lines after _file_offset. The offset passes each line before the
--- line is credited: a sink that raises loses that line, and never makes the
--- next drain credit the ones before it a second time.
--- @param fh userdata The opened ledger.
--- @param file_size number Its size when it was opened.
--- @return boolean capped True when the drain stopped at MAX_DRAIN_LINES.
local function drain_lines(fh, file_size)
	local open_tail = false
	if file_size > _file_offset then
		fh:seek("set", file_size - 1)
		open_tail = fh:read(1) ~= "\n"
	end
	fh:seek("set", _file_offset)

	local app_name = (_state and type(_state.active_app_name) == "string")
		and _state.active_app_name or "Unknown"

	local drained = 0
	for line in fh:lines() do
		local line_start = _file_offset
		-- What was appended after the size was read may be half a line: its own
		-- append calls the next drain
		if line_start >= file_size then break end
		_file_offset = fh:seek("cur") or error("the ledger has no position")
		-- A line still being appended is left for the drain that sees its newline
		if open_tail and _file_offset >= file_size then
			_file_offset = line_start
			break
		end
		local raw = TextUtils.trim(line)
		if raw ~= "" and credit_line(raw, app_name) then
			drained = drained + 1
			_drained_total = _drained_total + 1
		end
		if drained >= MAX_DRAIN_LINES then break end
	end
	if drained > 0 then
		Logger.debug(LOG, "Drained %d physical kc event(s) (total since start: %d).",
			drained, _drained_total)
	end
	return drained >= MAX_DRAIN_LINES
end

--- Drains new lines from KC_LOG_PATH since _file_offset.
--- Each line is a Karabiner key_code name (e.g. "left_command").
---
--- F-MED-26 / F-MED-33: KcBridge.init() arms the path watcher at module
--- load time regardless of whether the keystats feature is enabled (KE writes
--- to the log unconditionally), but _log_manager is only injected once the
--- feature is turned on. The file offset MUST always advance — even while
--- _log_manager is nil and the logging branch is skipped — otherwise every line
--- KE appends while the feature is off piles up unread, and the very first
--- drain_log() after the feature is enabled replays the entire backlog in one
--- burst with fabricated (current-time) timestamps instead of the real press times.
--- @return boolean more True when the drain stopped at MAX_DRAIN_LINES and
--- unread lines may remain.
local function drain_log()
	local fh, open_error, open_code = io.open(KC_LOG_PATH, "r")
	if not fh then
		if open_code == NO_SUCH_FILE then
			Logger.trace(LOG, "KC log not yet created — nothing to drain.")
		else
			Logger.error(LOG, "KC log could not be opened — its lines wait for the next append: %s.", tostring(open_error))
		end
		return false
	end

	-- Seek to where we left off, or determine file has been rotated (size shrank).
	-- A failed EOF probe is not evidence of truncation: replaying from byte zero
	-- would assign old physical events the current timestamp and application.
	local seek_ok, file_size, seek_error = xpcall(function()
		return fh:seek("end")
	end, debug.traceback)
	if not seek_ok or type(file_size) ~= "number" then
		local close_ok, close_result, close_error = xpcall(function()
			return fh:close()
		end, debug.traceback)
		Logger.error(LOG, "KC log EOF probe failed — drain deferred at byte %d: %s.",
			_file_offset, tostring(seek_ok and seek_error or file_size))
		if not close_ok or close_result ~= true then
			Logger.error(LOG, "KC log close after EOF probe failure did not commit: %s.",
				tostring(close_ok and close_error or close_result))
		end
		return false
	end
	if file_size < _file_offset then
		-- File was truncated/rotated — restart from the beginning
		Logger.info(LOG, "KC log rotated or truncated (was %d bytes, now %d) — resetting offset.", _file_offset, file_size)
		_file_offset = 0
	end
	local passed, capped = xpcall(drain_lines, debug.traceback, fh, file_size)
	fh:close()
	if not passed then error(capped, 0) end

	-- This file is an append-only hand-off from an independent Karabiner shell
	-- process. Any reader-side rewrite has an unavoidable tail-read-to-truncate
	-- window in which a new physical key can be lost, even when the unread tail
	-- is preserved. Keep the ledger append-only: its cursor gives O(new lines)
	-- drains and exact accounting. Storage maintenance must be done by a writer
	-- coordinated rotation, never by this consumer.
	return capped
end





-- ====================================
-- ====================================
-- ======= 3/ Guard Enforcement =======
-- ====================================
-- ====================================

--- Guards every _state-dependent function against being called before
--- M.init(). Kc_bridge was the sole keystats sibling module missing this
--- canonical guard (F-LOW-14) — every _state-touching function had
--- independently hand-rolled its own ad hoc `if not _state then return end`
--- check instead of routing through one shared, consistently-logged helper.
--- @param func_name string The calling function name for the error message.
--- @return boolean False if _state is not initialized yet, true otherwise.
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state, func_name, "M.init()", "bridge not functional")
end





-- =============================
-- =============================
-- ======= 4/ Public API =======
-- =============================
-- =============================

--- Returns true when the given macOS virtual keycode is a KE remap output.
--- Diagnostic only: an output keycode is not proof that a keystroke was
--- remapped, so no credit is ever suppressed on this answer (HS-274).
--- @param kc_num number The macOS virtual keycode to test.
--- @return boolean
function M.is_ke_managed_output_kc(kc_num)
	return _managed_output_kcs[kc_num] == true
end

--- Rebuilds the output suppression set after the user changes their KE config.
--- Should be called by keyboard/engine/init.lua after M.apply_config().
--- @param tap_hold_config table Map of key_id → binding (keyboard/engine/runtime/key_binding.lua).
--- @param available_actions table List of action definitions from actions.json.
--- @return boolean refreshed True only after the replacement set is published.
function M.refresh_managed_set(tap_hold_config, available_actions)
	if type(tap_hold_config) ~= "table" or type(available_actions) ~= "table" then
		Logger.warn(LOG, "refresh_managed_set: invalid arguments — skipping rebuild.")
		return false
	end
	build_managed_output_set(tap_hold_config, available_actions)
	return true
end

--- Releases every output-keycode claim without stopping the physical ledger.
--- Personal Karabiner may emit the same virtual keycodes as an Ergopti action;
--- therefore an inert, disabled or failed Ergopti lease must leave this set empty.
function M.clear_managed_set()
	_managed_output_kcs = {}
	return true
end

-- Forward declaration: the continuation it schedules calls it again.
local drain_for_generation

--- Releases the exact path watcher while retaining refused cleanup debt.
--- @return boolean settled True only when no watcher handle remains owned.
local function stop_path_watcher()
	if not _watcher then return true end
	local watcher = _watcher
	local ok, stopped = xpcall(function()
		if type(watcher.stop) ~= "function" then error("path watcher has no stop method") end
		return watcher:stop()
	end, debug.traceback)
	-- hs.pathwatcher:stop() is a void API; non-throw is its exact commitment.
	if not ok then
		Logger.error(LOG, "Path watcher cleanup failed; exact handle retained: %s.",
			tostring(stopped))
		return false
	end
	if _watcher == watcher then _watcher = nil end
	return true
end

--- Releases the exact drain continuation while retaining refused cleanup debt.
--- @return boolean settled True only when no native timer remains owned.
local function stop_continuation_timer()
	if not _continuation_timer then return true end
	local handle = _continuation_timer
	local ok, settled = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if not ok or settled ~= true then
		Logger.error(LOG, "Drain continuation cleanup failed; exact handle retained: %s.",
			tostring(ok and settled or settled))
		return false
	end
	if _continuation_timer == handle then _continuation_timer = nil end
	return true
end

--- Releases the watcher and the drain continuation without hiding a sibling
--- cleanup failure.
--- @return boolean settled True only when both exact capabilities were released.
local function stop_watchers()
	local watcher_stopped = stop_path_watcher()
	local continuation_stopped = stop_continuation_timer()
	return watcher_stopped and continuation_stopped
end

--- Moves the ledger cursor to a proven EOF and releases the exact read handle.
--- A transient cold-start read refusal leaves active drain producers at offset
--- zero. This proof is therefore separate from watcher ownership and must be
--- retried before persistence can become eligible.
--- @return boolean committed True only after open, seek and close all commit.
--- @return number|string eof_or_error Proven EOF or failure detail.
local function resync_cursor_to_eof()
	_cursor_trusted = false
	local open_ok, handle_or_err, open_err = xpcall(function()
		return io.open(KC_LOG_PATH, "r")
	end, debug.traceback)
	if not open_ok or not handle_or_err then
		return false, "open failed: " .. tostring(open_ok and open_err or handle_or_err)
	end

	local handle = handle_or_err
	local seek_ok, eof_or_err, seek_err = xpcall(function()
		return handle:seek("end")
	end, debug.traceback)
	local close_ok, closed_or_err, close_err = xpcall(function()
		return handle:close()
	end, debug.traceback)
	if not seek_ok or type(eof_or_err) ~= "number" then
		return false, "seek failed: " .. tostring(eof_or_err or seek_err)
	end
	if not close_ok or closed_or_err ~= true then
		return false, "close failed: " .. tostring(closed_or_err or close_err)
	end

	_file_offset = eof_or_err
	_cursor_trusted = true
	return true, eof_or_err
end

--- Creates the hand-off log and its folder before anything opens them.
--- Karabiner appends through a plain `echo >>`, which creates the file but never
--- its folder, and this bridge drains the log from module load whether Metrics
--- is on or not, before LogManager creates <config_dir>/metrics/. The folder is
--- therefore the bridge's to create: without it a fresh configuration loses every
--- physical press and the cold-start EOF proof is refused.
--- @return boolean ready True when the folder and the file exist.
--- @return string|nil failure The step and cause of a refusal.
local function ensure_log_file()
	-- The bridge arms from keystats module construction: a raising port must
	-- become this refusal, named in the caller's warning, or the half-built
	-- keystats module would refuse its own reload.
	local called, folder_ready, folder_err = pcall(function()
		return require("core.fs.adapters.file_system").prepare_parent_for_create(KC_LOG_PATH)
	end)
	if not called then folder_ready, folder_err = false, folder_ready end
	if not folder_ready then
		return false, string.format("cannot create the folder of '%s': %s", KC_LOG_PATH, tostring(folder_err))
	end
	local handle, open_err = io.open(KC_LOG_PATH, "a")
	if not handle then return false, string.format("cannot create '%s': %s", KC_LOG_PATH, tostring(open_err)) end
	handle:close()
	return true
end

--- Drains for one armed generation and continues a capped drain.
--- A stale callback from a stopped or replaced generation is inert.
--- @param generation number Watcher generation that produced the callback.
--- @param source string Producer named in the error log.
drain_for_generation = function(generation, source)
	if not _watchers_active or generation ~= _watcher_generation then return end
	local ok, more = pcall(drain_log)
	if not ok then
		Logger.error(LOG, "drain_log() raised (%s): %s.", source, tostring(more))
		return
	end
	if more ~= true or _continuation_timer then return end
	-- A capped drain continues on the next main-loop turn (a zero delay, no
	-- tunable duration) rather than waiting for another append: release
	-- timestamps are taken at drain time, so a burst's remainder must not wait
	-- for the next key press.
	local handle, committed = TimerScheduler.after(0, function()
		_continuation_timer = nil
		drain_for_generation(generation, "continuation")
	end)
	if committed ~= true then
		Logger.error(LOG, "Drain continuation refused; the remainder waits for the next append.")
		return
	end
	-- after() may already have fired synchronously in a test double.
	if handle.fired ~= true then _continuation_timer = handle end
end

--- Arms the path watcher. Idempotent: skips creation when the bridge is
--- already active so stop/start cycles can call this repeatedly.
--- Must only be called after _state is set.
--- @return boolean armed True only when the watcher started.
local function _arm_watchers()
	if not require_state("_arm_watchers") then return false end
	if _watchers_active then return true end
	if not stop_watchers() then
		Logger.error(LOG, "Watcher start refused: prior cleanup remains pending.")
		return false
	end
	_watcher_generation = _watcher_generation + 1
	local generation = _watcher_generation

	-- Touch: hs.pathwatcher binds to an inode; the file must exist before
	-- watcher:start() or creation events may be missed on some macOS versions.
	local log_ready, log_failure = ensure_log_file()
	if not log_ready then
		Logger.warn(LOG, "Karabiner hand-off log unavailable — bridge may not receive KE events: %s.", log_failure)
	end

	local watcher_ok, watcher_candidate = xpcall(function()
		return hs.pathwatcher.new(KC_LOG_PATH, function()
			drain_for_generation(generation, "watcher")
		end)
	end, debug.traceback)
	if not watcher_ok or watcher_candidate == nil or watcher_candidate == false then
		Logger.error(LOG, "Path watcher construction failed: %s.", tostring(watcher_candidate))
		return false
	end
	_watcher = watcher_candidate
	local watcher_start_ok, watcher_started = xpcall(function()
		if type(watcher_candidate.start) ~= "function" then error("path watcher has no start method") end
		return watcher_candidate:start()
	end, debug.traceback)
	if not watcher_start_ok or (watcher_started ~= true and watcher_started ~= watcher_candidate) then
		_watcher_generation = _watcher_generation + 1
		stop_path_watcher()
		Logger.error(LOG, "Path watcher start failed: %s.",
			tostring(watcher_start_ok and watcher_started or watcher_started))
		return false
	end

	_watchers_active = true
	Logger.trace(LOG, "Path watcher armed.")
	return true
end

--- Initializes the bridge: wires dependencies, builds the suppression set, and
--- starts watching KC_LOG_PATH for new physical key events.
--- @param core_state table The shared keystats CoreState table.
--- @param log_manager table The LogManager module reference.
--- @param tap_hold_config table Map of key_id → binding (keyboard/engine/runtime/key_binding.lua).
--- @param available_actions table List of action definitions from actions.json.
--- @param may_persist_fn function Canonical root enable/pause/privacy predicate.
function M.init(core_state, log_manager, tap_hold_config, available_actions, may_persist_fn)
	Logger.start(LOG, "Initializing KE physical-kc bridge…")

	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): core_state must be a table — bridge non-functional.")
		return false
	end
	if type(may_persist_fn) ~= "function" then
		Logger.error(LOG, "M.init(): may_persist_fn must be a function — bridge non-functional.")
		return false
	end
	if _state then
		local same_dependencies = _state == core_state
			and _log_manager == log_manager
			and _init_tap_hold_config == tap_hold_config
			and _init_available_actions == available_actions
			and _may_persist == may_persist_fn
		if same_dependencies and _watchers_active then
			Logger.warn(LOG, "M.init() called more than once with the same dependencies — reusing the committed bridge.")
			return true
		end
		Logger.error(LOG, "M.init() called again with different dependencies or an uncommitted lifecycle.")
		return false
	end

	_state        = core_state
	_log_manager  = log_manager
	_init_tap_hold_config = tap_hold_config
	_init_available_actions = available_actions
	_may_persist = may_persist_fn

	if type(tap_hold_config) == "table" and type(available_actions) == "table" then
		build_managed_output_set(tap_hold_config, available_actions)
	else
		Logger.debug(LOG, "Tap/hold configuration is deferred; suppression set starts empty.")
	end

	-- The EOF proof below opens the log for reading: create it first, or a fresh
	-- configuration refuses the proof at every cold start.
	local log_ready, log_failure = ensure_log_file()
	if not log_ready then
		Logger.warn(LOG, "Karabiner hand-off log unavailable at cold start: %s.", log_failure)
	end

	-- Set _file_offset to current end so we ignore stale lines from a prior session
	-- (those have already been counted in the persisted kc dict on disk).
	local cursor_ready, eof_or_err = resync_cursor_to_eof()
	if cursor_ready then
		Logger.debug(LOG, "KC log opened (%d bytes) — draining only future writes.", eof_or_err)
	else
		Logger.warn(LOG,
			"KC log EOF is untrusted at cold start — persistence stays denied until retry: %s.",
			tostring(eof_or_err))
	end

	if not _arm_watchers() then
		Logger.error(LOG, "M.init(): watcher transaction failed — bridge non-functional.")
		return false
	end

	Logger.success(LOG, "KE physical-kc bridge initialized (watching '%s').", KC_LOG_PATH)
	return true
end

--- Re-arms the path watcher after a stop/start cycle.
--- Idempotent: _arm_watchers() skips creation when handles already exist, so
--- calling start() while already running is a safe no-op. Calling it before
--- M.init() is also a no-op (no _state yet). Called unconditionally from
--- keystats M.start() so the bridge survives toggle OFF/ON.
function M.start()
	if not require_state("start") then return false end
	if not _watchers_active or not _cursor_trusted then
		local previous_offset = _file_offset
		local resynced, eof_or_err = resync_cursor_to_eof()
		if not resynced then
			Logger.error(LOG, "KE bridge start refused: cannot prove EOF resync: %s.",
				tostring(eof_or_err))
			return false
		end
		if eof_or_err > previous_offset then
			Logger.info(LOG, "Skipping %d byte(s) written outside a trusted session.",
				eof_or_err - previous_offset)
		end
	end
	if _watchers_active then return true end
	if not stop_watchers() then
		Logger.error(LOG, "KE bridge start refused: prior producer cleanup remains pending.")
		return false
	end

	if not _arm_watchers() then return false end
	Logger.done(LOG, "KE bridge watchers ensured.")
	return true
end

--- Injects the LogManager reference after deferred initialization.
--- Called by keystats/init.lua when M.start() enables the feature.
--- @param lm table The LogManager module reference.
function M.set_log_manager(lm)
	_log_manager = lm
	Logger.debug(LOG, "LogManager injected into KcBridge.")
end

--- Diagnostic: returns the cumulative number of physical kc events drained,
--- the number of suppressed output kcs, and the current log byte offset.
--- Useful from the HS console to verify the bridge is wired correctly:
---   require("metrics.adapters.kc_bridge").get_stats()
--- @return table { drained_total = number, suppressed = number, offset = number }
function M.get_stats()
	local n = TableUtil.count(_managed_output_kcs)
	return {
		drained_total = _drained_total,
		suppressed    = n,
		offset        = _file_offset,
		log_path      = KC_LOG_PATH,
	}
end

--- Stops the path watcher. Called from keystats M.stop().
function M.stop()
	_watchers_active = false
	_watcher_generation = _watcher_generation + 1
	local stopped = stop_watchers()
	-- Clear any keys held at stop time. Without this, a key pressed before stop()
	-- and released after start() computes (now - old_down_at) as an aberrant hold_ms.
	_pending_down = {}
	if not stopped then
		Logger.error(LOG, "KE physical-kc bridge stop incomplete: cleanup remains pending.")
		return false
	end
	Logger.done(LOG, "KE physical-kc bridge stopped.")
	return true
end

return M
