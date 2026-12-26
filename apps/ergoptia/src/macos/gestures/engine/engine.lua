--- gestures/engine/engine.lua

--- ==============================================================================
--- MODULE: Gestures Engine
--- DESCRIPTION:
--- Processes raw touch frames, computes vectors and thresholds, and triggers
--- the corresponding actions based on the global state configuration.
---
--- FEATURES & RATIONALE:
--- 1. Accurate Mathematical Engine: Evaluates vectors and dynamic scrolling offsets.
--- 2. Failsafe Architecture: Safely prevents system crashes during multi-touch processing.
--- ==============================================================================

local M = {}

local hs       = hs
local Logger   = require("core.logger.engine.logger")
local Timings  = require("core.timing.engine.timings")
local Geometry = require("gestures.engine.geometry")
local ContactJoin = require("gestures.engine.contact_join")
local Direction = require("gestures.engine.direction")
local Manifest = require("menu.engine.manifest_reader")
local FrameClock = require("gestures.engine.frame_clock")
local AccessibilityPermission = require("onboarding.adapters.accessibility_permission")
local MouseControl = require("shortcuts.adapters.mouse_control")
local EventProvenance = require("diagnostics.adapters.event_provenance")
local TimerScheduler = require("core.events.timer_scheduler")
local LOG      = "gestures.engine"

local _state      = nil
local _actions    = nil

-- Optional callback fired on every frame where at least one finger is touching
-- the trackpad. Registered by external modules (e.g. karabiner watcher) via
-- M.set_any_touch_hook(). Only one hook is supported at a time.
local _any_touch_hook = nil





-- =========================================
-- =========================================
-- ======= 1/ Constants & Thresholds =======
-- =========================================
-- =========================================

-- Timing constants come from the shared cross-driver registry
-- (_shared/core/timing/data/constants.toml [gestures]) so AHK and macOS stay in sync;
-- the spatial thresholds below it are driver-specific and stay local.
local TAP_MAX_SEC    = Timings.sec("gestures", "tap_max_ms")   -- Capture slightly slow multi-finger taps
-- Minimum centroid displacement (Manhattan distance) to confirm a swipe on commit.
-- Intentionally larger than SWIPE_MIN so brief frémissements during a tap that
-- were enough to lock a direction during live tracking are not misclassified as
-- swipes when fingers lift.
local TAP_MAX_DELTA  = 8.0    -- Units below which a gesture is always treated as a tap on commit
-- Swipe-distance thresholds live in gestures/geometry.lua (single source of
-- truth); the commit path reads SWIPE_MIN back from there so the direction
-- classifier and the commit threshold check can never drift apart.
local SWIPE_MIN      = Geometry.SWIPE_MIN
local LIVE_AXIS_MIN               = 1.0   -- Minimum signed distance to trigger non-scalable horizontal actions live
local LIVE_REARM_SEC              = Timings.sec("gestures", "live_rearm_ms")          -- Minimum delay between consecutive live axis triggers
local LIVE_REARM_REVERSE_FAST_SEC = Timings.sec("gestures", "live_rearm_reverse_ms")  -- Faster rearm when user reverses direction strongly
local LIVE_REVERSE_FAST_MIN       = 1.5   -- Signed distance threshold to unlock fast reversal rearm

-- Candidate confirmation for noisy multi-finger spikes (e.g., 3→5 transient).
-- The MS threshold used to be 0.12 s but logs showed real 4-finger swipes
-- being misclassified: the user held 4 fingers for ~100 ms then lifted one
-- to end the gesture, so the candidate=4 never confirmed and we fell back
-- to maxFingers=3 — producing 9 word_prev fires instead of 1 space_prev.
-- 50 ms is still long enough to filter out genuine palm-spike noise (which
-- typically lasts <30 ms / 1-2 frames at 60 Hz).
local FINGER_CONFIRM_FRAMES = 4
local FINGER_CONFIRM_SEC     = Timings.sec("gestures", "finger_confirm_ms")

-- Candidate confirmation for noisy multi-finger drops (flickering)
-- We are more aggressive in keeping a higher finger count active.
local FINGER_DROP_CONFIRM_FRAMES = 8
local FINGER_DROP_CONFIRM_SEC     = Timings.sec("gestures", "finger_drop_confirm_ms")

-- Finger count stability gate before allowing ANY live trigger.
-- Without this, a 4-finger swipe whose first frames register only 2-3 contacts
-- fires the WRONG action (e.g., swipe_2_left=arrow_up) before the engine
-- upgrades maxFingers to 4. Holding live fires for a short grace period gives
-- the rest of the fingers time to land and the centroid time to stabilise.
local FINGER_COUNT_STABLE_SEC = Timings.sec("gestures", "finger_count_stable_ms")   -- 60 ms — fast enough to feel instant, slow enough to absorb staggered contact

-- Minimum time a peak finger count must have been seen before we treat it as
-- the user's true intent (used to override a lower maxFingers at commit time
-- when fingers staggered down before the candidate could confirm).
local PEAK_FINGERS_CONFIRM_MS = 0.05

-- A two-finger contact set is native scrolling once it has scrolled: its
-- direction locked, or it travelled the two-finger lock distance, or macOS
-- scrolled for it, or it outlived its landing. Until then a third finger that
-- holds PAIR_JOIN_CONFIRM_SEC joins it; once it has scrolled, a contact joining
-- it (a resting thumb, a grazing palm) belongs to the scroll for good.
local MULTI_FINGER_LANDING_SEC = Timings.sec("gestures", "multi_finger_landing_ms")
local PAIR_JOIN_CONFIRM_SEC    = Timings.sec("gestures", "pair_join_confirm_ms")
local PAIR_SCROLL_TRAVEL       = Geometry.SWIPE_MIN_2

-- No three-or-more-finger gesture fires when it starts this soon after a real
-- scroll ended: a native momentum phase, or the lift of a locked two-finger
-- scroll. Landing fingers to stop a momentum scroll is not a tab swipe; a mere
-- two-finger touch arms nothing.
local SCROLL_MOMENTUM_GUARD_SEC = Timings.sec("gestures", "scroll_momentum_guard_ms")

-- Quartz scroll phases (kCGScrollPhaseBegan / Changed) and momentum phases
-- (kCGMomentumScrollPhaseBegin / Continue) that mean a scroll is under way.
local SCROLL_PHASES_ACTIVE   = { [1] = true, [2] = true }
local MOMENTUM_PHASES_ACTIVE = { [1] = true, [2] = true }

-- Awake time of the last scroll phase macOS reported for a pair this engine let
-- through, and of the last real scroll end (momentum, or a locked pair lifting).
local lastNativeScrollAt = nil
local lastScrollEndAt    = nil
-- Whether the latest scroll phase macOS reported was swallowed by the blocker.
-- macOS still emits momentum once the last two fingers of a swipe lift: that
-- momentum continues the swipe, not a scroll, and must not arm the guard, or
-- each swipe refuses the next one started within its momentum.
local scrollPhaseSwallowed = false

-- Touch frames are timed when the trackpad captured them: a stalled main thread
-- delivers queued frames in one burst, and timing them at delivery measured a
-- held third finger as a few milliseconds. Scroll events keep delivery time, so
-- every comparison with them uses the frame's delivery time (gs.startDelivery).
local frameClock = FrameClock.new()

local scrollBlocker  = nil
local scrollBlockerCommitted = false
local isBlockingScroll = false
local gs             = {}





-- =====================================
-- =====================================
-- ======= 2/ Blocking Utilities =======
-- =====================================
-- =====================================

--- Engages a local eventtap to swallow default macOS scrolling events.
local function startScrollBlock()
	if not isBlockingScroll then
		isBlockingScroll = true
	end
end

--- Disengages the scroll blocking interceptor.
local function stopScrollBlock()
	if isBlockingScroll then
		isBlockingScroll = false
	end
end

-- All directional slot suffixes a finger count can resolve to.
-- The horizontal axis slot of each finger count that offers one: the binding of
-- both horizontal directions. Two fingers have none (a two-finger left swipe
-- belongs to macOS).
local AXIS_SLOT_HORIZ = { [3] = "swipe_3_horiz", [4] = "swipe_4_horiz", [5] = "swipe_5_horiz" }
local SLOT_DIRS_ALL   = { "left", "right", "up", "down", "left_up", "right_up", "left_down", "right_down" }
local SLOT_DIRS_HORIZ = { "left", "right" }
local SLOT_DIRS_VERT  = { "up", "down" }
local SLOT_DIRS_DIAG  = { "left_up", "right_up", "left_down", "right_down" }

