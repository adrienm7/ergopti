--- keyboard/engine/runtime/install_progress.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Progress
--- DESCRIPTION:
--- The one state of the remap engine install the user watches (field report
--- 2026-12-16, release 1.2.0: « l'installation du moteur de remappage se fait
--- en arrière-plan, on n'a aucune information de l'état d'avancement »). The
--- artifact download, the administrator install, the driver activation and
--- the driver approval each ran in a task callback that only logged; the user
--- saw nothing until a final dialog, or nothing at all.
---
--- FEATURES & RATIONALE:
--- 1. Closed Steps: every part of the install reports one of STEPS, in order,
---    so the window, the menu bar and the Tap-Holds title name the same step
---    with the same « step N of M » across the reloads between the parts.
--- 2. One Session At A Time: a part begins a session on its first step and
---    ends it with done, failed, cancelled or released (its share finished,
---    the next part is the user's choice). A second origin while one runs is
---    refused and logged, never merged.
--- 3. Observers, Not Calls: the adapters report through a reporter; the
---    presenter (keyboard/ui/runtime_install_progress.lua) subscribes. A
---    throwing observer is logged and the others still hear the event.
--- 4. Pure: no hs.* here, so every transition is tested with fakes.
--- 5. Actions Inside A Step: a part may note what it does inside its step (the
---    administrator password, the file copy, the services), so the window's
---    step log shows the current action, not only the step (field report
---    2026-12-18: an empty log area under « Préparation… »).
--- 6. Hand-Over: a part that the next one continues without a break (the
---    install, then the in-place admission, then the driver approval it may
---    wait for) hands its session over instead of ending it, so the window and
---    its step log stay one (field report 2026-12-21).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Names = require("keyboard.engine.runtime_install_names")

local LOG = "remap.install_progress"

--- The steps the user sees, in the order the install takes them.
M.STEPS = { "download", "verify", "install", "activate", "approval" }

--- The actions a step may note inside itself, held once in _shared.
M.NOTES = Names.NOTE
local NOTE_NAMES = {}
for _, name in pairs(M.NOTES) do NOTE_NAMES[name] = true end

--- The outcomes a note reports.
M.NOTE_OUTCOMES = { running = true, done = true, failed = true }

--- Each step's position in M.STEPS.
M.STEP_INDEX = {}
for index, step in ipairs(M.STEPS) do M.STEP_INDEX[step] = index end

--- The parts that report, held once in _shared.
M.ORIGIN = Names.ORIGIN

--- The kinds of event observers receive, held once in _shared.
M.EVENT = Names.EVENT

local _session = nil
local _observers = {}




-- =====================================
-- =====================================
-- ======= 1/ Internal Helpers =========
-- =====================================
-- =====================================

--- Tells every observer one event.
--- @param event table The event, copied for each observer.
local function publish(event)
	for _, observer in ipairs(_observers) do
		local copy = {}
		for key, value in pairs(event) do copy[key] = value end
		local called, failure = pcall(observer, copy)
		if not called then Logger.error(LOG, "An install progress observer failed: %s.", tostring(failure)) end
	end
end

--- Builds the event of the current session.
--- @param kind string One of M.EVENT.
--- @return table event
local function event_of(kind)
	return {
		kind = kind,
		origin = _session.origin,
		step = _session.step,
		index = M.STEP_INDEX[_session.step],
		total = #M.STEPS,
		transfer = _session.transfer,
		retry = _session.retry,
	}
end

--- Checks a step name and its transfer.
--- @param step any Candidate step.
--- @param info any Candidate { path, bytes }.
--- @return boolean valid
local function valid_step(step, info)
	if M.STEP_INDEX[step] == nil then return false end
	if info == nil then return true end
	return type(info) == "table" and type(info.path) == "string" and info.path ~= ""
		and math.type(info.bytes) == "integer" and info.bytes > 0
end

--- Ends the current session with one terminal event.
--- @param kind string Terminal event kind.
--- @param fields table|nil Extra fields of the event.
local function close(kind, fields)
	local event = event_of(kind)
	for key, value in pairs(fields or {}) do event[key] = value end
	_session = nil
	publish(event)
end




-- ===============================
-- ===============================
-- ======= 2/ Public API =========
-- ===============================
-- ===============================

--- Subscribes an observer to every event.
--- @param observer function fn(event).
--- @return function unsubscribe
function M.subscribe(observer)
	assert(type(observer) == "function", "install_progress.subscribe(): an observer function is required")
	_observers[#_observers + 1] = observer
	return function()
		for index, candidate in ipairs(_observers) do
			if candidate == observer then
				table.remove(_observers, index)
				return
			end
		end
	end
end

--- The running session, or nil when no install part runs.
--- @return table|nil current { origin, step, index, total }.
function M.current()
	if not _session then return nil end
	return { origin = _session.origin, step = _session.step, index = M.STEP_INDEX[_session.step], total = #M.STEPS }
end

--- Moves the session of an origin to a step, beginning it when none runs.
--- @param origin string Who reports (artifact_fetch, install, driver_update, approval).
--- @param step string One of M.STEPS, never one before the current one.
--- @param info table|nil { path, bytes } of a download the presenter measures.
--- @param retry function|nil fn() the failure offers as « Retry ».
--- @return boolean accepted
function M.step(origin, step, info, retry)
	if type(origin) ~= "string" or origin == "" or not valid_step(step, info)
		or (retry ~= nil and type(retry) ~= "function") then
		Logger.error(LOG, "Install progress step refused: origin %s, step %s.", tostring(origin), tostring(step))
		return false
	end
	if _session and _session.origin ~= origin and _session.successor == origin then
		-- The running part yielded to this one: the same window and step log go on.
		Logger.info(LOG, "Remap engine install passed from %s to %s.", _session.origin, origin)
		_session.origin, _session.successor, _session.retry = origin, nil, nil
	end
	if _session and _session.origin ~= origin then
		Logger.error(LOG, "Install progress step %s of %s refused: %s is still running.", step, origin,
			_session.origin)
		return false
	end
	if _session and M.STEP_INDEX[step] < M.STEP_INDEX[_session.step] then
		Logger.error(LOG, "Install progress step %s of %s refused: the session is already at %s.", step, origin,
			_session.step)
		return false
	end
	if not _session then
		_session = { origin = origin }
		Logger.start(LOG, "Remap engine install (%s) shown to the user from step %s…", origin, step)
	end
	_session.step = step
	_session.transfer = info
	_session.retry = retry or _session.retry
	Logger.info(LOG, "Remap engine install (%s) at step %d/%d: %s.", origin, M.STEP_INDEX[step], #M.STEPS, step)
	publish(event_of(M.EVENT.STEP))
	return true
end

--- Notes one action inside the current step of an origin's session.
--- @param origin string The origin that began the session.
--- @param note string One of M.NOTES.
--- @param outcome string running, done or failed.
--- @return boolean accepted
function M.note(origin, note, outcome)
	if not NOTE_NAMES[note] or not M.NOTE_OUTCOMES[outcome] then
		Logger.error(LOG, "Install progress note refused: note %s, outcome %s.", tostring(note), tostring(outcome))
		return false
	end
	if not _session or _session.origin ~= origin then
		Logger.debug(LOG, "Install progress note %s of %s ignored: no session of its own.", note, tostring(origin))
		return false
	end
	Logger.info(LOG, "Remap engine install (%s) action %s: %s.", origin, note, outcome)
	local event = event_of(M.EVENT.NOTE)
	event.note, event.outcome = note, outcome
	publish(event)
	return true
end

--- Ends the session of an origin. A part that never reported a step has no
--- session: its caller tells the user itself, so nothing is published.
--- @param origin string The origin that began the session.
--- @param outcome string done, failed, cancelled or released.
--- @param reason string|nil Stable reason of a failure.
--- @param detail string|nil What the failure names.
--- @return boolean closed
function M.finish(origin, outcome, reason, detail)
	if not _session or _session.origin ~= origin then
		Logger.debug(LOG, "Install progress of %s ended (%s) without a session.", tostring(origin), tostring(outcome))
		return false
	end
	if outcome == M.EVENT.DONE then
		Logger.success(LOG, "Remap engine install (%s) finished.", origin)
		close(M.EVENT.DONE)
	elseif outcome == M.EVENT.RELEASED then
		Logger.success(LOG, "Remap engine install (%s) finished its part at step %s.", origin, _session.step)
		close(M.EVENT.RELEASED)
	elseif outcome == M.EVENT.CANCELLED then
		Logger.warn(LOG, "Remap engine install (%s) cancelled by the user at step %s.", origin, _session.step)
		close(M.EVENT.CANCELLED)
	elseif outcome == M.EVENT.FAILED then
		-- The part that failed logs its own failure at its own level (the owned
		-- runtime reports an offline first-start fetch as unavailable, a warning);
		-- an ERROR here turned an offline launch into a failed boot.
		Logger.warn(LOG, "Remap engine install (%s) failed at step %s (%s): %s", origin, _session.step,
			tostring(reason), tostring(detail))
		close(M.EVENT.FAILED, { reason = reason, detail = detail })
	else
		error("install_progress.finish(): unknown outcome " .. tostring(outcome), 2)
	end
	return true
end

--- Hands the running session of an origin to the part that continues it,
--- publishing nothing: the same window, step and step log go on, and the first
--- origin's later reports are ignored (field report 2026-12-21: the in-place
--- admission after the install was only in the menu bar and the Tap-Holds title).
--- @param origin string The origin that began the session.
--- @param successor string The origin that continues it.
--- @return boolean handed False when no session of the origin runs.
function M.hand_over(origin, successor)
	assert(type(successor) == "string" and successor ~= "" and successor ~= origin,
		"install_progress.hand_over(): a different successor is required")
	if not _session or _session.origin ~= origin then
		Logger.debug(LOG, "Install progress hand-over of %s to %s ignored: no session of its own.", tostring(origin),
			successor)
		return false
	end
	Logger.info(LOG, "Remap engine install (%s) continues as %s at step %s.", origin, successor, _session.step)
	_session.origin, _session.successor = successor, nil
	return true
end

--- Lets a later part take the running session over with its first step, so a
--- part that waits (the in-place admission) does not refuse the one it may
--- start (the driver approval watch). Until then the origin still reports.
--- @param origin string The origin that began the session.
--- @param successor string The origin whose first step takes the session over.
--- @return boolean accepted False when no session of the origin runs.
function M.yield_to(origin, successor)
	assert(type(successor) == "string" and successor ~= "" and successor ~= origin,
		"install_progress.yield_to(): a different successor is required")
	if not _session or _session.origin ~= origin then
		Logger.debug(LOG, "Install progress yield of %s to %s ignored: no session of its own.", tostring(origin),
			successor)
		return false
	end
	_session.successor = successor
	return true
end

--- A reporter bound to one origin, the shape the adapters take as their
--- optional `progress` port.
--- @param origin string Who reports.
--- @param retry function|nil fn() a failure offers as « Retry ».
--- @return table reporter { step(step, info), note(note, outcome), done(), failed(reason, detail), cancelled(),
---   released() }.
function M.reporter(origin, retry)
	assert(type(origin) == "string" and origin ~= "", "install_progress.reporter(): an origin is required")
	assert(retry == nil or type(retry) == "function", "install_progress.reporter(): retry must be a function")
	return {
		step = function(step, info) return M.step(origin, step, info, retry) end,
		note = function(note, outcome) return M.note(origin, note, outcome) end,
		done = function() return M.finish(origin, M.EVENT.DONE) end,
		failed = function(reason, detail) return M.finish(origin, M.EVENT.FAILED, reason, detail) end,
		cancelled = function() return M.finish(origin, M.EVENT.CANCELLED) end,
		released = function() return M.finish(origin, M.EVENT.RELEASED) end,
	}
end

--- Checks an adapter's optional progress port.
--- @param progress any Candidate reporter.
--- @param owner string Module name for the error.
function M.check_reporter(progress, owner)
	if progress == nil then return end
	assert(type(progress) == "table", "Invalid " .. owner .. " port: progress")
	for _, name in ipairs({ "step", "done", "failed", "cancelled", "released" }) do
		assert(type(progress[name]) == "function", "Invalid " .. owner .. " progress port: " .. name)
	end
	-- Notes are optional: a part without actions inside its steps reports none.
	assert(progress.note == nil or type(progress.note) == "function", "Invalid " .. owner .. " progress port: note")
end

return M
