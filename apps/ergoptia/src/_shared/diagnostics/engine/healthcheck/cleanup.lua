--- _shared/diagnostics/engine/healthcheck/cleanup.lua

--- ==============================================================================
--- MODULE: Diagnostic Cleanup Receipts
--- DESCRIPTION:
--- Keeps cancelled actors reachable until their own native settlement receipts.
--- Refresh and export observe cleanup separately from the sticky business result.
--- ==============================================================================

local M = {}

--- Reobserves current and archived actors without changing a business result.
--- @param session table Diagnostics session with its exact probe owners.
function M.refresh(session)
	if session.probes and session.probes.refresh_cleanup then session.probes.refresh_cleanup() end
	local history = session.probe_history or {}
	local rows = {}
	for _, cohort in ipairs(history) do
		if cohort.run and cohort.run.refresh_cleanup then cohort.run.refresh_cleanup() end
		if cohort.run and cohort.run.has_pending_cleanup and cohort.run.has_pending_cleanup() == false then
			cohort.run = nil
		end
		rows[#rows + 1] = { probes = cohort.probes }
	end
	session.snapshot.retired_probes = rows
end

--- Requests cancellation, retaining the actor and its exact observed result.
--- @param session table Diagnostics session.
function M.cancel(session)
	local run = session.probes
	if run then
		run.cancel()
		if run.refresh_cleanup then run.refresh_cleanup() end
	end
	-- Refreshed cohorts keep their exact actors until physical settlement too.
	for _, cohort in ipairs(session.probe_history or {}) do
		if cohort.run then
			cohort.run.cancel()
			if cohort.run.refresh_cleanup then cohort.run.refresh_cleanup() end
		end
	end
	for id, result in pairs(session.snapshot.probes) do
		if result.state == "pending" then
			local observed = run and run.results and run.results[id]
			session.snapshot.probes[id] = observed or { state = "cancelled", cleanup = "pending" }
			if session.snapshot.probes[id].cleanup == nil then session.snapshot.probes[id].cleanup = "pending" end
		end
	end
	M.refresh(session)
end

--- A settled business result can still retain exact native cleanup debt: retries
--- the probe's capabilities without finishing or publishing it again.
--- @param run table The probe run.
--- @param id string Probe id.
--- @param actor table|nil What the probe body returned.
--- @param cancel_timer function The host's timer cancellation, true once released.
--- @param refused function Receives the error of an actor that raised.
--- @return table|nil released The watchdog handle released now.
function M.retry(run, id, actor, cancel_timer, refused)
	if actor and type(actor.cancel) == "function" then
		local ok, err = pcall(actor.cancel)
		if not ok then refused(err) end
	end
	local retained = run.watchdogs[id]
	if not retained then return nil end
	local ok, acknowledged = pcall(cancel_timer, retained)
	if not (ok and acknowledged == true) then return nil end
	if run.watchdogs[id] == retained then run.watchdogs[id] = nil end
	return retained
end

--- Archives a cancelled cohort before the host replaces its snapshot.
--- @param session table Diagnostics session.
function M.archive(session)
	if not session.probes then return end
	M.cancel(session)
	session.probe_history = session.probe_history or {}
	session.probe_history[#session.probe_history + 1] = { run = session.probes, probes = session.snapshot.probes }
	session.probes = nil
	M.refresh(session)
end

return M
