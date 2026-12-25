--- diagnostics/adapters/runtime_capture_port.lua

--- ==============================================================================
--- MODULE: Owned Runtime Capture Port (Hammerspoon)
--- DESCRIPTION:
--- The production capture owner behind keyboard/adapters/runtime/owner.lua: it
--- prepares the managed physical history session over the installed-source task
--- port, starts it from the pinned capture declaration, reports its first
--- admitted stream and its loss, and stops it with exact settlement. The
--- session, the accounting mode, the privacy and pause history and the periodic
--- lease rotation are the existing physical_* modules; this adapter only drives
--- them. Required at every owned boot, the default unless `runtime = "shared"`.
---
--- FEATURES & RATIONALE:
--- 1. Pinned Declaration Only: the executable is the bundle-bound launcher, the
---    role is the installed-source stream and the requirement and limits come from
---    the pinned artifact. No caller-supplied path or argument is accepted.
--- 2. One Session Per Lua VM: the managed session is single-use by design, so a
---    second start is refused and named, never replaced silently. Changing the
---    capture takes a reload.
--- 3. Normalized Status: the policy's many internal states collapse to the three
---    the runtime owner understands (starting, admitted, stopped), so the owner
---    never depends on the history policy's vocabulary.
--- 4. Loss Is Pushed: a refusal of the session after it started reaches the owner
---    once through the registered callback; nothing retries a started session.
--- 5. Final Release: once the session is retired the native owner is asked to
---    shut down, so the launcher image and publisher lease are released.
--- 6. Acquisition Is Retried: the native owner is acquired before the session is
---    prepared. While the capture child an earlier Lua VM of this process left
---    is still ending, the module refuses with `retiring` and then reclaims that
---    owner by itself; the clock step used to fail and leave Karabiner
---    unadmitted (field reports 2026-12-08 and 2026-12-09). Only that transient
---    refusal is retried, on a timer within the runtime owner's readiness budget;
---    every other one is reported at once with its native reason. The session is
---    prepared only once the owner is held, so it stays single-use.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")

local LOG = "diagnostics.adapters.runtime_capture_port"

--- The identity refusals start() names, in the owner's own words (runtime owner REASON).
local OwnerReason = require("keyboard.adapters.runtime.owner").REASON
M.REFUSAL = {
	-- The installed runtime failed its proof: its reinstall replaces it.
	RUNTIME_IDENTITY = OwnerReason.IDENTITY_REFUSED,
	-- This copy of the app failed its own proof: only an app reinstall mends it.
	APP_IDENTITY = OwnerReason.APP_IDENTITY_REFUSED,
}

--- The native module's name of the installed runtime's identity proof; every
--- other proof it names belongs to the app bundle or its running process.
M.RUNTIME_PROOF = require("keyboard.engine.runtime_install_names").IDENTITY_PROOF.RUNTIME

--- The fields a pinned capture declaration must carry.
M.PIN_FIELDS = { "requirement", "batch_limit", "frame_limit", "history_capacity" }

--- Seconds between two acquisition attempts of the native owner.
M.ACQUIRE_RETRY_SEC = Timings.sec("adapters", "capture_acquire_retry_ms")
--- Attempts before a refused acquisition is reported as a loss. Their total stays
--- well inside the runtime owner's 30 s readiness budget.
M.ACQUIRE_ATTEMPTS = Timings.count("adapters", "capture_acquire_attempts")

local STARTING = { prepared = true, starting = true, waiting = true, suspended = true, suspending = true }

--- Validates a pinned capture declaration.
--- @param pin any Candidate declaration.
--- @return boolean valid
--- @return string|nil reason
local function validate_pin(pin)
	if type(pin) ~= "table" then return false, "the capture declaration is missing" end
	if type(pin.requirement) ~= "string" or pin.requirement == "" or pin.requirement:find("[%z\r\n]") then
		return false, "the pinned requirement is missing or malformed"
	end
	for _, name in ipairs({ "batch_limit", "frame_limit", "history_capacity" }) do
		local value = pin[name]
		if math.type(value) ~= "integer" or value < 1 then
			return false, "the pinned " .. name .. " is not a positive integer"
		end
	end
	return true
