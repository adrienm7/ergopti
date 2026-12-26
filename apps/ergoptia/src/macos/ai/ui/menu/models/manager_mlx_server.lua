--- ai/ui/menu/models/manager_mlx_server.lua

--- =============================================================================
--- MODULE: MLX Models Manager — Server Lifecycle
--- DESCRIPTION:
--- Attaches the MLX server-launch lifecycle (obj.start_server) onto the shared
--- MLX models-manager object. Owns everything between "user picked a model" and
--- "a healthy mlx_lm.server is answering on the configured port": cross-session
--- adoption, the detached bash launcher's serialized cleanup, readiness probing,
--- and crash auto-recovery.
---
--- FEATURES & RATIONALE:
--- 1. Shared-context mixin: install(ctx) attaches start_server onto ctx.obj, so the
---    factory's other methods (check_requirements, pull_model) keep calling
---    obj.start_server unchanged while this 570-line lifecycle lives on its own.
--- 2. Single canonical GC root: hs.task handles are pinned in ctx.active_tasks_gc_root
---    (the parent manager's M._active_tasks) so the same table roots every spawned
---    task and the GC cannot SIGTERM a readiness probe mid-run.
--- 3. Port identity: each request captures api_mlx's current port, and that exact
---    model/port pair is retained through deferred replacement and command creation.
--- 4. Exact teardown: native and adopted owners retain one latest transition
---    intent until the captured port is proved listener-free.
--- =============================================================================

local M = {}

local hs            = hs
local notifications = require("core.ui.engine.notifications")
local Logger        = require("core.logger.engine.logger")
local i18n          = require("core.i18n.engine.i18n")
local ConfigPaths   = require("settings.engine.paths")
local text_utils    = require("core.text.engine.utils")
local ApiCommon     = require("ai.engine.api.common")
local TaskLifecycle = require("core.process.adapters.task_lifecycle")
local ShellRunner   = require("core.process.adapters.shell_runner")
local TimerScheduler = require("core.events.timer_scheduler")
local JsonCodec = require("core.fs.adapters.json_codec")

-- Required to inform the discovery poller of the active server PID so it can
-- exclude it from zombie kills; safe to require here because api_mlx holds no
-- circular dependency on this file. A plain require (not pcall) because api_mlx is
-- the MLX backend's core module — if it cannot load, MLX predictions are dead
-- anyway, so failing fast is correct (and lets the port come straight from it).
local ApiMlx = require("ai.engine.api.mlx")

-- Same LOG tag as the parent manager so server-lifecycle log lines stay grouped
-- under "menu_llm.mlx" exactly as before the split.
local LOG = "menu_llm.mlx"





-- ===================================
-- ===================================
-- ======= 1/ Server Lifecycle =======
-- ===================================
-- ===================================

--- Attaches obj.start_server onto the manager object.
--- @param ctx table Shared context: {
---   obj = manager object, deps = injected deps,
---   project_venv_python_escaped = pinned interpreter path (shell-escaped),
---   active_tasks_gc_root = the parent manager's M._active_tasks GC-root table }.
function M.install(ctx)
	local obj                         = ctx.obj
	local deps                        = ctx.deps
	local project_venv_python_escaped = ctx.project_venv_python_escaped
	-- Single canonical GC root, shared with the parent manager: probe tasks
	-- are pinned here so the collector cannot SIGTERM them before their callbacks fire.
	local _active_tasks = ctx.active_tasks_gc_root or {}
	local active_model_file = ConfigPaths.get("MlxActiveModelPath")
	if type(active_model_file) ~= "string" or active_model_file == "" then
		error("MLX active-model path is unavailable", 0)
	end
	local active_model_file_quoted = text_utils.shell_quote(active_model_file)

	local function take_server_waiters()
		local waiters = obj._server_waiters or {}
		obj._server_waiters = {}
		return waiters
	end

	local function cancel_waiter_list(waiters)
		for _, waiter in ipairs(waiters or {}) do
			local callback = type(waiter) == "table" and waiter.on_cancel or nil
			ApiCommon.protected_call(callback, "MLX server waiter on_cancel")
		end
	end

	local function cancel_server_waiters()
		cancel_waiter_list(take_server_waiters())
	end
	local settle_server_requirement_requests

	local function task_proven_not_running(task, label)
		local ok_method, method = xpcall(function()
			return task and task.isRunning
		end, debug.traceback)
		if not ok_method or type(method) ~= "function" then return false end
		local ok_running, running = xpcall(function()
			return method(task)
		end, debug.traceback)
		if not ok_running then
			Logger.error(LOG, "%s running-state probe raised: %s.",
				tostring(label), tostring(running))
		end
		return ok_running == true and running == false
	end

	local function release_readiness_task(server_owner, task_owner)
		if type(task_owner) ~= "table" or task_owner.settled == true then return false end
		task_owner.settled = true
		local task = task_owner.task
		if task ~= nil then _active_tasks[task] = nil end
		if type(server_owner) == "table"
			and server_owner.readiness_task_owner == task_owner then
			server_owner.readiness_task_owner = nil
		end
		return true
	end

	local function cancel_readiness_task(server_owner)
		local task_owner = type(server_owner) == "table"
			and server_owner.readiness_task_owner or nil
		if type(task_owner) ~= "table" or task_owner.settled == true then return true end
		task_owner.authorized = false
		if task_owner.termination_accepted == true then return false end
		local task = task_owner.task
		local ok, result = xpcall(function()
			if task == nil or type(task.terminate) ~= "function" then return false end
			return task:terminate()
		end, debug.traceback)
		if task_owner.settled == true then return true end
		if not ok or result == false or result == nil then
			Logger.error(LOG,
				"MLX readiness task cancellation refused; exact handle retained: %s.",
				tostring(result))
			return false
		end
		task_owner.termination_accepted = true
		return false
	end

	local function cancel_readiness_timer(server_owner)
		local handle = type(server_owner) == "table"
			and server_owner.readiness_timer or nil
		if handle == nil then return true end
		local ok, settled = Logger.callback(LOG,
			"MLX readiness retry cancellation", TimerScheduler.cancel, handle)
		if ok == true and settled == true then
			if server_owner.readiness_timer == handle then
				server_owner.readiness_timer = nil
			end
			return true
		end
		if server_owner.readiness_timer_observed ~= handle then
			local observe_ok, observed = Logger.callback(LOG,
				"MLX readiness retry settlement observation",
				TimerScheduler.onSettled, handle, function()
					if server_owner.readiness_timer == handle then
						server_owner.readiness_timer = nil
					end
					if server_owner.readiness_timer_observed == handle then
						server_owner.readiness_timer_observed = nil
					end
					settle_server_requirement_requests(server_owner)
				end)
			if observe_ok == true and observed == true then
				server_owner.readiness_timer_observed = handle
			end
		end
		return false
	end

	local function cancel_server_readiness(server_owner)
		if type(server_owner) ~= "table" then return true end
		server_owner.readiness_revoked = true
		local timer_settled = cancel_readiness_timer(server_owner)
		local task_settled = cancel_readiness_task(server_owner)
		return timer_settled == true and task_settled == true
	end

	local function settle_requirement_request(request)
		if type(request) ~= "table" or request.settled == true then return false end
		request.settled = true
		local owner = request.owner
		if type(owner) == "table" and type(owner.requirement_requests) == "table"
			and owner.requirement_requests[request] == true then
			owner.requirement_requests[request] = nil
		end
		request.owner = nil
		if request.registered == true and type(request.lifecycle) == "table"
			and type(request.lifecycle.settle) == "function" then
			request.registered = false
			request.lifecycle.settle(request)
		end
		return true
	end

	settle_server_requirement_requests = function(server_owner)
		if type(server_owner) ~= "table"
			or server_owner.readiness_task_owner ~= nil
			or server_owner.readiness_timer ~= nil then
			return false
		end
		local requests = {}
		for request in pairs(server_owner.requirement_requests or {}) do
			requests[#requests + 1] = request
		end
		for _, request in ipairs(requests) do
			if request.owner == server_owner then settle_requirement_request(request) end
		end
		return true
	end

	local function server_has_live_demand(server_owner)
		if type(server_owner) ~= "table" then return false end
		local predicates = {}
		if type(server_owner.primary_is_current) == "function" then
			predicates[#predicates + 1] = server_owner.primary_is_current
		end
		for _, waiter in ipairs(obj._server_waiters or {}) do
			if type(waiter) == "table" and type(waiter.is_current) == "function" then
				predicates[#predicates + 1] = waiter.is_current
		end
		end
		for request in pairs(server_owner.requirement_requests or {}) do
			if type(request.is_current) == "function" then
				predicates[#predicates + 1] = request.is_current
			end
		end
		for _, predicate in ipairs(predicates) do
			local ok, current = xpcall(predicate, debug.traceback)
			if ok == true and current == true then return true end
		end
		return false
	end

	local function attach_requirement_request(server_owner, request, has_live_demand)
		if type(server_owner) ~= "table" or type(request) ~= "table" then return false end
		local previous = request.owner
		if previous ~= server_owner and type(previous) == "table"
			and type(previous.requirement_requests) == "table" then
			previous.requirement_requests[request] = nil
		end
		server_owner.requirement_requests = server_owner.requirement_requests or {}
		server_owner.requirement_requests[request] = true
		request.owner = server_owner
		request.has_live_demand = has_live_demand
		if request.registered == true then return true end
		if type(request.lifecycle) ~= "table"
			or type(request.lifecycle.adopt) ~= "function" then return true end

		request.pause_join = function()
			if request.settled == true then return true end
			local owner = request.owner
			if type(owner) ~= "table" then return settle_requirement_request(request) end
			request.revoked = true
			local live = false
			if type(request.has_live_demand) == "function" then
				local ok, result = xpcall(request.has_live_demand, debug.traceback)
				live = ok == true and result == true
			end
			if live then return settle_requirement_request(request) end

			local readiness_settled = cancel_server_readiness(owner)
			if owner.settled == true then
				if readiness_settled == true then
					settle_requirement_request(request)
					return true
				end
				return false
			end
			if request.stop_pending ~= true then
				local accepted = obj.stop_server_if_needed(function()
					request.stop_pending = false
					if cancel_server_readiness(owner) == true then
						settle_server_requirement_requests(owner)
					end
					return true
				end, {
					kind = "requirements_pause",
					on_cancel = function() request.stop_pending = false end,
				})
				if request.settled == true then return readiness_settled == true end
				request.stop_pending = accepted == true
			end
			return false
		end
		if request.lifecycle.adopt(request, request.pause_join,
			"MLX requirement server/readiness") ~= true then
			server_owner.requirement_requests[request] = nil
			request.owner = nil
			return false
		end
		request.registered = true
		return true
	end

	local function same_server_identity(left, right)
		return type(left) == "table"
			and type(right) == "table"
			and left.backend == right.backend
			and left.model == right.model
			and left.port == right.port
	end

	--- Allocates the next process-wide transition epoch for this manager.
	--- @return number epoch
	local function next_server_transition_epoch()
		obj._server_transition_epoch = (tonumber(obj._server_transition_epoch) or 0) + 1
		return obj._server_transition_epoch
	end

	--- Cancels one superseded intent at most once.
	--- @param intent table|nil Transition intent.
	--- @param reason string|nil Cancellation reason.
	local function cancel_server_intent(intent, reason)
		if type(intent) ~= "table" or intent.cancelled then return end
		intent.cancelled = true
		ApiCommon.protected_call(intent.on_cancel,
			"Superseded MLX server intent", reason or "superseded")
	end

	--- Installs the sole authoritative transition intent on an exact owner.
	--- @param owner table Exact lifecycle owner.
	--- @param intent table Candidate transition intent.
	--- @return table intent
	local function install_server_intent(owner, intent)
		local previous = owner.intent
		local epoch = obj._server_transition_epoch
		if type(previous) == "table" and previous ~= intent then
			cancel_server_intent(previous, "superseded")
		end
		-- The cancellation callback requested another transition: that newer one
		-- stays, or its caller would never hear from it.
		if obj._server_transition_epoch ~= epoch then
			cancel_server_intent(intent, "superseded")
			return intent
		end
		intent.epoch = next_server_transition_epoch()
		owner.intent = intent
		obj._server_transition_intent = intent
		return intent
	end

	--- Withdraws a refused intent without releasing its retryable owner.
	--- @param owner table Exact lifecycle owner.
	--- @param intent table Refused transition intent.
	--- @param reason string Refusal reason.
	local function withdraw_server_intent(owner, intent, reason)
		if owner.intent == intent then owner.intent = nil end
		if obj._server_transition_intent == intent then
			obj._server_transition_intent = nil
		end
		cancel_server_intent(intent, reason)
	end

	--- Runs a native Hammerspoon async callback behind a logged boundary.
	--- Errors escaping an hs.task/hs.timer callback otherwise go only to the
	--- Hammerspoon console, leaving the file log and the caller's lock silent.
	--- @param name string Callback name used in the diagnostic.
	--- @param callback function Callback body.
	--- @return boolean ok
	--- @return any result
	local function run_async_callback(name, callback)
		local ok, result = xpcall(callback, debug.traceback)
		if not ok then
			Logger.error(LOG, "Async callback '%s' raised: %s.", tostring(name), tostring(result))
			return false, nil
		end
		return true, result
	end

	--- Joins the complete API/discovery owner before a server identity is retired
	--- or replaced. Only literal true authorizes successor publication.
	--- @param operation string Diagnostic context.
	--- @param options table|nil `{ awaiting_pgid = true }` only before a cold launch,
	--- whose bash wrapper reports the PGID that stop and adoption never print.
	--- @return boolean settled
	local function reset_mlx_endpoints(operation, options)
		local ok_reset, reset_result = xpcall(function()
			if type(ApiMlx) ~= "table" or type(ApiMlx.reset_endpoints) ~= "function" then
				return false
			end
			return ApiMlx.reset_endpoints(options)
		end, debug.traceback)
		if not ok_reset or reset_result ~= true then
			Logger.error(LOG, "%s refused MLX endpoint reset: %s.",
				operation, tostring(reset_result))
			return false
		end
		return true
	end

	--- Claims one native completion for the exact server owner.
	--- @param task userdata|table Hammerspoon task handle.
	--- @return table|nil owner
	local function claim_server_completion(task)
		local owner = obj._server_lifecycle_owner
		if type(owner) ~= "table"
			or owner.phase ~= "native"
			or owner.task ~= task
			or owner.completion_seen then
			return nil
		end
		owner.completion_seen = true
		return owner
	end

	--- Transfers a completed native task into its retained cleanup owner.
	--- @param owner table Lifecycle owner returned by claim_server_completion.
	--- @return boolean released
	local function release_native_server_task(owner)
		if type(owner) ~= "table" or owner.phase ~= "native" then return false end
		local task = owner.task
		if _active_tasks["mlx_server"] == task then
			_active_tasks["mlx_server"] = nil
		end
		if deps.active_tasks and deps.active_tasks["mlx_server"] == task then
			deps.active_tasks["mlx_server"] = nil
		end
		if obj._server_owner == task then obj._server_owner = nil end
		owner.phase = "cleanup"
		return true
	end

	--- Hard-kills the listener bound to the owner's exact captured port and proves
	--- the socket is absent. A non-throwing nil/false result is still a refusal.
	--- @param owner table Exact lifecycle or adopted cleanup owner.
	--- @return boolean cleaned
	local function cleanup_server_listener(owner)
		local port = type(owner.identity) == "table" and tonumber(owner.identity.port) or nil
		if not port then
			Logger.error(LOG, "Cannot clean MLX listener: owner port identity is unavailable.")
			return false
		end
		local port_text = tostring(math.floor(port))
		local intent = owner.intent
		if type(intent) == "table" and intent.kind == "shutdown" then
			-- Process exit or reload: the proof below is two synchronous lsof runs
			-- on the Hammerspoon main thread while Quit waits. No successor in this
			-- Lua generation can reuse the port, so dispatch the hard kill as an
			-- async task (non-login /bin/sh, validated integer port) and settle.
			local handle = ShellRunner.spawn("/bin/sh", {
				"-c",
				"/usr/sbin/lsof -nP -tiTCP:" .. port_text
					.. " -sTCP:LISTEN | /usr/bin/xargs /bin/kill -9 2>/dev/null",
			}, nil)
			local start_ok, started = xpcall(handle.start, debug.traceback)
			if not start_ok or started ~= true then
				Logger.error(LOG, "Cannot dispatch MLX listener shutdown kill on port %s: %s.",
					port_text, tostring(started))
				return false
			end
			Logger.debug(LOG, "MLX listener shutdown kill dispatched on port %s.", port_text)
			return true
		end
		-- Apple's bundled /usr/sbin/lsof is still 4.91 and has no `-Q`. Its
		-- documented no-match shape is exit 1 with empty stdout/stderr, whereas a
		-- malformed query or operational failure writes a diagnostic. Capture that
		-- diagnostic explicitly so an empty error can never masquerade as absence.
		local lsof_query = "/usr/sbin/lsof -nP -tiTCP:" .. port_text .. " -sTCP:LISTEN"
		local command =
			"[ -x /usr/sbin/lsof ] || exit 1; " ..
			"err_file=$(/usr/bin/mktemp /tmp/ergopti_mlx_lsof.XXXXXX) || exit 1; " ..
			"trap '/bin/rm -f \"$err_file\"' EXIT HUP INT TERM; " ..
			"probe_listener() { " ..
			": > \"$err_file\" || return 2; " ..
			"output=$(" .. lsof_query .. " 2>\"$err_file\"); status=$?; " ..
			"if [ -s \"$err_file\" ]; then return 2; fi; " ..
			"if [ \"$status\" -eq 0 ]; then printf '%s' \"$output\"; return 0; fi; " ..
			"if [ \"$status\" -eq 1 ] && [ -z \"$output\" ]; then return 0; fi; " ..
			"return 2; }; " ..
			"pids=$(probe_listener) || exit 1; " ..
			"if [ -n \"$pids\" ]; then kill -9 $pids 2>/dev/null || exit 1; fi; " ..
			"remaining=$(probe_listener) || exit 1; " ..
			"[ -z \"$remaining\" ]"
		local ok_execute, result, exit_kind, exit_code = pcall(os.execute, command)
		if not ok_execute or result ~= true then
			Logger.error(LOG,
				"Cannot prove MLX listener absence on port %s: result=%s, kind=%s, code=%s.",
				port_text, tostring(result), tostring(exit_kind), tostring(exit_code))
			return false
		end
		Logger.debug(LOG, "MLX listener absence proved on port %s.", port_text)
		return true
	end

	--- Finalizes an exact cleanup owner and dispatches only its latest intent.
	--- @param owner table Owner whose native task already completed or was adopted.
	--- @return boolean settled
	local function settle_server_owner(owner)
		if type(owner) ~= "table" or owner.settled or owner.phase ~= "cleanup" then
			return false
		end
		if cleanup_server_listener(owner) ~= true then
			owner.stop_requested = false
			owner.settlement_result = false
			-- A signal accepted asynchronously already transferred terminal ownership
			-- to this intent. Refusing the later absence proof must therefore notify
			-- that exact waiter once, while the cleanup owner itself remains retryable.
			local intent = owner.intent
			if type(intent) == "table" then
				withdraw_server_intent(owner, intent, "cleanup_refused")
			end
			return false
		end
		if obj._server_identity == owner.identity
			and reset_mlx_endpoints("Server settlement") ~= true then
			owner.stop_requested = false
			owner.settlement_result = false
			local intent = owner.intent
			if type(intent) == "table" then
				withdraw_server_intent(owner, intent, "endpoint_reset_refused")
			end
			return false
		end

		owner.settled = true
		owner.settlement_result = true
		if obj._server_lifecycle_owner == owner then obj._server_lifecycle_owner = nil end
		if obj._server_identity == owner.identity then
			obj._server_identity = nil
			obj._server_target = nil
			obj._server_port = nil
			obj._server_ready = false
		end

		local intent = owner.intent
		owner.intent = nil
		if obj._server_transition_intent == intent then
			obj._server_transition_intent = nil
		end
		if type(intent) == "table" and not intent.cancelled then
			if intent.epoch ~= obj._server_transition_epoch then
				cancel_server_intent(intent, "stale_epoch")
				owner.settlement_result = false
			elseif type(intent.on_settled) == "function" then
				local ok_intent, intent_result = ApiCommon.protected_call(
					intent.on_settled, "MLX server transition settlement")
				if ok_intent ~= true or intent_result == false then
					Logger.error(LOG, "MLX server '%s' settlement continuation was refused.",
						tostring(intent.kind))
					owner.settlement_result = false
				end
			end
		end
		settle_server_requirement_requests(owner)
		return owner.settlement_result == true
	end

	--- Creates a retained cleanup owner for a detached or otherwise untracked
	--- listener. Even the no-task path must prove absence before reporting stop.
	--- @return table|nil owner
	local function create_legacy_cleanup_owner()
		local task = deps.active_tasks and deps.active_tasks["mlx_server"] or nil
		if task ~= nil then
			Logger.error(LOG, "MLX server stop refused: exact lifecycle owner is unavailable.")
			return nil
		end
		local ok_port, current_port = xpcall(function()
			return ApiMlx.get_port()
		end, debug.traceback)
		if not ok_port or tonumber(current_port) == nil then
			Logger.error(LOG, "Cannot create MLX cleanup owner: port lookup failed (%s).",
				tostring(current_port))
			return nil
		end
		local identity = obj._server_identity
		if type(identity) ~= "table" then
			identity = {
				backend = "mlx",
				model = obj._server_target,
				port = tonumber(current_port),
			}
			obj._server_identity = identity
			obj._server_port = identity.port
		end
		local owner = {
			task = nil,
			identity = identity,
			phase = "cleanup",
			completion_seen = true,
			settled = false,
			stop_requested = false,
			intent = nil,
			epoch = next_server_transition_epoch(),
			requirement_requests = {},
		}
		obj._server_lifecycle_owner = owner
		return owner
	end

	--- Checks that any published native task belongs to the exact lifecycle owner.
	--- @param owner table Exact lifecycle owner.
	--- @return boolean coherent
	local function server_owner_is_coherent(owner)
		local active_task = deps.active_tasks and deps.active_tasks["mlx_server"] or nil
		if active_task == nil then return true end
		return owner.phase == "native" and owner.task == active_task
	end

	--- Signals the exact MLX task and reports acceptance, never settlement.
	--- The task remains authoritative until its native completion callback drains
	--- on_stopped. A false/nil/throwing terminate is retryable and keeps ownership.
	--- @param on_stopped function|nil Called after exact native completion.
	--- @param opts table|nil Transition metadata with kind and on_cancel.
	--- @return boolean accepted
	function obj.stop_server_if_needed(on_stopped, opts)
		local owner = obj._server_lifecycle_owner
		local kind = type(opts) == "table" and opts.kind or "stop"
		if kind == "shutdown" and (type(owner) ~= "table" or owner.settled)
			and not (deps.active_tasks and deps.active_tasks["mlx_server"] ~= nil) then
			-- No server was started or adopted by this Lua generation, so there is no
			-- exact listener to prove absent. The legacy sweep below is a synchronous
			-- lsof pair; running it on every Quit blocked the main thread for nothing.
			-- Previous-session orphans belong to the async orphan sweep at exit.
			Logger.debug(LOG, "MLX shutdown: no server owned this session; listener proof skipped.")
			if type(on_stopped) ~= "function" then return true end
			local ok_settled, settled_result = ApiCommon.protected_call(
				on_stopped, "MLX server shutdown settlement")
			return ok_settled == true and settled_result ~= false
		end
		if type(owner) ~= "table" or owner.settled then
			owner = create_legacy_cleanup_owner()
			if not owner then return false end
		end
		if not server_owner_is_coherent(owner) then
			Logger.error(LOG, "MLX server stop refused: active task and lifecycle owner disagree.")
			return false
		end
		local intent = install_server_intent(owner, {
			kind = type(opts) == "table" and opts.kind or "stop",
			on_settled = on_stopped,
			on_cancel = type(opts) == "table" and opts.on_cancel or nil,
		})
		-- A nested request already took over and was handled there
		if intent.cancelled then return true end

		if owner.phase == "adopted" then owner.phase = "cleanup" end
		if owner.phase == "cleanup" then
			owner.stop_requested = true
			local settled = settle_server_owner(owner)
			if settled ~= true and owner.intent == intent then
				withdraw_server_intent(owner, intent, "cleanup_refused")
			end
			return settled == true
		end
		if owner.phase ~= "native" or owner.task == nil then
			withdraw_server_intent(owner, intent, "owner_unavailable")
			Logger.error(LOG, "MLX server stop refused: exact lifecycle owner is unavailable.")
			return false
		end
		if owner.stop_requested then return true end

		-- Latch before calling native code: a faithful double (or a future native
		-- implementation) may synchronously invoke the completion callback.
		owner.stop_requested = true
		local ok_terminate, signal = xpcall(function()
			return owner.task:terminate()
		end, debug.traceback)
		if owner.settled then return owner.settlement_result == true end
		if owner.phase == "cleanup" then
			if owner.intent == intent then
				withdraw_server_intent(owner, intent, "cleanup_refused")
			end
			return false
		end
		if not ok_terminate or not signal then
			owner.stop_requested = false
			withdraw_server_intent(owner, intent, "termination_refused")
			Logger.error(LOG, "MLX server stop signal was refused: %s.",
				tostring(ok_terminate and signal or signal))
			return false
		end
		ApiCommon.protected_call(owner.on_stop_accepted,
			"MLX server accepted-stop terminal")
		Logger.debug(LOG, "MLX server stop signal accepted; awaiting exact task completion.")
		return true
	end

	function obj.start_server(target_model, on_success, on_cancel, opts)
		local is_current = type(opts) == "table" and opts.is_current or function() return true end
		local requirement_lifecycle = type(opts) == "table"
			and opts._requirement_lifecycle or nil
		local requirement_request = type(opts) == "table"
			and opts._requirement_server_request or nil
		if requirement_request == nil and type(requirement_lifecycle) == "table"
			and type(requirement_lifecycle.adopt) == "function" then
			requirement_request = {
				lifecycle = requirement_lifecycle,
				is_current = is_current,
				registered = false,
				settled = false,
			}
		end
		local pinned_port = type(opts) == "table" and tonumber(opts._mlx_port) or nil
		local target_port = pinned_port or ApiMlx.get_port()
		local target_identity = {
			backend = "mlx",
			model = target_model,
			port = target_port,
		}
		local terminal_sent = false
		local function settle(callback, label, ...)
			if terminal_sent then return false end
			terminal_sent = true
			if type(callback) ~= "function" then return true end
			local ok, result = ApiCommon.protected_call(callback, label, ...)
			return ok and result ~= false
		end
		local function settle_cancel(...)
			return settle(on_cancel, "MLX server on_cancel", ...)
		end
		local function still_current()
			local ok, current = ApiCommon.protected_call(
				is_current, "MLX server freshness check")
			return ok == true and current == true
		end
		local function current_or_cancel()
			if still_current() then return true end
			settle_cancel("stale")
			return false
		end
		local function settle_success(...)
			if not current_or_cancel() then return false end
			return settle(on_success, "MLX server on_success", ...)
		end
		if not current_or_cancel() then return false end
		local repo = obj.get_mlx_repo(target_model)
		if not repo then
			Logger.warn(LOG, "Cannot start MLX server: no repository found for model %s.", tostring(target_model))
			-- Fire on_cancel so the caller's prediction lock is released; otherwise
			-- predictions stay silently disabled for the rest of the session
			settle_cancel("repository_unavailable")
			return false
		end
		Logger.info(LOG, "Ensuring MLX server for model %s…", tostring(target_model))
		local silent_notifications = type(opts) == "table" and opts.silent_notifications == true

		local function probe_matches_target(body)
			if type(body) ~= "string" or body == "" then return false end
			local parsed, decode_err = JsonCodec.decode(body)
			if decode_err ~= nil or type(parsed) ~= "table" then return false end

			local target_l = (target_model or ""):lower()
			local repo_l = (repo or ""):lower()

			local models = parsed.data
			if type(models) ~= "table" then return false end
			for _, item in ipairs(models) do
				if type(item) == "table" and type(item.id) == "string" then
					local id_l = item.id:lower()
					if id_l:find(target_l, 1, true) or id_l:find(repo_l, 1, true) then
						return true
					end
				end
			end
			return false
		end

		local lifecycle = obj._server_lifecycle_owner
		if type(lifecycle) == "table" and not lifecycle.settled then
			if not server_owner_is_coherent(lifecycle) then
				Logger.error(LOG, "Cannot replace MLX server: active task and lifecycle owner disagree.")
				settle_cancel("lifecycle_owner_mismatch")
				return false
			end
			local existing = lifecycle.task
			local running = lifecycle.phase == "adopted"
			if lifecycle.phase == "native" and existing ~= nil then
				local ok_running, native_running = xpcall(function()
					return type(existing.isRunning) == "function" and existing:isRunning()
				end, debug.traceback)
				running = ok_running and native_running == true
			end
			Logger.debug(LOG, "Existing MLX owner found — phase=%s, running=%s, server_target='%s', target_model='%s', server_port='%s', target_port='%s'.",
				tostring(lifecycle.phase), tostring(running), tostring(obj._server_target),
				tostring(target_model), tostring(obj._server_port), tostring(target_port))
			if running
				and lifecycle.stop_requested ~= true
				and lifecycle.startup_closed ~= true
				-- A revoked probe never retries: nobody would answer a new waiter
				and (obj._server_ready or lifecycle.readiness_revoked ~= true)
				and same_server_identity(lifecycle.identity, target_identity) then
				-- isRunning() means the PROCESS is alive, not that the model is loaded.
				-- Resolving on it fired the second caller's on_success while the first
				-- caller's readiness probe was still running, so a duplicate request was
				-- told the server was ready 60-90 s before it was.
				if obj._server_ready then
					Logger.info(LOG, "MLX server already ready for '%s' — reusing.",
						tostring(target_model))
					settle_success()
				elseif on_success or on_cancel then
					-- Join the startup already in flight. The waiter is drained by
					-- mark_server_ready below, so nobody is told "ready" early and nobody
					-- has their callback dropped either.
					obj._server_waiters = obj._server_waiters or {}
					table.insert(obj._server_waiters, {
						on_success = settle_success,
						on_cancel = settle_cancel,
						is_current = still_current,
					})
					if requirement_request ~= nil
						and attach_requirement_request(lifecycle, requirement_request,
							function() return server_has_live_demand(lifecycle) end) ~= true then
						settle_cancel("requirement_owner_adoption_refused")
						return false
					end
					Logger.info(LOG, "MLX server for '%s' still starting — joined as waiter #%d.",
						tostring(target_model), #obj._server_waiters)
				end
				return true
			end
			if not current_or_cancel() then return false end
			local replacement_epoch = obj._server_transition_epoch
			Logger.info(LOG, "MLX server identity changed — queueing replacement after exact predecessor settlement.")
			if not current_or_cancel() then return false end
			-- The diagnostic may have replaced this predecessor or its intent.
			if obj._server_lifecycle_owner ~= lifecycle
				or obj._server_transition_epoch ~= replacement_epoch then
				settle_cancel("superseded")
				return false
			end

			local replacement_opts = {}
			if type(opts) == "table" then
				for key, value in pairs(opts) do replacement_opts[key] = value end
			end
			replacement_opts._mlx_port = target_port
			if requirement_request ~= nil then
				replacement_opts._requirement_server_request = requirement_request
				if attach_requirement_request(lifecycle, requirement_request,
					function() return server_has_live_demand(lifecycle) end) ~= true then
					settle_cancel("requirement_owner_adoption_refused")
					return false
				end
			end
			local request = { identity = target_identity }
			request.launch = function()
				-- Reuse this request's terminal gate across the recursive launch. Passing
				-- the raw callbacks would create a second independent terminal owner and
				-- could notify the same caller twice when the successor returns false.
				return obj.start_server(target_model, settle_success, settle_cancel,
					replacement_opts)
			end
			local predecessor_waiters = obj._server_waiters
			local accepted = obj.stop_server_if_needed(function()
				local ok_launch, launch_result = ApiCommon.protected_call(request.launch,
					"MLX server successor launch")
				if ok_launch ~= true or launch_result ~= true then
					settle_cancel("successor_launch_error")
					return false
				end
				return true
			end, {
				kind = "replace",
				on_cancel = settle_cancel,
			})
			if accepted ~= true then
				return false
			end
			-- Only the waiters owned by the accepted predecessor signal are stale.
			-- If terminate completed synchronously, settlement may already have
			-- installed a successor with a different waiter table.
			if obj._server_lifecycle_owner == lifecycle
				and obj._server_waiters == predecessor_waiters then
				obj._server_waiters = {}
				cancel_waiter_list(predecessor_waiters)
			end
			return true
		end
		if deps.active_tasks and deps.active_tasks["mlx_server"] ~= nil then
			Logger.error(LOG, "Cannot replace MLX server: native task has no exact lifecycle owner.")
			settle_cancel("lifecycle_owner_unavailable")
			return false
		end
		if not current_or_cancel() then return false end

		-- Cross-session adoption — after a Hammerspoon reload the in-memory hs.task
		-- handle checked above is gone, but the detached Python server launched in
		-- the previous session is still listening on 8080 with the model already
		-- mapped into GPU memory. Replacing it and cold-reloading costs
		-- 45-90 s on every reload — the "rond rouge / jaune trop longtemps au
		-- démarrage" regression. A single /v1/models probe lets us adopt the live
		-- server instead: if it already serves the target model, skip the relaunch
		-- entirely and let the normal warmup path re-discover + prime it
		-- (a few seconds, weights already resident). This restores the behaviour of
		-- the old async pre-probe but synchronously with a hard 1 s curl timeout, so
		-- it can never stall the boot path the way the async callback could.
		if not (deps.active_tasks and deps.active_tasks["mlx_server"]) then
			local SystemCurl = require("core.network.adapters.system_curl")
			local ok_probe, body = SystemCurl.check("the MLX adoption probe"), nil
			if ok_probe then ok_probe, body = pcall(hs.execute,
				SystemCurl.PATH .. " --silent --max-time 1 --no-keepalive " ..
				"-H 'Connection: close' http://127.0.0.1:" .. target_port .. "/v1/models") end
			if not current_or_cancel() then return false end
			if ok_probe and probe_matches_target(body) then
				if reset_mlx_endpoints("Cross-session adoption") ~= true then
					settle_cancel("endpoint_reset_refused")
					return false
				end
				local adoption_epoch = obj._server_transition_epoch
				Logger.info(LOG, "Adopting MLX server from a previous session (already serving '%s' on :%d) — skipping cold restart.",
					tostring(target_model), target_port)
				if not current_or_cancel() then return false end
				-- A diagnostic sink may have dispatched and even completed a newer
				-- server. Preserve that transition before publishing this adoption.
				if obj._server_transition_epoch ~= adoption_epoch then
					settle_cancel("superseded")
					return false
				end
				local adopted_owner = {
					task = nil,
					identity = target_identity,
					phase = "adopted",
					completion_seen = true,
					settled = false,
					stop_requested = false,
					intent = nil,
					epoch = next_server_transition_epoch(),
					requirement_requests = {},
				}
				obj._server_lifecycle_owner = adopted_owner
				obj._server_target = target_model
				obj._server_port = target_port
				obj._server_identity = target_identity
				-- Adopted from a previous session with the weights already resident, so
				-- this one really is ready — a later duplicate request must resolve
				-- immediately rather than queue behind a startup that will never run.
				obj._server_ready = true
				cancel_server_waiters()
				if type(ApiMlx) == "table" and type(ApiMlx.set_model_hf_path) == "function" then
					ApiMlx.set_model_hf_path(repo)
				end
				settle_success()
				return true
			end
		end

		-- Skip the async pre-probe: if a server is already listening, probe_server_ready
		-- will detect it on the first 0.5 s tick. The asyncGet pre-probe was introduced
		-- to short-circuit task creation for an already-running server, but it blocked
		-- all subsequent server-start logic when the HTTP callback was delayed (e.g.
		-- connection refused on macOS can take several seconds to resolve asynchronously),
		-- causing the task to never be created and predictions to stay locked indefinitely.
		do
			if not current_or_cancel() then return false end
			if reset_mlx_endpoints("Cold server launch", { awaiting_pgid = true }) ~= true then
				settle_cancel("endpoint_reset_refused")
				return false
			end
			obj._server_target = target_model
			obj._server_port = target_port
			obj._server_identity = target_identity
			-- The new server process may run a different mlx-lm version or be
			-- configured for different routes than the previous one; clear the
			-- cached discovery result so the first warmup re-probes rather than
			-- reusing stale endpoint paths that return 404 for this new server
			-- Store the authoritative HF path used to launch the server so the
			-- discovery bypass can fall back to it when /v1/models returns a stale
			-- model ID. Without this, warmup sends the wrong model name and every
			-- request returns 404, creating an infinite discovery-reset loop.
			if type(ApiMlx) == "table" and type(ApiMlx.set_model_hf_path) == "function" then
				ApiMlx.set_model_hf_path(repo)
			end
			-- All MLX server output is funneled into the unified Ergopti log so
			-- the user has a single tail target. Each line is prefixed
			-- [MLX-SERVER] downstream so it stands out from Hammerspoon's own
			-- log entries.
			local unified_log_file = Logger.today_log_path()
			local launch_epoch = obj._server_transition_epoch
			Logger.info(LOG, "Starting MLX server process for model %s — output prefixed [MLX-SERVER] in %s",
				tostring(target_model), unified_log_file)
			if not current_or_cancel() then return false end
			-- A diagnostic continuation may already own a newer server or intent.
			if obj._server_lifecycle_owner ~= lifecycle
				or obj._server_transition_epoch ~= launch_epoch then
				settle_cancel("superseded")
				return false
			end
			local startup_confirmed = false
			local startup_closed = false
			-- A fresh server is not ready, and any waiter queued against the PREVIOUS
			-- one must not be resolved by this launch's probe: they asked about a
			-- process that has since been terminated.
			obj._server_ready = false
			cancel_server_waiters()

			-- Declared before every retry/error closure. A declaration beside the
			-- later constructor would bind those closures to a global `task` instead.
			local task
			local launched_lifecycle
			local probe_server_ready
			local fail_server_start

			local function waiter_is_current(waiter)
				if type(waiter) ~= "table" or type(waiter.is_current) ~= "function" then
					return true
				end
				local ok, current = ApiCommon.protected_call(
					waiter.is_current, "MLX server waiter freshness check")
				return ok == true and current == true
			end

			local function has_live_demand()
				-- Demand guards a startup only. A ready server has answered every caller
				-- and keeps printing one line per request, which must not stop it.
				if startup_confirmed then return true end
				if terminal_sent ~= true then
					if still_current() then return true end
					settle_cancel("stale")
				end
				for _, waiter in ipairs(obj._server_waiters or {}) do
					if waiter_is_current(waiter) then return true end
				end
				return false
			end

			local function mark_server_ready()
				if startup_confirmed or startup_closed then return end
				if not has_live_demand() then
					fail_server_start()
					obj.stop_server_if_needed()
					return
				end
				if obj._server_owner ~= task then
					fail_server_start()
					return
				end
				startup_confirmed = true
				-- Promoted to obj state: a start_server call arriving after this point
				-- must be able to see that the server is ready, and one arriving BEFORE
				-- it must be able to queue. A per-invocation local could do neither.
				obj._server_ready = true
				local ready_owner = obj._server_lifecycle_owner
				cancel_server_readiness(ready_owner)
				settle_server_requirement_requests(ready_owner)
				settle_success()
				local waiters = obj._server_waiters or {}
				obj._server_waiters = {}
				for _, waiter in ipairs(waiters) do
					local callback = type(waiter) == "table" and waiter.on_success or waiter
					ApiCommon.protected_call(callback, "MLX server waiter on_success")
				end
			end

			fail_server_start = function()
				if startup_confirmed or startup_closed then return false end
				startup_closed = true
				if type(launched_lifecycle) == "table" then
					launched_lifecycle.startup_closed = true
				end
				local owns_server_state = obj._server_owner == nil or obj._server_owner == task
				if owns_server_state then
					obj._server_ready = false
					-- Once native start committed, task/capability ownership survives every
					-- logical failure until the exact native completion callback. Before a
					-- task exists, this invocation can release its unpublished identity.
					if task == nil and obj._server_identity == target_identity then
						obj._server_identity = nil
						obj._server_target = nil
						obj._server_port = nil
					end
				end
				settle_cancel("server_start_failed")
				if owns_server_state then
					for _, waiter in ipairs(take_server_waiters()) do
						local callback = type(waiter) == "table" and waiter.on_cancel or nil
						ApiCommon.protected_call(callback, "MLX server waiter on_cancel")
					end
				end
				return true
			end

			local function close_after_async_error()
				if not fail_server_start() then
					startup_closed = true
					if obj._server_owner == task then obj._server_ready = false end
				end
				-- A failed scheduler leaves no readiness owner. Stop the exact server
				-- task rather than allowing an unobservable process to keep serving a
				-- model whose callers were already released as failed.
				if task then obj.stop_server_if_needed() end
			end

			local function demand_or_close()
				if has_live_demand() then return true end
				close_after_async_error()
				return false
			end

			local function schedule_probe_retry(retries)
				if not demand_or_close() then return false end
				if type(launched_lifecycle) ~= "table"
					or launched_lifecycle.readiness_timer ~= nil then
					Logger.error(LOG, "MLX readiness retry refused without an empty exact slot.")
					close_after_async_error()
					return false
				end
				local handle
				local ok_timer, candidate, committed = Logger.callback(LOG,
					"MLX readiness retry timer", TimerScheduler.after, 0.5, function()
						if launched_lifecycle.readiness_timer ~= handle then return false end
						launched_lifecycle.readiness_timer = nil
						launched_lifecycle.readiness_timer_observed = nil
						if launched_lifecycle.readiness_revoked == true then return false end
						local ok = run_async_callback("MLX readiness retry timer", function()
							if not demand_or_close() then return end
							probe_server_ready(retries)
						end)
						if not ok then close_after_async_error() end
						if startup_confirmed or launched_lifecycle.settled == true then
							settle_server_requirement_requests(launched_lifecycle)
						end
						return ok
					end)
				if type(candidate) == "table" and candidate.timer ~= nil then
					launched_lifecycle.readiness_timer = candidate
				end
				if ok_timer ~= true or type(candidate) ~= "table" or committed ~= true then
					Logger.error(LOG, "MLX readiness retry timer was not committed.")
					close_after_async_error()
					return false
				end
				handle = candidate
				launched_lifecycle.readiness_timer = handle
				return true
			end

			probe_server_ready = function(retries)
				if startup_closed or startup_confirmed then return end
				if not demand_or_close() then return end
				if retries <= 0 then
					-- A logically failed process cannot accept another waiter: the closed
					-- startup has no remaining callback capable of draining that queue
					Logger.error(LOG, "MLX server for model '%s' did not become ready within 60s — retiring the failed owner.",
						tostring(target_model))
					close_after_async_error()
					return
				end
				-- Use curl --no-keepalive so each probe opens a fresh TCP connection.
				-- hs.http pools connections and reuses a keep-alive socket to a zombie
				-- server, making this probe see the zombie's stale model ID indefinitely.
				if type(launched_lifecycle) ~= "table"
					or launched_lifecycle.readiness_task_owner ~= nil then
					close_after_async_error()
					return
				end
				local task_owner = {
					task = nil,
					authorized = true,
					settled = false,
					start_committed = false,
					dispatching = true,
					pending_terminal = nil,
					termination_accepted = false,
				}
				local probe_task
				local function finish_probe(exit_code, stdout)
					if task_owner.settled == true then return false end
					if task_owner.dispatching == true then
						if task_owner.pending_terminal == nil then
							task_owner.pending_terminal = table.pack(exit_code, stdout)
						end
						return true
					end
					local authorized = task_owner.authorized == true
						and task_owner.start_committed == true
						and launched_lifecycle.readiness_revoked ~= true
					release_readiness_task(launched_lifecycle, task_owner)
					if not authorized then
						-- The banner revokes a probe still in flight: its end is then the
						-- last chance to release the requests of a ready server.
						if startup_confirmed or launched_lifecycle.settled == true then
							settle_server_requirement_requests(launched_lifecycle)
						end
						return true
					end
					local ok = run_async_callback("MLX readiness probe completion", function()
						if startup_closed or startup_confirmed then return end
						if not demand_or_close() then return end
						if exit_code == 0 and probe_matches_target(stdout or "") then
							mark_server_ready()
						else
							schedule_probe_retry(retries - 1)
						end
					end)
					if not ok then close_after_async_error() end
					if startup_confirmed or launched_lifecycle.settled == true then
						settle_server_requirement_requests(launched_lifecycle)
					end
					return ok
				end
				probe_task = TaskLifecycle.native("MLX readiness probe", "/usr/bin/curl",
					finish_probe, {
					"--silent", "--max-time", "5", "--no-keepalive",
					"-H", "Connection: close",
					"http://127.0.0.1:" .. target_port .. "/v1/models",
				})
				task_owner.task = probe_task
				if probe_task then
					if not demand_or_close() then return end
					launched_lifecycle.readiness_task_owner = task_owner
					_active_tasks[probe_task] = true
					local started = TaskLifecycle.start(probe_task, "MLX readiness probe")
					task_owner.dispatching = false
					if started ~= true then
						task_owner.authorized = false
						if task_owner.pending_terminal ~= nil then
							task_owner.pending_terminal = nil
							release_readiness_task(launched_lifecycle, task_owner)
						elseif task_proven_not_running(probe_task,
							"MLX readiness start refusal") then
							release_readiness_task(launched_lifecycle, task_owner)
						else
							cancel_readiness_task(launched_lifecycle)
						end
						close_after_async_error()
						return
					end
					task_owner.start_committed = true
					if task_owner.pending_terminal ~= nil then
						local terminal = task_owner.pending_terminal
						task_owner.pending_terminal = nil
						finish_probe(table.unpack(terminal, 1, terminal.n))
					end
				else
					task_owner.dispatching = false
					task_owner.settled = true
					schedule_probe_retry(retries - 1)
				end
			end

			-- Every line of MLX stdout/stderr gets:
			--   1. timestamped + prefixed [MLX-SERVER] by a small bash
			--      `while read` loop. The previous awk-based version used
			--      `strftime()` and `fflush(file)` which are gawk extensions
			--      not supported by macOS' default BWK awk — the awk crashed
			--      on the first line, the pipe closed, and the whole MLX
			--      server died on SIGPIPE before producing any output.
			--   2. appended to the unified Ergopti log via `tee -a`
			--   3. ALSO emitted on the bash task's stdout (tee writes both)
			--      so the existing stream callback (server_log_buffer /
			--      crash detector / ready probe) keeps working unchanged.
			local bash_cmd =
				"export PATH=\"/opt/homebrew/bin:/usr/local/bin:$PATH\"; " ..
				"export HF_HUB_DISABLE_XET=1; " ..
				-- HF_HUB_OFFLINE=1 forces huggingface_hub to use ONLY the local cache
				-- and skip every HTTPS call to huggingface.co. Required behind a
				-- corporate relay with its own root certificate: a single
				-- snapshot-validation call on first inference would fail
				-- certificate verification and crash mlx_lm's _generate thread.
				-- The server needs no network, so it gets no CA file either.
				-- TRANSFORMERS_OFFLINE=1 mirrors the policy for transformers.
				"export HF_HUB_OFFLINE=1; " ..
				"export TRANSFORMERS_OFFLINE=1; " ..
				"export PYTHONUNBUFFERED=1; " ..
				-- Fail fast if the pinned project venv is missing — any other Python
				-- would bypass the pinned mlx-lm version
				"PYTHON_BIN=\"" .. project_venv_python_escaped .. "\"; " ..
				"if [ ! -x \"$PYTHON_BIN\" ]; then echo \"[MLX] ❌ venv introuvable : $PYTHON_BIN\"; exit 1; fi; " ..
				"echo \"[MLX] Python utilisé: $PYTHON_BIN\"; " ..
				-- Kill strategy: setsid launches Python in its own process group so we
				-- can kill the entire tree (Python + any fork()+exec() children whose
				-- argv no longer contains 'mlx_lm') with a single `kill -PGID`. This
				-- is the only reliable approach: pgrep misses exec-replaced argv,
				-- lsof misses processes between accept() calls, and PID-only kill
				-- leaves orphaned children alive. Three steps, each increasingly broad:
				--   1. PGID file: kill the whole process group of the previous server.
				--   2. pgrep fallback: catch any surviving mlx_lm process by argv.
				--   3. lsof fallback: last resort for anything still holding port 8080.
				"MLX_PID_FILE=/tmp/mlx_server.pid; " ..
				"MLX_PGID_FILE=/tmp/mlx_server.pgid; " ..
				-- IMPORTANT: we used to also kill by saved PGID (kill -9 -<PGID>) here.
				-- That turned out to be unsafe on macOS: PIDs/PGIDs are aggressively
				-- recycled, and after a Hammerspoon reload the recorded PGID could
				-- legitimately belong to the new Hammerspoon process (or any other
				-- innocent app), making `kill -9 -<PGID>` a roulette that tore down
				-- the menubar mid-switch. We now rely exclusively on the PID-based
				-- kill below — targeted, safe, and sufficient for cleaning up the
				-- previous mlx_lm.server. The PGID file is still written by the
				-- launcher (kept for future debugging) but ignored on shutdown.
				"if [ -f \"$MLX_PGID_FILE\" ]; then " ..
				"OLD_PGID=$(/bin/cat \"$MLX_PGID_FILE\" 2>/dev/null | /usr/bin/tr -d '[:space:]'); " ..
				"echo \"[MLX] Skipping PGID-kill of $OLD_PGID — PID-based kill is safer on macOS.\"; " ..
				"/bin/rm -f \"$MLX_PGID_FILE\"; " ..
				"fi; " ..
				-- Step 1: kill by PID (the recorded mlx_lm.server pid). Targeted
				-- and safe — no risk of hitting an unrelated process via PGID
				-- recycling.
				"if [ -f \"$MLX_PID_FILE\" ]; then " ..
				"OLD_PID=$(/bin/cat \"$MLX_PID_FILE\" 2>/dev/null | /usr/bin/tr -d '[:space:]'); " ..
				"if [ -n \"$OLD_PID\" ] && kill -0 \"$OLD_PID\" 2>/dev/null; then " ..
				-- macOS aggressively recycles PIDs after a Hammerspoon reload, so the
				-- PID we wrote at launch may now belong to ANY process — including
				-- Hammerspoon itself. Verify the process is still a python interpreter
				-- running mlx_lm before issuing kill -9; otherwise we risk taking
				-- down the menubar app on every model switch.
				"OLD_COMM=$(/bin/ps -o ucomm= -p \"$OLD_PID\" 2>/dev/null | /usr/bin/tr -d '[:space:]'); " ..
				"OLD_ARGS=$(/bin/ps -o args= -p \"$OLD_PID\" 2>/dev/null); " ..
				"if echo \"$OLD_COMM\" | /usr/bin/grep -qi python && echo \"$OLD_ARGS\" | /usr/bin/grep -q mlx_lm; then " ..
				"echo \"[MLX] Killing previous server PID $OLD_PID (verified python+mlx_lm)…\"; " ..
				"kill -9 \"$OLD_PID\" 2>/dev/null || true; " ..
				"else " ..
				"echo \"[MLX] ⚠️  PID $OLD_PID is alive but not a python+mlx_lm process (comm='$OLD_COMM') — refusing to kill (PID was recycled, likely Hammerspoon).\"; " ..
				"fi; " ..
				"else " ..
				"echo \"[MLX] PID file stale (PID $OLD_PID not running).\"; " ..
				"fi; " ..
				"/bin/rm -f \"$MLX_PID_FILE\"; " ..
				"fi; " ..
				-- Step 2: argv fallback — filter on COMM (executable basename), not on the
				-- full argv. A bare pgrep -f 'python.*mlx_lm' also matches THIS bash wrapper:
				-- its argv is "/bin/bash -c <SCRIPT>", and the script text literally contains
				-- the substring 'python… -m mlx_lm', so the regex hits it. Killing that PID
				-- is suicide on the Hammerspoon-watched task. Using $2 (comm) instead skips
				-- bash cleanly: only processes whose executable starts with python qualify.
				"PGREP_PIDS=$(/bin/ps -axo pid=,ucomm=,args= | /usr/bin/awk '$2 ~ /^[Pp]ython/ && /mlx_lm/ {print $1}' || true); " ..
				"if [ -n \"$PGREP_PIDS\" ]; then " ..
				"echo \"[MLX] mlx_lm process(es) still alive (PIDs: $PGREP_PIDS) — killing…\"; " ..
				"echo \"$PGREP_PIDS\" | /usr/bin/xargs /bin/kill -9 2>/dev/null || true; " ..
				"/bin/sleep 1; " ..
				"fi; " ..
				-- Step 3: lsof retry loop — port 8080 must be free before we start.
				-- The initial sleep gives the kernel time to finish releasing the socket
				-- after kill -9 AND lets any SO_REUSEPORT zombie re-bind so that lsof
				-- can see it. Without this pause, lsof catches the port "free" during
				-- the brief window between kill -9 and the zombie re-binding, allowing
				-- both processes to co-exist. 3 s is long enough for the zombie to
				-- re-bind while short enough to not frustrate the user.
				"/bin/sleep 3; " ..
				"LSOF_ATTEMPTS=0; " ..
				"while true; do " ..
				"STALE_PIDS=$(/usr/sbin/lsof -ti TCP:" .. target_port .. " 2>/dev/null || true); " ..
				"if [ -z \"$STALE_PIDS\" ]; then " ..
				"echo \"[MLX] Port " .. target_port .. " free — starting server.\"; " ..
				"break; " ..
				"fi; " ..
				"LSOF_ATTEMPTS=$((LSOF_ATTEMPTS + 1)); " ..
				"echo \"[MLX] Port " .. target_port .. " still occupied attempt $LSOF_ATTEMPTS (PIDs: $STALE_PIDS) — killing…\"; " ..
				"echo \"$STALE_PIDS\" | /usr/bin/xargs /bin/kill -9 2>/dev/null || true; " ..
				"if [ \"$LSOF_ATTEMPTS\" -ge 10 ]; then " ..
				"echo \"[MLX] ❌ Port " .. target_port .. " still occupied after 10 attempts — giving up.\"; " ..
				"exit 1; " ..
				"fi; " ..
				"/bin/sleep 0.5; " ..
				"done; " ..
				-- Launch Python in background, capture PID, write PID file, then attach
				-- the output loop to the background process via wait + fd redirect.
				-- Using a named FIFO lets us attach the streaming pipeline to a backgrounded
				-- process without /proc (Linux-only). The FIFO is created once per start,
				-- the Python server writes into it (via exec redirect), and the while-read
				-- loop drains it for as long as the server lives.
				"MLX_FIFO=$(/usr/bin/mktemp -u /tmp/mlx_out.XXXXXX); " ..
				"/usr/bin/mkfifo \"$MLX_FIFO\"; " ..
				-- hs.task owns this bash wrapper, not the background Python process.
				-- Latch an early signal before the child PID exists, then replace the
				-- latch with a reaping handler as soon as $! is captured. This closes
				-- the stop-before-bind race: task completion cannot outrun a child that
				-- would otherwise survive the wrapper and bind the port later.
				"MLX_PID=''; MLX_PGID=''; MLX_STOP_PENDING=0; MLX_CLEANED=0; " ..
				"OWN_PGID=$(/bin/ps -o pgid= -p $$ 2>/dev/null | /usr/bin/tr -d '[:space:]'); " ..
				"PARENT_PGID=$(/bin/ps -o pgid= -p $PPID 2>/dev/null | /usr/bin/tr -d '[:space:]'); " ..
				"cleanup_mlx_child() { " ..
				"if [ \"$MLX_CLEANED\" -eq 1 ]; then return 0; fi; " ..
				"MLX_CLEANED=1; trap '' TERM INT HUP; " ..
				"if [ -n \"$MLX_PID\" ] && kill -0 \"$MLX_PID\" 2>/dev/null; then " ..
				"KILL_TARGET=\"$MLX_PID\"; " ..
				"if [ -n \"$MLX_PGID\" ] && [ \"$MLX_PGID\" != \"$OWN_PGID\" ] && [ \"$MLX_PGID\" != \"$PARENT_PGID\" ]; then KILL_TARGET=\"-$MLX_PGID\"; fi; " ..
				"kill -TERM -- \"$KILL_TARGET\" 2>/dev/null || true; " ..
				"STOP_ATTEMPTS=0; " ..
				"while kill -0 -- \"$KILL_TARGET\" 2>/dev/null && [ \"$STOP_ATTEMPTS\" -lt 20 ]; do STOP_ATTEMPTS=$((STOP_ATTEMPTS + 1)); /bin/sleep 0.1; done; " ..
				"if kill -0 -- \"$KILL_TARGET\" 2>/dev/null; then kill -KILL -- \"$KILL_TARGET\" 2>/dev/null || true; fi; " ..
				"wait \"$MLX_PID\" 2>/dev/null || true; " ..
				"fi; /bin/rm -f \"$MLX_FIFO\"; }; " ..
				"trap 'MLX_STOP_PENDING=1' TERM INT HUP; " ..
				-- set -m (job control) makes bash assign a fresh PGID to every
				-- backgrounded job — the macOS-compatible replacement for Linux setsid.
				-- set +m immediately after so the rest of the script is unaffected.
				"set -m; " ..
				-- Resolve the local snapshot path BEFORE invoking mlx_lm. Passing
				-- the HF repo id (e.g. mlx-community/Qwen3.5-2B-4bit) makes mlx_lm
				-- call huggingface_hub.snapshot_download which, even in offline
				-- mode (HF_HUB_OFFLINE=1), insists on resolving a refs/main entry
				-- and a specific revision and crashes with "Cannot find an
				-- appropriate cached snapshot folder for the specified revision"
				-- when those metadata files are missing — common in caches built
				-- by alternative downloaders. By passing the snapshot directory
				-- directly as --model, mlx_lm treats it as a local path and
				-- bypasses huggingface_hub entirely.
				"REPO_ID=\"" .. repo .. "\"; " ..
				"CACHE_NAME=\"models--$(echo \"$REPO_ID\" | /usr/bin/sed 's|/|--|g')\"; " ..
				"CACHE_ROOT=\"$HOME/.cache/huggingface/hub/$CACHE_NAME\"; " ..
				"SNAPSHOT_DIR=$(/bin/ls -dt \"$CACHE_ROOT/snapshots/\"*/ 2>/dev/null | /usr/bin/head -1); " ..
				"if [ -n \"$SNAPSHOT_DIR\" ] && [ -d \"$SNAPSHOT_DIR\" ]; then " ..
				"MODEL_ARG=\"${SNAPSHOT_DIR%/}\"; " ..
				"echo \"[MLX] Using local snapshot path: $MODEL_ARG\"; " ..
				-- Persist the resolved snapshot path so api_mlx can use the SAME
				-- value in the "model" field of every POST payload. mlx_lm.server
				-- routes each request through model_provider.load() keyed by the
				-- payload’s "model" string; if we send the repo id instead of the
				-- local path, the server tries snapshot_download on the repo and
				-- fails with the offline error. Identical strings → cache hit on
				-- the model loaded at boot, no HF call.
				"printf '%s\\n' \"$MODEL_ARG\" > " .. active_model_file_quoted .. "; " ..
				-- mlx-lm 0.31.x's _download() always calls huggingface_hub
				-- snapshot_download even when the --model argument is an
				-- absolute local path. With HF_HUB_OFFLINE=1, snapshot_download
				-- still needs refs/<revision> on disk to resolve the snapshot
				-- hash; if that file is missing (caches built by uv, partial
				-- downloads, or pre-1.x hf-xet leave it out), the call fails
				-- with "Cannot find an appropriate cached snapshot folder for
				-- the specified revision" and every inference returns 404 with
				-- that error body. Synthesize refs/main from the snapshot dir
				-- name (which IS the commit hash) so the resolver succeeds.
				"REVISION=$(/usr/bin/basename \"$MODEL_ARG\"); " ..
				"/bin/mkdir -p \"$CACHE_ROOT/refs\"; " ..
				"if [ ! -f \"$CACHE_ROOT/refs/main\" ]; then " ..
				"echo \"$REVISION\" > \"$CACHE_ROOT/refs/main\"; " ..
				"echo \"[MLX] Wrote refs/main = $REVISION (was missing — required by HF offline mode).\"; " ..
				"fi; " ..
				"else " ..
				"MODEL_ARG=\"$REPO_ID\"; " ..
				"echo \"[MLX] No local snapshot found for $REPO_ID — falling back to repo id.\"; " ..
				"printf '%s\\n' \"$REPO_ID\" > " .. active_model_file_quoted .. "; " ..
				"fi; " ..
				-- --decode-concurrency 1 --prompt-concurrency 1 disables mlx-lm's
				-- BatchGenerator which is broken in 0.31.x: filtering across worker
				-- threads triggers `RuntimeError: There is no Stream(gpu, 0) in
				-- current thread` and the generate thread dies before sending the
				-- response body, leaving the client hanging on a 200 with empty body.
				-- Forcing serial execution sidesteps the bug entirely; for our
				-- single-user prediction use case batching brought no benefit anyway.
				-- --port pins the bind port to our resolved value. mlx_lm.server
				-- otherwise binds its own 8080 default, which would silently ignore
				-- the shared-config / user-override port and make every client probe
				-- the wrong address (the centralized port var would be a lie).
				"\"$PYTHON_BIN\" -m mlx_lm server --model \"$MODEL_ARG\" --port " .. target_port .. " --decode-concurrency 1 --prompt-concurrency 1 > \"$MLX_FIFO\" 2>&1 & " ..
				"MLX_PID=$!; " ..
				"trap 'cleanup_mlx_child' EXIT; " ..
				"trap 'cleanup_mlx_child; exit 15' TERM INT HUP; " ..
				"if [ \"$MLX_STOP_PENDING\" -eq 1 ]; then cleanup_mlx_child; exit 15; fi; " ..
				"set +m; " ..
				"MLX_PGID=$(/bin/ps -o pgid= -p $MLX_PID 2>/dev/null | /usr/bin/tr -d ' ' || echo ''); " ..
				"echo \"[MLX] Server started with PID $MLX_PID PGID $MLX_PGID.\"; " ..
				"echo \"$MLX_PID\" > \"$MLX_PID_FILE\"; " ..
				-- Persist the PGID only if `set -m` actually isolated python into its
				-- own process group. If MLX_PGID equals our own bash PGID or our
				-- parent's (Hammerspoon's), saving it would arm a fratricidal
				-- `kill -9 -<PGID>` on the next switch that wipes the menubar app.
				"if [ -n \"$MLX_PGID\" ] && [ \"$MLX_PGID\" != \"$OWN_PGID\" ] && [ \"$MLX_PGID\" != \"$PARENT_PGID\" ]; then " ..
				"echo \"$MLX_PGID\" > \"$MLX_PGID_FILE\"; " ..
				"echo \"[MLX] Persisted PGID $MLX_PGID (isolated from Hammerspoon group $PARENT_PGID).\"; " ..
				"else " ..
				"echo \"[MLX] ⚠️  set -m did not isolate python (MLX_PGID=$MLX_PGID, own=$OWN_PGID, parent=$PARENT_PGID) — NOT persisting PGID. Will rely on PID-only kill on next switch.\"; " ..
				"/bin/rm -f \"$MLX_PGID_FILE\"; " ..
				"fi; " ..
				"while IFS= read -r LINE; do " ..
				"OUT=\"$(/bin/date +%H:%M:%S) [MLX-SERVER] $LINE\"; " ..
				"printf '%s\\n' \"$OUT\"; " ..
				"printf '%s\\n' \"$OUT\" >> " .. text_utils.shell_quote(unified_log_file) .. "; " ..
				"done < \"$MLX_FIFO\"; " ..
				"wait \"$MLX_PID\"; MLX_STATUS=$?; " ..
				"/bin/rm -f \"$MLX_FIFO\"; " ..
				"exit \"$MLX_STATUS\""

			local server_last_line = ""
			local server_log_buffer = {}
			local crash_recovery_triggered = false

			-- Auto-recovery: when mlx_lm.server crashes loading the model (most often
			-- because HuggingFace shipped a new architecture / quantization format
			-- the local mlx-lm wheel does not yet understand), we get a Python
			-- traceback in the server stdout but the HTTP listener stays up and
			-- every request hangs forever. Detect those signature errors, kill the
			-- server, force-upgrade the MLX stack, and restart — once per model
			-- per Hammerspoon session to avoid loops.
			local function looks_like_arch_mismatch(text)
				if type(text) ~= "string" or text == "" then return false end
				-- Only match patterns that PROVE a model-loading failure. Earlier we
				-- also matched the bare 'Exception in thread Thread-1 (_generate)'
				-- header, which turned out to be a false positive: mlx-lm prints
				-- that line whenever its background generation thread sees an
				-- unexpected request (e.g. a 404 due to an endpoint route mismatch),
				-- and our recovery would then needlessly tear down a perfectly
				-- healthy server that just had a routing problem we should fix
				-- elsewhere.
				return text:find("Received %d+ parameters not in model")  ~= nil
				    or text:find("Missing %d+ parameters")                 ~= nil
				    or text:find("Unsupported model type",      1, true)   ~= nil
				    or text:find("ModuleNotFoundError",         1, true)   ~= nil
				    or text:find("ImportError",                 1, true)   ~= nil
			end

			--- Dumps the in-memory ring buffer (last ~15 lines captured live from
			--- the MLX server stdout) into the Hammerspoon log so the Python
			--- traceback header that triggered the crash detection lands in the
			--- same log file as everything else. The full server output is
			--- separately mirrored line-by-line into the unified rotating log via the
			--- awk prefixer, so the user can grep for [MLX-SERVER] there to see
			--- the complete trace if they need more than the last 15 lines.
			local function dump_mlx_server_log(prefix)
				if #server_log_buffer == 0 then
					Logger.warn(LOG, "%s — no buffered server lines to dump (tail %s).",
						prefix, unified_log_file)
					return
				end
				-- Only the summary line fires a notification (via Logger.error);
			-- individual trace lines use Logger.warn to avoid spamming the user
			-- with 15 separate macOS notifications for one crash event
			Logger.error(LOG, "%s — last %d line(s) from MLX server stdout (full trace in %s):",
					prefix, #server_log_buffer, unified_log_file)
				for _, line in ipairs(server_log_buffer) do
					if line:match("%S") then Logger.warn(LOG, "MLX server: | %s", line) end
				end
			end

			local function trigger_auto_recovery(reason_line)
				if crash_recovery_triggered then return end
				crash_recovery_triggered = true

				Logger.error(LOG, "MLX server for ‘%s’ crashed — giving up. Reason: %s",
					tostring(target_model), tostring(reason_line))
				dump_mlx_server_log("MLX crash for ‘" .. tostring(target_model) .. "’")
				if not silent_notifications then
					pcall(notifications.notify, i18n.get("mlx.model_incompatible_title"),
						string.format(i18n.get("mlx.model_incompatible"), tostring(target_model)), "error")
				end
				-- Flip api_mlx into the failed state so the status dot turns RED at once
				-- and the warmup retry loop stops — otherwise the HTTP server stays up,
				-- warmup keeps retrying, and the dot is stuck orange despite this crash.
				-- notify=false: the user-facing notification (if any) was just fired above.
				if ApiMlx and type(ApiMlx.mark_load_failed) == "function" then
					pcall(ApiMlx.mark_load_failed, target_model, false)
				end
				-- Release the caller’s prediction lock so the user can switch to a working
				-- model without having to reload Hammerspoon
				fail_server_start()
			end

			local active_tasks_gc_root = _active_tasks
			local server_starting = true
			local pending_server_completion = nil
			local server_completion
			server_completion = function(code)
				if server_starting then
					if pending_server_completion == nil then
						pending_server_completion = table.pack(code)
					end
					return true
				end
				local owner = claim_server_completion(task)
				if not owner then return end
				if owner.authorized ~= true or owner.start_committed ~= true then
					release_native_server_task(owner)
					settle_server_owner(owner)
					return true
				end
				local ok = run_async_callback("MLX server completion", function()
					if startup_confirmed then
						startup_closed = true
						Logger.info(LOG, "MLX server process exited with code %d.", code)
						return
					end
					if code == 15 then
						Logger.info(LOG, "MLX server process was terminated before readiness.")
						fail_server_start()
						return
					end

					if code == 0 and not startup_confirmed then
						-- Process exited cleanly before signalling readiness — this is unexpected
						Logger.error(LOG, "MLX server for model ‘%s’ exited before readiness (code 0).", tostring(target_model))
						-- Release prediction lock so future predictions are not silently disabled
						fail_server_start()
						return
					end

					if code ~= 0 then
						-- Look for the most informative line in the in-memory ring buffer
						-- (last ~15 lines captured live). The full server output is in
						-- The unified rotating log behind the [MLX-SERVER] prefix if needed.
						local error_msg = ""
						for _, line in ipairs(server_log_buffer) do
							if line:lower():match("error") or line:match("Traceback") or line:match("Exception") or
							   line:match("CUDA") or line:match("RuntimeError") or line:match("ModuleNotFoundError") then
								error_msg = line
								break
							end
						end
						if error_msg == "" and #server_log_buffer > 0 then
							error_msg = server_log_buffer[#server_log_buffer]
						end

						if error_msg ~= "" then
							Logger.error(LOG, "MLX server for model ‘%s’ crashed (code %d): %s", tostring(target_model), code, error_msg)
						else
							Logger.error(LOG, "MLX server for model ‘%s’ crashed (code %d).", tostring(target_model), code)
						end
						-- Release prediction lock so the session is not silently broken
						-- after an architecture-mismatch crash or any other startup failure
						fail_server_start()
					end
					Logger.info(LOG, "MLX server process exited with code %d.", code)
				end)
				if not ok then fail_server_start() end
				-- terminate() only requested SIGTERM. This exact native callback is the
				-- sole event that releases the task handle; the cleanup owner remains
				-- authoritative until the exact port is proved listener-free.
				release_native_server_task(owner)
				settle_server_owner(owner)
			end
			task = TaskLifecycle.native("MLX server launch", "/bin/bash",
				server_completion, function(_, stdout, stderr)
				local ok, continue_streaming = run_async_callback("MLX server stream", function()
					if startup_closed then return false end
					if not demand_or_close() then return false end
					if obj._server_owner ~= task then
						fail_server_start()
						return false
					end
					local out = (stdout or "") .. (stderr or "")
					if out ~= "" then
						Logger.debug(LOG, "MLX server stream chunk (%d bytes).", #out)
					end
					for line in out:gmatch("([^\n\r]+)") do
						server_last_line = line
						table.insert(server_log_buffer, line)
						while #server_log_buffer > 15 do table.remove(server_log_buffer, 1) end
						Logger.debug(LOG, "MLX server: %s", line)
						-- Inform api_mlx of the active server PGID as soon as bash reports it.
						-- The zombie-kill logic excludes the entire process group (bash wrapper
						-- + Python mlx_lm child) so it never terminates the server we just
						-- launched. PGID is used instead of PID because SO_REUSEPORT makes
						-- lsof only see the bash wrapper, not the Python child on the socket.
						local pgid_str = line:match("%[MLX%] Server started with PID %d+ PGID (%d+)")
						if pgid_str and type(ApiMlx) == "table" and type(ApiMlx.set_active_server_pgid) == "function" then
							ApiMlx.set_active_server_pgid(tonumber(pgid_str))
						end
					end
					if out:find("Starting httpd at") or out:find("Uvicorn running on") or out:find("Application startup complete") then
						mark_server_ready()
					end
					-- Lazy-loaded model crashes happen *after* the HTTP listener is up,
					-- so this detection must run on every stream chunk — not only on
					-- process exit (the process never exits when this happens)
					if not crash_recovery_triggered and looks_like_arch_mismatch(out) then
						trigger_auto_recovery(server_last_line)
					end
					return true
				end)
				if not ok then
					close_after_async_error()
					return false
				end
				return continue_streaming
			end, { "-c", bash_cmd })

			Logger.debug(LOG, "MLX server bash_cmd: %s", bash_cmd)
			if task then
				if not has_live_demand() then
					task = nil
					fail_server_start()
					return false
				end
				local lifecycle = {
					task = task,
					identity = target_identity,
					phase = "native",
					completion_seen = false,
					settled = false,
					stop_requested = false,
					intent = nil,
					epoch = next_server_transition_epoch(),
					authorized = true,
					start_committed = false,
					startup_closed = false,
					requirement_requests = {},
					primary_is_current = still_current,
					readiness_task_owner = nil,
					readiness_timer = nil,
					readiness_timer_observed = nil,
					readiness_revoked = false,
					on_stop_accepted = function()
						if not startup_confirmed then fail_server_start() end
					end,
				}
				launched_lifecycle = lifecycle
				obj._server_owner = task
				obj._server_lifecycle_owner = lifecycle
				if deps.active_tasks then deps.active_tasks["mlx_server"] = task end
				active_tasks_gc_root["mlx_server"] = task
				if requirement_request ~= nil
					and attach_requirement_request(lifecycle, requirement_request,
						function() return server_has_live_demand(lifecycle) end) ~= true then
					server_starting = false
					lifecycle.authorized = false
					release_native_server_task(lifecycle)
					settle_server_owner(lifecycle)
					fail_server_start()
					return false
				end
				local started = TaskLifecycle.start(task, "MLX server launch")
				server_starting = false
				if started == true then
					lifecycle.start_committed = true
					if obj._server_lifecycle_owner ~= lifecycle
						or lifecycle.phase ~= "native" then
						return false
					end
					if pending_server_completion ~= nil then
						local terminal = pending_server_completion
						pending_server_completion = nil
						server_completion(table.unpack(terminal, 1, terminal.n))
					end
					if obj._server_lifecycle_owner ~= lifecycle
						or lifecycle.phase ~= "native" then
						return false
					end
					Logger.info(LOG, "MLX server task started for model ‘%s’.", tostring(target_model))
				else
					lifecycle.authorized = false
					fail_server_start()
					if pending_server_completion ~= nil then
						local terminal = pending_server_completion
						pending_server_completion = nil
						server_completion(table.unpack(terminal, 1, terminal.n))
					elseif task_proven_not_running(task,
						"MLX server start refusal") then
						lifecycle.completion_seen = true
						release_native_server_task(lifecycle)
						settle_server_owner(lifecycle)
					end
					if lifecycle.phase == "native" then
						obj.stop_server_if_needed(nil, { kind = "start_refusal" })
					end
					return false
				end
				if not demand_or_close() then return false end
				-- 120 retries × 0.5 s = 60 s total; large models can take >30 s to load weights
				probe_server_ready(120)
			else
				fail_server_start()
				return false
			end
			return true
		end
	end
end

return M
