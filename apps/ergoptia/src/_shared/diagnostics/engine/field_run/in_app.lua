--- _shared/diagnostics/engine/field_run/in_app.lua

--- ==============================================================================
--- MODULE: In-App Field Run (Shared)
--- DESCRIPTION:
--- What the macOS and Linux field run sessions (diagnostics/engine/field_run/field_run.lua)
--- share for Débogage's « Lancer le field report »: which steps an in-app run
--- takes and why it leaves the others out, its request identifier, the
--- admission of the run, and the observer the menu watches it through.
---
--- FEATURES & RATIONALE:
--- 1. An in-app run takes the field check steps only: a guided step needs a
---    person, a timed reload ends the driver that shows the run, and the
---    other kinds (AI downloads, the diagnostics collection, the signed
---    install) are the collector's. Each is listed back with its reason.
--- 2. The run is the session's own: the caller's begin() writes the same
---    accepted, result and done files as a collector's request.
--- 3. An observer that raises is logged and never stops the run.
--- 4. A run its driver died under (a reload, a quit, a crash) is found at the
---    next start from its results folder alone, told once with the step it
---    stopped at and why, then marked reported in its done file (field report
---    2026-12-09: the window vanished and nothing was ever said).
--- ==============================================================================

local M = {}

--- The request id prefix of an in-app run, set apart from a collector's: the
--- shared protocol's in_app_prefix, which tools/test/test-field-run-protocol.cjs pins it to.
M.PREFIX = "app-"

--- Why a step of each kind is left out of an in-app run.
M.NOT_RUN = { guided = "needs_person", reload = "needs_collector" }

--- The reason of any other step left out (AI downloads, the diagnostics
--- collection, a step that needs the signed install).
M.NOT_RUN_DEFAULT = "needs_collector"