--- Returns true when every relevant swipe slot for the given finger count is
--- bound to "none" on the supplied axis. When axis is nil (gesture has not
--- locked a direction yet), the tap slot is also required to be "none" — we
--- don't yet know whether the user is tapping or swiping.
---
--- When this returns true, no live or commit fire can ever target this finger
--- count on this axis, so the engine is free to shortcut the spike-confirmation
--- period: there is literally nothing it could fire wrong, so being tolerant
--- about an N→M finger upgrade is risk-free.
---
--- The axis-aware variant matters because, in practice, users disable 2-finger
--- HORIZONTAL events (which collide with macOS native swipes) but keep
--- 2-finger vertical or diagonal events bound. With this helper, a horizontal
--- 4-finger swipe whose first contacts land staggered can promote to 4 fingers
--- the moment lockedDir resolves to "horiz", without waiting 120 ms for the
--- candidate confirmation that would otherwise be needed.
--- @param mf number Finger count to test.
--- @param axis string|nil "horiz", "vert", "diag", or nil (check all).
--- @return boolean
local function finger_count_is_inert(mf, axis)
	if not _state or not _state.ga then return false end
	local fc = tostring(mf)
	local dirs
	if     axis == "horiz" then dirs = SLOT_DIRS_HORIZ
	elseif axis == "vert"  then dirs = SLOT_DIRS_VERT
	elseif axis == "diag"  then dirs = SLOT_DIRS_DIAG
	else                        dirs = SLOT_DIRS_ALL end
	for _, dir in ipairs(dirs) do
		local action = _state.ga["swipe_" .. fc .. "_" .. dir]
		if action and action ~= "none" then return false end
	end
	-- An axis slot binds both horizontal directions, so it makes a horizontal
	-- (or unknown-axis) gesture of its finger count live.
	local axis_slot = AXIS_SLOT_HORIZ[math.min(mf, 5)]
	if axis_slot and (axis == nil or axis == "horiz") then
		local axis_action = _state.ga[axis_slot]
		if axis_action and axis_action ~= "none" then return false end
	end
	-- Tap only matters when direction is not yet known — a moving gesture
	-- past lockedDir cannot become a tap.
	if axis == nil then
		local tap_action = _state.ga["tap_" .. fc]
		if tap_action and tap_action ~= "none" then return false end
	end
	return true
end





-- =====================================
-- =====================================
-- ======= 3/ Math & State Logic =======
-- =====================================
-- =====================================

--- Resets the global tracking state for the current gesture.
local function resetGS()
	stopScrollBlock()
	gs = {
		active         = false,
		pointerDrag    = false, -- Sticky until the last lift: a button went down, the contacts are a click-drag
		startTime      = nil,
		startDelivery  = nil, -- Delivery time of the first frame, comparable with scroll events
		startPos       = nil,
		endPos         = nil,
		maxFingers     = 0,
		lockedDir      = nil,
		stepsCommitted = 0,
		lifting        = false,
		liveAxisSign   = nil,
		liveAxisSlot   = nil,  -- Slot of the most recent live fire (separate from sign — different slots are unrelated)
		hadLiveFire    = false, -- Sticky flag: true once any live fire fired; NOT cleared on rebase (unlike liveAxisSign)
		lastLiveFire   = 0,
		lastFirePos    = nil,  -- Position of the most recent incremental fire (for reversal detection)
		lastN          = nil,
		fingerCountChangedAt = 0,  -- Timestamp of the last finger count change (for stability gate)
		-- Peak finger count: highest n observed during the gesture (regardless
		-- of whether the candidate-confirmation path ever promoted maxFingers).
		-- Used at commit time to recover the user's true intent when a real
		-- 4-finger swipe ends with one finger lifting before the others.
		peakN          = 0,
		peakNFirstSeen = nil,
		-- Last frame the peak was still observed. Together with peakNFirstSeen this
		-- gives the span the peak was actually HELD, which is what the commit-time
		-- override tests — a single-frame spike must not win the commit slot.
		peakNLastSeen  = nil,
		-- Candidate spike confirmation state (joining)
		candidateFingers = nil,
		candidateSince   = nil,
		candidateFrames  = 0,
		lateUpgradeRejected = false,
		-- Candidate drop confirmation state (leaving)
		tentativeLifting       = false,
		tentativeLiftingSince  = nil,
		tentativeLiftingFrames = 0,
		dropPos                = nil, -- Centroid when the count first dropped
		-- Why no three-or-more-finger action may fire for this contact sequence
		-- (nil when it may): a scroll's momentum was still running at touch-down.
		multiFingerBlocked = nil,
		-- Sticky: a gesture of three or more fingers dropped to two for good. The
		-- remaining pair is scrolling, so nothing fires until every finger lifts.
		aborted        = false,
		-- Frames and capture time an aborted gesture spent below two contacts.
		abortedFloorFrames = nil,
		abortedFloorSince  = nil,
		-- Contacts ranked across each axis when the current count was confirmed,
		-- their latest positions, and whether they were seen moving together.
		contactsOrigin = nil,
		contactsLast   = nil,
		cohesive       = false,
		-- Why the confirmed three contacts cannot be one hand's fingers, or nil.
		contactRefusal = nil,
		-- Gates that already logged a rejected candidate for this contact sequence.
		rejections     = {},
	}
end
resetGS()

--- Logs, once per contact sequence and gate, why a three-finger candidate lost.
--- @param gate string Name of the rejecting gate.
--- @param fmt string Measured value, as a format string.
--- @param ... any Format arguments.
local function rejectCandidate(gate, fmt, ...)
	if gs.rejections[gate] then return end
	gs.rejections[gate] = true
	Logger.debug(LOG, "Three-finger candidate rejected by %s: " .. fmt .. ".", gate, ...)
end

--- Snapshots the contacts of the count the gesture has just confirmed.
--- @param touches table The raw touch data objects.
local function snapshotContacts(touches)
	gs.contactsOrigin = {
		horiz = Geometry.contactsAcross(touches, "horiz"),
		vert  = Geometry.contactsAcross(touches, "vert"),
	}
	gs.contactsLast = gs.contactsOrigin
	gs.cohesive     = false
	-- Three contacts that cannot be one hand's fingers (a resting thumb beside
	-- a pair) never commit a three-finger tap; joins refuse them earlier.
	local reason, detail = Geometry.joinRefusal(touches)
	gs.contactRefusal = reason and (reason .. ": " .. detail) or nil
end

--- Tells whether a three-or-more-finger gesture may fire on this axis.
--- A count that never reached three from a confirmed landing, a scroll still
--- running at touch-down, or contacts that did not travel together (two
--- scrolling fingers beside a resting thumb) are all refused.
--- @param mf number Finger count the action targets.
--- @param axis string|nil "horiz", "vert" or "diag".
--- @param slot string|nil Slot for the diagnostic.
--- @return boolean allowed
local function multiFingerAllowed(mf, axis, slot)
	if mf < 3 then return true end
	if gs.multiFingerBlocked then
		rejectCandidate("scroll guard", "%s (%d-finger %s)", gs.multiFingerBlocked, mf, tostring(slot))
		return false
	end
	if gs.cohesive or (axis ~= "horiz" and axis ~= "vert") then return true end
	local origin = gs.contactsOrigin and gs.contactsOrigin[axis]
	local last   = gs.contactsLast and gs.contactsLast[axis]
	local together, share = Geometry.movedTogether(origin, last, axis)
	if together then
		gs.cohesive = true
		return true
	end
	-- No travel since the promotion (the direction locked on that very frame)
	-- is not decided yet; logging it spent the gate's one line on a false 0.00.
	if share == nil then return false end
	rejectCandidate("cohesion", "least contact share %.2f < %.2f since promotion (%d-finger %s)",
		share, Geometry.COHESION_MIN_SHARE, mf, tostring(slot))
	return false
end

--- Records the end of a contact sequence that scrolled with two fingers.
--- @param delivered number Delivery time of the lift, comparable with scroll events.
local function noteGestureEnd(delivered)
	-- An aborted gesture that already fired was a swipe whose tail moved on as a
	-- pair, not a scroll.
	if (gs.aborted and not gs.hadLiveFire)
		or (gs.active and gs.maxFingers == 2 and gs.lockedDir ~= nil) then
		lastScrollEndAt = delivered
	end
end

--- Tells whether a two-finger contact set already belongs to native scrolling.
--- It does once it has scrolled (direction locked, lock distance travelled, or
--- macOS scrolled for it) or outlived its landing; a candidate count already
--- pending was admitted while it had not and keeps its chance to confirm.
--- @param now number Timestamp of the frame.
--- @return boolean owned
--- @return string|nil gate Rejecting gate, for the diagnostic.
--- @return string|nil detail Measured value, for the diagnostic.
local function twoFingerScrollOwns(now)
	if not gs.active or gs.maxFingers ~= 2 or gs.candidateFingers ~= nil then return false end
	local travel = 0
	if gs.startPos and gs.endPos then
		travel = math.abs(gs.endPos.x - gs.startPos.x) + math.abs(gs.endPos.y - gs.startPos.y)
	end
	if gs.lockedDir ~= nil then
		return true, "pair scroll", string.format("direction %s locked, travel %.2f", gs.lockedDir, travel)
	end
	if travel >= PAIR_SCROLL_TRAVEL then
		return true, "pair scroll", string.format("travel %.2f >= %.2f", travel, PAIR_SCROLL_TRAVEL)
	end
	if lastNativeScrollAt and gs.startDelivery and lastNativeScrollAt >= gs.startDelivery then
		return true, "pair scroll", "macOS reported a scroll phase for the pair"
	end
	local since_landing = now - (gs.startTime or now)
	if since_landing > MULTI_FINGER_LANDING_SEC then
		return true, "landing window", string.format("%.0f ms since the pair landed > %.0f ms",
			since_landing * 1000, MULTI_FINGER_LANDING_SEC * 1000)
	end
	return false
end

--- Records native scroll activity seen by the scroll-blocker tap.
--- @param event table|nil The scrollWheel or gesture event.
--- @param properties table|nil The event property names.
local function noteNativeScroll(event, properties)
	if type(event) ~= "table" and type(event) ~= "userdata" then return end
	if type(properties) ~= "table" or not event.getProperty then return end
	local scroll_phase   = event:getProperty(properties.scrollWheelEventScrollPhase)
	local momentum_phase = event:getProperty(properties.scrollWheelEventMomentumPhase)
	if SCROLL_PHASES_ACTIVE[scroll_phase] then
		lastNativeScrollAt = TimerScheduler.awake_time()
		scrollPhaseSwallowed = false
	end
	if MOMENTUM_PHASES_ACTIVE[momentum_phase] and not scrollPhaseSwallowed then
		lastScrollEndAt = TimerScheduler.awake_time()
	end
