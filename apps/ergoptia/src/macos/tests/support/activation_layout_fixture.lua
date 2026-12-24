--- tests/support/activation_layout_fixture.lua

--- ==============================================================================
--- MODULE: Exact-Lease Activation Layout Fixture
--- DESCRIPTION:
--- Drives the real remap coordinator over token-aware activation doubles.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The real contract: the double answers what the controller's Stop answers.
local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")
local M = {}
local REAL_MODULES = {
	"core.fs.adapters.file_system", "core.fs.engine.dir", "keyboard.adapters.karabiner.ke_variables",
	"core.fs.adapters.json_codec", "core.process.adapters.shell_runner", "core.timing.engine.deferred_work",
}

local TOKENS = {
	"00112233445566778899aabbccddeeff",
	"102132435465768798a9babbdcddedef",
	"2031425364758697a8b9cacbdcedfe0f",
}

local STUB_MODULES = {
	"core.logger.engine.logger",
	"settings.engine.paths",
	"core.timing.engine.timings",
	"keyboard.engine.runtime.defaults",
	"keyboard.engine.runtime.config",
	"keyboard.engine.runtime.generator",
	"keyboard.adapters.karabiner.ke_lifecycle",
	"keyboard.adapters.karabiner.lease_controller",
	"keyboard.engine.runtime.watchers",
	"platform.input.hotkey_registrar",
	"core.events.timer_scheduler",
	"metrics.adapters.kc_bridge",
	"gestures.engine.engine",
	"shortcuts.engine",
	"hs.caffeinate.watcher",
	"hs",
	"tests.stubs.hs",
	"keyboard.engine",
}


