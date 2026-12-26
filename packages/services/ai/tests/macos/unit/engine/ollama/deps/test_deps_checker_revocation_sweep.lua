--- tests/unit/ai/engine/ollama/deps/test_deps_checker_revocation_sweep.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Revocation Sweep
--- DESCRIPTION:
--- Every admission query is a point where ScriptControl can withdraw the run.
--- Each case below replays one phase once per query it makes and withdraws at
--- that one. From that instant the checker may ask nothing more of the window,
--- log nothing, publish no state, answer no caller and report the work undone.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function sec(section, key)
	return require("core.timing.engine.timings").sec(section, key)
end

--- Everything the checker has done so far that someone else can see.
local function effects(state, checker, heard)
	return {
		window = #state.ui, logs = #state.logs, daemon = #state.daemon_requests, heard = #heard,
		bootstrap = checker.get_state(), failure = checker.get_failure_message() or "",
		daemon_state = checker.get_daemon_state(), daemon_failure = checker.get_daemon_failure_message() or "",
	}
end

--- Runs `phase` with the run withdrawn at its nth admission query.
--- @return boolean reached False when the phase makes fewer than n queries.
local function withdrawn_at(n, options, arrange, phase)
	local reached = false
	F.run(options(), function(state, checker)
		local heard = {}
		local function caller(ok) heard[#heard + 1] = ok end
		checker.check_and_install_deps(caller)
		checker.check_and_install_deps(caller)
		arrange(state, checker)
		local queries, before = 0, nil
		state.epoch_hook = function()
			queries = queries + 1
			if queries ~= n then return end
			state.epoch = state.epoch + 1
			before = effects(state, checker, heard)
		end
		local result = phase(state, checker)
		state.epoch_hook = nil
		if not before then return end
		reached = true
		helpers.assert_eq(effects(state, checker, heard), before, "withdrawn at query " .. n)
		helpers.assert_true(not result, "work reported done after withdrawal at query " .. n)
	end)
	return reached
end

local function sweep(options, arrange, phase)
	local points = 0
	while withdrawn_at(points + 1, options, arrange, phase) do points = points + 1 end
	helpers.assert_true(points > 0, "the phase asks for admission")
end

local function plain() return {} end
local function nothing() end
local function open_window(state) state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "") end
local function complete(code, stderr)
	return function(state) return state.tasks[1]:complete(code, "", stderr) end
end
local function settle(ready)
	return function(state) return state.daemon_requests[1].on_settled(ready) end
end
local function succeed(state) state.tasks[1]:complete(0) end

local function refused_hide()
	return { timer_start_mode = function(timer)
		return timer.delay == sec("tooltip", "success_banner_autohide_ms") and "false" or "true"
	end }
end

local OUTPUT = "resolving\nOLLAMA_DOWNLOAD_PROGRESS 7\nOLLAMA_VERIFIED\nunpacking\n"

helpers.describe("Ollama checker output withdrawn at any query", function()
	helpers.it("stops a chunk that would open the window", function()
		sweep(plain, nothing, function(state) return state.tasks[1]:chunk(OUTPUT, "warning\n") end)
	end)

	helpers.it("stops a chunk written into an open window", function()
		sweep(plain, open_window, function(state) return state.tasks[1]:chunk(OUTPUT, "warning\n") end)
	end)

	helpers.it("refuses a chunk that completes no line yet", function()
		sweep(plain, open_window, function(state) return state.tasks[1]:chunk("half", "") end)
	end)

	helpers.it("stops the first step of a window kept from an earlier run", function()
		sweep(plain, function(state, checker)
			state.tasks[1]:complete(1, "", "broke\n")
			checker.check_and_install_deps(nil)
		end, function(state) return state.tasks[2]:chunk("OLLAMA_VERIFIED\n", "") end)
	end)
end)

helpers.describe("Ollama checker failure withdrawn at any query", function()
	helpers.it("stops a failure that has to open the window", function()
		sweep(plain, nothing, complete(1, "it broke\n"))
	end)

	helpers.it("stops a failure shown in the window already open", function()
		sweep(plain, open_window, complete(64, "refused\n"))
	end)

	helpers.it("stops a failure that another operation's window hides", function()
		sweep(function() return { ui_active = true, ui_session = 4 } end, nothing, complete(1, "broke\n"))
	end)
end)

