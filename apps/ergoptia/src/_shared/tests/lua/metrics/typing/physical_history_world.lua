--- _shared/tests/lua/metrics/typing/physical_history_world.lua

--- ==============================================================================
--- MODULE: History Coordinator Test World
--- DESCRIPTION:
--- Scripted capture, clock, five writers and a projection for the coordinator
--- contracts. Any port can be replaced by name, receipts are numbered and dated
--- as the real writers do, and `grant` plays every source up to a permission.
--- ==============================================================================

local M = {}

local Coordinator = require("metrics.engine.capture.physical_history_coordinator")

M.SOURCES = { "configuration", "context", "engine", "system", "pause" }
M.APP = { name = "Kate", bundle_id = "org.kde.kate", path = "/Apps/Kate.app", pid = 42 }

local ENGINE = { enabled = true, paused = false, runtime_generation = 1 }
local SYSTEM = { enabled = true, paused = false, hardware_committed = true, hardware_generation = 1,
	context_refresh_generation = 0 }
local POSTURE = { unlock = "unlocked", lock = "unlocked", screens_wake = "screen_awake", system_wake = "system_awake" }

local function merge(into, over)
	for name, value in pairs(over or {}) do
		if value == "absent" then into[name] = nil else into[name] = value end
	end
	return into
end

local function filters()
	return { private_filter_enabled = true, secure_field_filter_enabled = true, system_auth_filter_enabled = true,
		disabled_apps = {} }
end

--- A port that a case may replace under its name, counting what it is asked.
local function port(w, key, default)
	return function(...)
		w.calls[key] = (w.calls[key] or 0) + 1
		local override = w.port[key]
		if override then return override(...) end
		return default(...)
	end
end

local function yes() return true end

local function scope(w, key, token)
	return {
		identity = port(w, key .. ".identity", function() return token end),
		current = port(w, key .. ".current", yes),
		detach = port(w, key .. ".detach", yes),
		retired = port(w, key .. ".retired", yes),
		on_retired = port(w, key .. ".on_retired", function(_, _, callback) w.hints[key] = callback return true end),
	}
end

local function projection_of(w, history)
	local token = {}
	local subscription = scope(w, "projection", token)
	local function resolve(first, last) return history.resolve_interval(w.capture_token, w.clock_token, first, last) end
	return {
		context = port(w, "projection.context", function(ticks) return resolve(ticks) end),
		context_interval = port(w, "projection.context_interval", resolve),
		stop = port(w, "projection.stop", yes),
		subscription = port(w, "projection.subscription", function() return subscription end),
	}
end

--- One receipt of a writer, numbered after its last one.
function M.receipt(w, name, record)
	w.revision[name] = (w.revision[name] or 0) + 1
	w.at = w.at + 10
	return merge({ revision = w.revision[name], at = w.at }, record)
end

local function lifecycle(w, domain, source, stage, over)
	local complete = stage == "complete"
	local record = { kind = "physical_lifecycle", domain = domain, source = source, stage = stage, allowed = false,
		complete = complete, fields_complete = complete }
	if complete or stage == "observed" then merge(record, domain == "engine" and ENGINE or SYSTEM) end
	if stage == "observed" then
		merge(record, { fields_complete = true, settled = true, observation_complete = true, qualification = "observed" })
	end
	if POSTURE[source] then
		merge(record, { event = 7, component = POSTURE[source], value = source ~= "lock" })
	end
	return merge(M.receipt(w, domain, record), over)
end

--- The pause writer's receipt; `over` may replace any field.
function M.pause_record(w, source, stage, over)
	local record = { kind = "physical_lifecycle", domain = "pause", source = source, stage = stage, allowed = false,
		complete = stage == "complete", fields_complete = stage ~= "boundary" }
	if stage ~= "boundary" then
		merge(record, { paused = false, admission_released = true, settled = true, transition_generation = 1 })
	end
	if stage == "observed" then merge(record, { observation_complete = true, qualification = "observed" }) end
	return merge(M.receipt(w, "pause", record), over)
