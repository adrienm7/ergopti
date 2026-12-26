--- tests/support/gestures/click_desk.lua

--- ==============================================================================
--- MODULE: Held Click Desk
--- DESCRIPTION:
--- Runs the real gestures.engine.actions_click over a desk whose mouse buttons
--- can be read back: a posted or returned event moves the button as Quartz would,
--- and every native eventtap says whether it still runs. A test therefore states
--- what the user is left with (a button down, a tap alive, a line in the log)
--- instead of which function was called.
---
--- FEATURES & RATIONALE:
--- 1. One named boundary per native call ("construct:1", "start:2", "post:down"…):
---    `desk.on[name]` runs there, so a test refuses, raises or re-enters exactly
---    one of them. Returning a table replaces the native answer, its values being
---    the answer; returning nothing keeps the healthy one. `desk.shape[index]`
---    receives the handle of that tap once, to take a method away.
--- 2. The SyntheticInput double keeps the ownership rules of the real one: an
---    event is posted, returned or discarded once, and an attempted one can no
---    longer be discarded.
--- 3. The log is kept as text with its level, and deferred work waits for
---    desk.flush(), so a write from inside an eventtap callback is visible.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.TYPES = {
	leftMouseUp = 1, rightMouseUp = 2, leftMouseDown = 3, rightMouseDown = 4,
	mouseMoved = 5, leftMouseDragged = 6, rightMouseDragged = 7, keyDown = 10, flagsChanged = 12,
}
M.COOLDOWN_SEC = 0.25
M.STATUS_UNREADABLE = "unreadable"

local OWNED = {
	"gestures.engine.actions_click", "core.logger.engine.logger", "core.timing.engine.timings",
	"diagnostics.adapters.event_provenance", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "keyboard.adapters.event_tap_gate",
}
local BUTTON_OF = {
	[M.TYPES.leftMouseDown] = { "left", true }, [M.TYPES.leftMouseUp] = { "left", false },
	[M.TYPES.rightMouseDown] = { "right", true }, [M.TYPES.rightMouseUp] = { "right", false },
}





-- ==================================
-- ==================================
-- ======= 1/ Native Doubles ========
-- ==================================
-- ==================================

