--- tests/support/ai/engine/runtime/source_observation_world.lua

--- ==============================================================================
--- MODULE: Runtime Source Observation World
--- DESCRIPTION:
--- Controlled preference, profile and engine owners around the real runtime
--- source. Every answer a port gives is counted, and one single answer can be
--- falsified, so a sweep shows which observation decides an admission.
--- ==============================================================================

local M = {}

M.BACKEND = "llm.models.selected"
M.MODEL = "llm.models.ollama"
M.ENABLED = "llm.enabled"

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = item end
	return out
end

-- One contradicting answer per fact a port reports. A `read` answer is the
-- triple { values, image, revision } of one classified preference read.
local function value_fault(key, value)
	return function(answer) answer.values[key] = value end
end
local function image_fault(field, value)
	return function(answer) answer.image[field] = value end
end
local function state_fault(field, value)
	return function(answer) answer[field] = value; return answer end
end

M.FAULTS = {
	read = {
		enabled = function(answer) answer.values[M.ENABLED] = not answer.values[M.ENABLED] end,
		backend = value_fault(M.BACKEND, "api"),
		model = value_fault(M.MODEL, "other:model"),
		image_status = image_fault("status", "absent"),
		image_content = image_fault("content", "foreign bytes"),
		-- The same bytes saved once more: only the revision tells, from then on.
		revision = function(answer, world)
			answer.revision = answer.revision + 1
			world.revision = answer.revision
		end,
		unreadable = function(answer) answer.values, answer.image = nil, nil end,
	},
	state = {
		paused = state_fault("paused", true),
		blocked = state_fault("blocked", true),
		revision = function(answer) answer.revision = answer.revision + 1; return answer end,
		untyped_revision = state_fault("revision", "5"),
		app_epoch = function(answer) answer.app_epoch = answer.app_epoch + 1; return answer end,
		untyped_epoch = state_fault("app_epoch", "2"),
		native_enabled = function(answer) answer.enabled = not answer.enabled; return answer end,
		native_backend = state_fault("backend", "api"),
		origin = state_fault("origin", "http://127.0.0.1:1"),
		native_model = state_fault("model", "other:model"),
		absent = function() return nil end,
	},
	is_enabled = { profile = function(answer) return not answer end },
	admit = { denied = function() return false end, truthy = function() return "yes" end },
	is_current = { stale = function() return false end, truthy = function() return "yes" end },
	generation = { generation = function(answer) return answer + 1 end },
}

--- Reports one port call, applying the hook and the falsified answer due now.
local function observe(world, port, answer)
	local count = (world.calls[port] or 0) + 1
	world.calls[port] = count
	world.total = world.total + 1
	local previous = world.last
	world.last = port
	if world.at == world.total then world.on_call() end
	local fault = world.fault
	if fault and fault.port == port and fault.index == count then
		-- The bounded read answers a moved revision by reading again.
		world.retried = port == "is_current" and previous == "read"
		local altered = fault.alter(answer, world)
		if port ~= "read" then return altered end
	end
	return answer
end

local function preference_ports(world)
	local ports = {}
	function ports.get_many(keys)
		local values = {}
		for _, key in ipairs(keys) do values[key] = world.values[key] end
		local answer = observe(world, "read",
			{ values = values, image = copy(world.image), revision = world.revision })
		return answer.values, answer.image, answer.revision
	end
	function ports.generation() return observe(world, "generation", world.revision) end
	function ports.admit() return observe(world, "admit", world.allowed) end
	function ports.is_current_revision(revision)
		return observe(world, "is_current", revision == world.revision)
	end
	return ports
end

