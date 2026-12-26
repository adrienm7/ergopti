--- tests/support/diagnostics/field_run_transcript.lua

--- ==============================================================================
--- MODULE: Field Run Transcript Fixture (macOS)
--- DESCRIPTION:
--- A field run world that writes one ordered transcript of everything the
--- engine does: each log line with its level and each call of a port that
--- changes something. A test reads the transcript to state what a run promises.
--- The declaration is a small valid one, so each case can change one field.
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}

M.FOLDER = "/clone/build/fr"

local ENGINE = "diagnostics.engine.field_run.field_run"
local LEVELS = { "start", "success", "info", "warn", "error", "debug", "evidence", "trace", "done" }

--- A small valid declaration: a plain check, a download, a reload.
--- @return table
function M.declaration()
	return {
		schema = 1, folder = "build/fr",
		files = { ready = "ready.json", request = "request.json", refused = "refused.json",
			running = "running.json", results = "results", accepted = "accepted.json",
			done = "done.json", resume = "resume.json" },
		max_request_bytes = 4096, request_id_pattern = "^[A-Za-z0-9_-]{1,64}$",
		deadline_seconds = { min = 10, default = 1000, max = 1000 }, log_window_max_lines = 3,
		verdicts = { "pass", "fail", "skip", "timeout", "needs_person", "needs_typing" },
		reasons = { "malformed", "unknown_step", "bad_deadline", "busy", "duplicate_request", "failed" },
		guided = { prompt = "prompt.json", answer = "answer.json", poll_seconds = 2 },
		guard_step = "config_guard",
		steps = {
			{ id = "alpha", kind = "field_check", check = "lease", deadline_seconds = 45 },
			{ id = "pull", kind = "ai", deadline_seconds = 60, progress_max_seconds = 200 },
			{ id = "again", kind = "reload", deadline_seconds = 30 },
		},
	}
end

--- Loads a fresh engine whose log lines go to `events`.
--- @param events table
--- @return table FieldRun
function M.load(events)
	local logger = {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, format, ...)
			events[#events + 1] = level .. " " .. string.format(format, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded[ENGINE] = nil
	return require(ENGINE)
end

local function relative(path)
	return (path:gsub("^" .. M.FOLDER:gsub("%-", "%%-") .. "/", ""))
end

local function add_files(world, ports)
	local function note(text) world.events[#world.events + 1] = text end
	function ports.read(path)
		if world.files[path] == nil then return nil, "absent" end
		return world.files[path], "ok"
	end
	function ports.write(path, text)
		note("write " .. relative(path))
		if world.refuse_write and path:find(world.refuse_write, 1, true) then return false end
		world.files[path] = text
		return true
	end
	function ports.remove(path)
		note("remove " .. relative(path))
		if world.refuse_remove and path:find(world.refuse_remove, 1, true) then return false end
		world.files[path] = nil
		return true
	end
	function ports.exists(path) return world.files[path] ~= nil end
	function ports.make_dir(path)
		if world.refuse_dir and path:find(world.refuse_dir, 1, true) then return false end
		return true
	end
	function ports.list() return {} end
end

local function add_clock(world, ports)
	local function note(text) world.events[#world.events + 1] = text end
	function ports.after(seconds, callback)
		if world.refuse_after then return nil, false end
		world.armed = world.armed + 1
		local timer = { id = world.armed, at = world.now + seconds * 1000, seconds = seconds, callback = callback }
		world.timers[#world.timers + 1] = timer
		if seconds > 0 then note(string.format("after %g", seconds)) end
		return timer, true
	end
	function ports.cancel(timer)
		timer.cancelled = true
		note(string.format("cancel %g", timer.seconds))
		return true
	end
	function ports.now_ms() return world.now end
	function ports.iso_now() return "T" .. world.now end
	function ports.progress_mark() return world.mark end
end

local function add_driver(world, ports)
	local function note(text) world.events[#world.events + 1] = text end
	function ports.watch(folder, callback)
		world.watched, world.deliver = folder, callback
		local watcher = {}
		function watcher:start() note("watch start"); return world.watch_start == nil and self or world.watch_start end
		function watcher:stop()
			note("watch stop")
			if world.watch_stop == "raise" then error("stuck", 0) end
			return world.watch_stop == nil and self or world.watch_stop
		end
		if world.no_watcher then return nil end
		return watcher
	end
	function ports.log_ring() return { table.unpack(world.ring) } end
	function ports.config_snapshot()
		if world.snapshot_raises then error("unreadable", 0) end
		return { tag = "snapshot" }
	end
	function ports.config_restore()
		note("config_restore")
		if world.restore_raises then error("cannot restore", 0) end
		return world.restore or { restored = {}, failed = {} }
	end
	function ports.reload_driver(reason)
		note("reload_driver " .. reason)
		if world.reload_raises then error("no owner", 0) end
		return world.reload_answer == nil or world.reload_answer
	end
	function ports.run_step(step, finish)
		note("run " .. step.id)
		world.finishers[step.id] = finish
		local runner = world.runners[step.id]
		if runner then return runner(finish, step) end
		finish("pass", { "ok" }, { from = step.id })
	end
end

--- A fresh world.
--- @param events table The transcript, shared with the engine's logger.
--- @return table world
function M.world(events)
	local world = { events = events, files = {}, now = 1000, timers = {}, armed = 0, ring = {}, mark = 1,
		finishers = {}, runners = {} }
	local ports = {}
	add_files(world, ports)
	add_clock(world, ports)
	add_driver(world, ports)
	world.ports = ports
	--- Runs every timer due within `ms`, oldest first, moving the clock.
	function world.advance(ms)
		local limit = world.now + (ms or 0)
		while true do
			local best
			for index, timer in ipairs(world.timers) do
				if not timer.cancelled and timer.at <= limit and (not best or timer.at < world.timers[best].at) then
					best = index
				end
			end
			if not best then break end
			local timer = table.remove(world.timers, best)
			world.now = math.max(world.now, timer.at)
			timer.callback()
		end
		world.now = math.max(world.now, limit)
	end
	function world.json(name)
		local text = world.files[M.FOLDER .. "/" .. name]
		return text and Json.decode(text) or nil
	end
	function world.put(name, value)
		world.files[M.FOLDER .. "/" .. name] = type(value) == "string" and value or Json.encode(value)
	end
	--- Writes a request and rings the watcher.
	function world.request(steps, extra)
		local document = { schema = 1, request_id = "r1", steps = steps, deadline_seconds = 1000 }
		for key, value in pairs(extra or {}) do document[key] = value end
		world.put("request.json", document)
		world.deliver({ M.FOLDER .. "/request.json" })
		world.advance(0)
	end
	return world
end

--- A started session over a fresh engine, its start-up transcript discarded.
--- @param change function|nil fn(declaration, world) applied before the start.
--- @return table session
--- @return table world
--- @return table FieldRun
function M.started(change)
	local events = {}
	local FieldRun = M.load(events)
	local world = M.world(events)
	local declaration = M.declaration()
	if change then change(declaration, world) end
	local session = FieldRun.new({ spec = FieldRun.validate(declaration), folder = M.FOLDER, pid = 7,
		ports = world.ports })
	session:start()
	for index = #events, 1, -1 do events[index] = nil end
	return session, world, FieldRun
end

--- The transcript lines that start with `prefix`.
--- @param events table
--- @param prefix string
--- @return table
function M.lines(events, prefix)
	local found = {}
	for _, event in ipairs(events) do
		if event:sub(1, #prefix) == prefix then found[#found + 1] = event end
	end
	return found
end

return M
