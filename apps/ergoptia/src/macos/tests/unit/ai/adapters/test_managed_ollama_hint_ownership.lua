--- tests/unit/ai/adapters/test_managed_ollama_hint_ownership.lua

--- ==============================================================================
--- MODULE: Optional Runtime Metadata Ownership
--- DESCRIPTION:
--- Drives the metadata hint over controlled clock, timer, task, preflight and
--- file ports: admission of the public result, deadline and argv, caching,
--- cancellation, preflight and physical retirement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Settings = require("ai.engine.bootstrap.retry_generated")

local DIR, DRIVER = "/opt/managed", "/app/driver"

local SCOPE = { "ai.adapters.managed_ollama_hint", "core.fs.adapters.file_system",
	"ai.engine.bootstrap.managed_native_python", "core.events.timer_scheduler", "core.process.adapters.shell_runner",
	"core.process.adapters.task_lifecycle", "core.logger.engine.logger" }

local function answer(changes)
	local value = { version = 1, candidate = DIR .. "/ollama", budgets = { admission = 5, idle = 6, retirement = 7 } }
	for key, change in pairs(changes or {}) do
		if change == "nil" then value[key] = nil else value[key] = change end
	end
	return Json.encode(value)
end

--- Runs body over a hint whose every native port is scripted by `world`.
local function with_hint(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { clock = 1000, spawns = {}, timers = {}, started = {}, terminated = {}, warnings = {},
			resolves = {}, cancels = 0, files = {}, directory = "directory", start_result = true, terminate_result = true,
			committed = true, cancel_result = true, observed = true, python = "/native/python3", cancel_preflight = true,
			preflight_registered = true, attributes = { mode = "file", size = 1, modification = 2, change = 3, ino = 4,
				dev = 5, permissions = "rw-------" } }
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, format, ...) world.warnings[#world.warnings + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function(path)
			world.files[#world.files + 1] = path
			if world.file_raise then error("refused") end
			local attributes = {}
			for key, value in pairs(world.attributes) do attributes[key] = value end
			if world.missing == path then return nil, "absent" end
			return attributes, world.file_status or "ok"
		end }
		package.loaded["ai.engine.bootstrap.managed_native_python"] = {
			resolve = function(budget)
				world.resolves[#world.resolves + 1] = budget
				if world.resolve_hook then return world.resolve_hook() end
				return world.python, world.python_state
			end,
			onSettled = function(callback)
				world.preflight_callback = callback
				world.preflight_registrations = (world.preflight_registrations or 0) + 1
				if world.preflight_now then callback() end
				return world.preflight_registered
			end,
			cancel = function() world.cancels = world.cancels + 1; return world.cancel_preflight end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			awake_time = function()
				local value = world.clock
				if world.clock_sequence then value = table.remove(world.clock_sequence, 1) or world.clock end
				if value == "raise" then error("refused") end
				return value
			end,
			after = function(delay, fn)
				if world.after_raise then error("refused") end
				local timer = { delay = delay, fn = fn, cancels = 0 }
				world.timers[#world.timers + 1] = timer
				if world.fire_at_once then fn() end
				return timer, world.committed
			end,
			cancel = function(timer)
				timer.cancels = timer.cancels + 1
				if world.cancel_raise then error("refused") end
				return world.cancel_result
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(python, args, done, chunk, env, private)
			if world.spawn_raise then error("refused") end
			if world.spawn_result then return world.spawn_result end
			local handle = { python = python, args = args, done = done, private = private, settled = false }
			handle.isSettled = function()
				if world.settled_raise then error("refused") end
				return handle.settled
			end
			handle.onSettled = function(observer)
				if world.register_raise then error("refused") end
				handle.observer = observer
				return world.observed
			end
			world.spawns[#world.spawns + 1] = handle
			if world.spawn_hook then world.spawn_hook(handle) end
			return handle
		end }
		package.loaded["core.process.adapters.task_lifecycle"] = {
			start = function(handle, label)
				world.started[#world.started + 1] = { handle, label }
				if world.start_hook then world.start_hook(handle) end
				return world.start_result
			end,
			terminate = function(handle, label)
				world.terminated[#world.terminated + 1] = { handle, label }
				return world.terminate_result
			end,
		}
		package.loaded["ai.adapters.managed_ollama_hint"] = nil
		helpers.load_with_stubs("ai.adapters.managed_ollama_hint")
		hs.fs.symlinkAttributes = function(path)
			if world.directory == "raise" then error("refused") end
			if world.directory == "none" then return nil end
			world.queried = path
			return { mode = world.directory }
		end
		hs.processInfo = { arch = "arm64" }
		body(require("ai.adapters.managed_ollama_hint"), world)
	end)
end

local function get(hint) return hint.get(DIR, DRIVER) end

--- Completes the latest task physically.
local function finish(world, status, stdout, stderr)
	local handle = world.spawns[#world.spawns]
	handle.settled = true
	handle.done(status or 0, stdout or answer(), stderr or "")
end

helpers.describe("metadata snapshot admission", function()
	helpers.it("needs a real directory and reads exactly the eight owned files", function()
		for _, directory in ipairs({ "file", "none", "raise" }) do
			with_hint(function(hint, world)
				world.directory = directory
				local results = table.pack(get(hint))
				helpers.assert_nil(results[1])
				helpers.assert_nil(results[2])
				helpers.assert_eq(#world.resolves, 0)
				helpers.assert_eq(#world.files, 0)
			end)
		end
		with_hint(function(hint, world)
			get(hint)
			helpers.assert_eq(world.queried, DIR)
			local files = {}
			for index = 1, 8 do files[index] = world.files[index] end
			helpers.assert_eq(files, {
				DIR .. "/.ergopti-managed-runtime.json", DIR .. "/ollama",
				DRIVER .. "/../_shared/ai/data/managed_ollama_runtime.json",
				DRIVER .. "/../_shared/ai/data/managed_ollama_release.json",
				DRIVER .. "/../_shared/ai/data/managed_ollama_bootstrap.json",
				DRIVER .. "/ai/engine/network-retry.sh", DRIVER .. "/ai/engine/ollama/managed_ollama_hint.py",
				DRIVER .. "/../_shared/core/network/data/bootstrap_retry.json",
			})
		end)
	end)

	helpers.it("refuses a missing, foreign or unreadable file", function()
		for _, arrange in ipairs({ function(w) w.missing = DIR .. "/ollama" end, function(w) w.file_raise = true end,
			function(w) w.file_status = "other" end, function(w) w.attributes.mode = "link" end }) do
			with_hint(function(hint, world)
				arrange(world)
				helpers.assert_nil(get(hint))
				helpers.assert_eq(#world.resolves, 0)
			end)
		end
	end)

	helpers.it("drops a cached answer when any watched attribute changes", function()
		for _, field in ipairs({ "size", "modification", "change", "ino", "dev", "permissions" }) do
			with_hint(function(hint, world)
				get(hint)
				finish(world)
				helpers.assert_true(get(hint) ~= nil)
				world.attributes[field] = "changed"
				helpers.assert_eq(select(2, get(hint)), "pending", field)
				helpers.assert_eq(#world.spawns, 2)
			end)
		end
	end)
end)

helpers.describe("metadata task dispatch", function()
	helpers.it("arms the deadline and launches isolated Python with the remaining budget", function()
		with_hint(function(hint, world)
			world.resolve_hook = function() world.clock = 1004; return world.python end
			local result, state = get(hint)
			helpers.assert_nil(result)
			helpers.assert_eq(state, "pending")
			helpers.assert_eq(world.timers[1].delay, Settings.admission_seconds)
			helpers.assert_eq(world.resolves, { Settings.admission_seconds })
			local handle = world.spawns[1]
			helpers.assert_eq(handle.python, "/native/python3")
			helpers.assert_eq(handle.args, { "-IB", DRIVER .. "/ai/engine/ollama/managed_ollama_hint.py",
				"--timeout-seconds", tostring(Settings.admission_seconds - 4), "--policy-sha256", Settings.source_sha256,
				"--architecture", "arm64" })
			helpers.assert_eq(handle.private, true)
			helpers.assert_eq(world.started[1][2], "managed Ollama metadata")
			helpers.assert_eq(hint._active_tasks[handle], true)
			local pinned = 0
			for _ in pairs(hint._active_tasks) do pinned = pinned + 1 end
			helpers.assert_eq(pinned, 2)
			finish(world)
			helpers.assert_nil(next(hint._active_tasks))
			helpers.assert_eq(world.timers[1].cancels, 1)
		end)
	end)

	helpers.it("launches on x86_64 and refuses any other processor", function()
		with_hint(function(hint, world)
			hs.processInfo = { arch = "x86_64" }
			get(hint)
			helpers.assert_eq(world.spawns[1].args[8], "x86_64")
		end)
		with_hint(function(hint, world)
			hs.processInfo = { arch = "i386" }
			local result, state = get(hint)
			helpers.assert_nil(result)
			helpers.assert_nil(state)
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	helpers.it("fails without a native interpreter, answering it once more before a new attempt", function()
		for _, python in ipairs({ false, "relative/python", "" }) do
			with_hint(function(hint, world)
				world.python = python or nil
				local result, state = get(hint)
				helpers.assert_nil(result)
				helpers.assert_nil(state)
				helpers.assert_eq(#world.spawns, 0)
				helpers.assert_eq(#world.resolves, 1)
				helpers.assert_nil(get(hint))
				helpers.assert_eq(#world.resolves, 1, "the transient refusal is served once")
				get(hint)
				helpers.assert_eq(#world.resolves, 2)
			end)
		end
	end)

	helpers.it("treats a task that cannot be constructed as a transient failure", function()
		for _, arrange in ipairs({ function(w) w.spawn_raise = true end, function(w) w.spawn_result = 5 end }) do
			with_hint(function(hint, world)
				arrange(world)
				local result, state = get(hint)
				helpers.assert_nil(result)
				helpers.assert_nil(state)
				helpers.assert_nil(next(hint._active_tasks))
				helpers.assert_eq(#world.warnings, 0)
			end)
		end
	end)

	helpers.it("never starts a task that cannot be observed or already ended", function()
		local cases = {
			function(w) w.register_raise = true end,
			function(w) w.observed = false end,
			function(w) w.spawn_hook = function(h) h.settled = true end end,
			function(w) w.spawn_hook = function() w.clock = w.clock + Settings.admission_seconds end end,
			function(w) w.committed = false end,
			function(w) w.after_raise = true end,
		}
		for index, arrange in ipairs(cases) do
			with_hint(function(hint, world)
				arrange(world)
				get(hint)
				helpers.assert_eq(#world.started, 0, "case " .. index)
			end)
		end
		with_hint(function(hint, world)
			world.settled_raise = true
			helpers.assert_eq(select(2, get(hint)), "pending")
			helpers.assert_eq(#world.started, 0)
			helpers.assert_eq(#world.terminated, 1)
		end)
	end)

	helpers.it("terminates a refused start and keeps retrying a refused signal", function()
		with_hint(function(hint, world)
			world.start_result, world.terminate_result = false, false
			helpers.assert_eq(select(2, get(hint)), "pending")
			helpers.assert_eq(#world.terminated, 1)
			helpers.assert_eq(world.terminated[1][1], world.spawns[1])
			helpers.assert_eq(world.terminated[1][2], "managed Ollama metadata rollback")
			helpers.assert_eq(hint.cancel(), false)
			helpers.assert_eq(#world.terminated, 2)
			world.terminate_result = true
			hint.cancel()
			hint.cancel()
			helpers.assert_eq(#world.terminated, 3, "an accepted signal is not repeated")
			world.spawns[1].settled = true
			helpers.assert_eq(hint.cancel(), true)
		end)
	end)

	helpers.it("accepts a completion delivered while the start dispatches", function()
		with_hint(function(hint, world)
			world.start_hook = function(handle)
				handle.settled = true
				handle.done(0, answer(), "")
			end
			local result, state = get(hint)
			helpers.assert_eq(result.candidate, DIR .. "/ollama")
			helpers.assert_nil(state)
			helpers.assert_eq(select("#", get(hint)), 1)
		end)
	end)
end)

helpers.describe("metadata result admission", function()
	local function outcome(status, stdout, stderr)
		local first, warnings, spawns
		with_hint(function(hint, world)
			get(hint)
			finish(world, status, stdout, stderr)
			first = get(hint)
			get(hint)
			warnings, spawns = world.warnings, #world.spawns
		end)
		return first, warnings, spawns
	end

	helpers.it("admits and caches the exact public shape", function()
		local value, warnings, spawns = outcome(0, answer(), "")
		helpers.assert_eq(value, { version = 1, candidate = DIR .. "/ollama",
			budgets = { admission = 5, idle = 6, retirement = 7 } })
		helpers.assert_eq(warnings, {})
		helpers.assert_eq(spawns, 1)
		helpers.assert_true(outcome(0, answer({ budgets = { admission = 9007199254740991, idle = 1, retirement = 1 } }),
			"") ~= nil)
	end)

	helpers.it("refuses every other shape without probing again", function()
		local bad = {
			"not json", "5", answer({ version = 2 }), answer({ candidate = "/other/ollama" }),
			answer({ budgets = 5 }), answer({ budgets = "nil" }), answer({ extra = 1 }),
			answer({ budgets = { admission = 1, idle = 1 } }),
			answer({ budgets = { admission = 1, idle = 1, retirement = 1, other = 1 } }),
			answer({ budgets = { admission = 1, idle = 1, other = 1 } }),
			answer({ budgets = { admission = 0, idle = 1, retirement = 1 } }),
			answer({ budgets = { admission = 1, idle = -1, retirement = 1 } }),
			answer({ budgets = { admission = 1, idle = 1, retirement = 1.5 } }),
			answer({ budgets = { admission = 1, idle = 1, retirement = "1" } }),
			answer({ budgets = { admission = 9007199254740992.0, idle = 1, retirement = 1 } }),
		}
		for index, raw in ipairs(bad) do
			local value, warnings, spawns = outcome(0, raw, "")
			helpers.assert_nil(value, "case " .. index)
			helpers.assert_eq(spawns, 1, "case " .. index)
			helpers.assert_eq(#warnings, 1, "case " .. index)
		end
	end)

	helpers.it("requires a zero exit, empty stderr and a string result, and names the refusal", function()
		local value, warnings = outcome(1, answer(), "")
		helpers.assert_nil(value)
		helpers.assert_eq(warnings, { "Owned Ollama runtime metadata refused (exit=1): " })
		value, warnings = outcome(0, answer(), "check failed \n\n")
		helpers.assert_nil(value)
		helpers.assert_eq(warnings, { "Owned Ollama runtime metadata refused (exit=0): check failed" })
		value, warnings = outcome(78, "", string.rep("x", 300))
		helpers.assert_eq(warnings, { "Owned Ollama runtime metadata refused (exit=78): " .. string.rep("x", 200) })
		with_hint(function(hint, world)
			get(hint)
			local handle = world.spawns[1]
			handle.settled = true
			handle.done(0, nil, "")
			helpers.assert_nil(get(hint))
		end)
	end)

	helpers.it("refuses a result when the deadline passed or the files moved", function()
		with_hint(function(hint, world)
			get(hint)
			world.clock = world.clock + Settings.admission_seconds
			finish(world)
			helpers.assert_nil(get(hint))
			helpers.assert_eq(#world.warnings, 0)
			helpers.assert_eq(select(2, get(hint)), "pending", "the cancelled answer is served once")
		end)
		with_hint(function(hint, world)
			get(hint)
			world.attributes.size = 9
			finish(world)
			helpers.assert_eq(#world.warnings, 0)
			world.attributes.size = 1
			helpers.assert_nil(get(hint))
		end)
	end)
end)

helpers.describe("metadata cancellation and retirement", function()
	helpers.it("answers true when idle", function()
		with_hint(function(hint) helpers.assert_eq(hint.cancel(), true) end)
	end)

	helpers.it("terminates on cancel and waits for physical retirement", function()
		with_hint(function(hint, world)
			get(hint)
			helpers.assert_eq(hint.cancel(), false)
			helpers.assert_eq(#world.terminated, 1)
			finish(world)
			helpers.assert_eq(hint.cancel(), true)
			helpers.assert_nil(next(hint._active_tasks))
		end)
	end)

	helpers.it("terminates when the deadline timer fires and settles through the handle observer", function()
		with_hint(function(hint, world)
			get(hint)
			world.timers[1].fn()
			helpers.assert_eq(#world.terminated, 1)
			local handle = world.spawns[1]
			handle.settled = true
			handle.observer()
			helpers.assert_nil(next(hint._active_tasks))
			helpers.assert_eq(#world.warnings, 0)
		end)
	end)

	helpers.it("retries a timer that refuses or raises on cancel", function()
		for _, arrange in ipairs({ function(w) w.cancel_result = false end, function(w) w.cancel_raise = true end }) do
			with_hint(function(hint, world)
				get(hint)
				arrange(world)
				finish(world)
				helpers.assert_eq(select(2, get(hint)), "pending")
				world.cancel_result, world.cancel_raise = true, nil
				helpers.assert_true(get(hint) ~= nil)
				helpers.assert_eq(world.timers[1].cancels, 3)
			end)
		end
	end)

	helpers.it("cancels a pending transaction and reports it when the clock cannot be read", function()
		for _, clock in ipairs({ "raise", -1, math.huge, "nan", false }) do
			with_hint(function(hint, world)
				get(hint)
				world.clock = clock == "nan" and 0 / 0 or clock
				local result, state = get(hint)
				helpers.assert_nil(result)
				helpers.assert_eq(state, "pending", tostring(clock))
				helpers.assert_eq(#world.terminated, 1)
				world.spawns[1].settled = true
				result, state = get(hint)
				helpers.assert_nil(result)
				helpers.assert_nil(state)
				helpers.assert_nil(next(hint._active_tasks))
			end)
		end
	end)

	helpers.it("forgets the cache when the clock cannot be read", function()
		with_hint(function(hint, world)
			get(hint)
			finish(world)
			helpers.assert_true(get(hint) ~= nil)
			world.clock = -1
			local results = table.pack(get(hint))
			helpers.assert_nil(results[1])
			helpers.assert_nil(results[2])
			world.clock = 0
			helpers.assert_eq(select(2, get(hint)), "pending", "a zero clock is valid and the cache is gone")
		end)
	end)

	helpers.it("cancels when the clock fails between admission and dispatch", function()
		with_hint(function(hint, world)
			world.resolve_hook = function() world.clock = "raise"; return world.python end
			get(hint)
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)
end)

helpers.describe("metadata interpreter preflight", function()
	local function preflight(world)
		world.python, world.python_state = nil, "pending"
	end

	helpers.it("waits for the preflight and registers one observer", function()
		with_hint(function(hint, world)
			preflight(world)
			helpers.assert_eq(select(2, get(hint)), "pending")
			get(hint)
			helpers.assert_eq(world.preflight_registrations, 1)
			helpers.assert_eq(#world.spawns, 0)
			world.python, world.python_state = "/native/python3", nil
			world.preflight_callback()
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("continues after an observer that settles during registration", function()
		with_hint(function(hint, world)
			preflight(world)
			world.preflight_now = true
			local answers = 0
			world.resolve_hook = function()
				answers = answers + 1
				if answers == 1 then return nil, "pending" end
				return "/native/python3"
			end
			get(hint)
			helpers.assert_eq(answers, 2)
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("cancels an unobservable preflight", function()
		with_hint(function(hint, world)
			preflight(world)
			world.preflight_registered = false
			local result, state = get(hint)
			helpers.assert_nil(result)
			helpers.assert_nil(state)
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("keeps the transaction until the preflight cancels", function()
		with_hint(function(hint, world)
			preflight(world)
			get(hint)
			world.cancel_preflight = false
			helpers.assert_eq(hint.cancel(), false)
			helpers.assert_eq(world.cancels, 1)
			world.cancel_preflight = true
			helpers.assert_eq(hint.cancel(), true)
			helpers.assert_eq(world.cancels, 2)
			helpers.assert_eq(#world.spawns, 0)
			helpers.assert_eq(world.timers[1].cancels, 1)
		end)
	end)
end)

helpers.describe("metadata reentrancy and clock edges", function()
	helpers.it("needs a native file system", function()
		for _, arrange in ipairs({ function() hs.fs = nil end, function() hs.fs.symlinkAttributes = nil end }) do
			with_hint(function(hint, world)
				arrange()
				helpers.assert_nil(get(hint))
				helpers.assert_eq(#world.files, 0)
			end)
		end
	end)

	helpers.it("probes nothing on an infinite clock", function()
		with_hint(function(hint, world)
			world.clock = math.huge
			helpers.assert_nil(get(hint))
			helpers.assert_eq(#world.files, 0)
			helpers.assert_eq(#world.resolves, 0)
		end)
	end)

	helpers.it("cancels from a clock failure observed while the start dispatches", function()
		with_hint(function(hint, world)
			world.start_hook = function()
				world.clock = -1
				get(hint)
				world.clock = 1000
			end
			get(hint)
			helpers.assert_eq(#world.terminated, 1)
		end)
	end)

	helpers.it("ignores a late observer of a retired task", function()
		with_hint(function(hint, world)
			get(hint)
			local first = world.spawns[1]
			finish(world)
			world.attributes.size = 2
			get(hint)
			first.observer()
			helpers.assert_eq(hint.cancel(), false, "the successor is still owned")
		end)
	end)

	helpers.it("waits for the timer handle when it fires while being armed", function()
		with_hint(function(hint, world)
			world.fire_at_once = true
			get(hint)
			helpers.assert_eq(#world.resolves, 0)
			helpers.assert_eq(world.timers[1].cancels, 1)
		end)
	end)

	helpers.it("does not advance again from inside its own preflight", function()
		with_hint(function(hint, world)
			local nested = false
			world.resolve_hook = function()
				if not nested then nested = true; get(hint) end
				return "/native/python3"
			end
			get(hint)
			helpers.assert_eq(#world.resolves, 1)
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("consumes each preflight settlement once and cancels none while waiting", function()
		with_hint(function(hint, world)
			world.preflight_now = true
			world.resolve_hook = function()
				if #world.resolves < 4 then return nil, "pending" end
				return "/native/python3"
			end
			get(hint)
			helpers.assert_eq(#world.resolves, 2)
			get(hint)
			helpers.assert_eq(#world.resolves, 3)
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("cancels the preflight once, and only when one is pending", function()
		with_hint(function(hint, world)
			world.python, world.python_state = nil, "pending"
			get(hint)
			world.cancel_result = false
			helpers.assert_eq(hint.cancel(), false)
			world.cancel_result = true
			helpers.assert_eq(hint.cancel(), true)
			helpers.assert_eq(world.cancels, 1)
		end)
		with_hint(function(hint, world)
			get(hint)
			hint.cancel()
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("settles a task that was never started", function()
		with_hint(function(hint, world)
			world.observed = false
			get(hint)
			world.spawns[1].settled = true
			helpers.assert_eq(hint.cancel(), true)
		end)
	end)

	helpers.it("terminates at once when the deadline passes during the start", function()
		with_hint(function(hint, world)
			world.start_hook = function() world.clock = 1000 + Settings.admission_seconds end
			get(hint)
			helpers.assert_eq(#world.terminated, 1)
		end)
	end)

	helpers.it("arms the timer with the exact remainder", function()
		with_hint(function(hint, world)
			world.clock_sequence = { 1000, 1000 + Settings.admission_seconds - 0.5 }
			get(hint)
			helpers.assert_eq(world.timers[1].delay, 0.5)
		end)
	end)

	helpers.it("asks for an interpreter only while budget remains", function()
		for _, last in ipairs({ 1000 + Settings.admission_seconds, "raise" }) do
			with_hint(function(hint, world)
				-- admission, timer, expiry check, then the interpreter budget.
				world.clock_sequence = { 1000, 1000, 1000, last }
				get(hint)
				helpers.assert_eq(#world.resolves, 0, tostring(last))
			end)
		end
		with_hint(function(hint, world)
			world.clock_sequence = { 1000, 1000, 1000, 1000 + Settings.admission_seconds - 0.5 }
			get(hint)
			helpers.assert_eq(world.resolves, { 0.5 })
		end)
	end)

	helpers.it("launches only while budget remains after the preflight", function()
		with_hint(function(hint, world)
			world.resolve_hook = function() world.clock = 1000 + Settings.admission_seconds; return "/native/python3" end
			get(hint)
			helpers.assert_eq(#world.spawns, 0)
		end)
		with_hint(function(hint, world)
			world.resolve_hook = function() world.clock = 1000 + Settings.admission_seconds - 0.5; return "/native/python3" end
			get(hint)
			helpers.assert_eq(world.spawns[1].args[4], "0.5")
		end)
	end)

	helpers.it("retries after a refused processor or construction once the refusal was served", function()
		for _, arrange in ipairs({ function() hs.processInfo = { arch = "i386" } end,
			function(w) w.spawn_result = 5 end }) do
			with_hint(function(hint, world)
				arrange(world)
				get(hint)
				get(hint)
				helpers.assert_eq(#world.resolves, 1)
				get(hint)
				helpers.assert_eq(#world.resolves, 2)
			end)
		end
	end)
end)

return true