--- One acknowledged preference write, then the changed file observed once.
local function write(world, enabled, content)
	world.values[M.ENABLED], world.profile_enabled = enabled, enabled
	world.image = { status = "ok", content = content }
	world.revision = world.revision + 2
	world.writes[#world.writes + 1] = enabled
	return true
end

local function profile_ports(world)
	local ports = {}
	function ports.is_enabled() return observe(world, "is_enabled", world.profile_enabled) end
	function ports.enable(image, admission)
		world.enable_image = image
		if world.enable_raises then error("fixture enable raised") end
		if world.enable_refused or admission() ~= true then return false end
		write(world, true, world.candidate)
		if world.after_enable then world.after_enable() end
		return world.enable_answer
	end
	function ports.disable(image, admission)
		world.disable_image = image
		if world.disable_raises then error("fixture disable raised") end
		if admission() ~= true then return false end
		write(world, false, "disabled again")
		return world.disable_answer
	end
	return ports
end

local function engine_ports(world)
	local ports = {}
	function ports.state() return observe(world, "state", copy(world.native)) end
	function ports.admit_write(revision, app_epoch, enabled, observe_source)
		world.admissions[#world.admissions + 1] = { revision = revision, app_epoch = app_epoch, enabled = enabled }
		if observe_source() ~= true then return false end
		return world.admit_answer
	end
	function ports.publish_enabled(revision, app_epoch)
		world.published = { revision = revision, app_epoch = app_epoch }
		if world.publish_answer == true then world.native.enabled = true end
		if world.after_publish then world.after_publish() end
		return world.publish_answer
	end
	function ports.restore_disabled(revision, app_epoch)
		world.restored = { revision = revision, app_epoch = app_epoch }
		if world.restore_applies then world.native.enabled = false end
		return world.restore_answer
	end
	return ports
end

--- The complete dependencies of the runtime source over one world.
--- @param world table
--- @return table deps
function M.deps(world)
	return {
		backend_key = M.BACKEND, path = "/fixture/config.toml",
		preferences = preference_ports(world), profiles = profile_ports(world), engine = engine_ports(world),
		writer = { prepare_batch = function(path, rows, adapter, preimage)
			world.prepared = { path = path, rows = rows, adapter = adapter, preimage = preimage }
			if world.on_prepare then world.on_prepare() end
			return world.prepare_answer, nil, world.candidate, world.preimage or copy(preimage)
		end },
		manifest = {
			find_entry_by_path = function(path) return path == M.BACKEND and {} or nil end,
			sparse_operation = function(path, value) return { path = path, value = value } end,
		},
	}
end

--- Builds a disabled local Ollama source nobody else touches.
--- @return table world
function M.new()
	local world = {
		values = { [M.BACKEND] = "ollama", [M.MODEL] = "llama3.2:3b", [M.ENABLED] = false },
		image = { status = "ok", content = "original" }, revision = 10, candidate = "enabled bytes",
		native = { paused = false, blocked = false, enabled = false, backend = "ollama", model = "llama3.2:3b",
			origin = "http://127.0.0.1:11434", revision = 5, app_epoch = 2 },
		profile_enabled = false, allowed = true, prepare_answer = true, enable_answer = true, disable_answer = true,
		admit_answer = true, publish_answer = true, restore_answer = true, restore_applies = true,
		calls = {}, total = 0, writes = {}, admissions = {}, runtime = {},
	}
	world.source = require("ai.engine.local_servers.runtime_source").new(M.deps(world))
	function world.reset() world.calls, world.total, world.last = {}, 0, nil end
	function world.capture()
		world.handle = assert(world.source.capture(), "the healthy source must be captured")
		return world.handle
	end
	--- Publishes; the acknowledgement takes the app proof unless told otherwise.
	function world.publish(acknowledge)
		return world.source.publish(world.handle, acknowledge or function(proof)
			world.proof = proof
			world.app = world.source.app_capture(proof, world.handle, world.runtime, world.handle.origin)
			return world.app ~= nil
		end)
	end
	return world
end

--- Runs one operation again and again, falsifying one single answer each time.
--- @param prepare function Brings a fresh world to the state under test.
--- @param act function The operation; answers whether it admitted.
--- @param ignored table Fault names the operation must tolerate, "first <port> <name>"
---   or "last <port> <name>" for a fact only that answer of the port may contradict.
--- @return table mismatches Named observations whose effect was not the declared one.
--- @return number tried
function M.sweep(prepare, act, ignored)
	local function start(fault)
		local world = M.new()
		prepare(world)
		world.reset()
		world.fault = fault
		return act(world) == true, world
	end
	local healthy, reference = start(nil)
	local mismatches, tried = {}, 0
	if not healthy then mismatches[1] = "the healthy operation was refused" end
	for port, faults in pairs(M.FAULTS) do
		for index = 1, reference.calls[port] or 0 do
			for name, alter in pairs(faults) do
				local admitted, world = start({ port = port, index = index, alter = alter })
				tried = tried + 1
				local tolerated = ignored[name] or world.retried
					or index == 1 and ignored["first " .. port .. " " .. name]
					or index == reference.calls[port] and ignored["last " .. port .. " " .. name]
				if admitted ~= (tolerated == true) then
					mismatches[#mismatches + 1] = port .. "#" .. index .. " " .. name
				end
			end
		end
	end
	table.sort(mismatches)
	return mismatches, tried
end

return M
