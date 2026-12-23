--- gestures/engine/init.lua

--- ==============================================================================
--- MODULE: Multitouch Gestures Core
--- DESCRIPTION:
--- Utilizes the undocumented macOS touchdevice API to capture raw trackpad
--- inputs. Coordinates the mathematical engine with the action registry to map
--- multi-finger taps and swipes to system actions.
---
--- FEATURES & RATIONALE:
--- 1. Undocumented API: Subscribes to the raw OS touch frame callback loop.
--- 2. Module Delegation: Offloads math calculations and conflict resolution.
--- ==============================================================================

local M = {}
local BindingPublication = require("settings.engine.publication.binding_publication")

local hs            = hs
local notifications = require("core.ui.engine.notifications")
local Logger        = require("core.logger.engine.logger")
local EventTapGate  = require("keyboard.adapters.event_tap_gate")
local Manifest      = require("menu.engine.manifest_reader")
local Timings       = require("core.timing.engine.timings")
local TimerScheduler = require("core.events.timer_scheduler")
local GestureFrameEvidence = require("gestures.engine.frame_evidence")
local LOG           = "gestures"
local GESTURE_ACTION_PARENT = "gestures"

local function load_touchdevice_module()
	local candidates = {
		"hs._asm.undocumented.touchdevice",
		"vendor.hs_asm.undocumented.touchdevice",
	}
	for _, module_name in ipairs(candidates) do
		local ok, module_ref = pcall(require, module_name)
		if ok and module_ref then
			Logger.info(LOG, "Touchdevice module loaded from '%s'.", module_name)
			return module_ref
		end
	end
	return nil
end

local touchdevice = load_touchdevice_module()

local Engine    = require("gestures.engine.engine")
local Actions   = require("gestures.engine.actions")
local Conflicts = require("gestures.engine.conflicts")
local Sensitivity = require("gestures.engine.sensitivity")
local TableUtil = require("core.text.engine.table_util")
local ConfigKeys = require("settings.engine.keys")





-- =======================================
-- =======================================
-- ======= 1/ Constants & Defaults =======
-- =======================================
-- =======================================

M.SINGLE_SLOTS = {
	"tap_2", "tap_3", "tap_4", "tap_5",
	"swipe_2_left", "swipe_2_right", "swipe_2_up", "swipe_2_down",
	"swipe_2_left_up", "swipe_2_right_up", "swipe_2_left_down", "swipe_2_right_down",
	"swipe_3_left", "swipe_3_right", "swipe_3_up", "swipe_3_down",
	"swipe_3_left_up", "swipe_3_right_up", "swipe_3_left_down", "swipe_3_right_down",
	"swipe_4_left", "swipe_4_right", "swipe_4_up", "swipe_4_down",
	"swipe_4_left_up", "swipe_4_right_up", "swipe_4_left_down", "swipe_4_right_down",
	"swipe_5_left", "swipe_5_right", "swipe_5_up", "swipe_5_down",
	"swipe_5_left_up", "swipe_5_right_up", "swipe_5_left_down", "swipe_5_right_down",
}

M.AXIS_SLOTS = {
	"swipe_3_horiz",
	"swipe_4_horiz",
	"swipe_5_horiz",
}

