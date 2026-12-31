--- tests/support/metrics/engine/guard_world.lua

--- ==============================================================================
--- MODULE: Focus Guard World
--- DESCRIPTION:
--- The real focus guard over a desktop the test drives: the focused field, the
--- accessibility watcher, the detector, the privacy policy, the context helper
--- and the clock. Every effect the guard has on its collaborators is logged.
---
--- FEATURES & RATIONALE:
--- 1. Four desktops: an asynchronous context helper, a synchronous one, a
---    watcher without context, and a detector without a watcher.
--- 2. Each port can be refused, made to throw, to answer nonsense or to call
---    back into the guard, so every refusal and re-entry is reachable.
--- ==============================================================================

local M = {}

M.PASSWORD = 40
M.TEXT = 61

local function field(path, role, bus)
	return { bus = bus or ":1.7", path = path or "/a", role = role or M.TEXT }
end
M.field = field

--- A context as the desktop helper answers it.
function M.context(app, title, native)
	return { app_id = app or "editor", title = title or "Notes", native_identity = native or "window:1" }
end

--- The field the desktop shows now, as a fresh table.
local function shown_field(state)
	local shown = state.field
	return shown and { bus = shown.bus, path = shown.path, role = shown.role } or nil
end

--- Calls a test's hook, if it set one.
local function hook(state, name, ...)
	if state[name] then return state[name](...) end
end

--- The accessibility watcher.
local function new_watch(state)
	local watch = {
		on_change = function(listener) state.listener = listener end,
		invalidate = function()
			state.watch_invalidations = (state.watch_invalidations or 0) + 1
			state.echo_answer = state.listener(nil)
		end,
		pump = function()
			state.pumps = state.pumps + 1
			hook(state, "on_pump")
		end,
		barrier = function(budget)
			state.barriers[#state.barriers + 1] = budget or "input"
			hook(state, "on_barrier")
			local shown = shown_field(state)
			if shown and state.on_shown then shown = state.on_shown(shown) end
			if state.notify ~= false then state.listener(shown) end
			state.receipt = shown
			return shown
		end,
		snapshot = function()
			if state.cached_receipt then return state.receipt end
			return shown_field(state)
		end,
		authority = function() return state.authority end,
	}
	return watch
end

--- The secure-field detector, without the ports named.
local function new_detector(state, without)
	local detector = {
		invalidateFocus = function()
			state.invalidations = state.invalidations + 1
			state.epoch = state.epoch + 1
			state.verdict = nil
			hook(state, "on_invalidate")
			return state.epoch
		end,
		currentEpoch = function()
			if state.on_epoch then return state.on_epoch() end
			return state.epoch
		end,
		publishFocus = function(role, epoch, protected)
			state.focus_published = { role = role, epoch = epoch, protected = protected }
			local answer = state.accept_focus
			if type(answer) == "function" then return answer(role, epoch, protected) end
			if answer ~= nil then return answer end
			if epoch ~= state.epoch then return false end
			state.verdict = (role == M.PASSWORD or protected) and "secure" or "insecure"
			return true
		end,
		isSecureField = function()
			if state.secure_answer then return state.secure_answer() end
			return state.verdict ~= "insecure"
		end,
		getVerdict = function() return state.verdict or "unknown" end,
		refresh = function(epoch)
			state.refreshed = (state.refreshed or 0) + 1
			if state.on_refresh then return state.on_refresh(epoch) end
			state.verdict = state.field.role == M.PASSWORD and "secure" or "insecure"
			return true
		end,
	}
	for _, name in ipairs(without or {}) do detector[name] = nil end
	return detector
end

--- The privacy policy and the sink of the metrics verdicts.
local function new_keystats(state)
	local keystats = {
		set_secure_field = function(secure, read)
			state.verdicts[#state.verdicts + 1] = tostring(secure) .. (read == nil and "" or ("/" .. tostring(read)))
			state.metrics_closed = secure
		end,
		is_context_protected = function(app, title)
			if state.judge then return state.judge(app, title) end
			return state.protected
		end,
	}
	return keystats
end

--- The context helper of the mode, and its publisher.
local function add_context_ports(opts, state, mode)
	if mode == "async" or mode == "sync" then
		opts.publish_context = function(context)
			state.published[#state.published + 1] = { app_id = context.app_id, title = context.title,
				native_identity = context.native_identity }
			if state.publish then return state.publish(context) end
			return true, state.protected
		end
	end
	if mode == "async" then
		opts.retry_ms = 1000
		opts.capture_context_async = function(snapshot, request_options, callback)
			local request = { field = snapshot, owner = request_options.owner, authorized = request_options.authorized,
				callback = callback, settled = false, cancels = 0 }
			request.operation = {
				is_settled = function() return request.settled end,
				cancel = function()
					request.cancels = request.cancels + 1
					hook(state, "on_operation_cancel", request)
				end,
			}
			state.requests[#state.requests + 1] = request
			if state.dispatch then return state.dispatch(request) end
			return request.operation
		end
	elseif mode == "sync" then
		opts.capture_context = function(snapshot)
			state.captures = (state.captures or 0) + 1
			if state.capture then return state.capture(snapshot) end
			return M.context()
		end
	end
	return opts
end

--- Builds a guard.
--- @param options table|nil { mode = "async"|"sync"|"watch"|"probe", opts = overrides,
---   without = { detector port names }, no_detector = boolean }
--- @return table guard, table state
function M.new(options)
	options = options or {}
	local mode = options.mode or "async"
	local state = {
		now = 1000, field = field(), epoch = 0, secure = true, protected = false,
		verdicts = {}, cancels = 0, resets = 0, invalidations = 0, published = {}, requests = {},
		pumps = 0, barriers = {}, states = {}, authority = "unavailable",
	}
	local guard
	local watch = new_watch(state)
	local detector = new_detector(state, options.without)
	local keystats = new_keystats(state)

	local opts = {
		keystats = keystats, detector = detector, now_ms = function() return state.now end,
		prediction = { cancel = function() state.cancels = state.cancels + 1; hook(state, "on_cancel") end },
		reset_text = function() state.resets = state.resets + 1; hook(state, "on_reset") end,
		settle_ms = 250,
		on_state = function(name, reason) state.states[#state.states + 1] = name .. ":" .. reason end,
	}
	if options.no_detector then opts.detector = nil end
	if mode ~= "probe" then opts.watch = watch end
	add_context_ports(opts, state, mode)
	for key, value in pairs(options.opts or {}) do
		if value == false then opts[key] = nil else opts[key] = value end
	end
	guard = require("metrics.engine.focus_guard").new(opts)
	state.opts, state.watch, state.detector, state.keystats = opts, watch, detector, keystats

	--- Answers request `index` with a context (false for a failure) and retires it.
	function state.answer(index, context)
		local request = state.requests[index or #state.requests]
		if context == nil then context = M.context() end
		request.callback(context or nil)
		request.settled = true
	end

	--- Starts and completes a join of the focused field.
	function state.join(context)
		guard.refresh(true)
		state.answer(nil, context)
		return guard.refresh(true)
	end

	--- The verdicts the metrics received since the last call.
	function state.take()
		local out = table.concat(state.verdicts, " ")
		state.verdicts = {}
		return out
	end

	return guard, state
end

return M
