--- tests/support/platform/input_adapters_sender.lua

--- ==============================================================================
--- MODULE: Text Sender World
--- DESCRIPTION:
--- The text sender over the real clipboard adapter and a fake pasteboard, a timer
--- scheduler fired by hand and a synthetic input owner that hands a paste off only
--- when a case says so. Every native step can be made to refuse.
--- ==============================================================================

local World = require("tests.support.platform.input_adapters_world")

local M = {}

M.RESTORE_DELAY = 0.5
M.TEXT_TYPE = "public.utf8-plain-text"
M.ORIGINAL = { [M.TEXT_TYPE] = "the user's copy", ["public.html"] = "<b>the user's copy</b>" }

--- Runs the case's replacement for a native step, or the healthy one.
local function step(world, name, healthy, ...)
	local hook = world.hooks[name]
	if hook then return hook(...) end
	return healthy(...)
end

--- The pasteboard: every change of its content raises its count.
local function pasteboard(world)
	local function put(content)
		world.content, world.count = content, world.count + 1
	end
	return {
		changeCount = function() return step(world, "count", function() return world.count end) end,
		allContentTypes = function() return { {} } end,
		readAllData = function() return step(world, "read", function() return world.content end) end,
		setContents = function(text)
			put({ [M.TEXT_TYPE] = text })
			world.payloads[#world.payloads + 1] = text
			return step(world, "write", function() return true end)
		end,
		writeDataForUTI = function() return true end,
		writeAllData = function(content)
			world.restores = world.restores + 1
			return step(world, "restore", function() put(content); return true end, put, content)
		end,
		clearContents = function() world.restores = world.restores + 1; put({}) end,
	}
end

--- The timer scheduler: a handle keeps its native timer until it is cancelled.
local function scheduler(world)
	local timers = {}
	function timers.after(delay, callback)
		return step(world, "after", function()
			local handle = { timer = {}, delay = delay, callback = callback }
			world.timers[#world.timers + 1] = handle
			return handle, true
		end, delay, callback)
	end
	function timers.cancel(handle)
		if type(handle) ~= "table" or handle.timer == nil then return true end
		return step(world, "cancel_timer", function() handle.timer = nil; return true end, handle)
	end
	function timers.awake_time() return world.now end
	return timers
end

--- The synthetic input owner: it keeps one paste until the case settles it.
local function synthetic_input(world)
	local input = {}
	function input.begin(owner, effect, publication)
		return step(world, "begin", function()
			local tx = { owner = owner, effect = effect, publication = publication }
			world.pastes[#world.pastes + 1] = tx
			return tx
		end)
	end
	function input.on_dispatched(tx, callback) tx.dispatched = callback end
	function input.on_complete(tx, callback)
		return step(world, "on_complete", function() tx.complete = callback end)
	end
	function input.emit_guarded_key_stroke(modifiers, key, tx)
		tx.keys = table.concat(modifiers, "+") .. "+" .. key
		return step(world, "emit", function() return true end, tx)
	end
	function input.seal() return step(world, "seal", function() return true end) end
	function input.cancel(tx)
		tx.cancelled = true
		return step(world, "cancel", function() tx.complete(tx, "cancelled"); return true end, tx)
	end
	function input.emit_key_strokes(text)
		world.typed[#world.typed + 1] = text
		return step(world, "type", function() return true end)
	end
	function input.emit_key_stroke(modifiers, key, delay)
		world.keys[#world.keys + 1] = { modifiers = modifiers, key = key, delay = delay }
		return step(world, "key", function() return true end, #world.keys)
	end
	function input.defer_after_callback(label, callback)
		assert(type(label) == "string" and label ~= "", "a deferred callback is labelled")
		return step(world, "defer", function()
			world.deferred[#world.deferred + 1] = callback
			return true
		end, callback)
	end
	return input
end

--- The insertion rules of three applications.
local function insertion_policy()
	local rules = {
		["com.example.terminal"] = { id = "terminal" }, ["Custom Terminal"] = { id = "terminal" },
		["com.example.slow"] = { id = "slow", paced = true, key_delay_ms = 3, pre_paste_ms = 40 },
		["com.example.plain"] = { id = "plain" },
	}
	return { shipped = function(platform)
		assert(platform == "macos", "the policy is the one of this driver")
		return { rule = function(name) return rules[name or ""] or { id = "default" } end }
	end }
end

--- Adds the operations a case drives the world with.
local function add_operations(world)
	--- The live timers, in the order they were armed.
	function world.live_timers()
		local live = {}
		for _, handle in ipairs(world.timers) do
			if handle.timer ~= nil then live[#live + 1] = handle end
		end
		return live
	end
	--- Advances the awake clock, then fires every timer that was live.
	function world.fire_timers(elapsed)
		world.now = world.now + elapsed
		for _, handle in ipairs(world.live_timers()) do
			handle.timer = nil
			handle.callback()
		end
	end
	--- Runs an action at the nth read of the clipboard's change count from now.
	--- @param nth integer
	--- @param action function Its answer replaces the count when it gives one.
	function world.at_count_read(nth, action)
		local reads = 0
		world.hooks.count = function()
			reads = reads + 1
			if reads == nth then
				local answered = table.pack(action())
				if answered.n > 0 then return answered[1] end
			end
			return world.count
		end
	end
	--- Runs the work deferred until after the event callback.
	function world.run_deferred()
		local queued = world.deferred
		world.deferred = {}
		for _, callback in ipairs(queued) do callback() end
	end
	--- Settles the latest paste as the native owner does.
	--- @param status string Transaction status.
	--- @param batch table|nil Batch reported to the dispatch observer, none when nil.
	--- @param batch_status string|nil
	function world.settle_paste(status, batch, batch_status)
		local tx = world.pastes[#world.pastes]
		if batch then tx.dispatched(tx, batch, batch_status) end
		tx.complete(tx, status)
	end
	--- A copy made by the user or by another application.
	function world.copy(text)
		world.content, world.count = { [M.TEXT_TYPE] = text }, world.count + 1
	end
	function world.text() return world.content[M.TEXT_TYPE] end
	--- Whether other families are told the clipboard is borrowed.
	function world.borrowed() return world.borrowers.foreign_holder("unit") == "text_sender" end
end

--- Runs a case against a fresh sender.
--- @param callback function Receives the sender and its world.
function M.with_sender(callback)
	local world = {
		hooks = {}, now = 100, count = 7, content = M.ORIGINAL, restores = 0, payloads = {}, timers = {},
		pastes = {}, typed = {}, keys = {}, deferred = {}, reported = {},
	}
	add_operations(world)
	world.hs = { pasteboard = pasteboard(world) }
	World.with_adapter("platform.input.text_sender", {
		hs = world.hs,
		reload = { "clipboard.adapters.clipboard", "clipboard.borrowers" },
		modules = {
			["core.events.timer_scheduler"] = scheduler(world),
			["platform.input.synthetic_input"] = synthetic_input(world),
			["hotstrings.engine.matcher.insertion_policy"] = insertion_policy(),
			["keyboard.engine.capsword_output"] = {
				report = function(text) world.reported[#world.reported + 1] = text end,
			},
			["core.timing.engine.timings"] = { sec = function(section, key)
				assert(section == "debounce" and key == "clipboard_restore_ms", "the shared restore delay")
				return M.RESTORE_DELAY
			end },
		},
	}, function(sender, logger)
		world.logger, world.borrowers = logger, require("clipboard.borrowers")
		callback(sender, world)
	end)
end

return M