--- Splits the declared steps into the in-app run and the steps left out.
--- @param steps table The session's declared steps, in order.
--- @return table run, table not_run { {step, reason} }
function M.select(steps)
	local run, not_run = {}, {}
	for _, step in ipairs(steps) do
		if step.kind == "field_check" and not step.signed_app then
			run[#run + 1] = step
		else
			not_run[#not_run + 1] = { step = step.id, reason = M.NOT_RUN[step.kind] or M.NOT_RUN_DEFAULT }
		end
	end
	return run, not_run
end

--- Admits and starts one in-app run on a session.
--- @param session table { active, run, pending, spec, ports, results_dir(), begin(request, dir, observer) }.
--- @param observer table The run's observer.
--- @param opts table { busy = boolean (another owner holds the driver), valid_id = fn(id) -> boolean, log = fn(id) }.
--- @return table|nil run { request_id, dir, steps, not_run }, string|nil reason
function M.submit(session, observer, opts)
	if not session.active then return nil, "inactive" end
	if session.run or session.pending or opts.busy then return nil, "busy" end
	local steps, not_run = M.select(session.spec.steps)
	local request_id = M.PREFIX .. session.ports.iso_now():gsub("[^%w]", "")
	assert(opts.valid_id(request_id), "field run: the in-app request id breaks the shared rule")
	local dir = session:results_dir(request_id)
	if session.ports.exists(dir) then return nil, "duplicate_request" end
	if not session.ports.make_dir(dir) then return nil, "failed" end
	opts.log(request_id)
	session:begin({ request_id = request_id, steps = steps, deadline_seconds = session.spec.deadline_seconds.default },
		dir, observer)
	return { request_id = request_id, dir = dir, steps = steps, not_run = not_run }
end

--- The causes a run is not reported for at the next start: the person stopped
--- it themselves and saw its end in the window.
M.QUIET_CAUSES = { cancelled = true }

--- The cause of a run its driver died under without a teardown: no done file,
--- or the one the next start wrote without a cause (Session:close_interrupted).
M.LOST_CAUSE = { kind = "lost", reason = "no_teardown" }

--- The in-app run a reload, a quit or a crash cut short that nobody was told
--- about yet: the latest in-app results folder whose done file is absent, or
--- interrupted and not yet reported. The step it stopped at is the one its
--- teardown named, else the first accepted step without a result file.
--- @param ports table { list = fn(dir) -> names, read = fn(path) -> text|nil }.
--- @param results string The results folder.
--- @param files table The protocol's file names (accepted, done).
--- @param decode function text -> table|nil, never raising.
--- @return table|nil run { request_id, dir, index, step, total, kind, reason, done }
function M.interrupted_run(ports, results, files, decode)
	local latest = nil
	for _, name in ipairs(ports.list(results) or {}) do
		if name:sub(1, #M.PREFIX) == M.PREFIX and (latest == nil or name > latest) then latest = name end
	end
	if latest == nil then return nil end
	local dir = results .. "/" .. latest
	local accepted = decode(ports.read(dir .. "/" .. files.accepted))
	if type(accepted) ~= "table" or type(accepted.steps) ~= "table" then return nil end
	local done_text = ports.read(dir .. "/" .. files.done)
	local done = done_text and decode(done_text) or nil
	if done_text and type(done) ~= "table" then return nil end
	if done ~= nil and (done.interrupted ~= true or done.reported == true) then return nil end
	local cause = done and type(done.cause) == "table" and done.cause or M.LOST_CAUSE
	if M.QUIET_CAUSES[cause.kind] then return nil end
	local present = {}
	for _, name in ipairs(ports.list(dir) or {}) do present[name] = true end
	local index, step = nil, nil
	for position, id in ipairs(accepted.steps) do
		if not present[string.format("%02d_%s.json", position, tostring(id))] then
			index, step = position, id
			break
		end
	end
	-- A cause that names a step of the run wins; "none" or no name is no step
	for position, id in ipairs(accepted.steps) do
		if id == cause.step then index, step = position, id end
	end
	return { request_id = latest, dir = dir, index = index, step = step, total = #accepted.steps,
		kind = cause.kind or M.LOST_CAUSE.kind, reason = cause.reason or M.LOST_CAUSE.reason, done = done }
end

--- The done document that marks an interrupted run as reported, so it is
--- told once: the run's own done document with reported set, or, for a run
--- that has none, an interrupted one with its lost cause.
--- @param run table From M.interrupted_run.
--- @param base table { schema, pid, finished_at } for a run without a done file.
--- @return table document
function M.reported_done(run, base)
	local document = {}
	if run.done then
		for key, value in pairs(run.done) do document[key] = value end
		-- A decoded empty list would come back as an object
		if type(document.order) ~= "table" or next(document.order) == nil then document.order = base.empty_array end
	else
		document = { schema = base.schema, request_id = run.request_id, pid = base.pid, interrupted = true,
			cause = { kind = run.kind, reason = run.reason, step = run.step or "none" },
			finished_at = base.finished_at, verdicts = {}, order = base.empty_array }
	end
	document.reported = true
	return document
end

--- Takes the in-app run its driver died under from a session's folder and
--- marks its done file reported, so it is told once.
--- @param session table { spec, folder, pid, ports = { list, read, write, iso_now } }; it need not be started.
--- @param json table { encode, decode, array } of the driver's JSON codec.
--- @param logger table The driver's logger.
--- @param log string Its tag.
--- @return table|nil run From M.interrupted_run.
function M.take_interrupted(session, json, logger, log)
	local ports, spec = session.ports, session.spec
	local function decode(text)
		-- An absent file reads nil, which the protected decode refuses
		local ok, value = pcall(json.decode, text)
		return ok and value or nil
	end
	local run = M.interrupted_run({
		list = ports.list,
		read = function(path)
			local text = ports.read(path)
			return type(text) == "string" and text or nil
		end,
	}, session.folder .. "/" .. spec.files.results, spec.files, decode)
	if run == nil then return nil end
	local document = M.reported_done(run, { schema = spec.schema, pid = session.pid or 0,
		finished_at = ports.iso_now(), empty_array = json.array({}) })
	local ok, written = pcall(ports.write, run.dir .. "/" .. spec.files.done, json.encode(document) .. "\n")
	if not ok or written ~= true then
		logger.error(log, "The interrupted field run %s could not be marked reported.", run.request_id)
	end
	logger.warn(log, "In-app field run %s was cut short at step %s (%s: %s).", run.request_id,
		tostring(run.step), run.kind, run.reason)
	return run
end

--- Tells a run's observer about one event.
--- @param run table|nil The run.
--- @param event string "step_started", "step_recorded" or "finished".
--- @param on_error function fn(event, err) when the observer raised.
function M.notify(run, event, on_error, ...)
	local observer = run and run.observer
	if observer == nil or type(observer[event]) ~= "function" then return end
	local ok, err = pcall(observer[event], ...)
	if not ok then on_error(event, err) end
end

--- Gives a driver's Session class the in-app methods, so both drivers share
--- their one body: Session:submit_in_app(observer), Session:cancel_in_app() and
--- Session:notify(run, event, ...).
--- @param Session table The driver's session class.
--- @param opts table { busy = fn() -> boolean (another owner holds the driver),
---   valid_id = fn(session, id) -> boolean, cancel = fn(session, run) closing the run as
---   interrupted, logger = the driver's logger, log = its tag }.
function M.install(Session, opts)
	--- Runs the session's field check steps in-process for the menu's « Lancer
	--- le field report »: no request file, the same results; the steps left out
	--- are listed back with their reason.
	function Session:submit_in_app(observer)
		return M.submit(self, observer, {
			busy = opts.busy(),
			valid_id = function(id) return opts.valid_id(self, id) end,
			log = function(id) opts.logger.info(opts.log, "In-app field run %s requested from the menu.", id) end,
		})
	end

	--- Cancels the in-app run the person stopped: the driver closes it as
	--- interrupted, which tells the observer once.
	--- @return boolean cancelled False when no in-app run is going on.
	function Session:cancel_in_app()
		local run = self.run
		if run == nil or run.observer == nil or run.abandoned then return false end
		opts.cancel(self, run)
		opts.logger.info(opts.log, "In-app field run %s cancelled by the person.", run.request.request_id)
		return true
	end

	--- Tells the in-app run's observer about one event.
	function Session:notify(run, event, ...)
		M.notify(run, event, function(name, err)
			opts.logger.error(opts.log, "The field run observer raised on %s: %s", name, tostring(err))
		end, ...)
	end
end

return M