--- Runs one scenario while restoring every process-global test mutation.
--- @param options table Harness state overrides.
--- @param body function Test body receiving (remap, calls).
local function with_remap(options, body)
	options = options or {}
	local previous_getenv = os.getenv
	local previous_hs = _G.hs
	local previous_modules = {}
	for _, name in ipairs(STUB_MODULES) do previous_modules[name] = package.loaded[name] end
	local previous_hs_modules = {}
	for name, value in pairs(package.loaded) do
		if type(name) == "string" and name:match("^hs%.") then
			previous_hs_modules[name] = value
		end
	end

	local initial_phase = options.initial_phase or "prepared"
	local calls = {
		phase = initial_phase,
		current_token = TOKENS[1],
		status_token = TOKENS[1],
		token_index = 1,
		layout_revision = "layout-a",
		resolved_revision = "layout-a",
		resolve_count = 0,
		script_paused = options.paused == true,
		builds = {},
		deploy_tokens = {},
		classifier_refreshes = 0,
		next_build_failure = nil,
		next_deploy_failure = nil,
		next_classifier_failure = nil,
		pause_queries_until_failure = nil,
		start_callbacks = {},
		resume_callbacks = {},
		stop_callbacks = {},
		stale_callbacks = {},
		resume_tokens = {},
		stop_exact_tokens = {},
		stop_reasons = {},
		hs_timers = {},
		adapter_timers = {},
		saved_enabled = {},
		logs = {},
		public_stop_deferred = false,
		exact_stop_deferred = nil,
		remaining_layout_timer_failures = options.layout_timer_failures or 0,
		layout_timer_arm_attempts = 0,
		guardian_probe_calls = 0,
	}

	local function publish(phase, token)
		calls.phase = phase
		calls.status_token = token
		if calls.phase_listener then calls.phase_listener(phase, token) end
	end

	local function retain_stale_callback(callback)
		if type(callback) == "function" then
			calls.stale_callbacks[#calls.stale_callbacks + 1] = callback
		end
	end

	local function settle_token_callbacks(field, token, ok, reason)
		local pending = calls[field]
		calls[field] = {}
		for _, item in ipairs(pending) do
			if item.token == token then
				retain_stale_callback(item.callback)
				item.callback(ok == true, reason)
			else
				calls[field][#calls[field] + 1] = item
			end
		end
	end

	local ok, err = xpcall(function()
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "info", "warn", "error", "success" }) do
			logger[level] = function(_, message, ...)
				local rendered_ok, rendered = pcall(string.format, tostring(message), ...)
				calls.logs[#calls.logs + 1] = {
					level = level,
					message = rendered_ok and rendered or tostring(message),
				}
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		-- layers.toml, read at every regeneration, lives in get_config_dir(); none here.
		package.loaded["settings.engine.paths"] = {
			get = function() return "tests/unit/keyboard/engine/activation-layout-barrier.toml" end,
			get_config_dir = function() return "tests/unit/keyboard/engine/no-layers-toml" end,
		}
		-- The one timing keyboard/engine/init.lua reads; any other read is a new
		-- dependency this fixture must learn about, so it fails loudly.
		local timings_sec = {
			["debounce.layout_tis_settle_ms"] = 0.5,
		}
		package.loaded["core.timing.engine.timings"] = {
			sec = function(category, key)
				local value = timings_sec[category .. "." .. key]
				helpers.assert_true(value ~= nil, "unexpected timing read: " .. category .. "." .. key)
				return value
			end,
		}
		package.loaded["keyboard.engine.runtime.defaults"] = {
			tap_hold_timeout_ms = 200,
			sticky_timeout_ms = 1000,
			simultaneous_threshold_ms = 50,
			combo_symmetric = false,
			tap_dance_fields = { all = {}, max_count = 1 }, tap_dance_risky_keys = {}, tap_hold = {},
		}
		package.loaded["keyboard.engine.runtime.config"] = {
			load_available_actions = function() return { { id = "none" } } end,
			load_tap_hold_keys = function() return { { id = "left_shift" } } end,
			load_mod_combos = function() return { { id = "left_shift+right_shift" } } end,
			compute_non_canonical_combos = function() return {} end,
			load_user_config = function()
				return {
					enabled = options.enabled ~= false,
					tap_hold_config = {},
					mod_combos_config = {},
					tap_hold_timeout_ms = 200,
					sticky_timeout_ms = 1000,
					simultaneous_threshold_ms = 50,
					combo_symmetric = false,
				}
			end,
			save_user_config = function(state)
				calls.saved_enabled[#calls.saved_enabled + 1] = state.enabled == true
				return true
			end,
			resolve_layout_actions = function()
				calls.resolve_count = calls.resolve_count + 1
				calls.resolved_revision = calls.layout_revision
				return 1, "ansi"
			end,
		}
		package.loaded["keyboard.engine.runtime.generator"] = {
			build_karabiner_json = function(...)
				local token = select(7, ...)
				calls.builds[#calls.builds + 1] = {
					token = token,
					layout = calls.resolved_revision,
				}
				local failure = calls.next_build_failure
				calls.next_build_failure = nil
				if failure == "throw" then error("synthetic generation failure") end
				if failure == "false" then return nil, "synthetic generation failure" end
				return { token = token }
			end,
			deploy_owned_config = function(generated)
				calls.deploy_tokens[#calls.deploy_tokens + 1] = generated.token
				local failure = calls.next_deploy_failure
				calls.next_deploy_failure = nil
				if failure == "throw" then error("synthetic deploy failure") end
				if failure == "false" then return false, "synthetic deploy failure" end
				return true, "ok"
			end,
			KE_PHYSICAL_KC_LOG = nil,
		}
		-- No karabiner.json is part of this scenario (the rule-removal tests').
		package.loaded["keyboard.adapters.runtime.managed_rule_removal"] = {
			remove_managed_rules = function() return true, "absent", 0 end,
		}
		package.loaded["keyboard.adapters.karabiner.ke_lifecycle"] = {
			stop = function() return true end,
			notify_ready = function() return true end,
		}

		package.loaded["keyboard.adapters.karabiner.lease_controller"] = {
			init = function(listener)
				calls.phase_listener = listener
				return true
			end,
			status = function()
				return calls.phase, {
					phase = calls.phase,
					token = calls.status_token,
					activation_blocked = false,
				}
			end,
			token = function()
				if calls.current_token == nil then
					if calls.phase ~= "idle" and calls.phase ~= "failed" then return nil end
					calls.token_index = calls.token_index + 1
					calls.current_token = TOKENS[calls.token_index]
					helpers.assert_type(calls.current_token, "string",
						"test exhausted its fresh-token catalogue")
					publish("prepared", calls.current_token)
				end
				return calls.current_token
			end,
			start = function() error("fresh generations must start PAUSED") end,
			start_paused = function(on_done)
				local token = calls.current_token
				if calls.phase == "paused" and calls.status_token == token then
					on_done(true, "already-paused")
					return true
				end
				if calls.phase ~= "prepared" and calls.phase ~= "starting" then
					on_done(false, "invalid-phase")
					return false
				end
				publish("starting", token)
				calls.start_callbacks[#calls.start_callbacks + 1] = {
					token = token,
					callback = on_done,
				}
				return true
			end,
			resume_prepared = function(token, on_done)
				helpers.assert_eq(token, calls.current_token,
					"RESUME must name the exact current generation")
				calls.resume_tokens[#calls.resume_tokens + 1] = token
				publish("resuming", token)
				calls.resume_callbacks[#calls.resume_callbacks + 1] = {
					token = token,
					callback = on_done,
				}
				return true
			end,
			resume = function(on_done)
				local token = calls.current_token
				calls.resume_tokens[#calls.resume_tokens + 1] = token
				publish("resuming", token)
				calls.resume_callbacks[#calls.resume_callbacks + 1] = {
					token = token,
					callback = on_done,
				}
				return true
			end,
			pause = function(on_done)
				if calls.phase == "paused" then
					if on_done then on_done(true, "already-paused") end
					return true
				end
				if on_done then on_done(false, "invalid-phase") end
				return false
			end,
			stop_exact = function(token, reason, on_done)
				calls.stop_exact_tokens[#calls.stop_exact_tokens + 1] = token
				calls.stop_reasons[#calls.stop_reasons + 1] = reason
				if calls.phase == "stopping" and calls.status_token == token then return true end
				if token ~= calls.current_token then
					if on_done then on_done(true, "generation-gone") end
					return true
				end
				publish("stopping", token)
				settle_token_callbacks("start_callbacks", token, false, LeaseContract.STOPPED_BEFORE_READY)
				settle_token_callbacks("resume_callbacks", token, false,
					LeaseContract.COMMAND_SUPERSEDED_BY_STOP)
				if options.defer_exact_stop then
					calls.exact_stop_deferred = {
						token = token,
						callback = on_done,
						joined_callbacks = {},
					}
					return true
				end
				calls.current_token = nil
				publish("idle", nil)
				if on_done then on_done(true, "stopped") end
				return true
			end,
			stop = function(reason, on_done)
				calls.stop_reasons[#calls.stop_reasons + 1] = reason
				if calls.exact_stop_deferred then
					if on_done then
						local joined = calls.exact_stop_deferred.joined_callbacks
						joined[#joined + 1] = on_done
					end
					return true
				end
				if options.defer_disable_stop and not calls.public_stop_deferred then
					calls.public_stop_deferred = true
					local token = calls.current_token
					calls.current_token = nil
					publish("stopping", token)
					calls.stop_callbacks[#calls.stop_callbacks + 1] = {
						token = token,
						callback = on_done,
					}
					return true
				end
				local token = calls.current_token
				if token then
					publish("stopping", token)
					settle_token_callbacks("start_callbacks", token, false, LeaseContract.STOPPED_BEFORE_READY)
					settle_token_callbacks("resume_callbacks", token, false,
						LeaseContract.COMMAND_SUPERSEDED_BY_STOP)
				end
				calls.current_token = nil
				publish("idle", nil)
				if on_done then on_done(true, "stopped") end
				return true
			end,
			refresh_liveness = function() return true end,
			probe_guardian_status = function(callback)
				calls.guardian_probe_calls = calls.guardian_probe_calls + 1
				callback("ready")
				return { terminate = function() return true end }
			end,
			-- The guardian is already registered in these scenarios.
			guardian_registration_required = function() return false end,
		}

		local function make_handle(kind)
			return { kind = kind, enabled = true }
		end
		package.loaded["keyboard.engine.runtime.watchers"] = {
			start_gesture_watcher = function() return make_handle("gesture") end,
			stop_gesture_watcher = function(handle)
				if handle then handle.enabled = false end
				return true
			end,
			start_cycle_windows_hotkey = function() return make_handle("cycle") end,
			start_alt_tab_windows_hotkey = function() return make_handle("windows") end,
			start_alt_tab_monitor_hotkey = function() return make_handle("monitor") end,
			start_alt_tab_apps_hotkey = function() return make_handle("apps") end,
			stop_alt_tab_apps_tracker = function() return true end,
			start_input_source_watcher = function(callback)
				calls.input_source_callback = callback
				return true
			end,
			stop_input_source_watcher = function() return true end,
		}
		package.loaded["platform.input.hotkey_registrar"] = {
			unbind = function(handle)
				if handle then handle.enabled = false end
				return true
			end,
		}
		package.loaded["metrics.adapters.kc_bridge"] = {
			clear_managed_set = function() return true end,
			refresh_managed_set = function()
				calls.classifier_refreshes = calls.classifier_refreshes + 1
				local failure = calls.next_classifier_failure
				calls.next_classifier_failure = nil
				if failure == "throw" then error("synthetic classifier failure") end
				if failure == "false" then return false end
				return true
			end,
		}
		package.loaded["gestures.engine.engine"] = {}
		package.loaded["shortcuts.engine"] = {
			is_paused = function()
				if type(calls.pause_queries_until_failure) == "number" then
					calls.pause_queries_until_failure = calls.pause_queries_until_failure - 1
					if calls.pause_queries_until_failure == 0 then
						calls.pause_queries_until_failure = nil
						error("synthetic pause-state query failure")
					end
				end
				return calls.script_paused
			end,
			rebind_for_layout = function() return true end,
		}
		package.loaded["hs.caffeinate.watcher"] = {
			systemDidWake = 7,
			screensDidUnlock = 8,
			new = function()
				return {
					start = function(self) return self end,
					stop = function() return true end,
				}
			end,
		}

		local function make_timer(delay, callback, owner)
			local timer = {
				delay = delay,
				callback = callback,
				running = true,
				fired = false,
				owner = owner,
			}
			function timer:stop()
				self.running = false
				return self
			end
			function timer:fire(force)
				if (not self.running or self.fired) and force ~= true then return false end
				self.running = false
				self.fired = true
				self.callback()
				return true
			end
			return timer
		end

		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, callback)
				local handle = {
					fired = false,
					committed = false,
				}
				local timer = make_timer(delay, function()
					handle.fired = true
					handle.committed = false
					handle.timer = nil
					callback()
				end, "adapter")
				handle.timer = timer
				handle.committed = true
				calls.adapter_timers[#calls.adapter_timers + 1] = timer
				return handle, true
			end,
			cancel = function(handle)
				if type(handle) ~= "table" or handle.timer == nil then return true end
				handle.committed = false
				handle.timer:stop()
				handle.timer = nil
				handle.fired = true
				return true
			end,
		}

		os.getenv = function(name)
			if name == "ERGOPTI_REMAP_GUARDIAN_STATUS" then return "ready" end
			return previous_getenv(name)
		end

		package.loaded["hs"] = nil
		package.loaded["tests.stubs.hs"] = nil
		local hs_stub = require("tests.stubs.hs")
		hs_stub.__reset()
		hs_stub.execute = function() return "", true end
		hs_stub.keycodes = {
			inputSourceChanged = function() end,
			currentLayout = function() return calls.layout_revision end,
			map = { f17 = 64 },
		}
		hs_stub.timer = {
			doAfter = function(delay, callback)
				if calls.remaining_layout_timer_failures > 0 then
					calls.remaining_layout_timer_failures = calls.remaining_layout_timer_failures - 1
					calls.layout_timer_arm_attempts = calls.layout_timer_arm_attempts + 1
					return nil
				end
				local timer = make_timer(delay, callback, "hs")
				calls.hs_timers[#calls.hs_timers + 1] = timer
				return timer
			end,
			doEvery = function() return { stop = function() return true end } end,
			secondsSinceEpoch = function() return 1000 end,
			absoluteTime = function() return 0 end,
			usleep = function() end,
		}
		_G.hs = hs_stub
		package.loaded["hs"] = hs_stub
		package.loaded["keyboard.engine"] = nil
		local remap = require("keyboard.engine")
		require("tests.support.keyboard.engine.admitted_runtime").bind(remap)
		remap.init({
			expand_path = function(path) return path end,
			read = function() return nil end,
		})

		function calls.change_layout(layout)
			calls.layout_revision = layout
			helpers.assert_type(calls.input_source_callback, "function",
				"input-source watcher callback was not retained")
			calls.input_source_callback(layout)
		end

		function calls.deliver_ready(token)
			for index, item in ipairs(calls.start_callbacks) do
				if item.token == token then
					table.remove(calls.start_callbacks, index)
					calls.current_token = token
					publish("paused", token)
					item.callback(true, "ready-paused")
					return true
				end
			end
			return false
		end

		function calls.deliver_all_ready(token)
			local matching = {}
			local remaining = {}
			for _, item in ipairs(calls.start_callbacks) do
				if item.token == token then
					matching[#matching + 1] = item
				else
					remaining[#remaining + 1] = item
				end
			end
			if #matching == 0 then return false end
			calls.start_callbacks = remaining
			calls.current_token = token
			publish("paused", token)
			for _, item in ipairs(matching) do item.callback(true, "ready-paused") end
			return true
		end

		function calls.deliver_resumed(token)
			for index, item in ipairs(calls.resume_callbacks) do
				if item.token == token then
					table.remove(calls.resume_callbacks, index)
					calls.current_token = token
					publish("active", token)
					item.callback(true, "resumed")
					return true
				end
			end
			return false
		end

		function calls.fail_disable_stop(reason)
			local pending = table.remove(calls.stop_callbacks, 1)
			helpers.assert_type(pending, "table", "no retained disable STOP callback")
			calls.current_token = nil
			publish("failed", pending.token)
			calls.status_token = nil
			pending.callback(false, reason or "synthetic-stop-failure")
		end

		function calls.deliver_exact_stopped()
			local pending = calls.exact_stop_deferred
			helpers.assert_type(pending, "table", "no retained exact STOP callback")
			calls.exact_stop_deferred = nil
			calls.current_token = nil
			publish("idle", nil)
			for _, callback in ipairs(pending.joined_callbacks or {}) do
				callback(true, "stopped")
			end
			if pending.callback then pending.callback(true, "stopped") end
			return true
		end

		function calls.force_stale_successes()
			local callbacks = calls.stale_callbacks
			calls.stale_callbacks = {}
			for _, callback in ipairs(callbacks) do callback(true, "late-stale-success") end
		end

		function calls.fire_next_async_timer()
			for _, timers in ipairs({ calls.hs_timers, calls.adapter_timers }) do
				for _, timer in ipairs(timers) do
					if timer.running then return timer:fire() end
				end
			end
			return false
		end

		function calls.drain_until(predicate)
			for _ = 1, 20 do
				if predicate() then return true end
				if not calls.fire_next_async_timer() then break end
			end
			return predicate()
		end

		body(remap, calls)
	end, debug.traceback)

	os.getenv = previous_getenv
	_G.hs = previous_hs
	for name in pairs(package.loaded) do
		if type(name) == "string" and name:match("^hs%.") then package.loaded[name] = nil end
	end
	for name, value in pairs(previous_hs_modules) do package.loaded[name] = value end
	for _, name in ipairs(STUB_MODULES) do package.loaded[name] = previous_modules[name] end
	if not ok then error(err, 0) end
end


--- Runs remap construction and the complete activation scenario.
--- @param options table|nil Harness state overrides.
--- @param callback function Receives the real remap coordinator and observations.
function M.with_remap(options, callback)
	-- These real consumers capture the fixture's native host and collaborators.
	-- Restoring only the directly injected doubles leaves stale owners behind.
	return helpers.with_fresh_modules(REAL_MODULES, function()
		return with_remap(options, callback)
	end)
end

return M
