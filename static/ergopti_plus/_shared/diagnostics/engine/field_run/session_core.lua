--- _shared/diagnostics/engine/field_run/session_core.lua

--- ==============================================================================
--- MODULE: Field Run Session Core
--- DESCRIPTION:
--- The parts of the field run session both Lua drivers run the same way: the
--- declaration's name lists, the request admission, the session object, the
--- request queue and handling, the start's folder preparation and readiness
--- receipt, the step sequence with its fresh turn between steps, and the done
--- marker.
---
--- FEATURES & RATIONALE:
--- 1. One copy on both Lua drivers: the macOS and Linux field runs each spelled
---    these. Each driver keeps what differs (its folder watcher, its document
---    publication, its steps and its terminal coordinator) and passes it in.
--- 2. install() adds the methods to the driver's Session class, as the in-app
---    run does (diagnostics/engine/field_run/in_app.lua).
--- 3. Nothing here touches a file: every read, write and timer is a port.
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}





-- ===========================
-- ===========================
-- ======= 1/ Requests =======
-- ===========================
-- ===========================

local function is_integer(value)
	return type(value) == "number" and value == value and value % 1 == 0
end

--- The set of a nonempty list of plain, distinct names.
--- @param list any The declared list.
--- @param where string What it is, for the error.
--- @param raise function raise(message) stops the declaration's validation.
--- @return table set name -> true
function M.name_set(list, where, raise)
	if type(list) ~= "table" or #list == 0 then raise(where .. " must be a nonempty list") end
	local set = {}
	for _, item in ipairs(list) do
		if type(item) ~= "string" or not item:match("^[%w_]+$") or set[item] then
			raise(where .. " holds an invalid or duplicate name")
		end
		set[item] = true
	end
	return set
end