--- Runs the hook of one boundary.
--- @return boolean replaced True when the hook answers for the native call.
--- @return any ... The answer.
local function cross(desk, boundary, ...)
	desk.crossed[#desk.crossed + 1] = boundary
	local hook = desk.on[boundary]
	local answer = hook and hook(...)
	if answer == nil then return false end
	return true, table.unpack(answer, 1, answer.n or 2)
end

--- Builds one native eventtap whose life the desk can read.
local function new_tap(desk, types, callback)
	local index = #desk.taps + 1
	local tap = { index = index, types = types, callback = callback, running = false, stops = 0 }
	local handle = {}
	function handle.start(self)
		assert(self == handle, "a native tap method needs its own handle")
		tap.running = true
		local replaced, answer = cross(desk, "start:" .. index, tap)
		if replaced then return answer end
		return handle
	end
	function handle.stop(self)
		assert(self == handle, "a native tap method needs its own handle")
		tap.stops = tap.stops + 1
		local replaced, answer = cross(desk, "stop:" .. index, tap)
		if replaced then return answer end
		tap.running = false
		return handle
	end
	function handle.isEnabled(self)
		assert(self == handle, "a native tap method needs its own handle")
		local replaced, answer = cross(desk, "enabled:" .. index, tap)
		if replaced then return answer end
		return tap.running
	end
	tap.handle = handle
	if desk.shape[index] then desk.shape[index](handle) end
	desk.taps[index] = tap
	return handle
end

--- The constructor of the driver's taps, serving one action at a time.
local function tap_gate(desk)
	return { new = function(types, callback, options)
		assert(type(options) == "table" and options.waits == false, "a click tap must never wait for the permission")
		desk.constructions = desk.constructions + 1
		local replaced, answer = cross(desk, "construct:" .. desk.constructions)
		if replaced then return answer end
		return new_tap(desk, types, callback)
	end }
end

--- Moves the button an event names, as Quartz does when it receives it.
local function deliver(desk, event)
	local button = BUTTON_OF[event.type]
	if button then desk.down[button[1]] = button[2] end
	desk.received[#desk.received + 1] = event.type
end

--- Prepares one event under the rules of the real SyntheticInput.
local function prepare(desk, cleanup, owner, event_type, position, options)
	if type(owner) ~= "string" or owner == "" then return nil, "owner must be a non-empty string" end
	if type(position) ~= "table" then return nil, "position must be a table" end
	if cleanup and (options.phase ~= "up" or BUTTON_OF[event_type] == nil or BUTTON_OF[event_type][2]) then
		return nil, "cleanup mouse events must be mouseUp events in the up phase"
	end
	local button = BUTTON_OF[event_type]
	local replaced, answer, detail = cross(desk, "prepare:" .. options.phase .. (button and ":" .. button[1] or ""))
	if replaced then return answer, detail end
	local event = {
		owner = owner, type = event_type, position = position, phase = options.phase,
		cleanup = cleanup, source = options.source_state_id, state = "prepared",
	}
	desk.events[#desk.events + 1] = event
	return event
end

--- The SyntheticInput double.
local function synthetic_input(desk)
	local Input = {}
	function Input.prepare_mouse_event(...) return prepare(desk, false, ...) end
	function Input.prepare_mouse_cleanup_event(...) return prepare(desk, true, ...) end
	function Input.discard_mouse_event(event)
		assert(type(event) == "table", "only a prepared event can be discarded")
		desk.discards = desk.discards + 1
		if event.state ~= "prepared" then return false end
		event.state = "discarded"
		return true
	end
	function Input.post_mouse_event(event)
		if event.state ~= "prepared" then return false, "prepared mouse event is unavailable" end
		event.state = "attempted"
		local replaced, answer, detail = cross(desk, "post:" .. event.phase, event)
		if replaced then return answer, detail end
		event.state = "posted"
		deliver(desk, event)
		return true
	end
	function Input.prepare_mouse_handoff(events)
		local replaced, answer, detail = cross(desk, "handoff", events)
		if replaced then return answer, detail end
		assert(#events > 0, "a handoff needs an event")
		return { events = events }
	end
	function Input.commit_mouse_handoff(handoff)
		for _, event in ipairs(handoff.events) do event.state = "returned" end
		return handoff.events
	end
	function Input.defer_after_callback(label, callback)
		assert(type(label) == "string" and label ~= "", "deferred work needs a label")
		assert(cross(desk, "defer") == false, "deferral refused")
		desk.deferred[#desk.deferred + 1] = { label = label, callback = callback }
		return true
	end
	return Input
end

--- The logger double: every line kept as text, under the module's own name.
local function logger(desk)
	local Logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		Logger[level] = function(source, format, ...)
			desk.log[#desk.log + 1] = { source = source, level = level, text = string.format(format, ...) }
		end
	end
	return Logger
end





-- =============================
-- =============================
-- ======= 2/ Desk State =======
-- =============================
-- =============================

--- Adds the reads and gestures of a test to a desk.
local function add_reads(desk, Click)
	--- The texts logged at one level.
	function desk.lines(level)
		local texts = {}
		for _, line in ipairs(desk.log) do
			if line.level == level then texts[#texts + 1] = line.text end
		end
		return texts
	end
	--- Forgets the log so far.
	function desk.clear_log() desk.log = {} end
	--- Runs what waited for the end of the eventtap callback.
	function desk.flush()
		local waiting = desk.deferred
		desk.deferred = {}
		for _, item in ipairs(waiting) do item.callback() end
		return #waiting
	end
	--- The indexes of the taps macOS still runs.
	function desk.running()
		local indexes = {}
		for index, tap in ipairs(desk.taps) do
			if tap.running then indexes[#indexes + 1] = index end
		end
		return indexes
	end
	--- The last running tap that watches one event type.
	function desk.tap_for(event_type)
		for index = #desk.taps, 1, -1 do
			for _, watched in ipairs(desk.taps[index].types) do
				if watched == event_type and desk.taps[index].running then return desk.taps[index] end
			end
		end
		error("no running tap watches event type " .. tostring(event_type))
	end
	--- Presses a key: the watcher sees it, and Quartz receives what it returns.
	function desk.press_key(tap)
		local swallowed, returned = (tap or desk.tap_for(M.TYPES.keyDown)).callback({})
		for _, event in ipairs(returned or {}) do
			if event.type then deliver(desk, event) end
		end
		return swallowed, returned
	end
	--- Sends one physical mouse event to a drag tap.
	function desk.mouse_event(tap, event_type, location)
		return tap.callback({
			getType = function() return event_type end,
			location = location or function() return { x = 7, y = 9 } end,
		})
	end
	--- Which buttons the module says it holds.
	function desk.held()
		return { left = Click.is_left_click_held(), right = Click.is_right_click_held() }
	end
end

--- Builds an idle desk.
local function new_desk()
	return {
		on = {}, shape = {}, crossed = {}, taps = {}, events = {}, received = {}, deferred = {}, log = {},
		down = { left = false, right = false }, constructions = 0, discards = 0, now = 100,
		pointer = { x = 120, y = 80 }, consumers = {}, classify = function() return nil, "foreign", nil end,
	}
end

--- Runs `body` with a fresh click module on an idle desk.
--- @param body function fn(Click, desk)
function M.run(body)
	local desk, saved_hs = new_desk(), _G.hs
	helpers.with_fresh_modules(OWNED, function()
		package.loaded["core.logger.engine.logger"] = logger(desk)
		package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
			assert(section == "gestures" and key == "click_cooldown_ms", "unknown timing " .. section .. "." .. key)
			return M.COOLDOWN_SEC
		end }
		package.loaded["diagnostics.adapters.event_provenance"] = {
			STATUS_UNREADABLE = M.STATUS_UNREADABLE,
			classify_with_fence = function(event, consumer)
				desk.consumers[#desk.consumers + 1] = consumer
				return desk.classify(event)
			end,
		}
		package.loaded["platform.input.synthetic_input"] = synthetic_input(desk)
		package.loaded["core.events.timer_scheduler"] = { awake_time = function() return desk.now end }
		package.loaded["keyboard.adapters.event_tap_gate"] = tap_gate(desk)
		_G.hs = {
			mouse = { absolutePosition = function()
				local replaced, answer = cross(desk, "pointer")
				if replaced then return answer end
				return { x = desk.pointer.x, y = desk.pointer.y }
			end },
			eventtap = { event = { types = M.TYPES } },
		}
		local ok, err = xpcall(function()
			local Click = require("gestures.engine.actions_click")
			add_reads(desk, Click)
			body(Click, desk)
		end, debug.traceback)
		_G.hs = saved_hs
		if not ok then error(err, 0) end
	end)
end





-- ==================================
-- ==================================
-- ======= 3/ Shared Verdicts =======
-- ==================================
-- ==================================

--- Asserts that nothing is left behind: no button down, no tap alive, no event
--- prepared and forgotten, and nothing the module still calls held.
function M.assert_released(desk, message)
	helpers.assert_eq(desk.down, { left = false, right = false }, message .. ": no button stays down")
	helpers.assert_eq(desk.held(), { left = false, right = false }, message .. ": no hold is announced")
	helpers.assert_eq(desk.running(), {}, message .. ": no tap keeps running")
	for _, event in ipairs(desk.events) do
		helpers.assert_true(event.state ~= "prepared", message .. ": a prepared event was forgotten")
	end
end

--- Asserts that a level holds exactly one line, naming every given word.
function M.assert_one_line(desk, level, words, message)
	local lines = desk.lines(level)
	helpers.assert_eq(#lines, 1, message .. ": one " .. level .. " line, not " .. table.concat(lines, " | "))
	for _, word in ipairs(words) do helpers.assert_contains(lines[1], word, message) end
end

--- An answer that refuses, by value or by raising.
--- @param mode string "nil", "false" or "throw".
--- @param detail string What the native side says.
function M.refusal(mode, detail)
	return function()
		if mode == "throw" then error(detail, 0) end
		local answer = nil
		if mode == "false" then answer = false end
		return { answer, detail, n = 2 }
	end
end

--- A shape that takes one method away from a tap's handle.
--- @param method string
--- @param detail string|nil Raise this when the method is read, instead of answering nothing.
function M.without(method, detail)
	return function(handle)
		handle[method] = nil
		if detail then
			setmetatable(handle, { __index = function(_, name)
				if name == method then error(detail, 0) end
			end })
		end
	end
end

return M