end

local function bootstrap(w, name)
	if name == "engine" or name == "system" then
		w.emit(name, lifecycle(w, name, "binding", "boundary"))
	elseif name == "pause" then
		w.emit(name, M.pause_record(w, "binding", "boundary"))
	end
end

local function binders(w)
	local result = {}
	for _, name in ipairs(M.SOURCES) do
		local source = { token = {} }
		w.sources[name] = source
		source.scope = scope(w, name, source.token)
		result[name] = port(w, name .. ".bind", function(_, _, receive, refuse)
			source.receive, source.refuse = receive, refuse
			bootstrap(w, name)
			return source.token, nil, source.scope
		end)
	end
	return result
end

--- A coordinator over scripted ports.
--- @param options table|nil capacity, port overrides, at (the clock's start), edit(dependencies).
function M.new(options)
	options = options or {}
	local w = { calls = {}, port = {}, hints = {}, sources = {}, revision = {}, refusals = {}, owner = {},
		at = 1000, capture_token = {}, clock_token = {} }
	for key, value in pairs(options.port or {}) do w.port[key] = value end
	w.emit = function(name, record, token)
		local source = w.sources[name]
		return source.receive(record, token or source.token)
	end
	local d = {
		capture = {
			identity = port(w, "capture.identity", function() return w.capture_token end),
			current = port(w, "capture.current", yes),
			settled = port(w, "capture.settled", yes),
			admitted = port(w, "capture.admitted", function() return "armed" end),
		},
		clock = {
			identity = port(w, "clock.identity", function() return w.clock_token end),
			current = port(w, "clock.current", yes),
			read = port(w, "clock.read", function() w.at = w.at + 10 return w.at end),
			detach = port(w, "clock.detach", yes),
			retired = port(w, "clock.retired", yes),
			on_retired = port(w, "clock.on_retired", function(_, _, callback) w.hints.clock = callback return true end),
		},
		binders = binders(w),
		projection = port(w, "projection", function(history) w.history = history return projection_of(w, history) end),
		on_refused = function(reason) w.refusals[#w.refusals + 1] = reason end,
	}
	if options.edit then options.edit(d) end
	w.dependencies = d
	w.coordinator = Coordinator.new(w.owner, options.capacity or 64, d)

	function w.lifecycle(domain, source, stage, over) return w.emit(domain, lifecycle(w, domain, source, stage, over)) end
	function w.writer(domain, source, over)
		w.lifecycle(domain, source, "boundary")
		return w.lifecycle(domain, source, "complete", over)
	end
	function w.pause(source, stage, over) return w.emit("pause", M.pause_record(w, source, stage, over)) end
	function w.context_writer()
		w.emit("context", M.receipt(w, "context", { kind = "physical_context", source = "activation", stage = "boundary",
			complete = false, allowed = false }))
		w.emit("context", M.receipt(w, "context", { kind = "physical_context", source = "activation", stage = "complete",
			complete = true, allowed = true, fields_complete = true, correlated = true, private = false, secure = false,
			app = M.APP }))
	end
	--- Every source grants; `over` maps a writer to the fields it reports instead.
	function w.grant(over)
		over = over or {}
		w.emit("configuration", M.receipt(w, "configuration", merge({ kind = "physical_configuration" }, filters())))
		w.context_writer()
		if over.engine ~= false then w.writer("engine", "start", over.engine) end
		for _, source in ipairs({ "initialization", "unlock", "screens_wake", "system_wake" }) do
			w.writer("system", source, over.system)
		end
		if over.pause ~= false then
			w.pause("resume", "boundary")
			w.pause("resume", "complete", over.pause)
		end
		return w.coordinator.capture_ready()
	end
	--- What a key pressed now is granted.
	function w.decide()
		w.at = w.at + 10
		return w.coordinator.context(w.at)
	end
	function w.state() return w.coordinator.status().state end
	function w.reason() return w.coordinator.status().reason end
	return w
end

return M
