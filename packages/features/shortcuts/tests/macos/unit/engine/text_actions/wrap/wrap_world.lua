--- tests/unit/shortcuts/engine/text_actions/wrap/wrap_world.lua

--- ==============================================================================
--- MODULE: Text Action World
--- DESCRIPTION:
--- Loads the real text actions against hand-driven native ports: a pasteboard,
--- a one-shot scheduler and a synthetic-input adapter whose every call can be
--- refused, raised or delayed by one test, with every log line recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Destination = require("tests.support.core.text_destination_receipt")

local M = {}

local MODULES = {
	"shortcuts.engine.actions.text", "shortcuts.engine.actions.text_continuation",
	"shortcuts.engine.actions.text_dispatch", "shortcuts.engine.actions.text_transform_grace",
	"clipboard.adapters.clipboard", "clipboard.borrowers", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "core.logger.engine.logger", "core.fs.engine.paths",
	"hotstrings.engine.expander.utils",
}

-- The shared delays, read from the registry the module itself reads
M.DELAYS = setmetatable({}, { __index = function(_, key)
	return require("core.timing.engine.timings").sec("debounce", key)
end })

local PLAIN_UTI = "public.utf8-plain-text"
M.PLAIN_UTI = PLAIN_UTI

local function copy(value)
	local result = {}
	for key, item in pairs(value) do result[key] = item end
	return result
end





-- ==================================
-- ==================================
-- ======= 1/ Failure control =======
-- ==================================
-- ==================================

--- Consumes the next scripted outcome of one port: a function runs in place of
--- the port, "false"/"nil"/"throw" refuse it, anything else lets it succeed.
local function script(world, port, ...)
	local queue = world.plan[port]
	local step = queue and table.remove(queue, 1)
	if type(step) == "function" then return true, step(...) end
	if step == "throw" then error("scripted " .. port .. " failure") end
	if step == "false" then return true, false end
	if step == "nil" then return true, nil end
	return false
end





-- =============================
-- =============================
-- ======= 2/ Pasteboard =======
-- =============================
-- =============================

