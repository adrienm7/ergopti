--- tests/unit/ai/adapters/test_managed_ollama_hint_ownership.lua

--- ==============================================================================
--- MODULE: Optional Runtime Metadata Ownership
--- DESCRIPTION:
--- Drives the metadata hint over controlled clock, timer, task, preflight and
--- file ports: admission of the public result, deadline and argv, caching,
--- cancellation, preflight and physical retirement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Settings = require("ai.engine.bootstrap.retry_generated")
local Hint = require("tests.support.ai.managed_hint_fixture")
local DIR = Hint.DIR
local DRIVER = Hint.DRIVER
local answer = Hint.answer
local with_hint = Hint.with_hint
local get = Hint.get
local finish = Hint.finish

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
end)

helpers.describe("metadata task start refusals", function()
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
end)

helpers.describe("metadata result refusals", function()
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
end)

helpers.describe("metadata cancellation on clock failure", function()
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

return true
