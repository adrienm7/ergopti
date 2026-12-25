--- tests/unit/ai/engine/prediction/requests/test_engine_runtime_boundaries.lua

--- ==============================================================================
--- MODULE: Engine Wiring, Timers And User Activity
--- DESCRIPTION:
--- The one-time wiring and its refusals, the recovery of the managed Ollama
--- daemon, the typing pause, the revocation of pending work on user activity and
--- the questions the keymap bridge asks. A suspended driver answers every one of
--- them as if nothing was there.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local eq = helpers.assert_eq

local FETCH = "core.fetch_llm_prediction"
local BARE = { skip_init = true }

local function suspend(world) world.engine.set_runtime_guard(function() return false end) end

--- Raises with a text, blamed on this file.
--- @param text string
--- @param fn function
local function raises_here(text, fn)
	local ok, err = pcall(fn)
	eq(ok, false, "must raise: " .. text)
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "raised instead: " .. tostring(err))
	helpers.assert_true(tostring(err):find("test_engine_runtime_boundaries", 1, true) ~= nil, "the caller is blamed")
end

--- Shows one answer.
--- @param world table
local function show(world)
	local session = world.engine.open_answer_surface("Answers")
	eq(world.engine.show_answers(session, { "one" }, 1), true)
	world.calls = {}
end

helpers.describe("engine wiring", function()
	World.it("hands its own core, tooltip and metrics to its children", BARE, function(world)
		local warmup, streaming
		local warmup_init, handler_init = world.warmup.init, world.handler.init
		world.warmup.init = function(deps) warmup = deps; return warmup_init(deps) end
		world.handler.init = function(deps) streaming = deps; return handler_init(deps) end
		world.state.mappings = { {}, {} }
		eq(world.engine.init(world.state), true)
		helpers.assert_true(rawequal(warmup.core_llm, world.core) and rawequal(streaming.core_llm, world.core))
		helpers.assert_true(rawequal(streaming.tooltip, world.tooltip))
		helpers.assert_true(rawequal(streaming.keystats, package.loaded["metrics.engine"]))
		eq(warmup.get_llm_enabled(), true)
		eq(world.count("core.set_inference_client"), 0, "the backends keep their own clients")
		eq(world.logged("debug", "state injected (2 mapping(s))"), 1)
	end)

	World.it("accepts a state without mappings and arms real timers by default", BARE, function(world)
		world.state.mappings = nil
		eq(world.engine.init(world.state), true)
		eq(world.engine.start_timer(3), true)
		eq(world.armed()[1].delay, 3)
	end)

	World.it("injects a checked HTTP client", BARE, function(world)
		local client = { post = function() return true end, cancel = function() end }
		eq(world.engine.init(world.state, { HttpClient = client }), true)
		helpers.assert_true(rawequal(world.calls_of("core.set_inference_client")[1][1], client))
	end)
end)

helpers.describe("engine wiring refusals", function()
	World.it("refuses a state or ports that are no table", BARE, function(world)
		eq(world.engine.init(nil), false)
		eq(world.logged("error", "invalid core_state (expected table, got nil)"), 1)
		eq(world.engine.init(world.state, "ports"), false)
		eq(world.logged("error", "ports must be a table (got string)"), 1)
		eq(world.engine.start_live_prompt("x"), false, "nothing was wired")
		eq(world.engine.init(world.state), true, "a corrected call wires it")
	end)

	World.it("raises on a port that lacks a method, and stays unwired", BARE, function(world)
		for text, ports in pairs({
			["HttpClient lacks: cancel"] = { HttpClient = { post = function() end } },
			["TimerScheduler lacks: after"] = { TimerScheduler = { cancel = function() end } },
		}) do
			local ok, err = pcall(world.engine.init, world.state, ports)
			eq(ok, false)
			helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, tostring(err))
		end
		local paint = world.tooltip.show_predictions
		world.tooltip.show_predictions = nil
		eq(pcall(world.engine.init, world.state), false)
		world.tooltip.show_predictions = paint
		eq(world.engine.init(world.state), true)
		eq(world.level_count("warn"), 0, "no earlier call had wired it")
	end)

	World.it("stays unwired while a child refuses, then converges", BARE, function(world)
		local client = { post = function() return true end, cancel = function() end }
		for _, case in ipairs({
			{ owner = world.warmup, text = "warmup-controller dependency initialization refused" },
			{ owner = world.handler, text = "streaming-handler dependency initialization refused" },
		}) do
			local init = case.owner.init
			case.owner.init = function() return nil end
			eq(world.engine.init(world.state, { HttpClient = client }), false)
			case.owner.init = init
			eq(world.logged("error", case.text), 1)
			eq(world.engine.arm_chain(), false, "the engine is not usable")
		end
		eq(world.count("core.set_inference_client"), 0, "a refused wiring changes no client")
		eq(world.engine.init(world.state), true)
		eq(world.engine.arm_chain(), true)
	end)

	World.it("ignores a second wiring and refuses another state", {}, function(world)
		eq(world.engine.init(world.state), true)
		eq(world.logged("warn", "called more than once with the active state"), 1)
		eq(world.engine.init({ buffer = "other" }), false)
		eq(world.logged("error", "a different state is already active"), 1)
		world.engine.request_manual_prediction()
		eq(world.calls_of(FETCH)[1][1], "hello world", "the first state is still the one read")
	end)

	World.it("runs without a guard once the guard is removed", {}, function(world)
		show(world)
		suspend(world)
		eq(world.engine.is_visible(), false)
		world.engine.set_runtime_guard("not a guard")
		eq(world.engine.is_visible(), true)
	end)
