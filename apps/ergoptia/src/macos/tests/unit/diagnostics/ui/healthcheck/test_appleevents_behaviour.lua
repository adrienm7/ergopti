--- tests/unit/diagnostics/ui/healthcheck/test_appleevents_behaviour.lua

--- ==============================================================================
--- MODULE: AppleEvent Diagnostic Behaviour (macOS)
--- DESCRIPTION:
--- The boundaries and refusals the ownership controls leave open: the exact
--- script, the identity and clock admission, each native refusal with its
--- detail, the reply grammar and the retirement of what stays unsettled.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.ui.healthcheck.appleevents"
local SCOPE = { MODULE, "core.process.adapters.shell_runner", "core.events.timer_scheduler", "core.logger.engine.logger" }
local NONCE = "0123456789abcdef0123456789abcdef"
local ENGINE = require("core.text.engine.identifiers").app.engine_executable
local APP = "/owned/Example.app"
local OK_LINE = "OK:41:" .. NONCE .. "\n"

--- The logger and the Hammerspoon surface the probe reads.
--- @param options table Port refusals, read live.
--- @param world table
local function install_runtime(options, world)
	package.loaded["core.logger.engine.logger"] = {
		trace = function(_, text) world.traces[#world.traces + 1] = text end,
		done = function(_, text) world.dones[#world.dones + 1] = text end,
		error = function(_, text) world.errors[#world.errors + 1] = text end,
	}
	hs = {
		processInfo = { processID = 41, bundlePath = APP, bundleID = "owned.example",
			executablePath = APP .. "/Contents/MacOS/" .. ENGINE },
		host = { uuid = function()
			if options.uuid ~= nil then return options.uuid end
			return "01234567-89AB-CDEF-0123-456789ABCDEF"
		end },
		timer = { absoluteTime = function()
			if options.clock then return options.clock(world) end
			return world.now * 1e6
		end },
		allowAppleScript = function()
			if options.allowed == "absent" then return nil end
			return options.allowed ~= false
		end,
	}
end

--- The deadline owner.
--- @param options table
--- @param world table
local function install_scheduler(options, world)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local held = { callback = callback, delay = delay }
			world.timers[#world.timers + 1] = held
			if options.after_hook then options.after_hook(world) end
			return held, options.timer_uncommitted ~= true
		end,
		onSettled = function(held, callback)
			if options.timer_observer_refused then return false end
			held.observer = callback
			return true
		end,
		cancel = function(held)
			if options.cancel_hook then options.cancel_hook(world) end
			held.stopped = true
			if held.observer then held.observer() end
			return true
		end,
	}
end

--- The native task factory.
--- @param options table
--- @param world table
local function install_shell(options, world)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, args, completed)
			if options.spawn_throws then error("controlled spawn refusal") end
			local task = { executable = executable, args = args, completed = completed, settled = false, started = false }
			world.tasks[#world.tasks + 1] = task
			return {
				isSettled = function()
					if options.is_settled_throws then error("controlled settlement query") end
					return task.settled
				end,
				onSettled = function(callback)
					if options.task_observer_refused then task.settled = true return false end
					task.observer = callback
					return true
				end,
				terminate = function()
					world.terminated = world.terminated + 1
					if options.terminate_settles then task.settled = true end
					return true
				end,
				start = function()
					task.started = true
					if options.start_refused then task.settled = true return false end
					return true
				end,
			}
		end,
	}
end

--- The start and completion drivers of one world.
--- @param options table
--- @param world table
--- @param probe table
local function add_controls(options, world, probe)
	function world.start(started_ms, on_done)
		local actor = probe.body({ timeout_ms = 10000 })(on_done or function(result)
			world.replies[#world.replies + 1] = result
		end, function(cancel)
			world.cancel = cancel
			if options.cancel_at_registration then cancel() end
		end, started_ms or 0)
		return actor
	end
	function world.complete(code, stdout, stderr)
		local task = assert(world.tasks[1])
		task.settled = true
		task.completed(code, stdout, stderr)
		if task.observer then task.observer() end
	end
end

--- Runs body over the real probe and controlled ports.
--- @param options table Port refusals, read live.
--- @param body function(probe, world)
local function with_probe(options, body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { now = 0, tasks = {}, timers = {}, replies = {}, terminated = 0, errors = {}, traces = {}, dones = {} }
		install_runtime(options, world)
		install_scheduler(options, world)
		install_shell(options, world)
		local probe = require(MODULE)
		add_controls(options, world, probe)
		body(probe, world)
	end)
end

--- One case over a fresh probe.
local function case(name, options, body)
	helpers.it(name, function() with_probe(options, body) end)
end

helpers.describe("healthcheck AppleEvent diagnostic: command", function()
	case("compiles against the exact escaped bundle path", {}, function(_, world)
		local path = '/A "q"\\dir/Example.app'
		hs.processInfo.bundlePath = path
		hs.processInfo.executablePath = path .. "/Contents/MacOS/" .. ENGINE
		world.start()
		local task = world.tasks[1]
		helpers.assert_eq(task.executable, "/usr/bin/osascript")
		helpers.assert_eq(task.args, {
			"-e",
			"on run argv\ntry\ntell application \"/A \\\"q\\\"\\\\dir/Example.app\"\n"
				.. "set received to execute lua code (item 1 of argv)\nend tell\nreturn \"OK:\" & received\n"
				.. "on error ignored number status\nreturn \"ERR:\" & status\nend try\nend run",
			"return tostring(hs.processInfo.processID) .. ':" .. NONCE .. "'",
		})
		helpers.assert_eq(task.started, true)
	end)

	case("traces its start, retires once and reports a pending snapshot", {}, function(_, world)
		local actor = world.start()
		helpers.assert_eq(actor.snapshot(), { state = "pending", cleanup = "pending", runtime_pid = 41,
			sender_context = "driver_spawned_osascript", qualification_scope = "local_runtime_nonce" })
		helpers.assert_eq(world.traces, { "Diagnostic probe started." })
		helpers.assert_eq(#world.dones, 0)
		world.complete(0, OK_LINE, "")
		helpers.assert_eq(world.dones, { "Diagnostic native resources retired." })
		helpers.assert_eq(world.timers[1].stopped, true)
		helpers.assert_eq(actor.cancel(), "settled")
		helpers.assert_eq(world.replies[1].state, "ok", "a late cancel keeps the chosen result")
		helpers.assert_eq(world.replies[1].detail, "nonce_acknowledged")
		helpers.assert_eq(#world.replies, 1)
		helpers.assert_eq(#world.dones, 1)
		helpers.assert_eq(actor.snapshot(), { state = "ok", detail = "nonce_acknowledged", cleanup = "settled",
			native_status = 0, runtime_pid = 41, sender_context = "driver_spawned_osascript",
			qualification_scope = "local_runtime_nonce" })
		helpers.assert_eq(world.replies[1].runtime_pid, 41)
	end)

	case("cancel answers pending until the task settles", {}, function(probe, world)
		local actor = world.start()
		helpers.assert_eq(actor.cancel(), "pending")
		helpers.assert_eq(world.terminated, 1)
		helpers.assert_eq(probe.active_count(), 1)
		world.tasks[1].settled = true
		helpers.assert_eq(actor.cancel(), "settled")
		helpers.assert_eq(world.terminated, 1, "a settled task is not terminated again")
		helpers.assert_eq(#world.replies, 1, "retrying the cleanup never delivers the result twice")
		helpers.assert_eq(probe.active_count(), 0)
	end)

end)

helpers.describe("healthcheck AppleEvent diagnostic: retirement", function()
	case("releases a task that its termination settles", { terminate_settles = true }, function(probe, world)
		local actor = world.start()
		helpers.assert_eq(actor.cancel(), "settled")
		helpers.assert_eq(probe.active_count(), 0)
	end)

	local refusing = {}
	case("retains a task whose settlement cannot be read", refusing, function(probe, world)
		local actor = world.start()
		refusing.is_settled_throws = true
		helpers.assert_eq(actor.cancel(), "pending")
		helpers.assert_eq(world.terminated, 1)
		helpers.assert_eq(probe.active_count(), 1)
		refusing.is_settled_throws = false
		world.tasks[1].settled = true
		helpers.assert_eq(actor.cancel(), "settled")
	end)

	case("logs a result callback that raises", {}, function(probe, world)
		world.start(0, function() error("controlled consumer refusal") end)
		world.complete(0, OK_LINE, "")
		helpers.assert_eq(world.errors, { "Diagnostic result callback refused." })
		helpers.assert_eq(probe.active_count(), 0)
	end)

	case("answers busy while another probe holds native resources", {}, function(probe, world)
		world.start()
		local claimed
		local returned = probe.body({ timeout_ms = 1 })(function(result) claimed = result end, function() end, 0)
		helpers.assert_nil(returned)
		helpers.assert_eq(claimed, { state = "not_run", detail = "probe_busy", cleanup = "settled",
			sender_context = "driver_spawned_osascript", qualification_scope = "local_runtime_nonce" })
		helpers.assert_eq(#world.tasks, 1)
	end)
end)

helpers.describe("healthcheck AppleEvent diagnostic: admission", function()
	case("refuses invalid timings, owners and clocks without claiming the body", {}, function(probe)
		local nan = 0 / 0
		for _, config in ipairs({ false, {}, { timeout_ms = 0 }, { timeout_ms = -5 }, { timeout_ms = 1.5 },
			{ timeout_ms = "1" }, { timeout_ms = nan }, { timeout_ms = 2 ^ 53 } }) do
			local ok, err = pcall(probe.body, config or nil)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):match("Invalid diagnostic timing$"), "Invalid diagnostic timing")
		end
		helpers.assert_eq(type(probe.body({ timeout_ms = 2 ^ 53 - 1 })), "function")
		local body = probe.body({ timeout_ms = 1 })
		local function refused(message, ...)
			local ok, err = pcall(body, ...)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):sub(-#message), message)
		end
		local noop = function() end
		refused("Invalid diagnostic owner", nil, noop, 0)
		refused("Invalid diagnostic owner", noop, nil, 0)
		for _, started in ipairs({ false, -1, nan, math.huge, "0" }) do
			refused("Original diagnostic clock unavailable", noop, noop, started or nil)
		end
		helpers.assert_eq(probe.active_count(), 0)
		local reply
		body(function(result) reply = result end, noop, 0)
		refused("Diagnostic body already claimed", noop, noop, 0)
		helpers.assert_nil(reply, "the claimed body still waits for its process")
		helpers.assert_eq(probe.active_count(), 1)
	end)

	case("refuses each malformed runtime identity", {}, function(probe, world)
		local good = { processID = 41, bundlePath = APP, bundleID = "owned.example",
			executablePath = APP .. "/Contents/MacOS/" .. ENGINE }
		local function moved(path)
			return { bundlePath = path, executablePath = path .. "/Contents/MacOS/" .. ENGINE }
		end
		for index, change in ipairs({
			{ processID = 2 ^ 53 }, { processID = 0 / 0 }, moved("owned/Example.app"), moved("/owned/Example.ap"),
			moved("/own\ned/Example.app"), { bundleID = "" }, { bundleID = 7 },
			{ executablePath = APP .. "/Contents/MacOS/Other" }, { bundlePath = 3 },
		}) do
			local info = {}
			for key, value in pairs(good) do info[key] = value end
			for key, value in pairs(change) do info[key] = value end
			hs.processInfo = info
			world.start()
			helpers.assert_eq(world.replies[index].detail, "runtime_identity_unavailable", "row " .. index)
		end
		hs.processInfo = nil
		world.start()
		helpers.assert_eq(world.replies[#world.replies].state, "not_run")
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(probe.active_count(), 0)
	end)

end)

helpers.describe("healthcheck AppleEvent diagnostic: native work never started", function()
	for _, row in ipairs({
		{ "unknown scripting state", { allowed = "absent" }, 0, "not_run", "scripting_state_unavailable" },
		{ "disabled scripting", { allowed = false }, 0, "not_run", "scripting_disabled" },
		{ "a clock behind the original start", {}, 5, "error", "native_operation_refused" },
		{ "a negative native clock", { clock = function() return -1 end }, 0, "error", "native_operation_refused" },
		{ "an infinite native clock", { clock = function() return math.huge end }, 0, "error", "native_operation_refused" },
		{ "a non-string nonce", { uuid = 12 }, 0, "error", "native_operation_refused" },
		{ "a short nonce", { uuid = "abc" }, 0, "error", "native_operation_refused" },
		{ "a long nonce", { uuid = NONCE .. "a" }, 0, "error", "native_operation_refused" },
		{ "a non-hex nonce", { uuid = "0123456789abcdef0123456789abcdeg" }, 0, "error", "native_operation_refused" },
		{ "a cancel at registration", { cancel_at_registration = true }, 0, "cancelled", "cancelled" },
	}) do
		case("starts no native work for " .. row[1], row[2], function(probe, world)
			world.start(row[3])
			helpers.assert_eq(world.replies[1].state, row[4])
			helpers.assert_eq(world.replies[1].detail, row[5])
			helpers.assert_eq(world.replies[1].cleanup, "settled")
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(probe.active_count(), 0)
		end)
	end

end)

helpers.describe("healthcheck AppleEvent diagnostic: deadline and refusals", function()
	case("arms the last millisecond of the budget", {}, function(_, world)
		world.now = 9999
		world.start()
		helpers.assert_eq(world.timers[1].delay, 0.001)
		helpers.assert_eq(#world.tasks, 1)
	end)

	case("expires without a timer when no budget is left", {}, function(probe, world)
		world.now = 10000
		world.start()
		helpers.assert_eq(world.replies[1].state, "timeout")
		helpers.assert_eq(world.replies[1].detail, "deadline_expired")
		helpers.assert_eq(#world.timers, 0)
		helpers.assert_eq(probe.active_count(), 0)
	end)

	case("expires when arming the deadline used the budget",
		{ after_hook = function(world) world.now = 10000 end }, function(probe, world)
		world.start()
		helpers.assert_eq(world.replies[1].state, "timeout")
		helpers.assert_eq(world.replies[1].detail, "deadline_expired")
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(probe.active_count(), 0)
	end)

	for _, row in ipairs({
		{ "a refused timer observer", { timer_observer_refused = true }, "timer_observer_refused", 0 },
		{ "an uncommitted timer", { timer_uncommitted = true }, "timer_start_refused", 0 },
		{ "a refused task observer", { task_observer_refused = true }, "native_observer_refused", 1 },
		{ "a refused start", { start_refused = true }, "native_start_refused", 1 },
		{ "an identity change while arming", { after_hook = function() hs.processInfo.processID = 42 end },
			"native_operation_refused", 0 },
	}) do
		case("names the refusal of " .. row[1], row[2], function(probe, world)
			world.start()
			helpers.assert_eq(world.replies[1].state, "error")
			helpers.assert_eq(world.replies[1].detail, row[3])
			helpers.assert_eq(#world.tasks, row[4])
			helpers.assert_eq(probe.active_count(), 0)
		end)
	end

	case("retires a probe whose spawn raised", { spawn_throws = true }, function(probe, world)
		world.start()
		helpers.assert_eq(world.replies[1].detail, "native_operation_refused")
		helpers.assert_eq(world.replies[1].cleanup, "settled", "no handle means nothing was started")
		helpers.assert_eq(probe.active_count(), 0)
	end)

	case("times out on its own deadline and stops the task", {}, function(_, world)
		local actor = world.start()
		world.timers[1].callback()
		helpers.assert_eq(world.replies[1].state, "timeout")
		helpers.assert_eq(world.replies[1].detail, "deadline_expired")
		helpers.assert_eq(world.terminated, 1)
		helpers.assert_eq(actor.snapshot().cleanup, "pending")
	end)
end)

helpers.describe("healthcheck AppleEvent diagnostic: reply", function()
	for _, row in ipairs({
		{ "an unterminated acknowledgement", 0, "OK:41:" .. NONCE, "", "ok", "nonce_acknowledged", 0 },
		{ "a non-zero exit with a valid frame", 2, OK_LINE, "", "error", "native_exit" },
		{ "any stderr", 0, OK_LINE, "warning", "error", "native_output_refused" },
		{ "no stdout", 0, nil, "", "error", "native_output_refused" },
		{ "the largest status", 0, "ERR:2147483647\n", "", "error", "native_refused", 2147483647 },
		{ "the smallest status", 0, "ERR:-2147483648\n", "", "error", "native_refused", -2147483648 },
		{ "a status above 32 bits", 0, "ERR:2147483648\n", "", "error", "native_output_refused" },
		{ "a zero status", 0, "ERR:0\n", "", "error", "native_output_refused" },
		{ "an empty status", 0, "ERR:\n", "", "error", "native_output_refused" },
		{ "a status below 32 bits", 0, "ERR:-2147483649\n", "", "error", "native_output_refused" },
		{ "a reply longer than any frame", 0, OK_LINE .. "x", "", "error", "native_output_refused" },
		{ "refused automation", 0, "ERR:-1743\n", "", "error", "permission_refused", -1743 },
		{ "missing consent", 0, "ERR:-1744\n", "", "error", "consent_required", -1744 },
		{ "a native timeout", 0, "ERR:-1712\n", "", "timeout", "native_timeout", -1712 },
	}) do
		case("reads " .. row[1], {}, function(_, world)
			world.start()
			world.complete(row[2], row[3], row[4])
			helpers.assert_eq(world.replies[1].state, row[5])
			helpers.assert_eq(world.replies[1].detail, row[6])
			helpers.assert_eq(world.replies[1].native_status, row[7])
		end)
	end

end)

helpers.describe("healthcheck AppleEvent diagnostic: identity and clock at the reply", function()
	case("refuses a reply whose identity cannot be read", {}, function(_, world)
		world.start()
		hs.processInfo = setmetatable({}, { __index = function() error("controlled identity refusal") end })
		world.complete(0, OK_LINE, "")
		helpers.assert_eq(world.replies[1].detail, "runtime_identity_changed")
	end)

	for _, field in ipairs({ "bundlePath", "bundleID" }) do
		case("refuses a reply after the runtime's " .. field .. " changed", {}, function(_, world)
			world.start()
			if field == "bundlePath" then
				hs.processInfo.bundlePath = "/other/Example.app"
				hs.processInfo.executablePath = "/other/Example.app/Contents/MacOS/" .. ENGINE
			else
				hs.processInfo.bundleID = "other.example"
			end
			world.complete(0, OK_LINE, "")
			helpers.assert_eq(world.replies[1].state, "error")
			helpers.assert_eq(world.replies[1].detail, "runtime_identity_changed")
		end)
	end

	--- Clock that fails from the given read after `world.armed` is set.
	local function failing_clock(from)
		local reads = 0
		return function(world)
			if not world.armed then return world.now * 1e6 end
			reads = reads + 1
			if reads >= from then return nil end
			return world.now * 1e6
		end
	end

	for index, name in ipairs({ "when reading the reply", "before acknowledging it" }) do
		case("refuses a success whose clock fails " .. name, { clock = failing_clock(index) }, function(_, world)
			world.start()
			world.armed = true
			world.complete(0, OK_LINE, "")
			helpers.assert_eq(world.replies[1].state, "error")
			helpers.assert_eq(world.replies[1].detail, "clock_refused")
		end)
	end

	case("expires a success whose retirement passed the deadline",
		{ cancel_hook = function(world) world.now = 10000 end }, function(_, world)
		world.start()
		world.complete(0, OK_LINE, "")
		helpers.assert_eq(world.replies[1].state, "timeout")
		helpers.assert_eq(world.replies[1].detail, "deadline_expired")
	end)

	case("accepts a reply one millisecond before the deadline", {}, function(_, world)
		world.start()
		world.now = 9999
		world.complete(0, OK_LINE, "")
		helpers.assert_eq(world.replies[1].state, "ok")
	end)
end)