helpers.describe("Ollama checker success withdrawn at any query", function()
	helpers.it("stops a silent completion before the daemon is asked", function()
		sweep(plain, nothing, complete(0, ""))
	end)

	helpers.it("stops a completion that walks the open window", function()
		sweep(plain, open_window, complete(0, ""))
	end)

	for _, ready in ipairs({ true, false }) do
		helpers.it("stops a daemon settling " .. tostring(ready), function()
			sweep(plain, function(state)
				open_window(state)
				succeed(state)
			end, settle(ready))
		end)
	end

	helpers.it("stops the completion over another owner's installation", function()
		sweep(function() return { resolve = { F.RESOLVED_BIN, nil, "homebrew" } } end,
			open_window, complete(0, ""))
	end)

	helpers.it("stops the close that runs at once when its delay is refused", function()
		sweep(refused_hide, function(state)
			open_window(state)
			succeed(state)
		end, settle(true))
	end)

	helpers.it("leaves a replaced window unclosed when the delay is refused", function()
		sweep(function()
			local options = refused_hide()
			local refuse = options.timer_start_mode
			options.timer_start_mode = function(timer)
				local mode = refuse(timer)
				if mode == "false" then options.ui_session = 99 end
				return mode
			end
			return options
		end, function(state)
			open_window(state)
			succeed(state)
		end, settle(true))
	end)

	helpers.it("stops a metadata wait when it fires", function()
		sweep(function() return { candidate = { nil, nil, "pending" } } end, succeed, function(state)
			return F.live_timer(state, sec("llm", "ollama_runtime_metadata_poll_ms")):fire() and nil
		end)
	end)
end)

helpers.describe("Ollama checker delayed work withdrawn at any query", function()
	local function close_pending(state)
		open_window(state)
		succeed(state)
		state.daemon_requests[1].on_settled(true)
	end

	local function fire_close(state)
		F.live_timer(state, sec("tooltip", "success_banner_autohide_ms")):fire()
	end

	helpers.it("stops the window close", function()
		sweep(plain, close_pending, fire_close)
	end)

	helpers.it("stops the close that finds the window replaced", function()
		sweep(plain, function(state)
			close_pending(state)
			state.ui_session = 99
		end, fire_close)
	end)

	helpers.it("stops a daemon request that is refused", function()
		sweep(function() return { daemon = function() return false end } end, nothing, complete(0, ""))
	end)
end)

--- Runs `phase` over an idle checker, pausing at its nth query.
--- @return boolean reached False when the phase makes fewer than n queries.
local function initial_withdrawn_at(n, arrange, phase, check)
	local reached = false
	F.run(nil, function(state, checker)
		arrange(state, checker)
		local queries, logged = 0, #state.logs
		state.epoch_hook = function()
			queries = queries + 1
			if queries ~= n then return end
			reached = true
			state.epoch, state.paused = state.epoch + 1, true
		end
		local result = phase(state, checker)
		state.epoch_hook = nil
		if not reached then return end
		local added = #state.logs - logged
		state.paused = false
		check(state, checker, result, n, added)
	end)
	return reached
end

helpers.describe("Ollama checker launch withdrawn at any query", function()
	local function sweep_idle(arrange, phase, check)
		local points = 0
		while initial_withdrawn_at(points + 1, arrange, phase, check) do points = points + 1 end
		helpers.assert_true(points > 0)
	end

	helpers.it("leaves no initial check armed", function()
		sweep_idle(nothing, function(_, checker) return checker.schedule_initial_check() end,
			function(state, _, result)
				helpers.assert_eq(result, false)
				helpers.assert_eq(F.live_timer(state), nil)
			end)
	end)

	helpers.it("starts nothing when the initial delay fires", function()
		sweep_idle(function(_, checker) checker.schedule_initial_check() end,
			function(state) F.live_timer(state, 0):fire() end,
			function(state, _, _, query, added)
				helpers.assert_eq(state.tasks[1] and state.tasks[1].starts or 0, 0)
				if query == 1 then helpers.assert_eq(added, 0, "a stale delay says nothing") end
			end)
	end)

	helpers.it("answers a caller of a withdrawn launch with a failure or not at all", function()
		local heard
		sweep_idle(function() heard = {} end,
			function(_, checker)
				return checker.check_and_install_deps(function(ok) heard[#heard + 1] = ok end)
			end,
			function(state, checker, result)
				helpers.assert_eq(result, false)
				helpers.assert_true(heard[1] ~= true and heard[2] == nil)
				helpers.assert_eq(checker.get_state(), "pending")
				helpers.assert_eq(#state.daemon_requests, 0)
				if F.logged(state, "debug", "intent acquisition refused") then
					helpers.assert_eq(heard, {}, "a refused intent takes no caller")
					return
				end
				if checker.is_task_running() then state.tasks[#state.tasks]:complete(143) end
				helpers.assert_true(checker.check_and_install_deps(nil))
			end)
	end)
end)