end

--- Records a scroll phase the blocker swallowed: the momentum macOS emits after
--- it belongs to the gesture that swallowed it.
--- @param event table|nil The scrollWheel or gesture event.
--- @param properties table|nil The event property names.
local function noteSwallowedScroll(event, properties)
	if type(event) ~= "table" and type(event) ~= "userdata" then return end
	if type(properties) ~= "table" or not event.getProperty then return end
	if SCROLL_PHASES_ACTIVE[event:getProperty(properties.scrollWheelEventScrollPhase)] then
		scrollPhaseSwallowed = true
	end
end

--- Computes continuous signed distance (absolute trackpad coordinates).
--- @param pos table Current position coordinates.
--- @return number Adjusted delta.
local function signedDist(pos)
	if not gs.startPos then return 0 end
	return pos.x - gs.startPos.x
end

--- The direction a diagonal slot names (swipe_3_right_up gives right_up).
--- @param slot string Resolved swipe slot.
--- @return string name
local function slotDiagonal(slot)
	local name = type(slot) == "string" and slot:match("^swipe_%d+_(%a+_%a+)$") or nil
	assert(name, "a diagonal swipe needs a diagonal slot, got " .. tostring(slot))
	return name
end

--- Signed travel of a displacement along an axis ('horiz'|'vert'|'diag'); a
--- diagonal is projected on its slot's own axis (shared with Linux), which
--- signing it by dx + dy left to noise along right_up and left_down.
--- @param dx number Horizontal displacement.
--- @param dy number Vertical displacement.
--- @param axis string Axis name.
--- @param slot string Resolved swipe slot; read for a diagonal only.
local function alongAxis(dx, dy, axis, slot)
	if axis == "horiz" then return dx end
	if axis == "vert" then return dy end
	return Direction.along(slotDiagonal(slot), dx, dy)
end

--- Compute signed distance along a given axis ('horiz'|'vert'|'diag').
--- @param pos table Position table.
--- @param axis string Axis name.
--- @param slot string Resolved swipe slot; read for a diagonal only.
local function signedDistAxis(pos, axis, slot)
	if not gs.startPos then return 0 end
	return alongAxis(pos.x - gs.startPos.x, pos.y - gs.startPos.y, axis, slot)
end

--- The step of an incremental slot: its configured sensitivity, or the slot's
--- manifest default (25 mm horizontal and diagonal, 20 vertical) when the state
--- carries none. A local 3.5 mm fallback used to stand in for every slot.
--- @param slot string Resolved swipe slot.
--- @return number step Millimetres of travel per action after the first.
local function stepOf(slot)
	local step = _state.sensitivities and _state.sensitivities[slot]
	if step ~= nil then return step end
	return Manifest.default_for("gestures.sensitivities." .. slot)
end