end

--- Creates the capture port.
--- @param dependencies table|nil Optional test seams: source (installed-source port with
---   available, launcher, acquire, spawn, shutdown, closed), history (prepare_managed_metrics),
---   timer (after, cancel).
--- @return table port { start, stop, status, on_lost, closed }.
function M.new(dependencies)
	dependencies = dependencies or {}
	local Source = require("layouts.adapters.installed_physical_source")
	local source = dependencies.source or Source.new()
	local history = dependencies.history or require("metrics.engine.capture.physical_history_session")
	local timer = dependencies.timer or require("core.events.timer_scheduler")
	local manager, lost_observer = nil, nil
	local lost_reported = false
	local finalized = false
	local stop_target, acquiring

	--- Tells the owner, once, that the session is gone.
	--- @param reason any Reason text.
	local function report_loss(reason)
		if lost_reported then return end
		lost_reported = true
		Logger.error(LOG, "The physical capture session was refused: %s.", tostring(reason))
		if lost_observer then
			local ok, failure = pcall(lost_observer, reason)
			if not ok then Logger.error(LOG, "The capture loss observer failed: %s.", tostring(failure)) end
		end
	end

	--- Releases the native owner once the session is retired.
	local function finalize()
		if finalized then return end
		finalized = true
		source.shutdown()
	end

	--- The one observer identity handed to the session for its stop.
	--- @param value any True once the session is retired.
	local function stop_notify(value)
		if value ~= true then return end
		finalize()
		-- Only a stop given an observer hands this function to the session
		stop_target(true)
	end

	--- Prepares and starts the managed session once the native owner is held.
	--- @param pin table Validated pinned declaration.
	--- @param launcher string Bundle-bound launcher.
	--- @return boolean started
	local function open_session(pin, launcher)
		local prepared, reason = history.prepare_managed_metrics(pin.history_capacity, report_loss, source.spawn)
		if prepared == nil then
			Logger.error(LOG, "Physical capture not started: the managed session was refused (%s).", tostring(reason))
			return false
		end
		manager = prepared
		Logger.start(LOG, "Starting the physical capture session…")
		local started, failure = manager.start({
			executable = launcher,
			arguments = { Source.STREAM_ROLE },
			requirement = pin.requirement,
			batch_limit = pin.batch_limit,
			frame_limit = pin.frame_limit,
		})
		if started ~= true then
			Logger.error(LOG, "Physical capture session did not start (%s).", tostring(failure))
			return false
		end
		Logger.success(LOG, "Physical capture session started.")
		return true
	end

	local retry_acquisition

	--- Arms the next acquisition attempt.
	--- @return boolean armed
	local function schedule_acquisition()
		local handle, committed = timer.after(M.ACQUIRE_RETRY_SEC, retry_acquisition)
		if committed ~= true then
			Logger.error(LOG, "The native capture owner's next acquisition could not be scheduled.")
			return false
		end
		acquiring.handle = handle
		return true
	end

	--- One retried acquisition; opens the session once the owner is held.
	retry_acquisition = function()
		local pending = acquiring
		if pending == nil then return end
		pending.handle = nil
		local held, why, transient = source.acquire()
		if held == true then
			acquiring = nil
			Logger.info(LOG, "The native capture owner was acquired after %d attempts.", pending.attempts + 1)
			if not open_session(pending.pin, pending.launcher) then report_loss("the physical capture did not start") end
			return
		end
		pending.attempts = pending.attempts + 1
		if transient ~= true then
			acquiring = nil
			report_loss(tostring(why))
			return
		end
		if pending.attempts >= M.ACQUIRE_ATTEMPTS then
			acquiring = nil
			report_loss(tostring(why) .. " after " .. tostring(pending.attempts) .. " attempts")
			return
		end
		if not schedule_acquisition() then
			acquiring = nil
			report_loss("the native capture owner's acquisition could not be retried")
		end
	end

	local port = {}

	--- Registers the one loss observer.
	--- @param observer function fn(reason).
	function port.on_lost(observer)
		assert(type(observer) == "function", "Invalid capture loss observer")
		lost_observer = observer
	end

	--- Prepares and starts the managed session from the pinned declaration.
	--- @param pin table { requirement, batch_limit, frame_limit, history_capacity }.
	--- @return boolean accepted
	--- @return string|nil refusal One of M.REFUSAL when the native identity proof refused.
	function port.start(pin)
		local valid, why = validate_pin(pin)
		if not valid then
			Logger.error(LOG, "Physical capture not started: %s.", why)
			return false
		end
		if manager ~= nil then
			Logger.error(LOG, "Physical capture not started: a managed session is single-use in one Lua VM; reload to restart.")
			return false
		end
		if acquiring ~= nil then
			Logger.error(LOG, "Physical capture not started: the native owner's acquisition is already pending.")
			return false
		end
		local available, unavailable = source.available()
		if not available then
			Logger.error(LOG, "Physical capture not started: the installed source is unavailable (%s).", tostring(unavailable))
			return false
		end
		local launcher, launcher_reason = source.launcher()
		if not launcher then
			Logger.error(LOG, "Physical capture not started: no launcher (%s).", tostring(launcher_reason))
			return false
		end
		-- Nothing was prepared yet: a new attempt may report its own loss.
		lost_reported = false
		local held, why, transient, code, proof = source.acquire()
		if held == true then return open_session(pin, launcher) end
		if transient ~= true then
			-- `identity`, a key of Source.ACQUIRE_REASONS: the native identity proof refused.
			if code == "identity" then
				-- Only the runtime proof is the installed runtime's (field report 2026-12-16): a bundle proof
				-- (app_signature, embedded_signature, module_signature, process_signature, launcher_image...)
				-- is this copy of the app, which a runtime reinstall cannot mend. A module that names no proof
				-- keeps the runtime's reinstall, the one fix it offered before.
				if proof ~= nil and proof ~= M.RUNTIME_PROOF then
					Logger.warn(LOG, "Physical capture not started: %s; reinstalling the application is named.", tostring(why))
					return false, M.REFUSAL.APP_IDENTITY
				end
				-- A state the user can fix: the owner offers the runtime's reinstall.
				Logger.warn(LOG, "Physical capture not started: %s; the remapping engine is offered for reinstallation.",
					tostring(why))
				-- Named in the owner's own words: one of its USER_BLOCKS reasons.
				return false, M.REFUSAL.RUNTIME_IDENTITY
			end
			Logger.error(LOG, "Physical capture not started: %s.", tostring(why))
			return false
		end
		Logger.warn(LOG, "The native capture owner is not free yet: %s; retrying every %s s.", tostring(why),
			tostring(M.ACQUIRE_RETRY_SEC))
		acquiring = { pin = pin, launcher = launcher, attempts = 1 }
		if not schedule_acquisition() then
			acquiring = nil
			return false
		end
		return true
	end

	--- Stops the session. `on_settled(true)` is delivered once it is retired.
	--- @param on_settled function|nil fn(true).
	--- @return boolean settled True only when the session is already retired.
	function port.stop(on_settled)
		assert(on_settled == nil or type(on_settled) == "function", "Invalid capture stop observer")
		if acquiring ~= nil then
			-- Nothing is held or prepared while the owner is still being acquired.
			if acquiring.handle then timer.cancel(acquiring.handle) end
			acquiring = nil
		end
		if manager == nil then return true end
		-- The session keeps one observer identity for its whole stop, while the
		-- owner retries with a new closure each time; the target follows the latest.
		if on_settled then stop_target = on_settled end
		manager.stop(on_settled and stop_notify or nil)
		if manager.retired() == true then
			finalize()
			return true
		end
		return false
	end

	--- The normalized state of the session.
	--- @return table status { state = starting|admitted|stopped }.
	function port.status()
		if acquiring ~= nil then return { state = "starting" } end
		if manager == nil then return { state = "stopped" } end
		local state = manager.status().state
		if state == "admitted" then return { state = "admitted" } end
		if STARTING[state] then return { state = "starting" } end
		return { state = "stopped" }
	end

	--- Whether the native owner released its image and publisher lease.
	--- @return boolean closed
	function port.closed() return source.closed() end

	return port
end

return M
