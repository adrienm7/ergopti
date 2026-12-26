--- tests/support/hotstrings/worlds/terminator_replay_world.lua

--- ==============================================================================
--- MODULE: Terminator Replay World (macOS test support)
--- DESCRIPTION:
--- The real terminator replay over scripted collaborators: synthetic-input
--- reservations, the timer scheduler and the key sender. Each collaborator
--- records what it was asked and refuses when a case scripts it to.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOG = "keymap.terminator_replay"
local MODULE = "hotstrings.engine.expander.terminator_replay"

--- A synthetic-input double with the adapter's arities.
local function synthetic(w)
	local double = { PERIODIC_OWNER_TICK_SEC = 0.05 }
	local function refuse(step)
		if w.fail[step] == "throw" then error(step .. " exploded", 0) end
		return w.fail[step] == true
	end
	function double.prepare_reserved_successor(predecessor, build, app)
		if refuse("reserve") then return nil end
		local owner = { predecessor = predecessor, build = build, app = app, cancels = 0 }
		w.reservations[#w.reservations + 1] = owner
		return owner
	end
	function double.authorize_reserved_successor() return true end
	function double.commit_reserved_successor(owner) owner.committed = true end
	function double.activate_reserved_successor(owner)
		if refuse("activate") then return false end
		w.activated[#w.activated + 1] = owner
		return true
	end
	function double.on_reserved_complete(owner, callback)
		if refuse("reserved_observer") then error("observer refused", 0) end
		owner.settle = function(status) callback(owner, status) end
	end
	function double.on_complete(tx, callback)
		if refuse("observer") then error("observer refused", 0) end
		tx.observers[#tx.observers + 1] = callback
	end
	function double.cancel_reserved_successor(owner)
		owner.cancels = owner.cancels + 1
		if w.settle_on_cancel then owner.settle("cancelled") end
		if refuse("cancel") then return false end
		return true
	end
	return double
end

--- A timer-scheduler double; `w.fail.timer[n]` scripts the n-th acquisition.
local function scheduler(w)
	local function every(delay, callback)
		local handle = { timer = {}, delay = delay, callback = callback, cancels = 0 }
		w.timers[#w.timers + 1] = handle
		local mode = w.fail.timer and w.fail.timer[#w.timers]
		if mode == "throw" then error("no timer", 0) end
		if mode == "uncommitted" then return handle, false end
		if mode == "empty" then handle.timer = nil return handle, true end
		return handle, true
	end
	local function cancel(handle)
		handle.cancels = handle.cancels + 1
		if w.fail.timer_cancel == "throw" then error("cancel exploded", 0) end
		if w.fail.timer_cancel then return false end
		handle.timer = nil
		return true
	end
	return { every = every, cancel = cancel, awake_time = function() return w.now end }
end

local function sender(w)
	return {
		pressKey = function(key, modifiers, delay)
			w.sent[#w.sent + 1] = { key = key, modifiers = modifiers, delay = delay }
			return true
		end,
		send = function(chars, options)
			w.sent[#w.sent + 1] = { chars = chars, mode = options.mode }
			return true
		end,
	}
end

local function recording_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "done", "start", "success", "warn", "error" }) do
		logger[level] = function(log, message, ...)
			if log ~= LOG then return end
			w.lines[#w.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	return logger
end

--- Counts the recorded log lines holding `fragment`.
local function logged(w, fragment)
	local count = 0
	for _, line in ipairs(w.lines) do
		if line:find(fragment, 1, true) then count = count + 1 end
	end
	return count
end

local function add_drivers(w, replay)
	w.logged = function(fragment) return logged(w, fragment) end
	--- A replacement transaction, not yet terminal.
	function w.transaction() return { observers = {} } end
	--- Arms a held key; returns its owner, reservation, timers and transaction.
	function w.hold(spec)
		spec = spec or {}
		local tx = spec.transaction or w.transaction()
		local before = #w.timers
		local pending = replay.prepare({
			kind = spec.kind or "key", key = spec.key or "return", chars = spec.chars or "\r",
			transaction = tx, min_delay = spec.min_delay, dispatch_budget = spec.dispatch_budget,
			target_app = spec.target_app,
		})
		if not pending then return nil end
		assert(replay.authorize_prepared(pending) == true)
		assert(replay.commit_prepared(pending) == true)
		return { pending = pending, reservation = w.reservations[#w.reservations], tx = tx,
			watchdog = w.timers[before + 1], fence = w.timers[before + 2] }
	end
	--- Delivers the replacement's terminal status to its observers.
	function w.finish(held, status)
		held.tx.completed, held.tx.completion_status = true, status or "complete"
		for _, observer in ipairs(held.tx.observers) do observer(held.tx, held.tx.completion_status) end
	end
end

--- Runs `body(world)` over a fresh replay module.
--- @param options table|nil { uninitialized = boolean }
--- @param body function
function M.with(options, body)
	options = options or {}
	local w = { fail = {}, lines = {}, sent = {}, timers = {}, reservations = {}, activated = {}, now = 0 }
	local doubles = {
		["core.logger.engine.logger"] = recording_logger(w),
		["platform.input.synthetic_input"] = synthetic(w),
		["platform.input.text_sender"] = sender(w),
		["core.events.timer_scheduler"] = scheduler(w),
	}
	local names = { MODULE, "core.lifecycle.engine.init_guard" }
	for name in pairs(doubles) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		for name, module in pairs(doubles) do package.loaded[name] = module end
		local replay = require(MODULE)
		w.replay, w.state = replay, {}
		add_drivers(w, replay)
		if not options.uninitialized then assert(replay.init(w.state) == true) end
		body(w)
	end)
end

return M
