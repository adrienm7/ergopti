--- tests/support/keyboard/engine/lease_controller_rig.lua

--- ==============================================================================
--- MODULE: Lease Controller Rig
--- DESCRIPTION:
--- Runs the real lease controller over recorded ports and writes everything the
--- outside world can see of it, in order, as one trace: answers, client
--- callbacks, phases, processes, protocol writes, timers and log lines.
---
--- FEATURES & RATIONALE:
--- 1. One order: a phase published before or after a callback is a different
---    behavior, so a scenario compares one sequence instead of separate counts.
--- 2. The worst client: every client callback raises after it is recorded. The
---    controller must report it under the operation's name and carry on, so each
---    scenario also proves that a client cannot break the lease.
--- 3. Readable identities: tokens are written A, B, C in allocation order.
--- 4. Log lines are compared by variant and facts, never by their wording.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local CONTROLLER = "keyboard.adapters.karabiner.lease_controller"
local OWNED = {
	CONTROLLER, "core.logger.engine.logger", "core.process.adapters.shell_runner",
	"core.fs.adapters.storage", "core.events.timer_scheduler",
	"keyboard.adapters.karabiner.ke_paths", "keyboard.adapters.karabiner.lease_helper",
	"keyboard.adapters.karabiner.lease_memory_snapshot", "core.process.adapters.task_output_turn",
	"core.logger.engine.keystroke_integrity", "core.logger.engine.key_event_health",
}
local LOG_VARIANTS = { "trace", "done", "debug", "info", "start", "success", "warn", "error", "evidence" }
local TIMER_SLOP = 0.000001

M.LEDGER_KEY = "karabiner.used_tokens.v1"
M.TOKENS = {
	A = "00112233445566778899aabbccddeeff",
	B = "ffeeddccbbaa99887766554433221100",
	C = "0123456789abcdef0123456789abcdef",
	D = "fedcba9876543210fedcba9876543210",
}

--- Every way a helper process may not start, with the reason its caller hears.
M.LAUNCH_REFUSALS = {
	{ function(rig) rig.helper_error = "inode changed" end, "inode changed" },
	{ function(rig) rig.spawn_answers = { false } end, "helper-unavailable" },
	{ function(rig) rig.start_answers = { false } end, "helper-start-failed" },
	{ function(rig) rig.start_answers = { "nothing" } end, "helper-start-failed" },
	{ function(rig) rig.start_answers = { "raise" } end, "helper-start-raised: port raised" },
}

local Rig = {}
Rig.__index = Rig





-- =======================================
-- =======================================
-- ======= 1/ Trace And Comparison =======
-- =======================================
-- =======================================

--- Writes one value the way a trace shows it.
--- @param value any
--- @return string text
local function show(value)
	if type(value) == "table" then return "handle" end
	local text = tostring(value)
	for letter, token in pairs(M.TOKENS) do text = text:gsub(token, letter) end
	return (text:gsub("\n", "\\n"))
end

--- Writes several values, keeping the trailing nils a caller receives.
--- @return string text
local function show_all(...)
	local parts = table.pack(...)
	for index = 1, parts.n do parts[index] = show(parts[index]) end
	return table.concat(parts, " ")
end