local function pasteboard_port(world)
	local board = {}
	local function publish(data)
		world.count = world.count + 1
		world.clipboard = data
	end
	board.changeCount = function()
		local handled, value = script(world, "count")
		if handled then return value end
		return world.count
	end
	board.allContentTypes = function()
		local types = {}
		for uti in pairs(world.clipboard) do types[#types + 1] = uti end
		if #types == 0 then return {} end
		return { types }
	end
	board.readAllData = function()
		local handled, value = script(world, "read")
		if handled then return value end
		return copy(world.clipboard)
	end
	board.getContents = function()
		local handled, value = script(world, "get")
		if handled then return value end
		return world.clipboard[PLAIN_UTI]
	end
	board.setContents = function(text)
		world.calls.set = world.calls.set + 1
		publish({ [PLAIN_UTI] = text })
		local handled, value = script(world, "set")
		if handled then return value end
		return true
	end
	board.writeAllData = function(data)
		world.calls.restore = world.calls.restore + 1
		local handled, value = script(world, "restore")
		if handled then return value end
		publish(copy(data))
		return true
	end
	board.clearContents = function()
		world.calls.clear = world.calls.clear + 1
		local handled, value = script(world, "clear")
		if handled then return value end
		publish({})
	end
	board.writeDataForUTI = function(uti)
		world.markers[#world.markers + 1] = uti
		return true
	end
	return board
end





-- ============================
-- ============================
-- ======= 3/ Scheduler =======
-- ============================
-- ============================

local function scheduler_port(world)
	local scheduler = {}
	local function settle(handle)
		handle.timer = nil
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	function scheduler.awake_time() return world.now end
	function scheduler.after(delay, callback)
		local timer = { delay = delay, callback = callback,
			handle = { timer = {}, observers = {} } }
		local handled, value = script(world, "after", timer)
		if handled then return value, false end
		timer.due = world.now + delay
		world.timers[#world.timers + 1] = timer
		return timer.handle, true
	end
	function scheduler.onSettled(handle, observer)
		local handled, value = script(world, "observe")
		if handled then return value end
		if handle.timer == nil then observer()
		else handle.observers[#handle.observers + 1] = observer end
		return true
	end
	function scheduler.cancel(handle)
		world.calls.cancel = world.calls.cancel + 1
		local handled, value = script(world, "cancel", handle)
		if handled then return value end
		settle(handle)
		return true
	end

	--- Settles a native handle a refused stop had retained, without firing it.
	world.settle = settle

	--- Timers still armed, oldest first.
	function world.armed()
		local list = {}
		for _, timer in ipairs(world.timers) do
			if timer.handle.timer ~= nil then list[#list + 1] = timer end
		end
		return list
	end

	--- Fires the armed timer due first, advancing the clock to its deadline.
	--- @return number delay The delay it was armed with.
	function world.fire()
		local timer
		for _, candidate in ipairs(world.armed()) do
			if not timer or candidate.due < timer.due then timer = candidate end
		end
		assert(timer, "no armed timer")
		world.now = math.max(world.now, timer.due + 0.001)
		settle(timer.handle)
		timer.callback()
		return timer.delay
	end
	return scheduler
end





-- ==================================
-- ==================================
-- ======= 4/ Synthetic input =======
-- ==================================
-- ==================================

--- The ports of the retained, batched transaction the surround action uses.
local function add_batch_ports(input, world, finish)
	function input.retain(tx)
		local handled, value = script(world, "retain")
		if handled then return value end
		tx.retain_token = { active = true }
		return tx.retain_token
	end
	function input.release(tx, token)
		local handled, value = script(world, "release")
		if handled then return value end
		token.active = false
		finish(tx, "complete")
		return true
	end
	function input.begin_batch(tx, token)
		local handled, value = script(world, "begin_batch", tx)
		if handled then return value end
		assert(not tx.sealed or token == tx.retain_token, "sealed transaction without its retain")
		local batch = { tx = tx, events = {} }
		return batch
	end
	function input.discard_batch(batch)
		local handled, value = script(world, "discard")
		if handled then return value end
		if batch then batch.discarded = true end
		return true
	end
	function input.keyStroke(batch, mods, key)
		local handled, value = script(world, "key", batch)
		if handled then return value end
		batch.events[#batch.events + 1] = table.concat(mods, "+") .. "+" .. key
		return true
	end
	function input.keyStrokes(batch, text)
		local handled, value = script(world, "chars", batch)
		if handled then return value end
		batch.events[#batch.events + 1] = text
		return true
	end
	function input.dispatch(batch)
		world.batches[#world.batches + 1] = batch
		local handled, value = script(world, "dispatch", batch)
		if handled then return value end
		return true
	end
end

--- The ports that send keys straight to the application.
local function add_emission_ports(input, world)
	function input.emit_guarded_key_stroke(mods, key, tx)
		local handled, value = script(world, "paste", tx)
		if handled then return value end
		tx.stroke = table.concat(mods, "+") .. "+" .. key
		world.pasted[#world.pasted + 1] = { stroke = tx.stroke,
			text = world.clipboard[PLAIN_UTI], data = copy(world.clipboard) }
		return true
	end
	function input.emit_key_stroke(mods, key, delay)
		local handled, value = script(world, "stroke", mods, key)
		if handled then return value end
		world.typed[#world.typed + 1] = table.concat(mods, "+") .. "+" .. key
		world.stroke_delays[#world.stroke_delays + 1] = delay
		return true
	end
	function input.emit_key_strokes(text)
		local handled, value = script(world, "strokes")
		if handled then return value end
		world.typed[#world.typed + 1] = text
		return true
	end
end

--- The ports that open, observe and end one transaction.
local function add_transaction_ports(input, world, finish)
	function input.begin(name, _, publication)
		local handled, value = script(world, "begin")
		if handled then return value end
		local tx = { name = name, publication = publication, dispatched = {} }
		world.transactions[#world.transactions + 1] = tx
		return tx
	end
	function input.on_dispatched(tx, callback)
		local handled, value = script(world, "on_dispatched", tx, callback)
		if handled then return value end
		tx.dispatched[#tx.dispatched + 1] = callback
	end
	function input.on_complete(tx, callback)
		local handled, value = script(world, "on_complete", tx, callback)
		if handled then return value end
		tx.on_complete = callback
	end
	function input.seal(tx)
		local handled, value = script(world, "seal", tx)
		if handled then return value end
		tx.sealed = true
		return true
	end
	function input.cancel(tx)
		world.calls.input_cancel = world.calls.input_cancel + 1
		local handled, value = script(world, "input_cancel", tx)
		if handled then return value end
		if tx.done then return false end
		if tx.retain_token then tx.retain_token.active = false end
		finish(tx, "cancelled")
		return true
	end
end

local function synthetic_port(world)
	local input = {}
	local function finish(tx, status)
		if tx.done then return end
		tx.done = true
		if tx.on_complete then tx.on_complete(tx, status) end
	end
	add_transaction_ports(input, world, finish)
	add_emission_ports(input, world)
	function input.defer_after_callback(label, callback)
		local handled, value = script(world, "defer", callback)
		if handled then return value end
		world.deferred[#world.deferred + 1] = { label = label, callback = callback }
		return true
	end
	add_batch_ports(input, world, finish)

	--- Delivers the native terminal of one dispatched batch.
	function world.terminal(batch, status)
		if status == "dispatched" and not batch.delivered then
			batch.delivered = true
			for _, event in ipairs(batch.events) do world.typed[#world.typed + 1] = event end
		end
		for _, observer in ipairs(batch.tx.dispatched) do observer(batch.tx, batch, status) end
	end
	--- Reports the completion of one transaction, by default the latest.
	function world.complete(status, tx)
		tx = tx or world.transactions[#world.transactions]
		finish(tx, status or "complete")
	end
	--- Runs the deferred lifecycle callbacks queued so far.
	function world.run_deferred()
		local queue = world.deferred
		world.deferred = {}
		for _, item in ipairs(queue) do item.callback() end
		return #queue
	end
	--- Drives one selection transform to its end: the application answers Cmd+C
	--- with `selection` and every transaction completes.
	function world.drive(selection)
		local answered = false
		for _ = 1, 16 do
			local tx = world.transactions[#world.transactions]
			if tx and not tx.done then
				if not answered and selection and world.typed[#world.typed] == "cmd+c" then
					world.count = world.count + 1
					world.clipboard = { [PLAIN_UTI] = selection }
				end
				answered = answered or world.typed[#world.typed] == "cmd+c"
				world.complete("complete")
			end
			if #world.armed() == 0 then return end
			world.fire()
		end
		error("the selection transform did not end")
	end
	return input
end





-- ========================
-- ========================
-- ======= 5/ World =======
-- ========================
-- ========================

--- Whether one recorded log line of a level holds a fragment.
function M.logged(world, level, fragment)
	for _, line in ipairs(world.logs) do
		if line.level == level and line.text:find(fragment, 1, true) then return true end
	end
	return false
end

--- Runs a scenario against a fresh text-actions module.
--- @param options table|nil shared_path, clipboard, no_defer.
--- @param callback function Receives the world.
function M.run(options, callback)
	options = options or {}
	helpers.with_stub_scope(MODULES, function()
		local world = {
			plan = {}, logs = {}, timers = {}, transactions = {}, batches = {}, typed = {},
			pasted = {}, deferred = {}, markers = {}, stroke_delays = {}, now = 100, count = 0,
			calls = { set = 0, restore = 0, clear = 0, cancel = 0, input_cancel = 0 },
		}
		world.initial = options.clipboard or {
			[PLAIN_UTI] = "ORIGINAL", ["public.html"] = "<b>ORIGINAL</b>",
		}
		world.clipboard = copy(world.initial)
		local logger = {}
		for _, level in ipairs({ "debug", "info", "warn", "error", "done", "trace", "start", "success" }) do
			logger[level] = function(_, message, ...)
				local ok, text = pcall(string.format, message, ...)
				world.logs[#world.logs + 1] = { level = level, text = ok and text or message }
				if world.on_log then world.on_log(level, ok and text or message) end
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function() return options.shared_path end }
		local input = synthetic_port(world)
		if options.no_defer then input.defer_after_callback = nil end
		package.loaded["platform.input.synthetic_input"] = input
		package.loaded["core.events.timer_scheduler"] = scheduler_port(world)
		world.destination = Destination.install()
		world.text = helpers.load_with_stubs("shortcuts.engine.actions.text",
			{ pasteboard = pasteboard_port(world) })
		-- The stub loader installs its own path resolver: load again against ours
		package.loaded["core.fs.engine.paths"] = { shared = function() return options.shared_path end }
		package.loaded["shortcuts.engine.actions.text"] = nil
		world.logs = {}
		world.text = require("shortcuts.engine.actions.text")
		world.borrowers = package.loaded["clipboard.borrowers"]
		callback(world)
	end)
end

return M
