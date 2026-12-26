--- tests/unit/ai/engine/prediction/test_injection_owner.lua

--- ==============================================================================
--- MODULE: Prediction Injection Destination Ownership
--- DESCRIPTION:
--- Executes the real Engine acceptance, Main callback, focus guard, detector,
--- injector and clipboard with controlled native/I/O ports. Native qualification
--- belongs to the separate GTK proof; these cases claim no kernel input coverage.
--- ==============================================================================
local helpers = require("tests.helpers")
local ClipboardTargets = require("tests.support.platform.input.synthetic_input.clipboard_targets")

--- Runs a complete offer/accept workflow and restores every imported module.
--- @param action string Transition to deliver, or stable.
--- @param phase string External boundary at which to deliver it.
--- @param body function Receives the public outcome and observed effects.
local function scenario(action, phase, body)
	local saved = {}; for name, value in pairs(package.loaded) do saved[name] = value end
	local engine, guard, injector
	local ok, detail = pcall(function()
		for name in pairs(package.loaded) do
			if helpers.in_module_family(name, "modules.llm", true) then package.loaded[name] = nil end
		end
		for _, name in ipairs({ "metrics.engine.focus_guard", "metrics.engine.keystats", "platform.focus.secure_field_detector",
			"clipboard.adapters.clipboard", "layouts.adapters.keyboard_layout", "hotstrings.engine.injector" }) do package.loaded[name] = nil end
		local state = { logs = {}, bus = ":1.23", path = "/field/original", role = 61, now = 1000,
			rows = {}, held = {}, writes = {}, requests = {}, errors = {}, stopped = 0, resets = 0, output = 0, paused = false,
			owner_captures = 0, apply_admissions = 0, clipboard_reads = 0 }
		local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
		logger.set_level("trace")
		logger.set_sink(function(line) state.logs[#state.logs + 1] = line end)
		logger.set_error_observer(function(_, template) state.errors[#state.errors + 1] = template end)
		package.loaded["core.logger.engine.shim"] = logger
		local policy = require("metrics.engine.keystats")
		local configuration = assert(policy.configuration_snapshot()); configuration.private_filter_enabled = false
		assert(policy.apply_configuration(configuration))
		package.loaded["ai.engine.preferences"] = require("tests.support.ai.preferences_fixture").new({ initial = {
			["llm.models.selected"] = "api", ["llm.profiles.auto_profile_for_model"] = false,
			["llm.trigger.secure_filter_enabled"] = true,
		} })
		package.loaded["ai.engine.settings.profiles"] = { init = function() end, is_enabled = function() return true end }
		package.loaded["ai.engine.settings.api_entries"] = { active = function()
			return { id = "owned", provider = "openai_compat", model = "fixture-model" }
		end }
		package.loaded["ai.engine.api.api_remote"] = {
			provider = function() return { default_model = "fixture-model" } end, serves = function() return true end,
			chat = function(_, _, _, _, _, done) state.requests[#state.requests + 1] = done; return true end,
			cancel = function() return true end,
		}
		engine = require("ai.engine.prediction.engine")
		local listener, receipt
		local watch = {
			on_change = function(fn) listener = fn end,
			pump = function() end,
			barrier = function()
				receipt = { bus = state.bus, path = state.path, role = state.role }
				listener(receipt)
				return receipt
			end,
			snapshot = function() return receipt end,
			invalidate = function() receipt = nil; listener(nil) end,
		}
		guard = require("metrics.engine.focus_guard").new({ watch = watch,
			detector = require("platform.focus.secure_field_detector"), keystats = policy, prediction = engine,
			now_ms = function() return state.now end,
			capture_context = function() return { app_id = "owned-editor", title = "owned-field", native_identity = "owned-window" } end,
			publish_context = function(context) return true, policy.is_context_protected(context.app_id, context.title) end,
		})
		local capture_text_owner = guard.capture_text_owner
		guard.capture_text_owner = function(...)
			state.owner_captures = state.owner_captures + 1
			return capture_text_owner(...)
		end
		local function transition(point)
			if not state.armed or state.triggered or phase ~= point then return end
			state.triggered = true
			if action == "field" or action == "password" then
				state.path = "/field/successor"
				if action == "password" then state.role = 40 end
			elseif action == "cancel" then engine.cancel()
			elseif action == "pause" then state.paused = true
			elseif action == "shutdown" then engine.shutdown_runtime()
			elseif action == "successor" then
				engine.cancel()
				state.offer()
				state.successor = engine.get_suggestions()[1]
				state.successor_resets = state.resets
			end
		end
		local commands = {}
		-- A completed write is what the next read sees, as on a real clipboard.
		local clipboard = "SAVED"
		package.loaded["core.process.adapters.shell_runner"] = {
			has_command = function() return true end,
			exec_checked = function(command)
				if ClipboardTargets.is_listing(command) then return true, ClipboardTargets.TEXT_ONLY end
				state.clipboard_reads = state.clipboard_reads + 1
				transition("read"); return true, clipboard
			end,
			with_exact_stdin = function(_, text)
				local command = "controlled-prediction-clipboard-" .. (#commands + 1)
				commands[#commands + 1] = { command = command, text = text }; return command
			end,
			run = function(command)
				for _, item in ipairs(commands) do
					if item.command == command then
						state.writes[#state.writes + 1] = item.text
						if item.text ~= "SAVED" then transition("write") end
						clipboard = item.text
						return true
					end
				end
				return false
			end,
		}
		package.loaded["core.ui.engine.display_server"] = {
			is_x11 = function() return true end, is_wayland = function() return false end, kind = function() return "x11" end,
		}
		package.loaded["platform.input.keyboard_hook"] = {
			held_text_modifier_codes = function() return {} end, held_shortcut_modifier_codes = function() return {} end,
			held_forwarded_keys = function() return {} end, emergency_stop = function() state.stopped = state.stopped + 1 end,
		}
		local layout = require("layouts.adapters.keyboard_layout")
		layout._set_table_for_test({ o = { keycode = 24, mods = {} }, k = { keycode = 37, mods = {} }, [" "] = { keycode = 57, mods = {} } })
		local shortcut = layout.shortcut_keycode
		layout.shortcut_keycode = function(...) transition("lookup"); return shortcut(...) end
		injector = require("hotstrings.engine.injector")
		injector._set_uinput({ is_open = function() return true end, emit = function(code, value)
			state.rows[#state.rows + 1] = code .. ":" .. value; state.held[code] = value == 1 or nil; return true
		end })
		injector._set_nanosleep_for_test(function(seconds) if seconds == .03 then transition("settle") end end)
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
		local source = file:read("*a"); assert(file:close())
		local first = assert(source:find("\t\t\tapply_prediction = function(", 1, true))
		local last = assert(source:find("\n\t\t\tend,", first, true))
		local expression = source:sub(first + #"\t\t\tapply_prediction = ", last + #"\n\t\t\tend" - 1)
		local compile = loadstring or load
		local main_apply = assert(compile("return function(injector, secure_focus_guard, opts) return " .. expression .. " end"))()(
			injector, guard, { dry_run = action == "dry-run" })
		local function apply(candidate, context, authorized)
			return main_apply(candidate, context, function()
				state.apply_admissions = state.apply_admissions + 1
				return authorized()
			end)
		end
		local scheduler = require("tests.fakes").timer_scheduler()
		engine.init({ scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end,
			engine = { reset = function() state.resets = state.resets + 1 end, reset_after_text = function() state.resets = state.resets + 1 end },
			context = { text = function() return "btw" end, replaced = function() end },
			is_paused = function() return state.paused end,
			focus_id = function() local target = guard.focused_text_identity(); transition("focus"); return target end,
			privacy_guard = function() local blocked = guard.blocks_text(); transition("privacy"); return blocked end,
			privacy_context = guard.current_context,
			apply_prediction = apply,
			on_output = function()
				state.output = state.output + 1
				state.output_resets, state.output_candidate = state.resets, engine.get_suggestions()[1]
				transition("output-observer")
			end,
		})
		assert(guard.prime())
		state.text = phase == "native" and " ok ok ok ok ok ok" or " ok ok ok ok ok ☃"
		function state.offer()
			local before = #state.requests
			engine.predict("btw", nil, { num_predictions = 1, profile = { id = "raw", system_single = "{context}" } })
			-- A successor observes the real canonical provider pacing; advance only
			-- this controlled scheduler, never a native/privacy deadline.
			scheduler.test.advance(require("ai.engine.settings.trigger_settings").get("min_request_interval_ms") / 1000)
			assert(#state.requests == before + 1, "the real Engine dispatches one controlled provider request")
			state.requests[#state.requests](state.text, nil)
			assert(engine.has_suggestions(), "the real parser admits the six-word response")
		end
		state.offer(); state.armed = true
		state.before_accept_resets = state.resets
		local accepted = engine.accept(1, function(committed) state.completed = committed end)
		helpers.assert_eq(state.held, {}, "the exact original native key cleanup is balanced")
		body(accepted, state, engine, guard)
	end)
	if injector then injector._set_uinput(nil); injector._set_nanosleep_for_test(nil) end
	if guard then guard.stop() end
	if engine then engine.shutdown_runtime() end
	for name in pairs(package.loaded) do if saved[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(saved) do package.loaded[name] = value end
	if not ok then error(detail, 0) end
end

helpers.describe("AI continuation retains its injection authority", function()
	for _, route in ipairs({ "native", "clipboard" }) do
		helpers.it("keeps the accepted " .. route .. " prediction out of real trace logs", function()
			scenario("stable", route, function(accepted, state)
				helpers.assert_true(accepted and state.completed)
				local logs = table.concat(state.logs, "\n")
				helpers.assert_nil(logs:find(state.text, 1, true), "generated prediction text must not enter the log")
				helpers.assert_true(logs:find("content withheld", 1, true) ~= nil, "the real private injector path is used")
			end)
		end)
	end
	for _, route in ipairs({ "native", "clipboard" }) do
		helpers.it("refuses a dry-run " .. route .. " prediction before output", function()
			scenario("dry-run", route, function(accepted, state)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(state.completed, false)
				helpers.assert_eq(state.owner_captures, 0)
				helpers.assert_eq(state.apply_admissions, 0)
				helpers.assert_eq(state.clipboard_reads, 0)
				helpers.assert_eq(state.rows, {})
				helpers.assert_eq(state.writes, {})
				helpers.assert_eq(state.output, 0)
				helpers.assert_eq(state.resets, state.before_accept_resets)
				helpers.assert_eq(state.stopped, 0)
				helpers.assert_eq(state.errors, {}, "dry-run refusal is an expected diagnostic outcome")
			end)
		end)
		helpers.it("commits the original current " .. route .. " prediction", function()
			scenario("stable", route, function(accepted, state)
				helpers.assert_true(accepted and state.completed)
				helpers.assert_true(state.owner_captures > 0)
				helpers.assert_true(state.apply_admissions > 0)
				helpers.assert_eq(state.output, 1)
				helpers.assert_eq(state.stopped, 0)
				helpers.assert_eq(state.errors, {})
				if route == "clipboard" then
					helpers.assert_eq(table.concat(state.rows, " "), "29:1 47:1 47:0 29:0")
					helpers.assert_eq(state.writes, { " ok ok ok ok ok ☃", "SAVED" })
				else
					local expected = {}; for _ = 1, 6 do expected[#expected + 1] = "57:1 57:0 24:1 24:0 37:1 37:0" end
					helpers.assert_eq(table.concat(state.rows, " "), table.concat(expected, " "))
					helpers.assert_eq(state.writes, {})
				end
			end)
		end)
	end
	for _, action in ipairs({ "field", "password" }) do
		helpers.it("refuses a " .. action .. " changed during clipboard settle", function()
			scenario(action, "settle", function(accepted, state)
				helpers.assert_true(state.triggered)
				helpers.assert_eq(accepted, false); helpers.assert_eq(state.completed, false)
				helpers.assert_eq(state.rows, {})
				helpers.assert_eq(state.writes, { " ok ok ok ok ok ☃", "SAVED" })
				helpers.assert_eq(state.output, 0); helpers.assert_eq(state.stopped, 0)
			end)
		end)
	end
	helpers.it("acknowledges committed output without dismissing or resetting its observer's successor", function()
		scenario("successor", "output-observer", function(accepted, state, engine)
			helpers.assert_true(state.triggered)
			helpers.assert_true(accepted and state.completed, "the original physical edit remains acknowledged")
			helpers.assert_eq(table.concat(state.rows, " "), "29:1 47:1 47:0 29:0")
			helpers.assert_eq(state.writes, { " ok ok ok ok ok ☃", "SAVED" })
			helpers.assert_eq(state.output, 1)
			helpers.assert_eq(state.stopped, 0)
			helpers.assert_true(state.successor ~= nil)
			helpers.assert_true(rawequal(engine.get_suggestions()[1], state.successor), "the committed predecessor cannot dismiss the observer's new offer")
			helpers.assert_eq(state.resets, state.successor_resets, "no reset follows publication of the successor")
		end)
	end)
	helpers.it("acknowledges output but preserves the offer when its observer pauses without advancing the request", function()
		scenario("pause", "output-observer", function(accepted, state, engine)
			helpers.assert_true(state.triggered and state.paused)
			helpers.assert_true(accepted and state.completed, "the completed physical edit remains acknowledged")
			helpers.assert_eq(table.concat(state.rows, " "), "29:1 47:1 47:0 29:0")
			helpers.assert_eq(state.writes, { " ok ok ok ok ok ☃", "SAVED" })
			helpers.assert_eq(state.output, 1)
			helpers.assert_eq(state.stopped, 0)
			helpers.assert_true(engine.has_suggestions(), "paused continuation authority cannot retire the existing offer")
			helpers.assert_true(rawequal(engine.get_suggestions()[1], state.output_candidate), "the original offer identity remains current")
			helpers.assert_eq(state.resets, state.output_resets, "no buffer reset follows the observer's pause")
		end)
	end)
	for _, phase in ipairs({ "privacy", "focus", "read", "write", "settle", "lookup" }) do
		for _, action in ipairs({ "cancel", "pause", "shutdown", "successor" }) do
			helpers.it("retires " .. action .. " at " .. phase .. " without output or successor cleanup", function()
				scenario(action, phase, function(accepted, state, engine)
					helpers.assert_true(state.triggered)
					helpers.assert_eq(accepted, false); helpers.assert_eq(state.completed, false)
					helpers.assert_eq(state.rows, {})
					helpers.assert_eq(state.output, 0); helpers.assert_eq(state.stopped, 0)
					if action == "successor" then
						helpers.assert_true(state.successor ~= nil)
						helpers.assert_true(rawequal(engine.get_suggestions()[1], state.successor), "the old acceptance cannot dismiss the new offer")
					end
				end)
			end)
		end
	end
end)