--- Resolves the slot a classified swipe runs. The explicit direction slot wins;
--- a straight left or right swipe whose own slot is unbound runs the horizontal
--- axis slot of its finger count, so one gesture never runs two actions. This is
--- the rule Linux applies (maintainer decision of 2026-11-06). Vertical swipes
--- have no axis slot. A diagonal whose own slot is unbound runs the slot of its
--- dominant straight direction (and that one's axis slot), as Linux does; a
--- bound diagonal keeps its own (maintainer decision of 2026-11-11).
--- @param mf number Finger count.
--- @param dir string Axis the swipe travelled on: "horiz", "vert" or "diag".
--- @param dx number Horizontal displacement.
--- @param dy number Vertical displacement.
--- @return string|nil slot The slot to fire, or the unbound direction slot.
--- @return string axis The axis the slot answers on, the dominant one for a fallen-back diagonal.
local function resolveSwipeSlot(mf, dir, dx, dy)
	local slot = Geometry.slotForDir(mf, dir, dx, dy)
	local action = slot and _state.ga[slot]
	if action and action ~= "none" then return slot, dir end
	if dir == "diag" then
		local straight = math.abs(dx) >= math.abs(dy) and "horiz" or "vert"
		local answer, answer_axis = resolveSwipeSlot(mf, straight, dx, dy)
		local answer_action = answer and _state.ga[answer]
		if answer_action and answer_action ~= "none" then
			Logger.debug(LOG, "%s is unbound: its dominant direction %s answers.", tostring(slot), answer)
			return answer, answer_axis
		end
		return slot, dir
	end
	if dir ~= "horiz" then return slot, dir end
	local axis_slot = AXIS_SLOT_HORIZ[math.min(mf, 5)]
	local axis_action = axis_slot and _state.ga[axis_slot]
	if axis_action and axis_action ~= "none" then
		Logger.debug(LOG, "%s is unbound: the horizontal axis slot %s answers.", tostring(slot), axis_slot)
		return axis_slot, dir
	end
	return slot, dir
end

--- Calls one action dispatcher and preserves its exact boolean contract.
--- @param method_name string Dispatcher field on the actions module.
--- @param action string Action identifier.
--- @param ... any Dispatcher arguments after the action id.
--- @return string status accepted, refused, or invalid.
--- @return string detail Exact verdict or failure detail.
local function dispatchAction(method_name, action, ...)
	local method = type(_actions) == "table" and _actions[method_name] or nil
	if type(method) ~= "function" then
		Logger.error(LOG, "Gesture action dispatcher '%s' is unavailable.", method_name)
		return "invalid", "unavailable"
	end
	local ok, verdict = xpcall(method, debug.traceback, action, ...)
	if not ok then
		Logger.error(LOG, "Gesture action '%s' %s dispatch failed: %s.",
			tostring(action), method_name, tostring(verdict))
		return "invalid", tostring(verdict)
	end
	if verdict == true then return "accepted", "true" end
	if verdict == false then return "refused", "false" end
	Logger.error(LOG, "Gesture action '%s' %s returned an invalid verdict: %s.",
		tostring(action), method_name, tostring(verdict))
	return "invalid", tostring(verdict)
end

--- Whether macOS runs its own gesture on this slot while it is on in the
--- Trackpad settings: firing Ergopti's too would be a double action. Swipes and
--- taps both ask it before any dispatch.
--- @param slot string|nil Gesture slot provenance.
--- @param action string Action that would fire.
--- @return boolean held
local function system_holds(slot, action)
	if not slot or type(_state.system_held) ~= "function" or not _state.system_held(slot) then return false end
	Logger.debug(LOG, "Gesture %s -> %s held back: macOS uses this gesture.", tostring(slot), tostring(action))
	return true
end

--- Executes an action by trying the single registry before the axis fallback.
--- @param action string The action ID.
--- @param sign number The direction sign (1 for next, -1 for prev).
--- @param slot string|nil Gesture slot provenance.
--- @return boolean dispatched True only when one exact dispatcher accepted.
local function triggerAction(action, sign, slot)
	if not action or action == "none" then return false end
	if system_holds(slot, action) then return false end
	-- An AI action is unarmed while the AI is off, as for the keys.
	if require("shortcuts.engine.ai_actions").blocked(action) then
		Logger.debug(LOG, "Gesture %s -> %s held back: the AI is off.", tostring(slot), action)
		return false
	end
	local single_status, single_detail = dispatchAction("execute_single", action, slot)
	if single_status == "accepted" then
		gs.dispatchRefusal = nil
		-- One line per dispatched gesture, which the field run counts per slot
		Logger.debug(LOG, "Gesture dispatched: slot=%s action=%s.", tostring(slot), action)
		return true
	end
	if single_status ~= "refused" then return false end
	local axis_status, axis_detail = dispatchAction("execute_axis", action, sign > 0)
	if axis_status == "accepted" then
		gs.dispatchRefusal = nil
		Logger.debug(LOG, "Gesture dispatched: slot=%s action=%s.", tostring(slot), action)
		return true
	end
	if axis_status == "refused" then
		local refusal = table.concat({
			tostring(slot), tostring(action), single_detail, axis_detail,
		}, "\1")
		if gs.dispatchRefusal ~= refusal then
			gs.dispatchRefusal = refusal
			Logger.warn(LOG,
				"Gesture action dispatch refused (slot=%s, action=%s, single=%s, axis=%s).",
				tostring(slot), tostring(action), single_detail, axis_detail)
		end
	end
	return false
end

local function triggerIncrementalActions(action, sign, slot, count)
	local fired = 0
	while fired < count and triggerAction(action, sign, slot) do
		fired = fired + 1
	end
	return fired
end

--- Rejects an implausible frame before its requested actions can block the tap.
local function incrementalCountAdmitted(count, slot)
	if count <= Geometry.MAX_INCREMENTAL_ACTIONS_PER_FRAME then return true end
	Logger.error(LOG, "Gesture '%s' requested %s incremental actions in one frame; gesture aborted.",
		tostring(slot), tostring(count))
	gs.aborted = true
	if not gs.hadLiveFire then stopScrollBlock() end
	return false
end

--- Triggers non-scalable horizontal actions during the gesture to reduce latency.
--- @param slot string|nil The action slot resolved from direction and finger count.
--- @param pos table Current centroid position.
--- @param now number Current timestamp.
local function triggerLiveAxisIfNeeded(slot, pos, now, axis)
	-- Do not fire live actions while gestures are disabled or pause-suspended. The
	-- commit path gates on both axes; this live-fire path must match it, otherwise
	-- a swipe performed while the script is paused still executes real system
	-- actions (word_next, tab_next, …). Mirrors AHK native Suspend.
	if not _state.enabled or _state.suspended then return end
	if not slot or not _state.ga[slot] or _state.ga[slot] == "none" then return end
	local action = _state.ga[slot]

	-- Pending finger-spike confirmation gate. While the engine is still
	-- confirming whether the finger count just jumped (e.g., 2→4 takes up to
	-- FINGER_CONFIRM_SEC to confirm), maxFingers reflects the OLD count. Firing
	-- a live trigger here would target the wrong slot — typically swipe_2_<dir>
	-- instead of swipe_4_<dir> for a 4-finger swipe whose first contacts land
	-- staggered. Hold all live fires until the candidate resolves.
	if gs.candidateFingers ~= nil then
		Logger.debug(LOG, "live blocked: finger spike confirmation pending (candidate=%d, current=%d) slot=%s",
			gs.candidateFingers, gs.maxFingers, slot)
		return
	end

	-- Finger-count stability gate. After a confirmed count change, give the
	-- centroid a brief moment to stabilise before firing — quick single-finger
	-- joins (2→3, 3→4) skip the candidate path above so this catches them too.
	local stable_elapsed = now - (gs.fingerCountChangedAt or 0)
	if stable_elapsed < FINGER_COUNT_STABLE_SEC then
		Logger.debug(LOG, "live blocked: finger count unstable (%.0fms since change, need %.0fms) slot=%s",
			stable_elapsed * 1000, FINGER_COUNT_STABLE_SEC * 1000, slot)
		return
	end

	if not multiFingerAllowed(gs.maxFingers, axis, slot) then return end

	local mode = _state.modes[slot] or "x1"
	local sensitivity = stepOf(slot)

	if mode == "incremental" then
		-- Early reversal detection: if the user has fired in one direction and now
		-- moves at least LIVE_AXIS_MIN units back FROM THE LAST FIRE POSITION in
		-- the opposite direction, rebase immediately instead of waiting for them
		-- to come all the way back through the original origin. This makes reverse
		-- swipes feel as responsive as fresh ones.
		if gs.liveAxisSign and gs.lastFirePos then
			-- Same projection as signedDistAxis, so reversal detection is axis-aware.
			local local_delta = alongAxis(pos.x - gs.lastFirePos.x, pos.y - gs.lastFirePos.y, axis, slot)
			local local_sign = (local_delta > 0) and 1 or (local_delta < 0 and -1 or 0)
			local reverse_min = Geometry.incrementalReverseMin(sensitivity, LIVE_AXIS_MIN)
			if local_sign ~= 0 and local_sign ~= gs.liveAxisSign and math.abs(local_delta) >= reverse_min then
				Logger.info(LOG, string.format("INCREMENTAL REVERSAL DETECTED slot=%s axis=%s local_delta=%.2f prevSign=%d newSign=%d — rebasing startPos to (%.1f,%.1f)",
					slot, axis, local_delta, gs.liveAxisSign, local_sign, pos.x, pos.y))
				-- Clone pos: startPos and endPos must not alias the same table; the
				-- centroid-jump compensator mutates gs.startPos.x/y in place, which
				-- would corrupt gs.endPos if they point to the same table
				-- (gesture-engine-table-mutation).
				gs.startPos       = {x = pos.x, y = pos.y}
				gs.endPos         = {x = pos.x, y = pos.y}
				gs.stepsCommitted = 0
				gs.liveAxisSign   = nil
				gs.lastFirePos    = nil
				return
			end
		end

		local sd = signedDistAxis(pos, axis, slot)
		local targetSteps = Geometry.incrementalSteps(math.abs(sd), sensitivity)
		local diff = targetSteps - gs.stepsCommitted

		if diff > 0 then
			if not incrementalCountAdmitted(diff, slot) then return end
			local prior_steps = gs.stepsCommitted
			local fired = triggerIncrementalActions(action, sd, slot, diff)
			if fired > 0 then
				Logger.info(LOG, "INCREMENTAL FIRE slot=%s axis=%s sd=%.2f sensitivity=%.2f targetSteps=%d prevSteps=%d requested=%d fired=%d action=%s",
					slot, axis, sd, sensitivity, targetSteps, prior_steps, diff, fired,
					tostring(action))
				gs.stepsCommitted = prior_steps + fired
				gs.liveAxisSign   = (sd > 0) and 1 or -1
				gs.hadLiveFire    = true
				gs.lastFirePos    = pos
				gs.lastLiveFire   = now
			end
		end
		-- A shrinking distance holds the actions already fired. The former rebase
		-- here restarted the count from the current point, so hovering just below
		-- a step boundary (sd 39.78 after 8 steps, 4.91 after 1) fired the same
		-- step again on the next small move forward. A real reversal is caught
		-- above, from the last fire position.
		return
	end

	-- x1 mode
	local sd = signedDistAxis(pos, axis, slot)
	if math.abs(sd) < LIVE_AXIS_MIN then return end

	local sign = (sd > 0) and 1 or -1
	-- Block only if the EXACT same slot+sign already fired live. When the slot
	-- changes mid-gesture (e.g., user goes from 2 fingers to 4, swipe_2_left →
	-- swipe_4_left), the new slot is a fresh action and must be allowed to fire.
	if gs.liveAxisSign == sign and gs.liveAxisSlot == slot then
		Logger.debug(LOG, "x1 live blocked: same slot+sign as previous (slot=%s sign=%d sd=%.2f)", slot, sign, sd)
		return
	end

	local rearm_delay = LIVE_REARM_SEC
	local is_reversal = (gs.liveAxisSign and sign ~= gs.liveAxisSign)
	if is_reversal and math.abs(sd) >= LIVE_REVERSE_FAST_MIN then
		rearm_delay = LIVE_REARM_REVERSE_FAST_SEC
	end
	if gs.lastLiveFire and (now - gs.lastLiveFire) < rearm_delay then
		Logger.debug(LOG, "x1 live blocked: rearm delay (slot=%s elapsed=%.3fs need=%.3fs reversal=%s)",
			slot, now - gs.lastLiveFire, rearm_delay, tostring(is_reversal))
		return
	end

	if not triggerAction(action, sign, slot) then return end
	Logger.info(LOG, "x1 LIVE FIRE slot=%s axis=%s sign=%d sd=%.2f reversal=%s prevSlot=%s action=%s",
		slot, axis, sign, sd, tostring(is_reversal), tostring(gs.liveAxisSlot), tostring(action))

	-- Rebase after each live trigger so a quick direction reversal can fire promptly.
	gs.liveAxisSign = sign
	gs.liveAxisSlot = slot
	gs.hadLiveFire  = true
	gs.lastLiveFire = now
	gs.startPos     = {x = pos.x, y = pos.y}
	gs.endPos       = {x = pos.x, y = pos.y}
	gs.stepsCommitted = 0
end

--- Evaluates the gesture state upon release and issues the appropriate trigger.
--- @param now number Timestamp of the evaluation.
local function commitGesture(now)
	-- ENTRY DIAGNOSTIC — full state dump every commit
	local sp = gs.startPos and string.format("(%.1f,%.1f)", gs.startPos.x, gs.startPos.y) or "nil"
	local ep = gs.endPos   and string.format("(%.1f,%.1f)", gs.endPos.x,   gs.endPos.y)   or "nil"
	Logger.info(LOG, "commitGesture ENTRY: enabled=%s maxFingers=%d startPos=%s endPos=%s lockedDir=%s liveAxisSign=%s stepsCommitted=%d elapsed=%.3fs",
		tostring(_state.enabled), gs.maxFingers, sp, ep, tostring(gs.lockedDir),
		tostring(gs.liveAxisSign), gs.stepsCommitted, now - (gs.startTime or now))

	if not _state.enabled or _state.suspended or not gs.startPos or not gs.endPos then
		Logger.debug(LOG, "commitGesture: SKIP (enabled=%s suspended=%s startPos=%s endPos=%s)",
			tostring(_state.enabled), tostring(_state.suspended), sp, ep)
		return
	end

	local dx      = gs.endPos.x - gs.startPos.x
	local dy      = gs.endPos.y - gs.startPos.y
	local elapsed = now - (gs.startTime or now)
	-- Prefer the peak finger count over maxFingers when the peak was sustained
	-- long enough. This recovers user intent when a 4-finger swipe ends with
	-- one finger lifting early (n drops from 4 to 3 before the candidate path
	-- can confirm 4 as the new maxFingers). Without this, the commit would
	-- fire the 3-finger action instead of the 4-finger one.
	local mf = gs.maxFingers
	-- HELD duration, not wall time since the peak was first seen. Measuring from
	-- `now` meant a single-frame spike qualified as "sustained" purely because the
	-- gesture continued afterwards: touch 4 fingers for one frame, hold 3 for
	-- 200 ms, and the commit fired the 4-finger action. Only the span the peak was
	-- actually observed over expresses intent.
	local peak_elapsed = (gs.peakNLastSeen or gs.peakNFirstSeen or now) - (gs.peakNFirstSeen or now)
	-- Never from two fingers: a third contact joins a pair only through the
	-- confirmed landing, so an unconfirmed one on a scroll is not intent.
	if gs.peakN and gs.peakN > mf and mf >= 3 and peak_elapsed >= PEAK_FINGERS_CONFIRM_MS then
		Logger.info(LOG, "commitGesture: PEAK OVERRIDE — using peakN=%d (held %.3fs) over maxFingers=%d",
			gs.peakN, peak_elapsed, mf)
		mf = gs.peakN
	end

	-- Tap detection
	-- Critical guard: a gesture that already fired a live action is by
	-- definition NOT a tap. After a live fire we rebase startPos to the
	-- centroid at fire time, so the residual dx/dy at lift-off is naturally
	-- small (< TAP_MAX_DELTA). Without this guard the engine would classify
	-- the lift residue as a tap and fire the tap action ON TOP OF the
	-- legitimate swipe action — e.g., a 4-finger down swipe firing
	-- app_expose during the swipe, then app_window_previous on lift.
	-- Use the sticky hadLiveFire flag (not liveAxisSign) so a direction reversal
	-- that clears liveAxisSign via rebase does not hide the prior live fire from
	-- the tap guard below — without this, the rebase-then-lift path fires a
	-- spurious tap even though the gesture already triggered an action.
	local had_live_fire = gs.hadLiveFire
	local total_delta = math.abs(dx) + math.abs(dy)
	Logger.debug(LOG, "commitGesture: dx=%.2f dy=%.2f total_delta=%.2f TAP_MAX_DELTA=%.2f TAP_MAX_SEC=%.2f had_live_fire=%s",
		dx, dy, total_delta, TAP_MAX_DELTA, TAP_MAX_SEC, tostring(had_live_fire))
	if not had_live_fire and total_delta < TAP_MAX_DELTA then
		Logger.debug(LOG, "commitGesture: classified as TAP candidate (lockedDir=%s, total_delta=%.2f < %.2f)",
			tostring(gs.lockedDir), total_delta, TAP_MAX_DELTA)
		local geometry_refused = mf == ContactJoin.JOINED_COUNT and gs.contactRefusal ~= nil
		if geometry_refused then
			rejectCandidate("finger geometry", "%s (tap_%d)", gs.contactRefusal, mf)
		end
		if elapsed <= TAP_MAX_SEC and not geometry_refused and multiFingerAllowed(mf, nil, "tap_" .. tostring(mf)) then
			local slot = nil
			if     mf == 2 then slot = "tap_2"
			elseif mf == 3 then slot = "tap_3"
			elseif mf == 4 then slot = "tap_4"
			elseif mf >= 5 then slot = "tap_5" end

			local tap_action = slot and _state.ga[slot] or nil
			if tap_action and tap_action ~= "none" and system_holds(slot, tap_action) then
				Logger.debug(LOG, "commitGesture: tap %s not fired, macOS owns it.", tostring(slot))
			elseif tap_action and tap_action ~= "none" and require("shortcuts.engine.ai_actions").blocked(tap_action) then
				Logger.debug(LOG, "commitGesture: tap %s -> %s held back: the AI is off.", tostring(slot), tap_action)
			elseif tap_action and tap_action ~= "none" then
				local status, detail = dispatchAction("execute_single", tap_action, slot)
				if status == "accepted" then
					Logger.info(LOG, "TAP FIRE slot=%s action=%s elapsed=%.3fs fingers=%d",
						slot, tostring(tap_action), elapsed, mf)
				elseif status == "refused" then
					Logger.warn(LOG,
						"TAP REFUSED slot=%s action=%s elapsed=%.3fs fingers=%d verdict=%s.",
						slot, tostring(tap_action), elapsed, mf, detail)
				end
			else
				Logger.debug(LOG, "commitGesture: tap not fired (slot=%s, action=%s)",
					tostring(slot), tostring(tap_action))
			end
		elseif elapsed > TAP_MAX_SEC then
			Logger.debug(LOG, "commitGesture: tap too slow (elapsed=%.3fs > TAP_MAX_SEC=%.2fs)", elapsed, TAP_MAX_SEC)
		end
		return
	end
	if had_live_fire and total_delta < TAP_MAX_DELTA then
		Logger.debug(LOG, "commitGesture: tap-zone hit AFTER a live fire — refusing to fire spurious tap (residual=lift-off drift)")
		return
	end

	local dir = Geometry.computeDir(dx, dy, mf)
	Logger.debug(LOG, "commitGesture: computeDir → %s (lockedDir=%s)", tostring(dir), tostring(gs.lockedDir))
	if not dir then
		Logger.debug(LOG, "commitGesture: no direction computed — return")
		return
	end

	-- Enforce gesture axis lock at commit time. The post-last-live-fire centroid
	-- drift during finger lift-off can produce a dx/dy that points to a DIFFERENT
	-- axis than the gesture was locked on (e.g., a vertical swipe with a tail
	-- of horizontal drift). Without this guard, we would fire a spurious third
	-- action on the wrong axis on top of the legitimate live fires.
	if gs.lockedDir and gs.lockedDir ~= dir then
		Logger.debug(LOG, "commitGesture: dir=%s does not match gesture lockedDir=%s — skipping commit",
			dir, gs.lockedDir)
		return
	end

	local slot
	-- An unbound diagonal's dominant slot answers along its own straight axis.
	slot, dir = resolveSwipeSlot(mf, dir, dx, dy)
	Logger.debug(LOG, "commitGesture: slotForDir(%d, %s, %.2f, %.2f) → %s", mf, dir, dx, dy, tostring(slot))
	if not slot or _state.ga[slot] == "none" then
		Logger.debug(LOG, "commitGesture: slot=%s action=%s — skip",
			tostring(slot), tostring(slot and _state.ga[slot]))
		return
	end

	local action = _state.ga[slot]
	if not action or action == "none" then
		Logger.debug(LOG, "commitGesture: action missing for slot %s — skip", slot)
		return
	end
	if not multiFingerAllowed(mf, dir, slot) then return end

	local mode = _state.modes[slot] or "x1"
	local sensitivity = stepOf(slot)
	Logger.debug(LOG, "commitGesture: slot=%s action=%s mode=%s sensitivity=%.2f", slot, action, mode, sensitivity)

	if mode == "incremental" then
		local sd = signedDistAxis(gs.endPos, dir, slot)
		local targetSteps = Geometry.incrementalSteps(math.abs(sd), sensitivity)
		local diff = targetSteps - gs.stepsCommitted
		if diff > 0 and not incrementalCountAdmitted(diff, slot) then return end
		Logger.info(LOG, "commitGesture INCREMENTAL: sd=%.2f targetSteps=%d prevSteps=%d diff=%d",
			sd, targetSteps, gs.stepsCommitted, diff)

		if diff > 0 then
			local fired = triggerIncrementalActions(action, sd, slot, diff)
			if fired > 0 then
				Logger.info(LOG,
					"COMMIT INCREMENTAL FIRE slot=%s action=%s requested=%d fired=%d",
					slot, action, diff, fired)
				gs.stepsCommitted = gs.stepsCommitted + fired
			end
		end
	else
		-- x1 mode
		local sd = signedDistAxis(gs.endPos, dir, slot)
		local sign = (sd > 0) and 1 or (sd < 0 and -1 or 0)
		Logger.info(LOG, "commitGesture x1: dir=%s slot=%s sd=%.2f sign=%d prevLiveSlot=%s prevLiveSign=%s SWIPE_MIN=%.2f",
			dir, slot, sd, sign, tostring(gs.liveAxisSlot), tostring(gs.liveAxisSign), SWIPE_MIN)
		-- Block double-fire only when commit and the previous live fire targeted the
		-- EXACT same slot+sign. Two cases that must still fire at commit:
		--   1. Reversal: user swiped left (live fired swipe_X_left), then reversed to
		--      right and lifted before live re-armed — sign differs, must fire right.
		--   2. Finger transition: live fired swipe_2_left during a staggered 4-finger
		--      landing, then user actually swiped 4 fingers — slot differs (swipe_4_left
		--      vs swipe_2_left), so the 4-finger action must fire at commit.
		if gs.liveAxisSign == sign and gs.liveAxisSlot == slot then
			Logger.warn(LOG, "commitGesture x1: BLOCKED — same slot+sign as previous live fire (slot=%s sign=%d)",
				slot, sign)
			return
		end
		if math.abs(sd) >= SWIPE_MIN then
			if triggerAction(action, sd, slot) then
				Logger.info(LOG, "COMMIT X1 FIRE slot=%s action=%s sign=%d sd=%.2f (prevLiveSlot=%s prevLiveSign=%s)",
					slot, action, sign, sd, tostring(gs.liveAxisSlot), tostring(gs.liveAxisSign))
			end
		else
			Logger.warn(LOG, "commitGesture x1: BELOW THRESHOLD (|sd|=%.2f < SWIPE_MIN=%.2f) — not firing slot %s",
				math.abs(sd), SWIPE_MIN, slot)
		end
	end
end

--- Commits one gesture without allowing a callback failure to escape the frame.
--- @param now number Timestamp of the evaluation.
--- @return boolean completed True only when the commit returned without raising.
local function commitGestureSafely(now)
	return Logger.callback(LOG, "Gesture commit", commitGesture, now)
end

--- Starts one independent multi-finger gesture from the current frame.
--- @param n number Current finger count.
--- @param pos table Current centroid.
--- @param now number Capture time of the frame.
--- @param touches table The raw touch data objects.
--- @param delivered number Delivery time of the frame, comparable with scroll events.
local function beginGesture(n, pos, now, touches, delivered)
	gs.active         = true
	gs.aborted        = false
	gs.multiFingerBlocked = nil
	gs.startTime      = now
	gs.startDelivery  = delivered
	gs.startPos       = {x = pos.x, y = pos.y}
	gs.endPos         = {x = pos.x, y = pos.y}
	gs.maxFingers     = n
	gs.lockedDir      = nil
	gs.lastN          = n
	gs.stepsCommitted = 0
	gs.lifting        = false
	gs.liveAxisSign   = nil
	gs.liveAxisSlot   = nil
	gs.hadLiveFire    = false
	gs.lastLiveFire   = 0
	gs.lastFirePos    = nil
	gs.fingerCountChangedAt = now
	gs.peakN          = n
	gs.peakNFirstSeen = now
	gs.peakNLastSeen  = now
	gs.candidateFingers = nil
	gs.candidateSince   = nil
	gs.candidateFrames  = 0
	gs.lateUpgradeRejected = false
	gs.tentativeLifting       = false
	gs.tentativeLiftingSince  = nil
	gs.tentativeLiftingFrames = 0
	snapshotContacts(touches)
	gs.rejections = {}
	if lastScrollEndAt and delivered - lastScrollEndAt < SCROLL_MOMENTUM_GUARD_SEC then
		gs.multiFingerBlocked = string.format("%.0f ms since the last scroll < %.0f ms",
			(delivered - lastScrollEndAt) * 1000, SCROLL_MOMENTUM_GUARD_SEC * 1000)
	end
end





-- ========================================
-- ========================================
-- ======= 4/ Touch Frame Processor =======
-- ========================================
-- ========================================

--- Evaluates a raw frame array of touches from the trackpad API.
--- @param touches table The raw touch data objects.
--- @param frame_stamp number|nil The touch device's capture timestamp of the
---   frame, in seconds; nil when the caller has none (a replay), which times the
---   frame at its delivery.
function M.process_frame(touches, frame_stamp)
	if type(touches) ~= "table" then return end

	-- Signal that we are receiving data
	if not _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME and #touches > 0 then
		_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = true
	end

	if _any_touch_hook then Logger.callback(LOG, "Gesture any-touch hook", _any_touch_hook, touches) end

	local n   = #touches
	-- Gesture windows measure awake duration, independent of civil-clock
	-- corrections, between the moments the frames were captured.
	local delivered = TimerScheduler.awake_time()
	local now = frameClock.capture(frame_stamp, delivered)

	-- A click-drag is never a gesture. Pressing the trackpad with one finger and
	-- sliding another, or dragging after a tap to click, reports two or more
	-- moving contacts: read as a swipe, they fired the two-finger action
	-- (arrow_up in the recommended preset) or a three-finger tap in the middle of
	-- a text selection, which lost it. From the first frame a button is seen
	-- down to the last lift, the contacts belong to the pointer. One-finger
	-- frames skip the read: they start no gesture.
	if n > 0 and (gs.pointerDrag
		or ((n >= 2 or gs.active) and MouseControl.any_button_down())) then
		if not gs.pointerDrag then
			Logger.debug(LOG, "A mouse button is down — %d contact(s) are a click-drag, not a gesture.", n)
			gs.pointerDrag = true
		end
		stopScrollBlock()
		return
	end
	if n == 0 and gs.pointerDrag then
		resetGS()
		return
	end
	if n >= 2 and not Geometry.validPositions(touches) then
		-- A substituted zero would move the centroid and may fire an action.
		-- Quarantine the sequence until it drops below the ownership floor.
		gs.aborted = true
		stopScrollBlock()
	end

	-- A gesture of three or more fingers that dropped to two for good is a
	-- scroll from then on: nothing fires, not even at the lift.
	if gs.aborted then
		-- The pair left by a swipe that already fired is its tail: scrolling the
		-- page it just switched to would be a second, unwanted action.
		if not gs.hadLiveFire or n < 2 then stopScrollBlock() end
		if n == 0 then
			noteGestureEnd(delivered)
			resetGS()
		elseif n < 2 then
			-- One finger resting ends the aborted sequence as it ends any other
			-- gesture; waiting for every finger to lift refused every later swipe
			-- made with a finger left on the pad, without a line in the log.
			gs.abortedFloorFrames = (gs.abortedFloorFrames or 0) + 1
			gs.abortedFloorSince  = gs.abortedFloorSince or now
			local elapsed = now - gs.abortedFloorSince
			if gs.abortedFloorFrames >= FINGER_DROP_CONFIRM_FRAMES or elapsed >= FINGER_DROP_CONFIRM_SEC then
				Logger.debug(LOG, "Aborted gesture ended below the ownership floor (frames=%d, %.3fs).",
					gs.abortedFloorFrames, elapsed)
				noteGestureEnd(delivered)
				resetGS()
			end
		else
			gs.abortedFloorFrames = nil
			gs.abortedFloorSince  = nil
		end
		return
	end

	if n == 0 then
		stopScrollBlock()
		if gs.active and gs.startPos and gs.endPos then
			Logger.info(LOG, "process_frame: n=0 → fingers lifted, calling commitGesture (was active)")
			commitGestureSafely(now)
			noteGestureEnd(delivered)
		elseif gs.active then
			Logger.debug(LOG, "process_frame: n=0 but startPos/endPos missing (startPos=%s, endPos=%s)",
				tostring(gs.startPos), tostring(gs.endPos))
		end
		resetGS()
		return
	end

	-- A single remaining contact is below the gesture engine's ownership floor.
	-- Debounce it like other finger drops, then mark the current gesture complete
	-- without committing until either every contact leaves or a new multi-finger
	-- gesture arrives. This state used to be assigned only inside the n >= 2 block,
	-- making the n < 2 branch and the rapid re-tap restart unreachable.
	if n < 2 then
		stopScrollBlock()
		if not gs.active then return end
		if gs.candidateFingers ~= nil then
			gs.candidateFingers = nil
			gs.candidateSince   = nil
			gs.candidateFrames  = 0
		end
		if not gs.tentativeLifting then
			gs.tentativeLifting = true
			gs.tentativeLiftingSince = now
			gs.tentativeLiftingFrames = 1
		else
			gs.tentativeLiftingFrames = gs.tentativeLiftingFrames + 1
			local elapsed = now - (gs.tentativeLiftingSince or now)
			if not gs.lifting and (gs.tentativeLiftingFrames >= FINGER_DROP_CONFIRM_FRAMES
				or elapsed >= FINGER_DROP_CONFIRM_SEC) then
				Logger.info(LOG,
					"Confirmed gesture lift below ownership floor: %d -> %d (frames=%d, %.3fs).",
					gs.maxFingers, n, gs.tentativeLiftingFrames, elapsed)
				gs.lifting = true
			end
		end
		gs.lastN = n
		return
	end

	-- Once a two-finger gesture has locked its direction, travelled past its
	-- landing or outlived it, it belongs to native scrolling for the rest of that
	-- contact sequence. Some touch devices report a ghost third contact for longer
	-- than the generic spike-confirmation window, and a thumb resting while two
	-- fingers scroll is a real one; promoting that late count executes a
	-- configured three-finger action and swallows the user's scroll. A real
	-- three-finger gesture still starts at three contacts or lands its third
	-- within the landing window, before the pair travels.
	local late_two_finger_upgrade, owner_gate, owner_detail = false, nil, nil
	if n > 2 then late_two_finger_upgrade, owner_gate, owner_detail = twoFingerScrollOwns(now) end
	if late_two_finger_upgrade then
		stopScrollBlock()
		if not gs.lateUpgradeRejected then
			rejectCandidate(owner_gate, "%s (2 -> %d)", owner_detail, n)
			gs.lateUpgradeRejected = true
		end
		return
	elseif gs.lateUpgradeRejected then
		Logger.debug(LOG, "Locked 2-finger scroll returned to its accepted contact count.")
		gs.lateUpgradeRejected = false
	end

	if n >= 3 and _state and _state.enabled and not _state.suspended then startScrollBlock() end

	if n >= 2 then
		local pos = Geometry.avgPos(touches)
		if not gs.active then
			Logger.info(LOG, "GESTURE START: fingers=%d pos=(%.1f,%.1f) ts=%.3f", n, pos.x, pos.y, now)
			beginGesture(n, pos, now, touches, delivered)
		else
			if gs.lifting then
				-- A confirmed sub-two-finger bridge ended the previous gesture.
				-- Commit it before the new contact set can overwrite its state, then
				-- restart from the current count even when it differs from the old one.
				Logger.debug(LOG, "Rapid re-tap detected (%d finger(s)) — committing and restarting.", n)
				if gs.startPos then commitGestureSafely(now) end
				noteGestureEnd(delivered)
				beginGesture(n, pos, now, touches, delivered)
				return
			end

			-- Track the peak finger count seen so far. This recovers user
			-- intent at commit time when a real 4-finger swipe ends with one
			-- finger lifting before the others, draining maxFingers below the
			-- gesture's actual peak before the candidate path can confirm.
			if n > (gs.peakN or 0) then
				gs.peakN = n
				gs.peakNFirstSeen = now
				gs.peakNLastSeen  = now
			elseif n == gs.peakN then
				-- Extend the held span only while the peak is CONTINUOUSLY on the
				-- trackpad. gs.lastN still holds the previous frame's count here, so
				-- a mismatch means the peak was dropped and re-attained: two
				-- momentary spikes with a dip between them, which the old
				-- unconditional extension measured as one long hold and let the
				-- override promote. Restarting the span on re-attainment means each
				-- spike is judged on the time it was actually held.
				if gs.lastN == gs.peakN then
					gs.peakNLastSeen = now
				else
					gs.peakNFirstSeen = now
					gs.peakNLastSeen  = now
				end
			end

			-- StartPos Compensation: if finger count changed, the centroid (pos) jumps.
			-- We adjust startPos to maintain the same relative displacement,
			-- effectively absorbing the jump and preserving momentum/fluidity.
			if n ~= gs.lastN and gs.endPos then
				local jumpX = pos.x - gs.endPos.x
				local jumpY = pos.y - gs.endPos.y
				gs.startPos.x = gs.startPos.x + jumpX
				gs.startPos.y = gs.startPos.y + jumpY
				-- lastFirePos is used by the reversal detector (local_delta = pos − lastFirePos).
				-- Without this compensation the detector sees the full centroid jump as
				-- movement in the opposite direction and fires a spurious reversal.
				if gs.lastFirePos then
					gs.lastFirePos = {x = gs.lastFirePos.x + jumpX, y = gs.lastFirePos.y + jumpY}
				end
				-- The pair-travel origin of a pending drop moves with it too: a 4 -> 3
				-- -> 2 cascade measured the pair from the three-finger centroid, and
				-- the jump alone aborted a gesture whose fingers were lifting still.
				if gs.dropPos then
					gs.dropPos = {x = gs.dropPos.x + jumpX, y = gs.dropPos.y + jumpY}
				end
				-- Move endPos with it. A frame in a tentative drop leaves endPos
				-- frozen, so shifting startPos alone turned the jump itself into a
				-- displacement: a palm touching below two scrolling fingers for one
				-- frame committed a vertical three-finger swipe toward the palm.
				gs.endPos = { x = pos.x, y = pos.y }
				Logger.debug(LOG, string.format("Centroid jump compensated: n %d -> %d (jump: %.1f, %.1f).", gs.lastN or 0, n, jumpX, jumpY))
			end
			gs.lastN = n

			-- Retire a pending spike candidate the moment the observed count stops
			-- matching it: the spike did not persist, so there is nothing left to
			-- confirm. The candidate was only ever cleared inside the n > maxFingers
			-- branch, so once the count fell back the clearing path was unreachable and
			-- the candidate stayed armed until finger-lift — keeping the live-fire gate
			-- in triggerLiveAxisIfNeeded closed and silently swallowing the rest of the
			-- gesture. Placed here so it covers all three count branches at once.
			if gs.candidateFingers ~= nil and n ~= gs.candidateFingers then
				Logger.debug(LOG, string.format("Finger spike candidate retired (candidate=%d, current=%d).",
					gs.candidateFingers, n))
				if gs.maxFingers == 2 then
					rejectCandidate("frames held", "%d -> %d held %d frame(s), %.0f ms < %.0f ms",
						gs.maxFingers, gs.candidateFingers, gs.candidateFrames,
						(now - (gs.candidateSince or now)) * 1000, PAIR_JOIN_CONFIRM_SEC * 1000)
					-- The refused contact armed the scroll blocker: the pair scrolls on.
					if n == 2 and not gs.hadLiveFire then stopScrollBlock() end
				end
				gs.candidateFingers = nil
				gs.candidateSince   = nil
				gs.candidateFrames  = 0
			end

			if n < gs.maxFingers then
				-- Flickering / Drop Debouncing: don't commit to "lifting" (end of gesture)
				-- too quickly. Fingers often lose contact for 50-150ms during swipes.
				if not gs.tentativeLifting then
					gs.tentativeLifting = true
					gs.tentativeLiftingSince = now
					gs.tentativeLiftingFrames = 1
					gs.dropPos = { x = pos.x, y = pos.y }
				else
					gs.tentativeLiftingFrames = gs.tentativeLiftingFrames + 1
					local elapsed = now - gs.tentativeLiftingSince
					local drop_confirmed = gs.tentativeLiftingFrames >= FINGER_DROP_CONFIRM_FRAMES
						or elapsed >= FINGER_DROP_CONFIRM_SEC
					-- Fingers lifting one by one leave the rest still; a pair that
					-- travels on after the drop is scrolling.
					local pair_travel = 0
					if gs.dropPos then
						pair_travel = math.abs(pos.x - gs.dropPos.x) + math.abs(pos.y - gs.dropPos.y)
					end
					if n == 2 and gs.maxFingers >= 3
						and (drop_confirmed or pair_travel >= PAIR_SCROLL_TRAVEL) then
						-- Three or more fingers became a scrolling pair: that pair is
						-- never the rest of the swipe, a tap nor a two-finger action.
						Logger.info(LOG, "Gesture aborted: %d -> 2 fingers (frames=%d, %.3fs, pair travel %.2f).",
							gs.maxFingers, gs.tentativeLiftingFrames, elapsed, pair_travel)
						gs.aborted = true
						if not gs.hadLiveFire then stopScrollBlock() end
						return
					elseif drop_confirmed then
						if not gs.lifting then
							Logger.info(LOG, string.format("Confirmed finger drop: %d -> %d (frames=%d, %.3fs).", gs.maxFingers, n, gs.tentativeLiftingFrames, elapsed))
						end
						-- Counts below the two-contact ownership floor returned earlier, so
						-- every confirmed drop here is a still-multi-finger count change.
						-- Demote instead of ending the gesture; otherwise n stays below
						-- maxFingers and the remainder of the swipe is silently discarded.
						gs.maxFingers           = n
						gs.lifting              = false
						gs.tentativeLifting     = false
						gs.fingerCountChangedAt = now
						gs.candidateFingers     = nil
						gs.candidateSince       = nil
						gs.candidateFrames      = 0
						-- Rebase the peak on the confirmed count as well. Demoting
						-- maxFingers alone left peakN holding the count the user just
						-- abandoned, and the peak override at commit re-promoted it —
						-- so a confirmed 4→3 change still fired the 4-finger action,
						-- the exact outcome this demotion exists to prevent. The peak
						-- is meant to recover intent from a finger lifting a frame
						-- early, not to outrank a change we spent frames confirming.
						gs.peakN          = n
						gs.peakNFirstSeen = now
						gs.peakNLastSeen  = now
						snapshotContacts(touches)
					end
				end
			elseif n > gs.maxFingers and n == ContactJoin.JOINED_COUNT and Geometry.joinRefusal(touches) then
				-- A far or oversized third contact, a resting thumb beside the pair
				-- (field report 2026-11-05): neither join path may take it. Judged
				-- every frame, so no candidate is armed and the pair keeps its lock.
				gs.tentativeLifting = false
				local reason, detail = Geometry.joinRefusal(touches)
				rejectCandidate("finger geometry", "%s, %s (%d -> %d), contacts %s", reason, detail,
					gs.maxFingers, n, Geometry.describeContacts(touches))
				-- Armed for three contacts above: a refused one must not stop the pair.
				if gs.maxFingers == 2 and not gs.hadLiveFire then stopScrollBlock() end
				gs.candidateFingers = nil
				gs.candidateSince   = nil
				gs.candidateFrames  = 0
			elseif n > gs.maxFingers then
				-- Reset tentative lifting if finger count is restored
				gs.tentativeLifting = false

				-- A new finger joined. Accept single-finger joins immediately,
				-- but require confirmation for large spikes (e.g., 3→5) which are often transient.
				-- Fast-path: accept the new count immediately when either it is
				-- only one above the current count (normal sequential landing) OR
				-- the CURRENT finger count is inert on the locked axis (no
				-- configured actions can fire). If nothing was going to fire at
				-- maxFingers anyway, there is no false-positive to protect against
				-- — being tolerant is free. Using the locked axis (rather than
				-- "all directions") means a horizontal swipe benefits from
				-- 2-finger HORIZONTAL being "none" even if 2-finger vertical or
				-- diagonal is bound.
				--
				-- Exception: when a direction is already locked AND the INCOMING
				-- finger count has active actions on that axis, skip the fast-path and
				-- require candidate confirmation. Locked 2-finger gestures are handled
				-- earlier and never reach this branch because their ownership stays
				-- with native scrolling for the complete contact sequence.
				local inert = finger_count_is_inert(gs.maxFingers, gs.lockedDir)
				local new_count_active_on_locked_axis = gs.lockedDir ~= nil
					and not finger_count_is_inert(n, gs.lockedDir)
				-- A pair never takes the fast path: two is the native scroll count,
				-- so a joining contact must hold through the whole confirmation
				-- before the gesture is recognised at three or more.
				local use_fast_path = gs.maxFingers ~= 2
					and (n <= gs.maxFingers + 1 or inert)
					and not new_count_active_on_locked_axis
				if use_fast_path then
					-- Each contact's position and size calibrate the far or
					-- oversized contact a resting thumb adds (field report 2026-11-05).
					Logger.info(LOG, string.format("Finger join (fast-path): %d → %d (inert_at_%d_on_%s=%s), contacts %s",
						gs.maxFingers, n, gs.maxFingers, tostring(gs.lockedDir), tostring(inert),
						Geometry.describeContacts(touches)))
					gs.maxFingers = n
					gs.lifting    = false
					gs.fingerCountChangedAt = now
					gs.candidateFingers = nil
					gs.candidateSince   = nil
					gs.candidateFrames  = 0
					snapshotContacts(touches)
				else
					if gs.candidateFingers == n then
						gs.candidateFrames = gs.candidateFrames + 1
						local elapsed = now - (gs.candidateSince or now)
						-- A pair's third finger joins once it has held PAIR_JOIN_CONFIRM_SEC
						-- (two frames at least, since it was first seen on an earlier one);
						-- larger spikes keep the stricter frame-and-time confirmation.
						local confirmed
						if gs.maxFingers == 2 then
							confirmed = elapsed >= PAIR_JOIN_CONFIRM_SEC
						else
							confirmed = gs.candidateFrames >= FINGER_CONFIRM_FRAMES and elapsed >= FINGER_CONFIRM_SEC
						end
						if confirmed then
							Logger.info(LOG, string.format("Confirmed multi-finger join: %d → %d (frames=%d, %.3fs), contacts %s.",
								gs.maxFingers, n, gs.candidateFrames, elapsed, Geometry.describeContacts(touches)))
							gs.maxFingers = n
							gs.lifting    = false
							-- The candidate-confirmation period already enforced stability:
							-- the user has held this finger count for >= FINGER_CONFIRM_SEC.
							-- Zero out fingerCountChangedAt so the live-fire stability gate
							-- does not impose an ADDITIONAL 60 ms wait on top of that.
							gs.fingerCountChangedAt = 0
							gs.candidateFingers = nil
							gs.candidateSince   = nil
							gs.candidateFrames  = 0
							snapshotContacts(touches)
						else
							Logger.debug(LOG, string.format("Tentative finger spike persists (%d frames, %.3fs): %d → %d.", gs.candidateFrames, elapsed, gs.maxFingers, n))
						end
					else
						gs.candidateFingers = n
						gs.candidateSince   = now
						gs.candidateFrames  = 1
						Logger.debug(LOG, string.format("Observed spurious finger spike, awaiting confirmation: %d → %d.", gs.maxFingers, n))
					end
				end
			elseif n == gs.maxFingers then
				-- If we were tentatively lifting but the finger came back, cancel it.
				if gs.tentativeLifting then
					Logger.debug(LOG, "Finger flickering recovered (count restored to " .. tostring(n) .. ").")
					gs.tentativeLifting = false
					gs.tentativeLiftingSince = nil
					gs.tentativeLiftingFrames = 0
				end

			end

			-- Update endPos and process movement ONLY if we are not in a tentative
			-- lift state (to avoid jitter from centroid shifts) and not confirmed lifting.
			if not gs.lifting and not gs.tentativeLifting then
				gs.endPos = pos
				if n == gs.maxFingers then
					gs.contactsLast = {
						horiz = Geometry.contactsAcross(touches, "horiz"),
						vert  = Geometry.contactsAcross(touches, "vert"),
					}
				end

				-- No direction locks while a joining count is unconfirmed: the lock
				-- would use the old count's threshold, and a locked pair is a scroll
				-- that could no longer become the gesture being confirmed.
				if gs.lockedDir == nil and gs.candidateFingers == nil then
					local dx = pos.x - gs.startPos.x
					local dy = pos.y - gs.startPos.y
					local tentative = Geometry.lockDir(dx, dy, gs.maxFingers)
					if tentative ~= nil then
						Logger.info(LOG, "LOCKED DIR=%s (dx=%.2f dy=%.2f maxFingers=%d)",
							tentative, dx, dy, gs.maxFingers)
					end
					gs.lockedDir = tentative
				end

				if gs.lockedDir then
					local axis = gs.lockedDir
					local dx = pos.x - gs.startPos.x
					local dy = pos.y - gs.startPos.y
					local slot
					slot, axis = resolveSwipeSlot(gs.maxFingers, axis, dx, dy)

					if slot and _state.ga[slot] and _state.ga[slot] ~= "none" then
						triggerLiveAxisIfNeeded(slot, pos, now, axis)
					end
				end
			end
		end
	end
end





-- =============================
-- =============================
-- ======= 5/ Module API =======
-- =============================
-- =============================

--- Logically revokes and then releases the exact scroll-blocker eventtap.
--- @param label string Stable diagnostic label.
--- @return boolean settled True only when the native tap is proven disabled.
local function stop_scroll_blocker(label)
	local blocker = scrollBlocker
	scrollBlockerCommitted = false
	isBlockingScroll = false
	if not blocker then return true end
	local stop_ok, stop_result = xpcall(function()
		if type(blocker.stop) ~= "function" then error("eventtap stop is unavailable") end
		return blocker:stop()
	end, debug.traceback)
	local probe_ok, enabled_or_error = xpcall(function()
		if type(blocker.isEnabled) ~= "function" then
			error("eventtap isEnabled is unavailable")
		end
		return blocker:isEnabled()
	end, debug.traceback)
	if not stop_ok or stop_result == nil or stop_result == false
		or not probe_ok or enabled_or_error ~= false then
		Logger.error(LOG,
			"%s did not settle; exact handle retained (stop=%s, enabled=%s).",
			label, tostring(stop_result), tostring(enabled_or_error))
		return false
	end
	if scrollBlocker == blocker then scrollBlocker = nil end
	return true
end

--- Mounts the shared state and dependencies.
--- @param core_state table The shared state object.
--- @param actions_mod table The actions registry module reference.
--- @return boolean initialized True only after the scroll blocker commits.
function M.init(core_state, actions_mod)
	if _state then
		if _state == core_state and _actions == actions_mod and scrollBlockerCommitted then
			Logger.warn(LOG, "M.init() called more than once — exact dependencies already active.")
			return true
		end
		Logger.error(LOG, "M.init() called with mismatched or incomplete engine ownership.")
		return false
	end
	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): core_state must be a table — module non-functional.")
		return false
	end
	if type(actions_mod) ~= "table" then
		Logger.error(LOG, "M.init(): actions_mod must be a table — module non-functional.")
		return false
	end
	Logger.start(LOG, "Initializing gestures engine dependencies…")
	if scrollBlocker and stop_scroll_blocker("Prior gesture scroll-blocker cleanup") ~= true then
		return false
	end

	-- Vital: Permanent event tap to block scroll events dynamically via flag.
	-- Dynamically calling :start() and :stop() triggers a 10s macOS Accessibility block.
	local evApi = hs.eventtap.event
	local evTypes, evProperties = evApi.types, evApi.properties
	local candidate = nil
	local created, candidate_or_error = xpcall(function()
		candidate = require("keyboard.adapters.event_tap_gate").new(
			{ evTypes.scrollWheel, evTypes.gesture },
			function(event)
				local blocking = scrollBlocker == candidate
					and scrollBlockerCommitted == true
					and isBlockingScroll == true
					-- A scroll action of this very gesture is not the fingers' scroll.
					and not EventProvenance.is_owned(event)
				-- A scroll this tap lets through is the user's native scroll or its
				-- momentum: a multi-finger gesture landing on it must not fire.
				if blocking then noteSwallowedScroll(event, evProperties)
				elseif scrollBlocker == candidate then noteNativeScroll(event, evProperties) end
				return blocking
			end
		)
		return candidate
	end, debug.traceback)
	if not created or not candidate_or_error then
		Logger.error(LOG, "Gesture scroll-blocker construction failed: %s.",
			tostring(candidate_or_error))
		return false
	end
	scrollBlocker = candidate
	scrollBlockerCommitted = false
	local started, start_result = xpcall(function()
		if type(candidate.start) ~= "function" then error("eventtap start is unavailable") end
		return candidate:start()
	end, debug.traceback)
	local probe_ok, enabled_or_error = xpcall(function()
		if type(candidate.isEnabled) ~= "function" then
			error("eventtap isEnabled is unavailable")
		end
		return candidate:isEnabled()
	end, debug.traceback)
	if not started or start_result ~= candidate or not probe_ok or enabled_or_error ~= true then
		-- An untrusted process gets a tap that never enables. Before onboarding
		-- grants Accessibility that is the expected state, and gestures start()
		-- initializes the engine again once boot has checked the permission.
		if started and probe_ok and enabled_or_error == false
			and AccessibilityPermission.is_trusted() == false then
			Logger.warn(LOG, "Gesture scroll-blocker deferred: Accessibility is not granted yet.")
		else
			Logger.error(LOG, "Gesture scroll-blocker start did not commit (start=%s, enabled=%s).",
				tostring(start_result), tostring(enabled_or_error))
		end
		stop_scroll_blocker("Gesture scroll-blocker rollback")
		return false
	end
	scrollBlockerCommitted = true
	_state   = core_state
	_actions = actions_mod
	Logger.success(LOG, "Gestures engine dependencies initialized.")
	return true
