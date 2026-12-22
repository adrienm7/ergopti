--- core/ui/adapters/ax_caret_observer.lua

--- ==============================================================================
--- MODULE: Accessibility Caret Observer
--- DESCRIPTION:
--- Tells the tooltip that the caret of the focused field moved, from the
--- AXSelectedTextChanged notification the application posts itself, so a
--- visible tooltip follows the caret without polling Accessibility.
---
--- FEATURES & RATIONALE:
--- 1. One owner: a single native observer exists at a time, for the application
---    of the last tooltip. Watching another application stops the previous one
---    first, and one whose stop was refused blocks its replacement.
--- 2. The focused element is watched, not the application element: Chromium
---    posts the notification on the field it belongs to, and no Apple document
---    promises that an application element receives those of its descendants.
--- 3. Bounded: moves fold into one callback per [tooltip]
---    caret_follow_min_interval_ms, always run from a timer, so the event tap's
---    waiting keys are served first.
--- 4. Released: registering costs a message to the application, and tooltips
---    show and hide with nearly every word, so the observer outlives a hide; it
---    is stopped once no tooltip came back for caret_layer_memory_ms.
--- ==============================================================================

local M = {}
local hs = hs
local Logger = require("core.logger.engine.logger")
local LOG = "ax_caret_observer"
local AXResponsiveness = require("onboarding.adapters.accessibility_permission")
local Timings = require("core.timing.engine.timings")

local NOTIFICATION = "AXSelectedTextChanged"

-- The live watch: { pid, element, observer, on_move }, or nil.
local _watch = nil
-- An observer whose stop was refused, kept reachable and retried.
local _debt = nil
-- The field whose application refused the notification: { pid, element }. It is
-- not asked again on every render.
local _refused = nil
-- Pending timers, retained here: Hammerspoon collects an unreferenced one.
local _flush_timer = nil
local _release_timer = nil
local _last_flush_ms = nil




-- =============================================
-- =============================================
-- ======= 1/ Native Ownership =================
-- =============================================
-- =============================================

--- The clock of the caret readers.
--- @return number milliseconds Monotonic now.
function M.now_ms()
	return hs.timer.absoluteTime() / 1e6
end

--- Stops a retained timer.
--- @param timer userdata|table|nil
local function cancel(timer)
	if timer then pcall(function() timer:stop() end) end
end

--- Stops the observer whose stop was refused earlier.
--- @return boolean settled
local function settle_debt()
	if not _debt then return true end
	local stopped, result = pcall(function() return _debt:stop() end)
	if not stopped or result == false then return false end
	_debt = nil
	return true
end

--- Stops the live watch and its pending callback.
--- @return boolean stopped False when the native observer refused to stop.
function M.stop()
	cancel(_flush_timer)
	cancel(_release_timer)
	_flush_timer, _release_timer = nil, nil
	local watch = _watch
	_watch = nil
	if watch then
		-- A watch starts only once every earlier observer stopped, so the debt slot
		-- is free here.
		_debt = watch.observer
		if not settle_debt() then
			Logger.error(LOG, "The caret observer of PID %s refused to stop; no other one starts until it does.",
				tostring(watch.pid))
			return false
		end
		Logger.done(LOG, "Caret observer of PID %s stopped.", tostring(watch.pid))
	end
	return settle_debt()
end




-- =============================================
-- =============================================
-- ======= 2/ Coalescing =======================
-- =============================================
-- =============================================

--- Runs the listener for the newest caret move of the live watch.
local function flush()
	_flush_timer = nil
	local watch = _watch
	if not watch then return end
	_last_flush_ms = M.now_ms()
	local ok, err = xpcall(function() watch.on_move(watch.pid, watch.element) end, debug.traceback)
	if not ok then Logger.error(LOG, "The caret move listener failed: %s.", tostring(err)) end
end

--- Schedules one flush, at the bounded rate. Moves inside the window fold into it.
local function on_notification()
	if _flush_timer then return end
	local wait_ms = 0
	if _last_flush_ms then
		wait_ms = math.max(0, Timings.ms("tooltip", "caret_follow_min_interval_ms") - (M.now_ms() - _last_flush_ms))
	end
	_flush_timer = hs.timer.doAfter(wait_ms / 1000, flush)
end




-- =============================================
-- =============================================
-- ======= 3/ Public API =======================
-- =============================================
-- =============================================

--- Watches the caret of one focused field, replacing the previous watch. A
--- field already watched costs nothing.
--- @param pid number The application's process.
--- @param element userdata|table Its focused text element.
--- @param on_move function Receives (pid, element), at the bounded rate.
--- @return boolean watching
function M.watch(pid, element, on_move)
	assert(type(pid) == "number" and element ~= nil and type(on_move) == "function",
		"a caret watch needs a process, an element and a listener")
	cancel(_release_timer)
	_release_timer = nil
	if _watch and _watch.pid == pid and _watch.element == element then
		_watch.on_move = on_move
		return true
	end
	if _refused and _refused.pid == pid and _refused.element == element then return false end
	if not M.stop() then return false end

	Logger.trace(LOG, "Watching the caret of PID %s…", tostring(pid))
	local observer = nil
	local ok, err = pcall(function()
		observer = assert(hs.axuielement.observer.new(pid), "no observer was created")
		observer:callback(function()
			if _watch and _watch.observer == observer then on_notification() end
		end)
		observer:addWatcher(element, NOTIFICATION)
		observer:start()
		assert(observer:isRunning() == true, "the observer did not start")
	end)
	if not ok then
		_refused = { pid = pid, element = element }
		_debt = observer
		if tostring(err):find(AXResponsiveness.UNANSWERED_ERROR, 1, true) then AXResponsiveness.mark_unanswered(pid) end
		Logger.debug(LOG, "PID %s announces no caret move (%s); its tooltip keeps the place it was drawn at.",
			tostring(pid), tostring(err))
		if not settle_debt() then Logger.error(LOG, "A refused caret observer could not be stopped.") end
		return false
	end
	_refused = nil
	_watch = { pid = pid, element = element, observer = observer, on_move = on_move }
	Logger.done(LOG, "Caret of PID %s watched.", tostring(pid))
	return true
end

--- Tells that no tooltip is on screen: the watch is kept for the next one, and
--- stopped when none comes within [tooltip] caret_layer_memory_ms.
function M.idle()
	cancel(_flush_timer)
	_flush_timer = nil
	if not _watch or _release_timer then return end
	_release_timer = hs.timer.doAfter(Timings.sec("tooltip", "caret_layer_memory_ms"), function()
		_release_timer = nil
		M.stop()
	end)
end

--- The process whose caret is watched, for tests and diagnostics.
--- @return number|nil pid
function M.watched_pid()
	return _watch and _watch.pid or nil
end

return M