end)

--- Loads an Ollama owner that records its start requests.
--- @param world table
--- @return table starts
local function load_ollama(world)
	local starts = {}
	package.loaded["ai.engine.api.ollama"] = {
		ensure_running = function(request) starts[#starts + 1] = request; return true end,
		stop_warmup = function() return true end,
	}
	return starts
end

helpers.describe("Ollama daemon exit", function()
	World.it("restarts the daemon, then warms it up", {}, function(world)
		local starts = load_ollama(world)
		eq(world.engine.on_ollama_daemon_exit(), true)
		eq(#starts, 1)
		eq(starts[1].is_authorized(), true)
		starts[1].on_settled(true)
		eq(world.warmups, { "ollama daemon exit" })
	end)

	World.it("parks the restart while suspended and runs it at the resume", {}, function(world)
		local starts = load_ollama(world)
		suspend(world)
		eq(world.engine.on_ollama_daemon_exit(), true)
		eq(#starts, 0)
		eq(world.logged("debug", "recovery parked behind the runtime guard"), 1)
		world.engine.set_runtime_guard(nil)
		world.engine.is_visible()
		eq(#starts, 1)
	end)

	World.it("parks on the guard's first answer", {}, function(world)
		local starts = load_ollama(world)
		local asked = 0
		world.engine.set_runtime_guard(function() asked = asked + 1; return asked > 1 end)
		eq(world.engine.on_ollama_daemon_exit(), true)
		eq(#starts, 0)
	end)

	World.it("drops the answer of a start made before the AI was switched off and on", {}, function(world)
		local starts = load_ollama(world)
		world.engine.on_ollama_daemon_exit()
		world.engine.set_llm_enabled(false)
		world.engine.set_llm_enabled(true)
		world.engine.on_ollama_daemon_exit()
		eq(#starts, 2)
		world.warmups = {}
		starts[1].on_settled(true)
		eq(#world.warmups, 0)
		starts[2].on_settled(true)
		eq(world.warmups, { "ollama daemon exit" })
	end)
end)

helpers.describe("repeated Ollama daemon exits", function()
	World.it("starts again for a daemon that exits while it starts, and drops the first answer", {}, function(world)
		local starts = load_ollama(world)
		world.engine.on_ollama_daemon_exit()
		eq(world.engine.on_ollama_daemon_exit(), true)
		eq(#starts, 2)
		eq(starts[1].is_authorized(), false)
		starts[1].on_settled(true)
		eq(#world.warmups, 0)
		starts[2].on_settled(true)
		eq(#world.warmups, 1)
	end)

	World.it("withdraws the retry of the exit before it", {}, function(world)
		local starts = load_ollama(world)
		world.engine.on_ollama_daemon_exit()
		starts[1].on_settled(false, "no port")
		eq(#world.armed(), 1, "a failed start is retried later")
		eq(world.engine.on_ollama_daemon_exit(), true)
		eq(#world.armed(), 0)
		eq(#starts, 2)
	end)

	World.it("answers false when that retry cannot be withdrawn", {}, function(world)
		local starts = load_ollama(world)
		world.engine.on_ollama_daemon_exit()
		starts[1].on_settled(false, "no port")
		world.scheduler.cancel = function() return false end
		eq(world.engine.on_ollama_daemon_exit(), false)
		eq(#starts, 1)
	end)

	World.it("stops restarting a daemon that keeps exiting", {}, function(world)
		local attempts = require("core.timing.engine.timings").count("llm", "ollama_daemon_restart_attempts")
		package.loaded["core.ui.engine.notifications"] = { notify = function() return true end }
		local starts = load_ollama(world)
		for _ = 1, attempts + 3 do world.engine.on_ollama_daemon_exit() end
		eq(#starts, attempts)
		eq(world.logged("error", "the daemon exited"), 1)
	end)
end)

helpers.describe("typing pause", function()
	World.it("arms the delay it is given and asks once it elapsed", {}, function(world)
		eq(world.engine.start_timer(1.5), true)
		eq(world.armed()[1].delay, 1.5)
		world.fire()
		eq(world.count(FETCH), 1)
		eq(world.calls_of(FETCH)[1][10], false, "typing asks for nothing explicitly")
	end)

	World.it("raises, at its caller, without a delay", {}, function(world)
		raises_here("start_timer needs a delay", function() world.engine.start_timer() end)
		raises_here("start_timer needs a delay", function() world.engine.start_timer("1") end)
		eq(#world.armed(), 0)
	end)

	World.it("waits the configured pause after a word, or none when instant", {}, function(world)
		eq(world.engine.start_timer_word_end(), true)
		eq(world.armed()[1].delay, 0.2)
		world.engine.set_llm_instant_on_word_end(true)
		eq(world.engine.start_timer_word_end(), true)
		eq(world.armed()[1].delay, 0)
	end)

	World.it("arms nothing while suspended or with the AI off", {}, function(world)
		suspend(world)
		eq(world.engine.start_timer(1), false)
		eq(world.engine.start_timer_word_end(), false)
		world.engine.set_runtime_guard(nil)
		world.engine.set_llm_enabled(false)
		eq(world.engine.start_timer(1), false)
		eq(world.engine.start_timer_word_end(), false)
		eq(#world.armed(), 0)
	end)

	World.it("arms nothing for a guard that opens only after it refused", {}, function(world)
		for _, start in ipairs({
			function() return world.engine.start_timer(1) end,
			function() return world.engine.start_timer_word_end() end,
		}) do
			local asked = 0
			world.engine.set_runtime_guard(function() asked = asked + 1; return asked > 1 end)
			eq(start(), false, "the first answer decides")
		end
		eq(#world.armed(), 0)
	end)

	World.it("stops the pause and the stream together", {}, function(world)
		world.engine.start_timer(1)
		eq(world.engine.stop_timer(), true)
		eq(#world.armed(), 0)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.level_count("error"), 0)
	end)

	World.it("still cancels the stream when the pause cannot be stopped", {}, function(world)
		world.engine.start_timer(1)
		world.scheduler.cancel = function() return false end
		eq(world.engine.stop_timer(), false)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.logged("error", "Inactivity timer cancellation did not commit (result: false)"), 1)
	end)

	World.it("reports a stream it could not cancel", {}, function(world)
		for index, cancel in ipairs({ function() return false end, function() error("no task") end }) do
			world.engine.start_timer(1)
			world.core.cancel_streaming = cancel
			eq(world.engine.stop_timer(), false)
			eq(#world.armed(), 0)
			eq(world.logged("error", "Active stream cancellation did not commit"), index)
		end
	end)
end)

helpers.describe("user activity", function()
	World.it("has nothing to revoke when idle", {}, function(world)
		eq(world.engine.revoke_for_activity(), nil)
		eq(world.engine.current_request_revision(), 0)
	end)

	World.it("takes the pause's authority without a native call", {}, function(world)
		world.engine.start_timer(1)
		local revision = world.engine.current_request_revision()
		helpers.assert_true(type(world.engine.revoke_for_activity()) == "number")
		eq(world.engine.has_pending_work(), false)
		eq(world.engine.current_request_revision(), revision + 1)
		eq(#world.armed(), 1, "the native timer waits for the settlement")
		eq(#world.calls, 0)
		world.fire()
		eq(world.count(FETCH), 0)
		eq(world.engine.revoke_for_activity(), nil)
	end)

	World.it("takes the chain's authority", {}, function(world)
		world.engine.arm_chain()
		world.engine.revoke_for_activity()
		eq(world.engine.is_chain_pending(), false)
		eq(world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN), false)
		world.fire()
		eq(world.count(FETCH), 0)
		eq(world.level_count("warn"), 0, "the revoked fallback does not run at all")
	end)

	World.it("takes the authority of a chained check already deferred", {}, function(world)
		world.engine.arm_chain()
		world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN)
		world.engine.revoke_for_activity()
		world.fire()
		eq(world.count(FETCH), 0)
	end)

	World.it("keeps a revoked chained check inert when it is delivered during the settlement", {}, function(world)
		world.engine.arm_chain()
		world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN)
		local token = world.engine.revoke_for_activity()
		world.tooltip.mark_chain_complete = function() world.fire(); return true end
		eq(world.engine.settle_activity_cancel(token), true)
		eq(world.count(FETCH), 0)
	end)
end)

helpers.describe("user activity settlement", function()
	World.it("settles with a full reset when nothing was armed since", {}, function(world)
		world.engine.start_timer(1)
		local token = world.engine.revoke_for_activity()
		eq(world.engine.settle_activity_cancel(token), true)
		eq(#world.armed(), 0)
		eq(world.count("tooltip.hide_forced_silent"), 1)
		eq(world.count("core.cancel_streaming"), 1)
	end)

	World.it("leaves the surface and the pause armed since to their owner", {}, function(world)
		world.engine.start_timer(1)
		local token = world.engine.revoke_for_activity()
		world.engine.start_timer(2)
		world.calls = {}
		eq(world.engine.settle_activity_cancel(token), true)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.count("tooltip.hide_forced_silent"), 0)
		eq(#world.armed(), 1)
		eq(world.armed()[1].delay, 2)
	end)

	World.it("reports a settlement that did not commit", {}, function(world)
		world.engine.start_timer(1)
		local token = world.engine.revoke_for_activity()
		world.core.cancel_streaming = function() return false end
		eq(world.engine.settle_activity_cancel(token), false)
		eq(world.engine.settle_activity_cancel(token - 1), false)
		eq(world.logged("error", "Activity stream cancellation did not commit (result: false)"), 1)
		world.core.cancel_streaming = function() error("no task") end
		eq(world.engine.stop_streams_for_activity(), false)
		eq(world.logged("error", "Activity stream cancellation did not commit"), 2)
	end)

	World.it("raises, at its caller, on a token it never gave", {}, function(world)
		raises_here("activity cancel token must be a number", function() world.engine.settle_activity_cancel(nil) end)
		eq(#world.calls, 0)
	end)
end)

helpers.describe("bridge questions", function()
	World.it("tells an automatic request from an explicit one until it is retired", {}, function(world)
		eq(world.engine.ai_activity(), nil)
		world.engine.perform_check(false)
		eq(world.engine.ai_activity(), "automatic")
		world.engine.perform_check(true)
		eq(world.engine.ai_activity(), "explicit")
		world.engine.revoke_for_activity()
		eq(world.engine.ai_activity(), nil)
	end)

	World.it("answers as if nothing was there while suspended", {}, function(world)
		show(world)
		world.engine.arm_chain()
		suspend(world)
		eq(world.engine.is_visible(), false)
		eq(world.engine.is_chain_pending(), false)
		eq(world.engine.get_predictions(), {})
		eq(world.engine.get_current_index(), nil)
		eq(world.engine.navigate(1), false)
		eq(world.count("tooltip.navigate"), 0)
		world.engine.set_runtime_guard(nil)
		eq(world.engine.is_visible(), true)
		eq(world.engine.is_chain_pending(), true)
		eq(#world.engine.get_predictions(), 1)
	end)

	World.it("moves the selection and reads it from the tooltip", {}, function(world)
		eq(world.engine.get_current_index(), 2)
		eq(world.engine.navigate(-1), -1)
		eq(world.calls_of("tooltip.navigate")[1][1], -1)
	end)

	World.it("lets Enter accept once the user navigated", {}, function(world)
		eq(world.count("tooltip.set_enter_validates"), 0)
		eq(world.navigate_callback(), true)
		eq(world.calls_of("tooltip.set_enter_validates")[1][1], true)
	end)

	World.it("gives its modifiers out as lists", {}, function(world)
		eq(world.engine.get_validation_mods(), { "alt" })
		eq(world.engine.get_navigation_mods(), { "ctrl" })
		world.engine.set_llm_val_modifiers("cmd")
		world.engine.set_llm_nav_modifiers("shift")
		eq(world.engine.get_validation_mods(), { "cmd" })
		eq(world.engine.get_navigation_mods(), { "shift" })
		eq(world.engine.normalize_mods("cmd"), { "cmd" })
		eq(world.engine.normalize_mods(nil), {})
	end)

	World.it("exports the chain key and the shared fallback delay", {}, function(world)
		eq(world.engine.KEYCODE_LLM_CHAIN, require("platform.input.keycodes").F16_LLM_CHAIN_SIGNAL)
		eq(world.engine.CHAIN_FALLBACK_SEC, require("core.timing.engine.timings").sec("llm", "chain_fallback_ms"))
	end)
end)