--- Publishes the complete parameter-binding gesture domain from this owner's
--- shipped slot lists. A malformed native inventory is a broken publication,
--- never evidence that every stored gesture has been retired.
--- @return table catalogue Native prefix and complete slot-id set.
function M.gesture_slot_catalogue()
	assert(type(M.SINGLE_SLOTS) == "table" and type(M.AXIS_SLOTS) == "table",
		"gestures: invalid published slot catalogue")
	local slots = {}
	for _, list in ipairs({ M.SINGLE_SLOTS, M.AXIS_SLOTS }) do
		assert(type(list) == "table" and #list > 0, "gestures: invalid published slot catalogue")
		local count = 0
		for index, slot in pairs(list) do
			assert(type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #list
				and type(slot) == "string" and slot ~= "" and not slot:find("__", 1, true)
				and not slots[slot], "gestures: invalid published slot catalogue")
			count = count + 1
			slots[slot] = true
		end
		assert(count == #list, "gestures: invalid published slot catalogue")
	end
	return { prefix = "", slots = slots }
end

-- Preserve the constructor's genuine source identities and ordered scalar image.
-- Public runtime tables cannot certify retirement after replacement or mutation.
local gesture_slot_getter = M.gesture_slot_catalogue
local gesture_slot_sources = { M.SINGLE_SLOTS, M.AXIS_SLOTS }
local gesture_slot_ids = { {}, {} }
for list_index, source in ipairs(gesture_slot_sources) do
	for index, slot in ipairs(source) do gesture_slot_ids[list_index][index] = slot end
end

--- Returns the complete native gesture domain only while its issuer and source live.
--- Malformed current inventories remain errors; well-formed changed sources withdraw
--- judgment. No public replacement getter is invoked and no IO is performed.
--- @return table|nil catalogue Detached current gesture identities.
function M.published_binding_catalogue()
	if not BindingPublication.owner_is_current("gesture", "gestures.engine", M)
		or not rawequal(rawget(M, "gesture_slot_catalogue"), gesture_slot_getter) then return nil end
	local single, axis = rawget(M, "SINGLE_SLOTS"), rawget(M, "AXIS_SLOTS")
	assert(type(single) == "table" and type(axis) == "table"
		and getmetatable(single) == nil and getmetatable(axis) == nil,
		"gestures: invalid published slot catalogue")
	local current = gesture_slot_getter()
	for list_index, source in ipairs({ single, axis }) do
		if not rawequal(source, gesture_slot_sources[list_index])
			or #source ~= #gesture_slot_ids[list_index] then return nil end
		for index, slot in ipairs(gesture_slot_ids[list_index]) do
			if rawget(source, index) ~= slot then return nil end
		end
	end
	return current
end

-- Neutral bindings come from the shared manifest; recommendations are applied
-- only by an explicit scoped restore.
M.DEFAULT_GESTURES = {}
M.RECOMMENDED_GESTURES = {}
for _, slots in ipairs({ M.SINGLE_SLOTS, M.AXIS_SLOTS }) do
	for _, slot in ipairs(slots) do
		M.DEFAULT_GESTURES[slot] = Manifest.default_for("gestures." .. slot)
		M.RECOMMENDED_GESTURES[slot] = Manifest.recommended_for("gestures." .. slot)
	end
end

M.DEFAULT_MODES = {
}

M.DEFAULT_STATE = {
	gestures = Manifest.default_for(ConfigKeys.KEY.GESTURES_ENABLED),
	modes = {},
	sensitivities = {},
}

-- Every swipe slot's mode and step come from the shared manifest, as on Linux
-- and Windows; the axis slots (swipe_N_horiz) are declared there too. A local
-- table had drifted: it made the vertical three-finger swipes incremental
-- (the manifest ships x1), matched the diagonals through their prefix and gave
-- the axis slots a 3.5 mm step of their own.
for k in pairs(M.DEFAULT_GESTURES) do
	if k:match("^swipe_") then
		M.DEFAULT_STATE.modes[k] = Manifest.default_for("gestures.modes." .. k)
		M.DEFAULT_STATE.sensitivities[k] = Manifest.default_for("gestures.sensitivities." .. k)
	end
end






-- ====================================
-- ====================================
-- ======= 2/ Core Architecture =======
-- ====================================
-- ====================================

-- `enabled` starts OFF: the native runtime is acquired only by enable_all() or
-- start(), so a loaded module never claims ON before the saved preference applies.
local CoreState = {
	enabled        = false,
	suspended      = false,  -- set by pause/resume (separate from the user feature flag)
	ga             = {},
	modes          = {},
	sensitivities  = {},
	-- Flat binding__action → parameter map. Keeping this separate from action
	-- assignments prevents a URL selected for one gesture leaking into another.
	action_params  = {},
	-- Whether macOS itself uses a slot's gesture right now: the engine fires no
	-- action of a slot it holds, so there is never a double action.
	system_held    = Conflicts.slot_held_by_system,
}

-- Initialize active actions with defaults
for k, v in pairs(M.DEFAULT_GESTURES) do CoreState.ga[k] = v end
for k, v in pairs(M.DEFAULT_STATE.modes) do CoreState.modes[k] = v end
for k, v in pairs(M.DEFAULT_STATE.sensitivities) do CoreState.sensitivities[k] = v end

-- Initialize action dependencies without acquiring input devices.
Actions.init(CoreState)
-- Acquiring an event tap belongs to explicit startup, after permission and opt-in.
local initial_engine_committed = false

-- Prevent garbage collection by storing both device objects and watchers globally.
_G.ERGOPTI_TOUCH_DEVICES = _G.ERGOPTI_TOUCH_DEVICES or {}
_G.ERGOPTI_TOUCH_WATCHERS = _G.ERGOPTI_TOUCH_WATCHERS or {}
_G.ERGOPTI_TOUCH_WATCHER_TOKENS = _G.ERGOPTI_TOUCH_WATCHER_TOKENS or {}
local touch_devices  = _G.ERGOPTI_TOUCH_DEVICES
local touch_watchers = _G.ERGOPTI_TOUCH_WATCHERS
local touch_watcher_tokens = _G.ERGOPTI_TOUCH_WATCHER_TOKENS

-- Global discovery timer and event loop primer
local discovery_timer = nil
local discovery_generation = 0
local discovery_cleanup_debt = {}

-- Wake-from-sleep watcher. On some hardware (notably external Magic Trackpads
-- and after long sleeps), macOS tears down the multitouch subscription during
-- system sleep — frames never resume on wake even though our Lua-side watcher
-- still thinks it is attached. We re-create the device on systemDidWake /
-- screensDidUnlock to recover, mirroring the pattern BetterTouchTool uses.
_G.ERGOPTI_SLEEP_WATCHER = _G.ERGOPTI_SLEEP_WATCHER or nil
local sleep_watcher = _G.ERGOPTI_SLEEP_WATCHER
local sleep_watcher_committed = false

-- Vital: Permanent eventtap to keep the macOS gesture subsystem "awake".
-- Also serves as a wakeup signal: if a gesture-class event reaches the primer
-- but the touchdevice subscription has not yet delivered a frame, we know the
-- subscription is stale and trigger an emergency recycle in time to capture the
-- user's CURRENT gesture rather than waiting for the next discovery tick.
_G.ERGOPTI_GESTURE_PRIMER = _G.ERGOPTI_GESTURE_PRIMER or nil
local gesture_primer = _G.ERGOPTI_GESTURE_PRIMER
local gesture_primer_committed = false
local engine_needs_init = not initial_engine_committed
local gesture_lifecycle_epoch = 0
local gesture_start_attempt = nil
-- One existing replay intent covers interrupted startup and wake recovery deferred by PAUSE.
local gesture_resume_start_required = false
local teardown_gesture_runtime
local release_native_runtime

-- True only between a committed start() and the next native release. The runtime
-- follows the feature switch: enable_all() acquires it, disable_all() releases it.
local runtime_live = false

--- Returns whether any native gesture owner is live or retained as cleanup debt.
--- @return boolean owned
local function native_runtime_owned()
	return runtime_live == true
		or gesture_primer ~= nil
		or sleep_watcher ~= nil
		or discovery_timer ~= nil
		or next(discovery_cleanup_debt) ~= nil
		or next(touch_watchers) ~= nil
end

-- Debounce for primer-triggered emergency recycles
local last_emergency_recycle = 0

-- Track if we've actually received any data yet (reset on start)
_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = false

--- Force-loads all dependencies used by the actions module to prevent
--- lazy-loading delays during the first gesture.
local function prewarm_dependencies()
	Logger.debug(LOG, "Pre-warming gesture dependencies…")
	local modules = {
		"hs.window", "hs.spaces", "hs.eventtap", "hs.mouse", 
		"hs.asapplescript", "hs.layout", "hs.timer", "hs.canvas"
	}
	for _, mod in ipairs(modules) do pcall(require, mod) end
	-- Actions/Engine are already initialised at module load (see top of file); the
	-- pre-warm only force-loads the hs.* extensions above. Re-initialising here was
	-- a no-op that logged a spurious "M.init() called more than once" every boot.
end

--- Aggressive kickstart of the system HID subsystem.
--- Flooding the event loop with minor interactions can force macOS to
--- wake up dormant HID dispatch queues.
local function kickstart_hid()
	pcall(function()
		-- Minor mouse move (using 1px to ensure OS doesn't round to 0)
		local pos = hs.mouse.absolutePosition()
		hs.mouse.absolutePosition({x = pos.x + 1, y = pos.y + 1})
		hs.mouse.absolutePosition(pos)
		
		-- Synthetic scroll wheel events (HID-level wakeup)
		hs.eventtap.event.newScrollWheelEvent({0, 0}, {}, "pixel"):post()
		
		-- Poll focused window (IOKit activity)
		hs.window.focusedWindow()
	end)
end





-- ==================================
-- ==================================
-- ======= 3/ Device Watchers =======
-- ==================================
-- ==================================

-- Frame counters per device (for diagnostic heartbeat logging).
-- Reset whenever a device gets a fresh watcher via create_watcher.
local frame_counters = {}

-- Devices whose current touch session already logged its heartbeat. A session
-- runs from the first frame with a finger down to the first frame with none:
-- frames arrive about a hundred times a second while touching, so one line per
-- session is the most the log can usefully carry.
local touch_session_logged = {}

-- Watcher count the health check last reported, nil before its first report. A
-- stable 30 s tick is not news; only a changed count is logged.
local health_reported_watchers = nil

--- Counts currently-registered watchers (diagnostic helper).
--- @return number Watcher count.
local function count_watchers()
	return TableUtil.count(touch_watchers)
end

--- Safely invokes a method on the touchdevice object and stringifies the result.
--- Used by create_watcher to capture the device introspection methods even when
--- they are missing from older versions of the undocumented library.
--- @param dev table The touchdevice device object.
--- @param method_name string Name of the method to invoke.
--- @return string Stringified result, "no_method", or "err:<msg>".
local function safe_dev_call(dev, method_name)
	local m = dev[method_name]
	if type(m) ~= "function" then return "no_method" end
	local ok, val = pcall(m, dev)
	if not ok then return "err:" .. tostring(val) end
	return tostring(val)
end

--- Enumerates trackpad devices via the touchdevice library.
--- The actual API is `touchdevice.devices()` — `allDevices()` does not exist.
--- @return table List of device IDs (empty table on failure).
local function enumerate_devices()
	if not touchdevice then return {} end
	local ok, devices = pcall(touchdevice.devices)
	if not ok or type(devices) ~= "table" then
		Logger.error(LOG, "enumerate_devices: touchdevice.devices() failed (ok=%s, type=%s)", tostring(ok), type(devices))
		return {}
	end
	return devices
end

--- Reads one method from a native Lua table/userdata without letting a hostile
--- `__index` metamethod escape the lifecycle boundary.
--- @param object table|userdata Native capability.
--- @param method_name string Method key.
--- @return function|nil method
local function native_method(object, method_name)
	local object_type = type(object)
	if object_type ~= "table" and object_type ~= "userdata" then return nil end
	local readable, method = pcall(function() return object[method_name] end)
	if not readable or type(method) ~= "function" then return nil end
	return method
end

--- Reads the native running state without confusing an exception with false.
--- @param watcher table|userdata Native touchdevice watcher candidate.
--- @return boolean observed Whether running state was readable.
--- @return boolean|nil running Exact running state when observed.
local function watcher_running(watcher)
	local running_method = native_method(watcher, "running")
	if not running_method then return false, nil end
	local observed, running = pcall(running_method, watcher)
	if not observed or type(running) ~= "boolean" then return false, nil end
	return true, running
end

--- Fences and releases one exact watcher only after native state proves stopped.
--- @param deviceID number|string Touchdevice identifier.
--- @param watcher table|userdata Exact owned watcher.
--- @return boolean settled True only when the native watcher is no longer running.
local function stop_owned_watcher(deviceID, watcher)
	local token = touch_watcher_tokens[deviceID]
	if token then token.committed = false end

	local stopped, stop_result = false, "missing stop method"
	local stop_method = native_method(watcher, "stop")
	if stop_method then
		stopped, stop_result = xpcall(function() return stop_method(watcher) end,
			debug.traceback)
	end
	local observed, running = watcher_running(watcher)
	if observed and running == false then
		if touch_watchers[deviceID] == watcher then
			touch_watchers[deviceID] = nil
			touch_devices[deviceID] = nil
			frame_counters[deviceID] = nil
			if touch_watcher_tokens[deviceID] == token then
				touch_watcher_tokens[deviceID] = nil
			end
		end
		if not stopped or stop_result == false then
			Logger.warn(LOG,
				"Watcher device=%s reported a stop error after native state settled: %s.",
				tostring(deviceID), tostring(stop_result))
		end
		return true
	end

	Logger.error(LOG,
		"Watcher device=%s stop remains unsettled; exact owner retained (call_ok=%s, result=%s, state_observed=%s, running=%s).",
		tostring(deviceID), tostring(stopped), tostring(stop_result),
		tostring(observed), tostring(running))
	return false
end

--- Safely creates and commits a touch frame watcher for a specific device ID.
--- @param deviceID number|string Touchdevice identifier.
--- @return boolean committed True only when the exact watcher is running.
local function create_watcher(deviceID)
	Logger.info(LOG, "create_watcher: ENTRY deviceID=%s", tostring(deviceID))
	if not touchdevice then
		Logger.warn(LOG, "create_watcher: touchdevice unavailable, aborting")
		return false
	end

	local existing = touch_watchers[deviceID]
	if existing then
		local observed, running = watcher_running(existing)
		local token = touch_watcher_tokens[deviceID]
		Logger.info(LOG,
			"create_watcher: existing watcher present (running=%s, observed=%s, committed=%s)",
			tostring(running), tostring(observed), tostring(token and token.committed == true))
		if observed and running == true and token and token.committed == true then
			Logger.info(LOG, "create_watcher: existing watcher already running — keeping it")
			return true
		end
		if stop_owned_watcher(deviceID, existing) ~= true then return false end
	end

	local ok_dev, dev = pcall(touchdevice.forDeviceID, deviceID)
	if not ok_dev or not dev then
		Logger.error(LOG, "create_watcher: touchdevice.forDeviceID FAILED (ok=%s, dev=%s)", tostring(ok_dev), tostring(dev))
		return false
	end

	-- Dump device introspection: helps diagnose why frames do not flow
	Logger.info(LOG, "create_watcher: device introspection — id=%s, builtin=%s, alive=%s, running=%s, MTHID=%s, driverReady=%s, productName=%s",
		safe_dev_call(dev, "deviceID"),
		safe_dev_call(dev, "builtin"),
		safe_dev_call(dev, "alive"),
		safe_dev_call(dev, "running"),
		safe_dev_call(dev, "MTHIDDevice"),
		safe_dev_call(dev, "driverReady"),
		safe_dev_call(dev, "productName"))

	local candidate
	local token = { committed = false }
	local callback_ok, callback_result = xpcall(function()
		candidate = dev:frameCallback(function(_, touches, frame_stamp, _)
			if touch_watchers[deviceID] ~= candidate
				or touch_watcher_tokens[deviceID] ~= token
				or token.committed ~= true
				or not CoreState.enabled
				or CoreState.suspended then
				return
			end

			frame_counters[deviceID] = (frame_counters[deviceID] or 0) + 1
			local fc = frame_counters[deviceID]
			if not _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME
				and type(touches) == "table" and #touches > 0 then
				_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
				local first = touches[1] or {}
				local pos = (first.absoluteVector or {}).position or {}
				Logger.success(LOG, "FIRST RAW TOUCH FRAME received! device=%s, frame#=%d, touches=%d, first_pos=(%.1f,%.1f).",
					tostring(deviceID), fc, #touches,
					tonumber(pos.x) or -1, tonumber(pos.y) or -1)
			end
			local finger_count = type(touches) == "table" and #touches or 0
			if finger_count == 0 then
				touch_session_logged[deviceID] = nil
			elseif not touch_session_logged[deviceID] then
				touch_session_logged[deviceID] = true
				Logger.debug(LOG, "Touch session started on device=%s (frame %d, touches=%d).",
					tostring(deviceID), fc, finger_count)
			end
			-- The engine times frames on this capture stamp: frames queued behind a
			-- busy main thread arrive in one burst. A device that reports none is a
			-- broken contract; its frames are then timed at delivery, said once.
			if type(frame_stamp) ~= "number" or frame_stamp ~= frame_stamp then
				if not token.stamp_reported then
					token.stamp_reported = true
					Logger.error(LOG, "Touch frame from device=%s has no capture timestamp (%s); gesture timing uses delivery time.",
						tostring(deviceID), tostring(frame_stamp))
				end
				frame_stamp = nil
			end
			-- The field run proves the stamp from these counts (ledger L46).
			GestureFrameEvidence.note(frame_stamp)
			if not Logger.pcall(LOG, Engine.process_frame, touches, frame_stamp) then
				-- A failed frame may leave the native scroll blocker engaged
				pcall(Engine.emergency_reset)
			end
		end)
		return candidate
	end, debug.traceback)
	if not callback_ok or callback_result == nil then
		Logger.error(LOG, "create_watcher: frameCallback failed for device=%s: %s",
			tostring(deviceID), tostring(callback_result))
		return false
	end
	local start_method = native_method(candidate, "start")
	if not start_method or not native_method(candidate, "stop")
		or not native_method(candidate, "running") then
		Logger.error(LOG, "create_watcher: watcher contract incomplete for device=%s (w=%s)",
			tostring(deviceID), tostring(candidate))
		return false
	end

	-- Publish uncommitted ownership before start because native activation can
	-- succeed and then raise, which still requires exact rollback capability
	touch_devices[deviceID] = dev
	touch_watchers[deviceID] = candidate
	touch_watcher_tokens[deviceID] = token
	frame_counters[deviceID] = 0

	local start_ok, start_result = xpcall(function() return start_method(candidate) end,
		debug.traceback)
	local running_observed, running = watcher_running(candidate)
	local alive_ok, alive = pcall(function() return candidate:alive() end)
	if start_ok and start_result ~= false and running_observed and running == true then
		token.committed = true
		Logger.info(LOG,
			"create_watcher: ATTACHED device=%s, running=true, alive=%s",
			tostring(deviceID), alive_ok and tostring(alive) or "err")
		return true
	end

	Logger.error(LOG,
		"create_watcher: start failed for device=%s (call_ok=%s, result=%s, state_observed=%s, running=%s).",
		tostring(deviceID), tostring(start_ok), tostring(start_result),
		tostring(running_observed), tostring(running))
	if stop_owned_watcher(deviceID, candidate) ~= true then
		Logger.error(LOG, "create_watcher: partial acquisition cleanup retained for device=%s.",
			tostring(deviceID))
	end
	return false
end

--- Stops all watchers and optionally re-attaches new ones.
--- @param reattach boolean When true re-attaches after stopping.
--- @return boolean settled True when every stop and requested attach committed.
local function recycle_watchers(reattach)
	if reattach == nil then reattach = true end
	local before = count_watchers()
	Logger.info(LOG, "recycle_watchers: BEGIN (watchers_before=%d, first_frame=%s, reattach=%s)",
		before, tostring(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME), tostring(reattach))
	local stopped = 0
	local settled = true
	local owned = {}
	for id, watcher in pairs(touch_watchers) do
		owned[#owned + 1] = { id = id, watcher = watcher }
	end
	for _, entry in ipairs(owned) do
		if stop_owned_watcher(entry.id, entry.watcher) == true then
			stopped = stopped + 1
		else
			settled = false
		end
	end

	if reattach then
		local devices = enumerate_devices()
		if #devices == 0 then
			Logger.error(LOG, "  recycle_watchers: no devices found — gestures will not work")
		else
			Logger.info(LOG, "  recycle_watchers: found %d device(s) to attach", #devices)
			for i, id in ipairs(devices) do
				Logger.debug(LOG, "    device #%d: id=%s", i, tostring(id))
				if touch_watchers[id] then
					Logger.error(LOG,
						"  recycle_watchers: device=%s still owns cleanup debt; successor refused.",
						tostring(id))
					settled = false
				elseif create_watcher(id) ~= true then
					settled = false
				end
			end
		end
	end
	Logger.info(LOG, "recycle_watchers: END (watchers_after=%d, stopped=%d, settled=%s)",
		count_watchers(), stopped, tostring(settled))
	return settled
end

--- Ensures all connected touch devices have active watchers.
local function ensure_watchers()
	if not touchdevice then return end
	for _, id in ipairs(enumerate_devices()) do
		local exists = touch_watchers[id]
		local running = false
		if exists then
			local ok_r, r = pcall(function() return exists:running() end)
			running = ok_r and r
		end
		if not exists or not running then
			Logger.info(LOG, "ensure_watchers: (re)creating watcher for device=%s (existed=%s, running=%s)",
				tostring(id), tostring(exists ~= nil), tostring(running))
			if create_watcher(id) ~= true then
				Logger.error(LOG, "ensure_watchers: watcher acquisition failed for device=%s.",
					tostring(id))
			end
		end
	end
end





-- =============================
-- =============================
-- ======= 4/ Public API =======
-- =============================
-- =============================

M.AX_NAMES           = Actions.AX_NAMES
M.SG_NAMES           = Actions.SG_NAMES
M.get_sg_names       = Actions.get_sg_names
M.get_action_label   = Actions.get_label
M.get_action_parameter_spec = Actions.get_action_parameter_spec
M.program_binding_supported = Actions.program_binding_supported
M.is_assignable     = Actions.is_assignable
M.validate_action_parameter = Actions.validate_action_parameter
M.parameter_prompt   = Actions.parameter_prompt
M.parameter_error    = Actions.parameter_error
M.get_action_parameter = Actions.get_action_parameter
M.set_action_parameter = Actions.set_action_parameter
M.send_vocabulary    = Actions.send_vocabulary
M.llm_prompt_choices = Actions.llm_prompt_choices
M.llm_prompt_default_count = Actions.llm_prompt_default_count
M.llm_vision_choices = Actions.llm_vision_choices
M.llm_language_choices = Actions.llm_language_choices
M.get_all_action_parameters = Actions.get_all_action_parameters
M.configure_program_admission = Actions.configure_program_admission
M.program_admission_available = Actions.program_admission_available
M.split_action_parameter_key = Actions.split_action_parameter_key
M.replace_action_parameters = Actions.replace_action_parameters
M.begin_click_binding_change = Actions.begin_click_binding_change
M.finish_click_binding_change = Actions.finish_click_binding_change
M.forceCleanup       = Actions.force_cleanup
M.toggleRightClick   = Actions.toggle_right_click
M.triggerLookup      = Actions.trigger_lookup
M.isRightClickHeld   = Actions.is_right_click_held
M.on_action_changed  = Conflicts.on_action_changed

function M.apply_all_overrides()    return Conflicts.apply_all_overrides(CoreState.ga, function() return CoreState.enabled end) end
function M.restore_all_overrides()  return Conflicts.restore_all_overrides()    end
function M.refresh_system_gestures(callback) return Conflicts.refresh(callback) end
function M.system_gesture_conflicts() return Conflicts.active_conflicts(CoreState.enabled and CoreState.ga or {}) end
function M.open_system_gestures() return Conflicts.open_settings() end
function M.system_pinch_enabled() return Conflicts.native_pinch_enabled() end
function M.system_slot_state(slot) return Conflicts.slot_system_state(slot) end
function M.set_system_gestures_listener(listener) return Conflicts.set_state_listener(listener) end
function M.get_action(slot)         return CoreState.ga[slot]                   end

--- Stores one gesture action through an exact project-level setter contract.
--- @param slot string Gesture slot identifier.
--- @param action string Action identifier.
--- @return boolean committed
function M.set_action(slot, action, defer_click_cleanup)
	if type(slot) ~= "string" or type(action) ~= "string" then
		Logger.error(LOG, "set_action(): slot and action must be strings.")
		return false
	end
	-- Refused like Windows refuses it: an id the catalogue does not offer here
	-- (renamed, another OS's, or a typo in config.toml) used to be stored and
	-- then dispatched as a silent no-op, indistinguishable from a gesture that
	-- was never recognised.
	if not Actions.is_assignable(action) then
		Logger.warn(LOG, "set_action(): refusing unknown action '%s' for slot '%s'.", action, slot)
		return false
	end
	local previous = CoreState.ga[slot]
	local change
	if previous ~= action and not defer_click_cleanup then
		change = Actions.begin_click_binding_change(slot, previous)
		if not change then return false end
	end
	CoreState.ga[slot] = action
	if change and Actions.finish_click_binding_change(change, true) ~= true then
		Logger.error(LOG, "Gesture click cleanup remains pending for '%s'.", slot)
	end
	Logger.debug(LOG, "Gesture action '%s' → '%s'.", slot, action)
	return true
end
function M.get_mode(slot)           return CoreState.modes[slot] or "x1"        end

--- Stores one supported gesture firing mode.
--- @param slot string Gesture slot identifier.
--- @param mode string Either "x1" or "incremental".
--- @return boolean committed
function M.set_mode(slot, mode)
	if type(slot) ~= "string" or slot == "" then
		Logger.error(LOG, "set_mode(): slot must be a non-empty string.")
		return false
	end
	if mode ~= "x1" and mode ~= "incremental" then
		Logger.error(LOG, "set_mode('%s'): unsupported mode %s.", slot, tostring(mode))
		return false
	end
	CoreState.modes[slot] = mode
	Logger.debug(LOG, "Gesture mode '%s' → '%s'.", slot, mode)
	return true
end

--- The manifest default step of a swipe slot.
--- @param slot string Gesture slot identifier.
--- @return number|nil step nil for a slot that has no step (a tap).
local function default_sensitivity(slot)
	return Sensitivity.coerce(M.DEFAULT_STATE.sensitivities[slot])
end

--- The step of a swipe slot: its stored value, else its manifest default.
--- @param slot string Gesture slot identifier.
--- @return number|nil step nil for a slot that has no step (a tap).
function M.get_sensitivity(slot)
	return Sensitivity.coerce(CoreState.sensitivities[slot]) or default_sensitivity(slot)
end

--- Stores a gesture sensitivity, falling back to the slot's manifest default when the
--- value is outside the menu's supported range. A persisted config.toml / plist value can
--- arrive as a string (hand edit, AHK migration, half-written plist); the engine
--- divides by this (Geometry.incrementalSteps(abs(sd), sensitivity)) inside the gesture eventtap
--- and the menu runs string.format("%.1f", …) on it, so a non-number would crash
--- the tap (swallowed to Console) and blank the gestures submenu under the
--- menu-builder pcall. The fallback IS the single-source default (no new literal).
--- @param slot string Gesture slot id.
--- @param s any Candidate sensitivity (coerced within the supported range).
--- @return boolean committed
function M.set_sensitivity(slot, s)
	if type(slot) ~= "string" or slot == "" then
		Logger.error(LOG, "set_sensitivity(): slot must be a non-empty string.")
		return false
	end
	if default_sensitivity(slot) == nil then
		Logger.error(LOG, "set_sensitivity('%s'): the slot has no step (only swipes do).", slot)
		return false
	end
	local n = Sensitivity.coerce(s)
	if n ~= nil then
		CoreState.sensitivities[slot] = n
		Logger.debug(LOG, "Sensitivity['%s'] = %s.", tostring(slot), tostring(n))
	else
		local fallback = default_sensitivity(slot)
		CoreState.sensitivities[slot] = fallback
		Logger.warn(LOG, "set_sensitivity('%s'): unsupported value %s — using default %s.",
			tostring(slot), tostring(s), tostring(fallback))
	end
	return true
end

function M.get_all_actions()
	local t = {}
	for k, v in pairs(CoreState.ga) do t[k] = v end
	return t
end
function M.get_all_modes()
	local t = {}
	for k, v in pairs(CoreState.modes) do t[k] = v end
	return t
end
function M.get_all_sensitivities()
	local t = {}
	for k, v in pairs(CoreState.sensitivities) do t[k] = v end
	return t
end

--- Enables every gesture through an exact project-level lifecycle contract.
--- @return boolean committed
function M.enable_all()
	if CoreState.suspended == true then
		local ok_cleanup, cleanup_result = xpcall(
			Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
		if not ok_cleanup or cleanup_result ~= true then
			Logger.error(LOG,
				"Gesture enable refused and cleanup behind global pause remains pending: %s.",
				tostring(cleanup_result))
		else
			Logger.warn(LOG,
				"Gesture enable refused while ScriptControl suspension is active.")
		end
		return false
	end
	-- The native runtime exists only while Gestures is ON, so ON acquires it
	-- unless it is already live. Without a touchdevice API only the feature flag
	-- is published; start() logs that degraded runtime.
	if gesture_resume_start_required == true or (touchdevice and runtime_live ~= true) then
		if teardown_gesture_runtime(true) ~= true then
			Logger.error(LOG,
				"Gesture enable cannot rebuild while native rollback debt remains.")
			return false
		end
		CoreState.enabled = true
		local start_ok, start_result = xpcall(M.start, debug.traceback)
		if not start_ok or start_result ~= true then
			CoreState.enabled = false
			gesture_resume_start_required = true
			local cleanup_ok, cleanup_result = xpcall(
				Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
			if not cleanup_ok or cleanup_result ~= true then
				Logger.error(LOG, "Gesture enable restart cleanup remains pending: %s.",
					tostring(cleanup_result))
			end
			return false
		end
		return true
	end
	local lifecycle = Actions.resume_after_cleanup
	local ok_resume, resume_result = xpcall(
		lifecycle, debug.traceback, GESTURE_ACTION_PARENT)
	if not ok_resume or resume_result ~= true then
		Logger.error(LOG, "Gesture enable refused while action cleanup remains pending: %s.",
			tostring(resume_result))
		return false
	end
	CoreState.enabled = true
	Logger.debug(LOG, "All gestures enabled.")
	return true
end

--- Disables gestures entirely (menu master toggle and the dedicated "disable
--- all" action both route through this single function). Mirrors what
--- M.suspend()/M.stop() already do: cancel the in-flight gesture and release
--- any held synthetic click-lock BEFORE flipping the flag. Merely unblocking
--- scroll leaves gesture state that a later lift can commit after re-enable.
function M.disable_all()
	gesture_lifecycle_epoch = gesture_lifecycle_epoch + 1
	gesture_start_attempt = nil
	local cleanup_settled
	if gesture_resume_start_required == true then
		cleanup_settled = teardown_gesture_runtime(true)
	else
		local ok_cancel, cancel_result = xpcall(
			Engine.cancel_current_gesture, debug.traceback)
		local ok_cleanup, cleanup_result = xpcall(
			Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
		cleanup_settled = ok_cancel and cancel_result == true
			and ok_cleanup and cleanup_result == true
		-- OFF releases the native runtime too: otherwise the touch watchers, the
		-- primer tap and the health-check timer keep polling with Gestures off.
		if cleanup_settled and native_runtime_owned() then
			cleanup_settled = release_native_runtime()
		end
	end
	if cleanup_settled ~= true then
		Logger.error(LOG, "Gesture disable cleanup refused; feature state preserved.")
		return false
	end
	CoreState.enabled = false
	Logger.info(LOG, "Gestures disabled; no native gesture owner remains.")
	return true
end
function M.enable(name)
	if name ~= "all" then return false end
	return M.enable_all()
end
-- Delegates to M.disable_all() (single source of truth) so this legacy
-- name-based entry point gets the same click-lock release (F-MED-22).
function M.disable(name)
	if name ~= "all" then return false end
	return M.disable_all()
end
function M.is_enabled()  return CoreState.enabled end

-- Suspend/resume keep the user feature flag (enabled) intact while enforcing
-- "pause = everything off". The engine gate checks BOTH axes: a gesture only
-- fires when enabled==true AND suspended==false. This means toggling gestures
-- ON/OFF via the menu during pause has the correct effect at resume — we never
-- clobber the user's intent with a stale snapshot.
function M.suspend()
	-- "Pause = everything off": cancel state armed mid-gesture. The suspended flag
	-- gates the physical lift frame, so merely unblocking scroll preserves a gesture
	-- that the first fresh frame after resume could commit.
	-- Publish the logical fence before fallible native cleanup. During a failed
	-- RESUME transaction ScriptControl may call suspend() as a rollback; even if a
	-- native owner then refuses cleanup, newly arriving gestures must remain gated
	-- for as long as the global state is still PAUSED.
	gesture_lifecycle_epoch = gesture_lifecycle_epoch + 1
	gesture_start_attempt = nil
	CoreState.suspended = true
	local ok_cancel, cancel_result = xpcall(
		Engine.cancel_current_gesture, debug.traceback)
	local ok_cleanup, cleanup_result = xpcall(
		Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
	if not ok_cancel or cancel_result ~= true or not ok_cleanup or cleanup_result ~= true then
		Logger.error(LOG, "Gesture suspend cleanup refused; logical fence retained.")
		return false
	end
	Logger.debug(LOG, "Gestures suspended (feature flag preserved).")
	return true
end
function M.resume()
	if CoreState.enabled ~= true then
		if gesture_resume_start_required == true
			and teardown_gesture_runtime(true) ~= true then
			Logger.error(LOG,
				"Gesture OFF resume cannot settle interrupted startup rollback debt.")
			return false
		end
		local cleanup_ok, cleanup_result = xpcall(
			Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Gesture cleanup-only resume remains pending: %s.",
				tostring(cleanup_result))
			return false
		end
		CoreState.suspended = false
		Logger.debug(LOG, "Gesture resume kept the disabled action scope fenced.")
		return true
	end
	if gesture_resume_start_required == true then
		-- An interrupted start or a wake observed under PAUSE requires a fresh
		-- native runtime. Settle every exact prior owner before one guarded
		-- restart; a refusal keeps the resume intent and suspension intact.
		if teardown_gesture_runtime(true) ~= true then
			Logger.error(LOG,
				"Gesture resume cannot rebuild while native cleanup remains pending.")
			return false
		end
		CoreState.suspended = false
		local start_ok, start_result = xpcall(M.start, debug.traceback)
		if not start_ok or start_result ~= true then
			CoreState.enabled = true
			CoreState.suspended = true
			gesture_resume_start_required = true
			local cleanup_ok, cleanup_result = xpcall(
				Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
			if not cleanup_ok or cleanup_result ~= true then
				Logger.error(LOG,
					"Gesture resume restart refusal left action cleanup debt: %s.",
					tostring(cleanup_result))
			end
			return false
		end
		Logger.debug(LOG, "Gestures resumed by rebuilding the required native runtime.")
		return true
	end
	local ok_resume, resume_result = xpcall(
		Actions.resume_after_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
	if not ok_resume or resume_result ~= true then
		Logger.error(LOG, "Gesture resume refused while action cleanup remains pending: %s.",
			tostring(resume_result))
		return false
	end
	CoreState.suspended = false
	Logger.debug(LOG, "Gestures resumed.")
	return true
end
function M.is_suspended() return CoreState.suspended end

--- Records the feature switch while ScriptControl suspension is active. A pause
--- stops typing, not configuration (EDD-1): OFF releases the native runtime at
--- once (nothing fires under suspension either way), ON publishes only the
--- feature flag and the start intent, so resume() acquires the runtime.
--- @param desired boolean Requested feature posture.
--- @return boolean committed
function M.set_enabled_under_suspension(desired)
	if type(desired) ~= "boolean" then
		Logger.error(LOG, "Gesture switch under pause refused: the posture must be a boolean.")
		return false
	end
	if CoreState.suspended ~= true then
		Logger.error(LOG, "Gesture switch under pause refused: no suspension is active.")
		return false
	end
	if desired == false then return M.disable_all() end
	-- The same condition enable_all() uses to rebuild: a runtime that is not
	-- live is started by resume(), never here.
	if gesture_resume_start_required == true or (touchdevice and runtime_live ~= true) then
		gesture_resume_start_required = true
	end
	CoreState.enabled = true
	Logger.info(LOG, "Gestures switched on during the pause; they start on resume.")
	return true
end

-- Startup-phase timing.
--
-- DESIGN NOTE (definitive, after deep reverse-engineering audit of every
-- MultitouchSupport.framework symbol — see project_touchdevice_dormancy_is_kernel
-- memory): the macOS touchdevice subsystem CANNOT be activated from userspace
-- before the user's first physical touch. The streaming gate is in the kernel
-- driver (AppleMultitouchDriver / AppleHSSPIHIDDriver), which has no userspace
-- "force tick" entry point. MTDeviceStart only ARMS the callback path; the
-- sensor itself stays dormant until non-zero contact. Confirmed by 15+ years of
-- public RE across BetterTouchTool, FingerMgmt, OpenMultitouchSupport,
-- libpointing, Kivy mactouch — all accept the dormancy.
--
-- Empirical logs prove this: recycling at 2 s for 30 s produced 14 identical
-- "running=true, alive=false" introspections, and the first frame arrived
-- exactly when the user first touched (which happened to be at +27 s). The
-- recycles changed nothing.
--
-- So: recycle ONCE at +5 s as a safety net for a hypothetical dropped initial
-- attach, then stop. Once frames flow, the health-check loop runs every 30 s
-- for hot-plug recovery only. A wake-from-sleep watcher recreates the device
-- on resume (the BetterTouchTool pattern), since sleep DOES tear down the
-- subscription on some hardware.
-- Shared cross-driver values ([gestures]) so timers stay in sync across drivers.
local STARTUP_SAFETY_PROBE_SEC   = Timings.sec("gestures", "startup_safety_probe_ms")  -- One-shot retry if no frame yet
local STARTUP_PHASE_TIMEOUT_SEC  = Timings.sec("gestures", "startup_phase_timeout_ms") -- Give up the aggressive phase after this
local HEALTH_CHECK_INTERVAL_SEC  = Timings.sec("gestures", "health_check_interval_ms") -- Slow cadence once frames are flowing
local STARTUP_PROBE_INTERVAL_SEC = Timings.sec("gestures", "probe_interval_ms")        -- First-frame watch during the startup phase
-- Cooldown between primer-triggered emergency recycles, so a fast burst of
-- gesture events at the moment of the first user contact does not retrigger
-- the heavy recycle path several times in a row.
local EMERGENCY_RECYCLE_COOLDOWN = 1.0

-- Forward declarations: the startup and health-check loops reference each
-- other so the timer can swap modes once a frame arrives.
local start_health_check_loop
local start_startup_probe_loop

--- Retires all exact recurring-timer capabilities left by earlier stop refusal.
--- @return boolean settled True only when every cleanup debt was released.
local function retry_discovery_timer_cleanup()
	local snapshot = {}
	for handle in pairs(discovery_cleanup_debt) do snapshot[#snapshot + 1] = handle end
	local settled = true
	for _, handle in ipairs(snapshot) do
		if TimerScheduler.cancel(handle) == true then
			discovery_cleanup_debt[handle] = nil
		else
			settled = false
		end
	end
	if not settled then
		Logger.error(LOG, "Gesture discovery timer cleanup remains pending; exact handles retained.")
	end
	return settled
end

--- Fences callbacks before cancelling the currently owned recurring timer.
--- @param reason string Lifecycle reason included in diagnostics.
--- @return boolean settled True only when no owned recurring timer remains.
local function cancel_discovery_timer(reason)
	discovery_generation = discovery_generation + 1
	local settled = retry_discovery_timer_cleanup()
	local handle = discovery_timer
	discovery_timer = nil
	if handle and TimerScheduler.cancel(handle) ~= true then
		discovery_cleanup_debt[handle] = true
		Logger.error(LOG, "Gesture discovery timer stop failed during %s.", tostring(reason))
		settled = false
	end
	return settled
end

--- Acquires one generation-fenced recurring timer transactionally.
--- @param interval_sec number Repeat interval in seconds.
--- @param label string Diagnostic timer-mode label.
--- @param callback function Generation-current callback body.
--- @return boolean started True only when the native timer is committed.
local function start_discovery_timer(interval_sec, label, callback)
	if retry_discovery_timer_cleanup() ~= true then return false end

	local generation = discovery_generation + 1
	local candidate
	local committed
	candidate, committed = TimerScheduler.every(interval_sec, function()
		if not candidate then return end
		retry_discovery_timer_cleanup()
		if generation ~= discovery_generation then return end
		if not CoreState.enabled or CoreState.suspended then return end
		callback()
	end)

	if committed == true and type(candidate) == "table" then
		local previous = discovery_timer
		discovery_timer = candidate
		discovery_generation = generation
		if previous and TimerScheduler.cancel(previous) ~= true then
			discovery_cleanup_debt[previous] = true
			Logger.error(LOG,
				"Gesture %s timer replaced its predecessor, whose cleanup remains retryable.", label)
		end
		Logger.debug(LOG, "Gesture %s recurring timer committed.", label)
		return true
	end

	-- The adapter returns the exact candidate even when native start activated
	-- before raising, so acquisition rollback never depends on a nil assignment
	if type(candidate) == "table" and TimerScheduler.cancel(candidate) ~= true then
		discovery_cleanup_debt[candidate] = true
		Logger.error(LOG, "Gesture %s timer acquisition failed; cleanup retained for retry.", label)
	else
		Logger.error(LOG, "Gesture %s timer acquisition failed.", label)
	end
	return false
end

--- Schedules a single safety-net recycle at +STARTUP_SAFETY_PROBE_SEC if no
--- frame has been received by then, and arms a one-shot watcher for the very
--- first frame at which point we hand off to the slow health-check loop.
---
--- We do NOT keep recycling indefinitely: every empirical log run confirms
--- recycling does not influence when frames start (the kernel driver decides).
--- See project_touchdevice_dormancy_is_kernel memory for the full audit.
start_startup_probe_loop = function()
	local started_at = hs.timer.secondsSinceEpoch()
	Logger.info(LOG, "ENTER startup phase — single safety probe scheduled at +%.1fs, watching for first frame",
		STARTUP_SAFETY_PROBE_SEC)

	-- Fast poll just to detect the first-frame moment so we can hand off to
	-- the health-check loop. The poll itself does no recycling.
	local started = start_discovery_timer(STARTUP_PROBE_INTERVAL_SEC, "startup probe", function()
		local elapsed = hs.timer.secondsSinceEpoch() - started_at
		if _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME then
			Logger.success(LOG, "Startup phase EXIT — first frame received after %.2fs.", elapsed)
			start_health_check_loop()
			return
		end
		if elapsed > STARTUP_PHASE_TIMEOUT_SEC then
			Logger.info(LOG, "Startup phase timeout (%.1fs) — switching to slow health-check (subsystem will wake on first physical touch).", elapsed)
			start_health_check_loop()
			return
		end
	end)
	if started ~= true then return false end
	local startup_generation = discovery_generation

	-- One-shot safety recycle: in the rare case the very first attach was
	-- somehow dropped, give it ONE retry. Beyond that, recycling is futile.
	hs.timer.doAfter(STARTUP_SAFETY_PROBE_SEC, function()
		-- Ghost-timer guard: if M.stop() was called while this timer was pending,
		-- do not kick or recycle — CoreState.enabled is the canonical stopped signal
		-- (gesture-engine-ghost-timer).
		-- CoreState.enabled is the FEATURE flag; CoreState.suspended is the pause.
		-- Checking only the first let kickstart_hid warp the cursor and post a
		-- synthetic scroll while the script was paused, which the invariant
		-- "pause = everything off" forbids — and a cursor that jumps during a
		-- pause is the most visible way to break it.
		if startup_generation ~= discovery_generation then return end
		if not CoreState.enabled or CoreState.suspended then return end
		if _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME then return end
		Logger.info(LOG, "Safety-net recycle at +%.1fs (no frame yet) — one-shot, will not retry further",
			STARTUP_SAFETY_PROBE_SEC)
		kickstart_hid()
		if recycle_watchers() ~= true then
			Logger.error(LOG, "Safety-net watcher recycle left cleanup or acquisition debt.")
		end
	end)
	return true
end

--- Runs the slow health-check loop, entered on the first frame or when the
--- startup phase times out on an untouched trackpad.
--- Reattaches any watcher that died (device sleep, cable disconnect, etc.).
--- No frame yet is the normal idle state, not a lost stream: the kernel wakes
--- the touch device on the first physical touch, and the primer recycles the
--- watchers if a gesture arrives before any frame. Restarting the startup probe
--- from here re-ran its "one-shot" recycle and warned every minute of idleness.
start_health_check_loop = function()
	Logger.info(LOG, "ENTER slow health-check loop (cadence=%.0fs)", HEALTH_CHECK_INTERVAL_SEC)
	-- Each entry reports its own settled count once: after a restart, the
	-- count the recovery reached is exactly the news.
	health_reported_watchers = nil
	return start_discovery_timer(HEALTH_CHECK_INTERVAL_SEC, "health check", function()
		-- Reattach any watcher that stopped (device sleep, USB disconnect…)
		for id, w in pairs(touch_watchers) do
			local ok, r = pcall(function() return w:running() end)
			if not ok or not r then
				Logger.warn(LOG, "Health-check: restoring dead listener for device %s.", tostring(id))
				if create_watcher(id) ~= true then
					Logger.error(LOG, "Health-check: watcher recovery failed for device %s.",
						tostring(id))
				end
			end
		end
		ensure_watchers()
		-- The settled count, reported only when it changed: logging every tick
		-- wrote thousands of identical lines a day and said nothing new.
		local watchers = count_watchers()
		if watchers ~= health_reported_watchers then
			-- Formatted here, not by the logger: repeat collapsing keys an info
			-- line on its template, which would fold every later change into the
			-- first report's streak; the formatted text keys each change apart.
			Logger.info(LOG, string.format("Health-check: %d watcher(s) attached (previously %s).", watchers,
				health_reported_watchers == nil and "unreported" or tostring(health_reported_watchers)))
			health_reported_watchers = watchers
		end
	end)
end

--- Emergency-recycle the watchers when the primer eventtap sees a gesture
--- event before any frame has been received.  The primer fires synchronously
--- on the main thread; we defer the heavy recycle to the next tick so the
--- eventtap callback returns immediately.
--- @return boolean True if a recycle was scheduled, false if debounced.
local function schedule_emergency_recycle()
	local now = hs.timer.secondsSinceEpoch()
	if (now - last_emergency_recycle) < EMERGENCY_RECYCLE_COOLDOWN then
		Logger.debug(LOG, "schedule_emergency_recycle: DEBOUNCED (last fire was %.2fs ago)", now - last_emergency_recycle)
		return false
	end
	last_emergency_recycle = now
	Logger.debug(LOG, "schedule_emergency_recycle: SCHEDULED in 20ms (first_frame=%s, watchers=%d)",
		tostring(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME), count_watchers())
	local emergency_generation = discovery_generation
	hs.timer.doAfter(require("core.timing.engine.timings").sec("gestures", "emergency_recycle_delay_ms"), function()
		-- CoreState.enabled is the FEATURE flag; CoreState.suspended is the pause.
		-- Checking only the first let kickstart_hid warp the cursor and post a
		-- synthetic scroll while the script was paused, which the invariant
		-- "pause = everything off" forbids — and a cursor that jumps during a
		-- pause is the most visible way to break it.
		if emergency_generation ~= discovery_generation then return end
		if not CoreState.enabled or CoreState.suspended then return end
		if _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME then
			Logger.done(LOG, "Emergency recycle ABORTED — first frame arrived in the meantime.")
			return
		end
		Logger.debug(LOG, "EMERGENCY RECYCLE executing now (primer caught gesture event before any frame)")
		kickstart_hid()
		if recycle_watchers() ~= true then
			Logger.error(LOG, "Emergency watcher recycle left cleanup or acquisition debt.")
		end
	end)
	return true
end

--- Counter for primer events received (diagnostic).
local primer_event_count = 0
local primer_last_log_time = 0

--- Stops and unpublishes the exact primer only after native release succeeds.
--- The callback is fenced first so queued delivery cannot run during rollback.
--- @return boolean settled True only when no primer capability remains owned.
local function stop_gesture_primer()
	local candidate = gesture_primer
	if not candidate then return true end
	gesture_primer_committed = false
	local stopped, result_or_err = xpcall(function() return candidate:stop() end,
		debug.traceback)
	if not stopped or result_or_err == nil or result_or_err == false then
		Logger.error(LOG, "Gesture primer stop failed; exact cleanup remains owned: %s.",
			tostring(result_or_err))
		return false
	end
	if gesture_primer == candidate then
		gesture_primer = nil
		_G.ERGOPTI_GESTURE_PRIMER = nil
	end
	return true
end

--- Stops and unpublishes the exact wake watcher after native release succeeds.
--- @return boolean settled True only when no wake-watcher capability remains owned.
local function stop_sleep_watcher()
	local candidate = sleep_watcher
	if not candidate then return true end
	sleep_watcher_committed = false
	local stopped, result_or_err = xpcall(function() return candidate:stop() end,
		debug.traceback)
	if not stopped or result_or_err == nil or result_or_err == false then
		Logger.error(LOG, "Gesture wake watcher stop failed; exact cleanup remains owned: %s.",
			tostring(result_or_err))
		return false
	end
	if sleep_watcher == candidate then
		sleep_watcher = nil
		_G.ERGOPTI_SLEEP_WATCHER = nil
	end
	return true
end

--- Releases every native gesture owner: touch watchers, the primer tap, the
--- discovery or health-check timer, the wake watcher and the engine. The feature
--- flag and the action scope stay with the caller.
--- @return boolean settled True only when no native owner remains.
release_native_runtime = function()
	runtime_live = false
	local watchers_stopped = recycle_watchers(false)
	local primer_stopped = stop_gesture_primer()
	local timer_stopped = cancel_discovery_timer("module stop")
	local wake_watcher_stopped = stop_sleep_watcher()
	local engine_stopped, engine_stop_result = xpcall(Engine.stop, debug.traceback)
	if engine_stopped and engine_stop_result == true then
		engine_needs_init = true
	else
		Logger.error(LOG, "Gesture engine stop failed: %s.", tostring(engine_stop_result))
	end

	if watchers_stopped ~= true or timer_stopped ~= true
		or primer_stopped ~= true or wake_watcher_stopped ~= true
		or not engine_stopped or engine_stop_result ~= true then
		Logger.error(LOG, "Gesture native runtime release incomplete; cleanup is retryable.")
		return false
	end
	return true
end

--- Settles every native gesture runtime owner without necessarily changing the
--- user feature snapshot. Startup rollback under ScriptControl PAUSE uses the
--- preserving form so RESUME can reconstruct the exact previously-ON posture.
--- @param preserve_feature_state boolean
--- @return boolean settled
teardown_gesture_runtime = function(preserve_feature_state)
	local cleanup_ok, cleanup_result = xpcall(
		Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
	if preserve_feature_state ~= true then CoreState.enabled = false end

	local native_released = release_native_runtime()
	if not cleanup_ok or cleanup_result ~= true or native_released ~= true then
		Logger.error(LOG, "Gestures runtime teardown incomplete; native cleanup is retryable.")
		return false
	end
	return true
end

--- Rejects startup and rolls back every capability acquired by this attempt.
--- @param reason string Exact failed startup boundary.
--- @return boolean Always false.
local function reject_gesture_start(reason)
	Logger.error(LOG, "Gesture startup rejected: %s.", tostring(reason))
	if M.stop() ~= true then
		Logger.error(LOG, "Gesture startup rollback remains incomplete and retryable.")
	end
	return false
end

local function gesture_start_is_current(attempt)
	return gesture_start_attempt == attempt
		and gesture_lifecycle_epoch == attempt.epoch
		and CoreState.suspended ~= true
end

--- Initializes and binds multi-touch listeners.
function M.start()
	Logger.start(LOG, "Starting gestures module…")
	Logger.info(LOG, "============== GESTURES STARTUP DIAGNOSTIC ==============")
	Logger.info(LOG, "Hammerspoon timestamp: %.3f", hs.timer.secondsSinceEpoch())
	Logger.info(LOG, "touchdevice module available: %s", tostring(touchdevice ~= nil))
	-- ScriptControl suspension is an admission claim, not merely an engine hint.
	-- A re-entrant/duplicate start while globally paused must perform action
	-- cleanup only; it may not recycle or construct native gesture owners.
	if CoreState.suspended == true then
		local cleanup_ok, cleanup_result = xpcall(
			Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Gesture startup cleanup under suspension did not settle: %s.",
				tostring(cleanup_result))
		end
		Logger.warn(LOG, "Gesture startup refused while ScriptControl suspension is active.")
		return false
	end
	if gesture_start_attempt ~= nil then
		Logger.warn(LOG, "Gesture startup refused while another start attempt is active.")
		return false
	end
	if not touchdevice then
		Logger.warn(LOG, "Touchdevice API is not available — gestures module disabled on this runtime.")
		return
	end
	-- A gesture ends in a posted key, click or window move, which macOS refuses
	-- without the Accessibility permission, and the primer is an event tap. The
	-- choice is kept and the runtime starts with the grant (on_event_tap_gate).
	if not EventTapGate.is_open() then
		CoreState.enabled = true
		gesture_resume_start_required = true
		Logger.info(LOG, "Gestures wait for the Accessibility permission.")
		return true
	end
	-- A reload, duplicate start, or earlier failed rollback can leave exact native
	-- owners published. Settle them before creating any successor capability.
	if gesture_primer or sleep_watcher or discovery_timer
		or next(discovery_cleanup_debt) ~= nil or next(touch_watchers) ~= nil then
		if teardown_gesture_runtime(true) ~= true then
			Logger.error(LOG, "Gesture startup refused while prior cleanup remains pending.")
			return false
		end
	end
	if CoreState.suspended == true then
		local cleanup_ok, cleanup_result = xpcall(
			Actions.force_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Gesture startup cleanup after owner settlement did not commit: %s.",
				tostring(cleanup_result))
		end
		return false
	end
	-- start() is the ON transition: from here the feature flag carries the user's
	-- intent, and a PAUSE-interrupted attempt keeps it so RESUME rebuilds the runtime.
	CoreState.enabled = true
	gesture_lifecycle_epoch = gesture_lifecycle_epoch + 1
	local start_attempt = { epoch = gesture_lifecycle_epoch }
	gesture_start_attempt = start_attempt
	local function reject_attempt(reason)
		local paused_during_start = CoreState.suspended == true
		if paused_during_start then
			Logger.error(LOG, "Gesture startup rejected: %s.", tostring(reason))
			gesture_lifecycle_epoch = gesture_lifecycle_epoch + 1
			gesture_start_attempt = nil
			local rollback_settled = teardown_gesture_runtime(true)
			CoreState.enabled = true
			CoreState.suspended = true
			gesture_resume_start_required = true
			if rollback_settled ~= true then
				Logger.error(LOG,
					"Gesture PAUSE startup rollback remains incomplete and retryable.")
			end
		else
			reject_gesture_start(reason)
		end
		return false
	end
	local actions_ok, actions_result = xpcall(
		Actions.resume_after_cleanup, debug.traceback, GESTURE_ACTION_PARENT)
	if not actions_ok or actions_result ~= true then
		Logger.error(LOG, "Gesture startup refused while action cleanup remains pending: %s.",
			tostring(actions_result))
		return reject_attempt("action lifecycle did not commit: " .. tostring(actions_result))
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during action lifecycle")
	end
	if engine_needs_init then
		local engine_ok, engine_err = xpcall(function()
			return Engine.init(CoreState, Actions)
		end, debug.traceback)
		if not engine_ok or engine_err == false then
			return reject_attempt("engine reinitialization failed: " .. tostring(engine_err))
		end
		if not gesture_start_is_current(start_attempt) then
			return reject_attempt("startup superseded during engine initialization")
		end
		engine_needs_init = false
	end

	-- Dump touchdevice top-level methods so we can spot missing APIs.
	local td_keys = TableUtil.sorted_keys(touchdevice)
	Logger.info(LOG, "touchdevice top-level keys (%d): %s", #td_keys, table.concat(td_keys, ", "))

	-- Enumerate devices before doing anything.
	local pre_devices = enumerate_devices()
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during device enumeration")
	end
	Logger.info(LOG, "touchdevice.devices() returned %d device(s) at startup", #pre_devices)
	for i, id in ipairs(pre_devices) do
		Logger.info(LOG, "  pre-init device #%d: id=%s", i, tostring(id))
	end

	_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = false
	last_emergency_recycle = 0
	primer_event_count = 0
	primer_last_log_time = 0

	-- 1. Pre-warm all lazy Hammerspoon modules so the first gesture fires fast.
	Logger.info(LOG, "STEP 1/4: pre-warming Hammerspoon dependencies…")
	prewarm_dependencies()
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during dependency prewarm")
	end

	-- 2. Prime the WindowServer HID routing tree by consuming gesture events.
	-- Without this consumer, the OS never initialises the gesture dispatch
	-- path and touchdevice frame callbacks silently go nowhere.
	-- The primer subscribes to ALL gesture-class event types so the OS fully
	-- initialises the dispatch path on first run, and serves a second purpose:
	-- when the primer sees a gesture event but no touchdevice frame has been
	-- received yet, the subscription is stale — we trigger an emergency recycle
	-- so the user's current gesture is captured rather than lost.
	Logger.info(LOG, "STEP 2/4: configuring gesture primer eventtap…")
	local ev = hs.eventtap.event.types
	local types_to_watch = { ev.gesture, ev.scrollWheel }
	local extra_names = {"beginGesture", "endGesture", "swipe", "magnify", "rotate", "directTouch", "smartMagnify"}
	local added = { "gesture", "scrollWheel" }
	for _, name in ipairs(extra_names) do
		if ev[name] then
			table.insert(types_to_watch, ev[name])
			table.insert(added, name)
		else
			Logger.debug(LOG, "  primer event type '%s' is unavailable in this Hammerspoon version (skipped).", name)
		end
	end
	Logger.info(LOG, "  primer subscribing to %d types: %s", #types_to_watch, table.concat(added, ", "))
	local primer_candidate = nil
	local ok_tap, new_tap = xpcall(function()
		primer_candidate = require("keyboard.adapters.event_tap_gate").new(types_to_watch, function(event)
			if gesture_primer ~= primer_candidate or gesture_primer_committed ~= true then
				return false
			end
			local t = event:getType()
			primer_event_count = primer_event_count + 1
			-- Wakeup signal: gesture-class event reached us but the touchdevice
			-- callback has not fired yet → the subscription is dormant. Recycle.
			-- That dormancy is the only thing this line diagnoses, so it is logged
			-- only then, throttled to 5 per second; once frames flow, every scroll
			-- passes through here and a line per event said nothing new.
			if not _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME then
				local now = hs.timer.secondsSinceEpoch()
				if (now - primer_last_log_time) > 0.2 then
					primer_last_log_time = now
					Logger.debug(LOG, "PRIMER caught event#%d type=%d BEFORE any touchdevice frame — calling schedule_emergency_recycle()",
						primer_event_count, t)
				end
				schedule_emergency_recycle()
			end
			return false
		end)
		return primer_candidate
	end, debug.traceback)
	if not ok_tap or new_tap == nil or type(new_tap.start) ~= "function" then
		return reject_attempt("primer construction failed: " .. tostring(new_tap))
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during primer construction")
	end
	gesture_primer = new_tap
	_G.ERGOPTI_GESTURE_PRIMER = gesture_primer
	local primer_start_ok, primer_start_result = xpcall(function()
		return gesture_primer:start()
	end, debug.traceback)
	local primer_enabled_ok, primer_enabled = true, true
	if type(gesture_primer.isEnabled) == "function" then
		primer_enabled_ok, primer_enabled = pcall(function()
			return gesture_primer:isEnabled()
		end)
	end
	if not primer_start_ok or primer_start_result == false
		or not primer_enabled_ok or primer_enabled ~= true then
		return reject_attempt("primer start failed: " .. tostring(primer_start_result))
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during primer start")
	end
	gesture_primer_committed = true
	Logger.info(LOG, "  primer eventtap committed")

	-- 3. Immediate first attachment attempt.
	Logger.info(LOG, "STEP 3/4: kickstart HID + first watcher recycle…")
	kickstart_hid()
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during HID kickstart")
	end
	if recycle_watchers() ~= true then
		return reject_attempt("touch watcher acquisition failed")
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during touch watcher acquisition")
	end

	-- 4. Startup phase: a single safety-net recycle + first-frame detection.
	-- The previous burst/loop approach was futile — empirical logs show the
	-- kernel-side driver gates frame delivery on the first physical touch and
	-- no userspace recycling changes that. See project_touchdevice_dormancy
	-- memory for the full audit.
	Logger.info(LOG, "STEP 4/5: starting first-frame watcher…")
	if start_startup_probe_loop() ~= true then
		Logger.error(LOG, "Gesture startup aborted because the discovery timer could not be committed.")
		M.stop()
		return false
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during discovery timer acquisition")
	end

	-- 5. Wake-from-sleep watcher (BetterTouchTool pattern). Sleep can silently
	-- tear down the multitouch subscription on some hardware; we re-create the
	-- device when the system or screens wake so frames resume reliably.
	Logger.info(LOG, "STEP 5/5: arming wake-from-sleep watcher…")
	local ok_cw, cw_module = pcall(require, "hs.caffeinate.watcher")
	if not ok_cw or type(cw_module) ~= "table" or type(cw_module.new) ~= "function" then
		return reject_attempt("wake watcher module unavailable: " .. tostring(cw_module))
	end
	local wake_candidate = nil
	local wake_new_ok, wake_or_err = xpcall(function()
		wake_candidate = cw_module.new(function(event)
			if sleep_watcher ~= wake_candidate or sleep_watcher_committed ~= true then return end
			if event == cw_module.systemDidWake or event == cw_module.screensDidUnlock then
				if CoreState.enabled and CoreState.suspended then
					gesture_resume_start_required = true
					Logger.debug(LOG, "Wake recovery deferred until gestures resume.")
				end
				if not CoreState.enabled or CoreState.suspended then return end
				Logger.info(LOG, "Wake-from-sleep detected (event=%d) — recycling watchers", event)
				kickstart_hid()
				if recycle_watchers() ~= true then
					Logger.error(LOG, "Wake watcher recycle left cleanup or acquisition debt.")
				end
			end
		end)
		return wake_candidate
	end, debug.traceback)
	if not wake_new_ok or wake_or_err == nil or type(wake_or_err.start) ~= "function" then
		return reject_attempt("wake watcher construction failed: " .. tostring(wake_or_err))
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during wake watcher construction")
	end
	sleep_watcher = wake_or_err
	_G.ERGOPTI_SLEEP_WATCHER = sleep_watcher
	local wake_start_ok, wake_start_result = xpcall(function()
		return sleep_watcher:start()
	end, debug.traceback)
	if not wake_start_ok or wake_start_result ~= wake_or_err then
		return reject_attempt("wake watcher start failed: " .. tostring(wake_start_result))
	end
	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded during wake watcher start")
	end
	sleep_watcher_committed = true
	Logger.info(LOG, "  wake-from-sleep watcher committed")

	if not gesture_start_is_current(start_attempt) then
		return reject_attempt("startup superseded before final commit")
	end
	gesture_start_attempt = nil
	gesture_resume_start_required = false
	runtime_live = true
	Logger.success(LOG, "============== gestures module startup COMPLETE — primer events so far: %d ==============", primer_event_count)
	return true
end

--- Follows the Accessibility permission: the runtime starts with the grant and
--- is released with the removal, the user's switch kept in both cases. A pause
--- stays a pause: its resume starts what the grant could not.
--- @param open boolean Whether the event taps run now.
local function on_event_tap_gate(open)
	if CoreState.enabled ~= true then return end
	if not open then
		if runtime_live ~= true then return end
		gesture_lifecycle_epoch = gesture_lifecycle_epoch + 1
		gesture_resume_start_required = true
		if teardown_gesture_runtime(true) ~= true then
			Logger.error(LOG, "Gestures could not release their runtime without the Accessibility permission.")
		end
		return
	end
	if CoreState.suspended == true or gesture_resume_start_required ~= true then return end
	if M.enable_all() ~= true then
		Logger.error(LOG, "Gestures did not start after the Accessibility grant.")
		-- enable_all publishes OFF on refusal; the saved switch still reads on.
		CoreState.enabled = true
	end
end
EventTapGate.on_change("gestures", on_event_tap_gate)

--- Stops all multitouch listeners and background timers.
function M.stop()
	Logger.start(LOG, "Stopping gestures module…")
	gesture_lifecycle_epoch = gesture_lifecycle_epoch + 1
	gesture_start_attempt = nil
	gesture_resume_start_required = false
	if teardown_gesture_runtime(false) ~= true then return false end
	Logger.success(LOG, "Gestures module stopped.")
	return true
end

--- Dumps a complete snapshot of the gestures runtime state to the log.
--- Useful for diagnosing what the watchers, primer, and timers are doing
--- without having to add ad-hoc print statements.
function M.diagnose()
	Logger.info(LOG, "============== M.diagnose() snapshot ==============")
	Logger.info(LOG, "  first_frame_received: %s", tostring(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME))
	Logger.info(LOG, "  CoreState.enabled:    %s", tostring(CoreState.enabled))
	Logger.info(LOG, "  primer alive:         %s", tostring(gesture_primer ~= nil))
	Logger.info(LOG, "  primer event count:   %d", primer_event_count)
	Logger.info(LOG, "  watchers count:       %d", count_watchers())
	for id, w in pairs(touch_watchers) do
		local ok_run, running = pcall(function() return w:running() end)
		local ok_alive, alive = pcall(function() return w:alive() end)
		local fc = frame_counters[id] or 0
		Logger.info(LOG, "    device=%s running=%s alive=%s frame_count=%d",
			tostring(id),
			ok_run and tostring(running) or "err",
			ok_alive and tostring(alive) or "err",
			fc)
	end
	local devices = enumerate_devices()
	Logger.info(LOG, "  currently visible devices (%d):", #devices)
	for i, id in ipairs(devices) do
		Logger.info(LOG, "    device #%d: id=%s, watched=%s", i, tostring(id), tostring(touch_watchers[id] ~= nil))
	end
	Logger.info(LOG, "============== end diagnose ==============")
end

BindingPublication.register("gesture", "gestures.engine", M, M.published_binding_catalogue)

return M
