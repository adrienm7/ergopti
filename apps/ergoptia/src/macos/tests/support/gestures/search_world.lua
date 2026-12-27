--- tests/support/gestures/search_world.lua

--- ==============================================================================
--- MODULE: Web Search World
--- DESCRIPTION:
--- One search_web scenario over a native-shaped clipboard, timers and clock, and
--- a synthetic-input broker whose edges the test delivers by hand: a refusal, a
--- pause or a copy of the user can be placed at any step of the search.
--- ==============================================================================

local helpers = require("tests.helpers")
local Typing = require("tests.support.gestures.typing_fixture")
local M = {}

local TEXT, RICH = "public.utf8-plain-text", "public.html"
local TEMPLATE = "https://example.test/?q=%s"
local NS_PER_SEC = 1000000000

M.BINDING, M.SHORTCUT = "tap_3", "keyboard__primary_1"
M.GESTURES, M.SHORTCUTS = "gestures", "shortcut_bindings"
-- Wait after the copy, from the timing double of the Actions fixture, in seconds
M.SETTLE = 0.2

--- Answers one refusal the way a native call can give it.
--- @param mode string `false`, `nil` or `throw`.
--- @param text string Text of the raised error.
function M.refuse(mode, text)
	if mode == "throw" then error(text) end
	if mode == "false" then return false end
	return nil
end

--- Runs the hook a scenario placed on one native step, once unless it says so.
local function hook(w, name)
	local callback = w.on[name]
	if callback then w.on[name] = nil; return callback() end
end