end

--- Releases an armed scroll-block (the permanent scrollBlocker eventtap keeps
--- running but its swallow decision goes back to false). Called on pause/suspend:
--- a scroll-block armed mid-gesture (3+ fingers) otherwise keeps swallowing native
--- scroll until the user lifts all fingers — a "pause = everything off" violation.
--- Idempotent and safe when nothing is armed.
--- @return boolean settled
function M.unblock_scroll()
	stopScrollBlock()
	return true
end

--- Returns whether the scroll-block is currently swallowing scroll events.
--- @return boolean
function M.is_blocking_scroll()
	return isBlockingScroll
end

--- Cancels the current gesture without committing an action.
--- This is the lifecycle boundary used when input admission closes while the
--- physical lift frame may never reach process_frame().
--- @return boolean settled
function M.cancel_current_gesture()
	resetGS()
	return true
end

--- Stops the engine and releases the scroll-blocker eventtap.
--- Must be called from gestures init.lua M.stop() so the tap is not left armed
--- across reloads (N reloads without stop → N concurrent scroll eventtaps).
--- @return boolean settled True only after the exact eventtap is disabled.
function M.stop()
	M.cancel_current_gesture()
	lastNativeScrollAt = nil
	lastScrollEndAt    = nil
	scrollPhaseSwallowed = false
	frameClock.reset()
	if stop_scroll_blocker("Gesture scroll-blocker teardown") ~= true then return false end
	_state   = nil
	_actions = nil
	Logger.done(LOG, "Gestures engine stopped.")
	return true
end

--- Whether touch frames reach this engine now: Gestures is on and not paused.
--- @return boolean
function M.receives_touches()
	return _state ~= nil and _state.enabled == true and _state.suspended ~= true
end

--- Registers a callback fired with the touches of every trackpad frame, even none.
--- Pass nil to unregister.
--- @param hook fun(touches: table)|nil
function M.set_any_touch_hook(hook)
	_any_touch_hook = hook
end

--- Forces all gesture-tracking state back to idle and clears the scroll block.
--- Called from the frame-callback error path when process_frame throws: without
--- this, a crash after startScrollBlock() leaves isBlockingScroll=true and the
--- user can never scroll again until Hammerspoon is reloaded. Idempotent.
function M.emergency_reset()
	Logger.warn(LOG, "emergency_reset() called — forcing gesture state reset and scroll unblock.")
	resetGS()
end

return M