--- Appends one event and returns its index.
--- @param text string
--- @return integer index
function Rig:note(text)
	self.trace[#self.trace + 1] = { text = text }
	return #self.trace
end

--- Records one log line, or attaches a raised client callback to its event.
--- @param variant string
--- @param tag any
--- @param template string
function Rig:log(variant, tag, template, ...)
	local facts = table.pack(...)
	local message = show(facts.n > 0 and string.format(template, ...) or template)
	if tag ~= "karabiner.lease" then message = "UNTAGGED " .. message end
	local label, client = message:match("^(.-) callback threw: client#(%d+)")
	local event = client and variant == "error" and self.trace[tonumber(client)]
	if event and event.pending then
		event.text, event.pending = label .. " -> " .. event.text, nil
		return
	end
	for index = 1, facts.n do facts[index] = show(facts[index]) end
	self.trace[#self.trace + 1] = { log = variant, message = message, facts = facts }
end

--- Builds one client callback: it records its arguments, runs an optional
--- re-entrant action, then raises.
--- @param name string Name of the client in the trace.
--- @param action function|nil Runs with the callback's arguments.
--- @return function callback
function Rig:client(name, action)
	return function(...)
		local index = self:note((name .. " " .. show_all(...)):gsub(" $", ""))
		self.trace[index].pending = true
		if action then action(...) end
		error("client#" .. index, 0)
	end
end

--- Writes one event as the line a scenario expects.
--- @param event table
--- @return string line
local function render(event)
	if not event.log then return (event.pending and "UNREPORTED " or "") .. event.text end
	local facts = {}
	for index = 1, event.facts.n do facts[index] = event.facts[index] end
	return table.concat({ event.log, table.unpack(facts) }, " | ")
end

--- Tells whether an event is the one a line expects. A log line matches on its
--- variant and on every fact, in the order of the message or not.
--- @param event table|nil
--- @param line string
--- @return boolean matches
local function matches(event, line)
	if not event then return false end
	if not event.log then return render(event) == line end
	local variant, rest = line:match("^(%S+)(.*)$")
	if variant ~= event.log then return false end
	for fact in rest:gmatch("| ([^|]+)") do
		if not event.message:find(fact:gsub(" $", ""), 1, true) then return false end
	end
	return true
end

--- Compares everything seen since the last comparison, then forgets it.
--- @param why string What the scenario proves.
--- @param expected string[] One line per event.
function Rig:expect(why, expected)
	local seen = self.trace
	self.trace = {}
	local lines, differs = {}, #seen ~= #expected
	for index, event in ipairs(seen) do
		local same = matches(event, expected[index] or "")
		differs = differs or not same
		lines[index] = (same and "   " or ">> ") .. string.format("%q", render(event)) .. ","
			.. (event.log and "  -- " .. event.message or "")
	end
	helpers.assert_true(not differs, why .. " (" .. #expected .. " events expected); seen:\n"
		.. table.concat(lines, "\n"))
end

--- Forgets everything seen so far: the steps that lead to a scenario.
function Rig:forget() self.trace = {} end





-- ========================
-- ========================
-- ======= 2/ Ports =======
-- ========================
-- ========================

--- Runs a configured fault: a function is called, "raise" raises, any other
--- value is the port's answer.
--- @param queue table Answers still to give, first one first.
--- @param default any Answer of a healthy port.
--- @return any answer
local function answer(queue, default)
	if #queue == 0 then return default end
	local next_answer = table.remove(queue, 1)
	if type(next_answer) == "function" then return next_answer() end
	if next_answer == "raise" then error("port raised", 0) end
	if next_answer == "nothing" then return nil end
	return next_answer
end

--- Builds the process port. Each task keeps its answers in its own queues.
--- @param rig table
--- @return table port
local function process_port(rig)
	return {
		spawn = function(executable, arguments, on_done, on_chunk, environment)
			local id = #rig.tasks + 1
			local task = { id = id, settled = false, observers = {} }
			rig.tasks[id] = task
			rig:note(string.format("spawn %d %s %s%s", id, executable, show(table.concat(arguments, " ")),
				environment and " env=" .. show(environment.identity) or ""))
			if answer(rig.spawn_answers, true) ~= true then return nil end
			function task.exit(code, stdout, stderr) on_done(code, stdout, stderr) end
			function task.out(stdout, stderr) return on_chunk({}, stdout, stderr) end
			--- Reports that the native process is really gone.
			function task.settle()
				task.settled = true
				for _, observer in ipairs(task.observers) do observer() end
			end
			local handle = {}
			function handle.start() return answer(rig.start_answers, true) end
			function handle.set_input(data)
				rig:note("write " .. id .. " " .. show(data))
				return answer(rig.input_answers, true)
			end
			function handle.close_input()
				rig:note("close " .. id)
				return answer(rig.close_answers, true)
			end
			function handle.terminate()
				rig:note("terminate " .. id)
				return answer(rig.terminate_answers, true)
			end
			function handle.isSettled() return task.settled end
			function handle.onSettled(observer)
				task.observers[#task.observers + 1] = observer
				return answer(rig.observer_answers, true)
			end
			if rig.shape_handle then rig.shape_handle(handle, task) end
			return handle
		end,
	}
end

--- Builds the timer port. A fault is keyed by the delay it applies to, once.
--- @param rig table
--- @return table port
local function timer_port(rig)
	local function arm(verb, delay, callback)
		local timer = { delay = delay, fire = callback, fired = false, repeating = verb == "every" }
		local text = string.format("%s %gs", verb, delay)
		rig:note(text)
		local fault = rig.timer_faults[text]
		rig.timer_faults[text] = nil
		if fault == "raise" then error("timer port raised", 0) end
		if fault == "text" then return "not a timer", true end
		rig.timers[#rig.timers + 1] = timer
		if fault == "early" then callback() end
		if fault == "spent" then timer.fired = true end
		return timer, fault ~= "uncommitted"
	end
	return {
		awake_time = function() return rig.clock end,
		after = function(delay, callback) return arm("after", delay, callback) end,
		every = function(delay, callback) return arm("every", delay, callback) end,
		cancel = function(timer)
			rig:note(string.format("cancel %gs", timer.delay))
			local canceled = answer(rig.cancel_answers, true)
			if canceled == true then timer.canceled = true end
			return canceled
		end,
	}
end

--- Installs the ports that only report: logs, health counters, output turns.
--- @param rig table
local function install_reporting_ports(rig)
	local logger = helpers.make_logger_stub()
	for _, variant in ipairs(LOG_VARIANTS) do
		logger[variant] = function(...) rig:log(variant, ...) end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.logger.engine.keystroke_integrity"] = {
		note_exposure = function(cause) rig:note("exposure " .. cause); return true end,
	}
	package.loaded["core.logger.engine.key_event_health"] = {
		lease_kind = function(reason) return "kind of " .. reason end,
		note_lease_failure = function(reason)
			rig.counted = reason
			rig:note("counted " .. show(reason))
		end,
	}
	package.loaded["keyboard.adapters.karabiner.lease_memory_snapshot"] = {
		note_failure = function(kind)
			local expected = kind == "kind of " .. tostring(rig.counted)
			rig:note(expected and "memory of it" or "memory of another failure: " .. show(kind))
			return answer(rig.memory_answers, true)
		end,
	}
	package.loaded["core.process.adapters.task_output_turn"] = {
		request = function(label, on_turn)
			rig:note("turn " .. show(label))
			rig.turn = on_turn
			local refusal = answer(rig.turn_answers, true)
			if refusal ~= true then return nil, refusal end
			return { cancel = function()
				rig:note("turn canceled")
				return answer(rig.turn_cancel_answers, nil)
			end }
		end,
	}
end





-- ===========================
-- ===========================
-- ======= 3/ Scenario =======
-- ===========================
-- ===========================

--- Calls one public function and records what it answers after its effects.
--- @param name string Public function name.
--- @return ... The function's own results.
function Rig:call(name, ...)
	local results = table.pack(self.controller[name](...))
	self:note((name .. " = " .. show_all(table.unpack(results, 1, results.n))):gsub(" $", ""))
	return table.unpack(results, 1, results.n)
end

--- Records the public status, one fact at a time.
function Rig:status()
	local phase, snapshot = self.controller.status()
	local names, parts = {}, { "status " .. show(phase) }
	for name in pairs(snapshot) do names[#names + 1] = name end
	table.sort(names)
	for _, name in ipairs(names) do
		if snapshot[name] ~= false then parts[#parts + 1] = name .. "=" .. show(snapshot[name]) end
	end
	self:note(table.concat(parts, " "))
end

--- Finds the newest timer of a delay.
--- @param delay number
--- @param canceled boolean|nil True for a canceled one, whose callback may
---   already have been queued by the native run loop.
--- @return table timer
function Rig:timer(delay, canceled)
	for index = #self.timers, 1, -1 do
		local timer = self.timers[index]
		if math.abs(timer.delay - delay) < TIMER_SLOP and not timer.fired
			and (timer.canceled == true) == (canceled == true) then return timer end
	end
	error("no such timer: " .. delay .. " s", 2)
end

--- Lets a delay pass and fires its timer.
--- @param delay number
--- @param lateness number|nil Seconds the run loop was held.
function Rig:fire(delay, lateness)
	local timer = self:timer(delay)
	self.clock = self.clock + delay + (lateness or 0)
	timer.fired = not timer.repeating
	timer.fire()
end

--- Loads a fresh controller over the rig's ports without initializing it.
--- @return table controller
function Rig:load()
	package.loaded["core.process.adapters.shell_runner"] = process_port(self)
	package.loaded["core.events.timer_scheduler"] = timer_port(self)
	install_reporting_ports(self)
	package.loaded["core.fs.adapters.storage"] = {
		read_exact = function(key)
			if answer(self.read_answers, true) ~= true then return false, nil end
			return true, self.store[key]
		end,
		set = function(key, value)
			local written = answer(self.write_answers, true)
			if written == true then self.store[key] = value end
			return written
		end,
	}
	package.loaded["keyboard.adapters.karabiner.ke_paths"] = { CLI = "/cli" }
	package.loaded["keyboard.adapters.karabiner.lease_helper"] = {
		resolve = function()
			if self.helper_error then return nil, self.helper_error end
			return "/helper", nil, self.environment
		end,
	}
	self.controller = helpers.load_with_stubs(CONTROLLER, { host = self.host })
	return self.controller
end

--- Starts a generation and reads its READY.
--- @param paused boolean|nil True for a generation that starts paused.
function Rig:ready(paused)
	self.controller[paused and "start_paused" or "start"]()
	self.tasks[#self.tasks].out("READY\n")
end

--- Builds one rig with healthy ports.
--- @return table rig
local function new_rig()
	local rig = setmetatable({
		trace = {}, tasks = {}, timers = {}, timer_faults = {}, clock = 100, store = {},
		uuids = { M.TOKENS.A, M.TOKENS.B, M.TOKENS.C, M.TOKENS.D },
		spawn_answers = {}, start_answers = {}, input_answers = {}, close_answers = {},
		terminate_answers = {}, observer_answers = {}, cancel_answers = {}, memory_answers = {},
		turn_answers = {}, turn_cancel_answers = {}, read_answers = {}, write_answers = {},
	}, Rig)
	rig.host = { uuid = function() return answer(rig.uuids, M.TOKENS.D) end }
	return rig
end

--- Runs one scenario on a fresh controller, then restores every module.
--- @param callback function fn(rig, controller) with an uninitialized controller.
function M.run(callback)
	helpers.with_stub_scope(OWNED, function()
		local rig = new_rig()
		callback(rig, rig:load())
	end)
end

--- Runs one scenario on an initialized controller whose phases are recorded.
--- @param callback function fn(rig, controller)
function M.run_ready(callback)
	M.run(function(rig, controller)
		controller.init(rig:client("phase"))
		rig:forget()
		callback(rig, controller)
	end)
end

return M