--- Installs a clipboard whose generation moves on each write, as macOS does.
--- @param w table The scenario world.
local function add_clipboard(w)
	w.original = { [TEXT] = "ORIGINAL", [RICH] = "<b>ORIGINAL</b>" }
	w.board, w.generation = w.original, 7
	w.clears, w.writes, w.reads = 0, 0, 0
	local function put(data)
		w.board, w.generation = data, w.generation + 1
	end
	--- The user copies something else.
	function w.copy(text) put({ [TEXT] = text }) end
	function w.text() return w.board[TEXT] end
	--- What a write of the snapshot does until it is accepted again.
	--- @param mode string|nil `false`, `nil`, `throw`, `cleared` when the refused
	--- write has emptied the clipboard all the same, or nil to accept.
	function w.refuse_writes(mode) w.write_mode = mode end
	local native = w.hs.pasteboard
	native.allContentTypes = function()
		local types = {}
		for uti in pairs(w.board) do types[#types + 1] = uti end
		return #types == 0 and {} or { types }
	end
	native.readAllData = function()
		local copy = {}
		for uti, data in pairs(w.board) do copy[uti] = data end
		w.snapshot = setmetatable({ copy }, { __mode = "v" })
		hook(w, "snapshot")
		return copy
	end
	native.changeCount = function()
		local step = w.count_steps and w.count_steps[1]
		if step then
			table.remove(w.count_steps, 1)
			if step() == "unavailable" then return nil end
		end
		return w.generation
	end
	--- Places a step on the nth reading of the clipboard generation from now.
	--- @param nth number 1 for the next reading.
	--- @param step function Runs before it; answers "unavailable" to refuse it.
	function w.at_count(nth, step)
		w.count_steps = w.count_steps or {}
		for index = #w.count_steps + 1, nth - 1 do w.count_steps[index] = function() end end
		w.count_steps[nth] = step
	end
	native.clearContents = function()
		w.clears = w.clears + 1
		hook(w, "clear")
		put({})
	end
	native.getContents = function()
		w.reads = w.reads + 1
		local text = w.board[TEXT]
		if w.on.read then text = hook(w, "read") or text end
		return text
	end
	native.writeAllData = function(data)
		w.writes = w.writes + 1
		hook(w, "write")
		if w.write_mode == "cleared" then put({}); return false end
		if w.write_mode then return M.refuse(w.write_mode, "WRITE_RAISED") end
		local copy = {}
		for uti, value in pairs(data) do copy[uti] = value end
		put(copy)
		return true
	end
end

--- Installs one-shot timers that keep every handle, and a clock in nanoseconds.
--- @param w table The scenario world.
local function add_timers(w)
	w.now, w.timers, w.timer_plans = 0, {}, {}
	w.hs.timer.absoluteTime = function()
		hook(w, "clock")
		return w.now
	end
	w.hs.timer.doAfter = function(delay, callback)
		local timer = { delay = delay, armed = true, stops = 0, callback = callback, born = w.now }
		timer.handle = {
			stop = function()
				timer.stops = timer.stops + 1
				if w.stop_mode and not timer.stoppable then return M.refuse(w.stop_mode, "STOP_RAISED") end
				timer.armed = false
				if timer.on_stop then timer.on_stop() end
				return true
			end,
		}
		w.timers[#w.timers + 1] = timer
		-- A plan is one timer the scenario answers for itself.
		local plan = table.remove(w.timer_plans, 1)
		if plan then return plan(timer) end
		return timer.handle
	end
	--- Plans one timer macOS refuses to create.
	function w.refuse_timer(mode)
		w.timer_plans[#w.timer_plans + 1] = function(timer)
			timer.armed = false
			return M.refuse(mode or "nil", "TIMER_RAISED")
		end
	end
	--- Plans one ordinary timer.
	function w.allow_timer()
		w.timer_plans[#w.timer_plans + 1] = function(timer) return timer.handle end
	end
	--- Plans one timer whose creation runs a step of the scenario.
	function w.during_timer(step)
		w.timer_plans[#w.timer_plans + 1] = function(timer) step(timer); return timer.handle end
	end
	function w.armed()
		local out = {}
		for _, timer in ipairs(w.timers) do if timer.armed then out[#out + 1] = timer end end
		return out
	end
	--- Delivers one timer, the only armed one by default, at its due time.
	function w.fire(timer)
		if not timer then
			local armed = w.armed()
			helpers.assert_eq(#armed, 1, "exactly one timer must be armed")
			timer = armed[1]
		end
		w.now = math.max(w.now, timer.born + math.ceil(timer.delay * NS_PER_SEC))
		timer.armed = false
		timer.callback()
	end
end

--- Installs a broker whose dispatch and completion the scenario delivers.
--- @param w table The scenario world.
local function add_broker(w)
	local input = w.input
	-- A copy still queued is given up at once, unless the scenario leaves it pending.
	w.deferrals, w.cancel_settles = {}, true
	input.begin = function(owner, effect, publication)
		hook(w, "begin")
		w.tx = {
			owner = owner, effect = effect, publication = publication,
			completions = {}, dispatches = {}, cancels = 0,
		}
		return w.tx
	end
	input.on_complete = function(tx, callback) tx.completions[#tx.completions + 1] = callback end
	input.on_dispatched = function(tx, callback) tx.dispatches[#tx.dispatches + 1] = callback end
	input.emit_key_stroke = function(mods, key, delay, tx)
		w.calls.keys[#w.calls.keys + 1] = { mods = mods, key = key, delay = delay, tx = tx }
		hook(w, "emit")
		if w.emit_mode then return M.refuse(w.emit_mode, "EMIT_RAISED") end
		return true
	end
	input.seal = function(tx)
		tx.sealed = true
		hook(w, "seal")
		return not w.seal_refused
	end
	input.cancel = function(tx)
		tx.cancels = tx.cancels + 1
		if w.cancel_settles then w.complete("cancelled", tx) end
		return true
	end
	input.defer_after_callback = function(label, callback)
		if w.defer_mode ~= "accept" then return M.refuse(w.defer_mode or "false", "DEFER_RAISED") end
		w.deferrals[#w.deferrals + 1] = { label = label, run = callback }
		return true
	end
	--- The copy leaves the queue: the focused application writes the clipboard.
	function w.dispatched(status, tx)
		if (status or "dispatched") == "dispatched" then w.copy(w.selection) end
		for _, callback in ipairs((tx or w.tx).dispatches) do callback(tx or w.tx, {}, status or "dispatched") end
	end
	function w.complete(status, tx)
		for _, callback in ipairs((tx or w.tx).completions) do callback(tx or w.tx, status or "complete") end
	end
end

--- Adds the gestures a scenario makes and the questions it asks at the end.
--- @param w table The scenario world.
local function add_steps(w)
	--- Asks for a search and answers what the handler returned.
	function w.search(binding)
		local _, answer = w.run("search_web", binding or M.BINDING)
		return answer
	end
	--- Lets the copy in the queue reach the clipboard.
	function w.deliver()
		w.dispatched()
		w.complete()
	end
	--- Starts one search whose copy has reached the clipboard.
	function w.copied(binding)
		helpers.assert_eq(w.search(binding), true)
		w.deliver()
	end
	function w.pause(parent) return w.actions.force_cleanup(parent or M.GESTURES) end
	function w.resume(parent) return w.actions.resume_after_cleanup(parent or M.GESTURES) end
	--- The feature stops admitting actions, and nothing is cleaned up yet.
	function w.close_admission(closed)
		w.admission_closed = closed ~= false
	end
	--- Requires that the actions wrote no line; the clipboard adapter has its own.
	function w.expect_silent()
		for _, line in ipairs(w.log) do
			helpers.assert_true(line.module ~= "gestures.actions", line.level .. ": " .. line.text)
		end
	end
	--- Runs a step once, when a line holding this text is written.
	function w.when_logged(needle, step)
		w.on_log = function(_, text)
			if not text:find(needle, 1, true) then return end
			w.on_log = nil
			step()
		end
	end
	--- Requires the user's clipboard back and nothing left behind.
	function w.expect_restored()
		helpers.assert_eq(w.board, w.original, "the user's clipboard is back, every type of it")
		helpers.assert_eq(#w.armed(), 0, "no timer is left")
	end
	--- Requires that a further search works from start to end.
	function w.expect_healthy()
		local opened, keys = #w.urls, #w.calls.keys
		w.copied()
		helpers.assert_eq(w.search(), nil, "a second gesture during a search is ignored")
		helpers.assert_eq(#w.calls.keys, keys + 1)
		w.fire()
		helpers.assert_eq(#w.urls, opened + 1)
		w.expect_restored()
	end
end

--- Registers one search scenario that owns its world.
--- @param name string Test case name.
--- @param scenario function Receives the world.
function M.it(name, scenario)
	Typing.it(name, function(w)
		w.on, w.selection = {}, "selected words"
		add_clipboard(w)
		add_timers(w)
		add_broker(w)
		add_steps(w)
		local is_paused = w.aux.is_paused
		w.aux.is_paused = function(parent)
			if w.admission_closed then return true end
			return is_paused(parent)
		end
		w.actions.init({ action_params = {} })
		for _, binding in ipairs({ M.BINDING, M.SHORTCUT }) do
			helpers.assert_true(w.actions.set_action_parameter(binding, "search_web", TEMPLATE))
		end
		w.log = {}
		scenario(w)
	end)
end

return M