--- Admits one request text.
--- @param spec table Validated declaration.
--- @param text any Raw request bytes.
--- @param rules table { is_request_id(value) -> boolean, allowed_key(key) -> boolean, all_steps }.
--- @return table|nil request { request_id, steps = { step declarations }, deadline_seconds }
--- @return string|nil reason A declared refusal reason.
--- @return string|nil echoed_id The request's own valid identifier, when it had one.
function M.parse_request(spec, text, rules)
	if type(text) ~= "string" or #text == 0 or #text > spec.max_request_bytes then return nil, "malformed" end
	local ok, request = pcall(Json.decode, text)
	if not ok or type(request) ~= "table" then return nil, "malformed" end
	local echoed = rules.is_request_id(request.request_id) and request.request_id or nil
	for key in pairs(request) do
		if not rules.allowed_key(key) then return nil, "malformed", echoed end
	end
	if request.schema ~= spec.schema or not echoed or type(request.steps) ~= "table" or #request.steps == 0 then
		return nil, "malformed", echoed
	end
	local deadline = request.deadline_seconds
	if deadline == nil then deadline = spec.deadline_seconds.default end
	if not is_integer(deadline) or deadline < spec.deadline_seconds.min or deadline > spec.deadline_seconds.max then
		return nil, "bad_deadline", echoed
	end
	local names, seen = {}, {}
	for _, name in ipairs(request.steps) do
		if type(name) ~= "string" or seen[name] then return nil, "malformed", echoed end
		seen[name] = true
		names[#names + 1] = name
	end
	local steps = {}
	if #names == 1 and names[1] == rules.all_steps then
		for _, step in ipairs(spec.steps) do steps[#steps + 1] = step end
	else
		for _, name in ipairs(names) do
			if not spec.step_by_id[name] then return nil, "unknown_step", echoed end
		end
		-- Declaration order, whatever order the request lists them in.
		for _, step in ipairs(spec.steps) do
			if seen[step.id] then steps[#steps + 1] = step end
		end
	end
	return { request_id = echoed, steps = steps, deadline_seconds = deadline }
end





-- ==========================
-- ==========================
-- ======= 2/ Session =======
-- ==========================
-- ==========================

--- Creates one session of a driver's Session class; it publishes nothing until start().
--- @param Session table The driver's Session class.
--- @param opts table { spec, folder, pid, ports, reload_ms? }; reload_ms is the duration of the
---   reload the driver's boot completed, nil when it follows none.
--- @return table session
function M.new(Session, opts)
	assert(type(opts) == "table" and type(opts.spec) == "table", "field run needs its declaration")
	assert(type(opts.folder) == "string" and opts.folder:sub(1, 1) == "/", "field run needs an absolute folder")
	assert(type(opts.pid) == "number" and opts.pid > 0, "field run needs this process id")
	assert(type(opts.ports) == "table", "field run needs its ports")
	assert(opts.reload_ms == nil or (type(opts.reload_ms) == "number" and opts.reload_ms >= 0),
		"field run needs a reload duration of zero or more milliseconds")
	return setmetatable({ spec = opts.spec, folder = opts.folder, pid = opts.pid, ports = opts.ports,
		reload_ms = opts.reload_ms, started = false, active = false, watcher = nil, pending = nil, run = nil }, Session)
end

--- Adds the shared methods to a driver's Session class.
--- @param Session table The driver's Session class.
--- @param hooks table { parse(session, text) -> request|nil, reason, echoed; busy(session) -> boolean;
---   publish_done(session, path, document) -> boolean; publish_ready(session, document) -> boolean;
---   after_finish(run)|nil; logger; log; driver }.
function M.install(Session, hooks)
	local logger, log = hooks.logger, hooks.log

	--- Opens a start: marks it started, prepares the folder, closes an
	--- interrupted run unless a timed reload suspended one, and drops a request
	--- an earlier session left.
	--- @param folder_error string The error a folder that cannot be created raises.
	--- @return table|nil resumed The run a timed reload suspended.
	function Session:open_start(folder_error)
		if self.started then error("the field run session cannot be started twice", 3) end
		self.started = true
		if not self.ports.make_dir(self:path("results")) then error(folder_error, 0) end
		local resumed = self:take_resume()
		if not resumed then self:close_interrupted() end
		-- A request left from an earlier session was written for a driver that is gone.
		if self.ports.exists(self:path("request")) then
			logger.warn(log, "A stale field run request was left by an earlier session; removed.")
			self.ports.remove(self:path("request"))
		end
		return resumed
	end

	--- Ends a start once the folder is watched: publishes the readiness receipt
	--- last, then goes on with the run a timed reload suspended.
	--- @param resumed table|nil
	function Session:close_start(resumed)
		self.active = true
		local ids = {}
		for _, step in ipairs(self.spec.steps) do ids[#ids + 1] = step.id end
		if not hooks.publish_ready(self, { schema = self.spec.schema, driver = hooks.driver, pid = self.pid,
			steps = Json.array(ids) }) then
			error("the field run readiness file could not be written", 0)
		end
		if resumed then
			self.pending = self.ports.after(0, function()
				self.pending = nil
				if self.active then self:resume(resumed) end
			end)
		end
	end

	--- Defers one request out of the watcher callback.
	function Session:queue_request()
		self.pending = self.ports.after(0, function()
			self.pending = nil
			if self.active then self:handle() end
		end)
	end

	--- Consumes and admits one request, then starts its run.
	--- @return boolean started
	function Session:handle()
		local request_path = self:path("request")
		if not self.ports.exists(request_path) then return false end
		local text = self.ports.read(request_path)
		if not self.ports.remove(request_path) then
			self:refuse(nil, "failed")
			return false
		end
		local request, reason, echoed = hooks.parse(self, text)
		if not request then
			self:refuse(echoed, reason)
			return false
		end
		if self.run or hooks.busy(self) then
			self:refuse(request.request_id, "busy")
			return false
		end
		local dir = self:results_dir(request.request_id)
		if self.ports.exists(dir) then
			self:refuse(request.request_id, "duplicate_request")
			return false
		end
		if not self.ports.make_dir(dir) then
			self:refuse(request.request_id, "failed")
			return false
		end
		return self:begin(request, dir)
	end

	--- Runs continue on a fresh turn: a step that settles at once must not grow
	--- the stack by one frame per step. The timer is the run's until it fires.
	--- @param run table The running run.
	--- @param continue function
	function Session:next_turn(run, continue)
		local handle
		handle = self.ports.after(0, function()
			if handle then run.timers[handle] = nil end
			continue()
		end)
		if handle then run.timers[handle] = true end
	end

	--- Runs the steps of the current run from one index on, then the
	--- configuration guard; an abandoned run stops at its next step.
	--- @param first integer Index of the first step to run.
	function Session:advance(first)
		local run = self.run
		local function next_step(index)
			if run == nil or run.abandoned then return end
			local step = run.request.steps[index]
			if step == nil then return self:guard(index) end
			self:run_step(index, step, function() self:next_turn(run, function() next_step(index + 1) end) end)
		end
		next_step(first)
	end

	--- Publishes the done marker and frees the session for the next request.
	--- @return boolean finished
	function Session:finish()
		local run, spec = self.run, self.spec
		local counts = {}
		for _, verdict in pairs(run.verdicts) do counts[verdict] = (counts[verdict] or 0) + 1 end
		local written = hooks.publish_done(self, run.dir .. "/" .. spec.files.done, {
			schema = spec.schema, request_id = run.request.request_id, pid = self.pid, interrupted = false,
			started_at = run.started_at, finished_at = self.ports.iso_now(),
			elapsed_ms = math.floor(self.ports.now_ms() - run.started_ms),
			verdicts = run.verdicts, counts = counts, order = Json.array(run.order),
		})
		self.ports.remove(self:path("running"))
		self.run = nil
		self:notify(run, "finished", { request_id = run.request.request_id, interrupted = false }, run.dir)
		if written then
			logger.success(log, "Field run %s finished.", run.request.request_id)
		else
			logger.error(log, "Field run %s finished, but its done marker was not written.", run.request.request_id)
		end
		if hooks.after_finish then hooks.after_finish(run) end
		return written
	end
end

return M
