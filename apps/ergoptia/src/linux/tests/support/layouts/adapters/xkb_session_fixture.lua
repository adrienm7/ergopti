--- tests/support/layouts/adapters/xkb_session_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for the state half of xkb_capture
--- DESCRIPTION:
--- A controlled backend with the whole surface of the native one, for the promises
--- that need no keymap: what is refused, what is released and in which order, and
--- which answers survive a source that changes while it is being read.
---
--- FEATURES & RATIONALE:
--- 1. Every backend call is recorded in state.calls, so an order or a missing side
---    effect is visible.
--- 2. state.on[name] runs inside that call, where a real desktop change lands.
--- 3. state.answer[name] replaces one answer, a raised error included.
--- ==============================================================================

local helpers = require("tests.helpers")

local CAPTURE = "layouts.adapters.xkb_capture"

local M = {}

--- The plain answers of the backend, over the values of `state`.
local function answers(state)
	local function sealed()
		local group, generation = state.group, state.generation
		return function()
			if state.on.seal then state.on.seal() end
			return state.group == group and state.generation == generation
		end
	end
	return {
		create = function(text, locale)
			state.sessions = state.sessions + 1
			state.session = { number = state.sessions, text = text, locale = locale, identity = state.identity,
				groups = state.groups }
			return state.session
		end,
		destroy = function() end,
		source_group = function() return state.group, state.generation, sealed() end,
		capture_group = function() return state.capture_group or state.group end,
		set_group = function() return true end,
		update_key = function() end,
		key_sym = function() return state.symbol end,
		sym_utf8 = function() return "identity" end,
		key_utf8 = function() return "text" end,
		compose_feed = function() return true end,
		compose_status = function() return state.status end,
		compose_utf8 = function() return "composed" end,
		compose_reset = function() end,
		caps_locked = function() return true end,
		inverse = function() return state.rows end,
		direct_sources = function() return {} end,
	}
end

--- One recorded backend function: hook, then replaced or plain answer.
local function recorded(state, name, plain)
	return function(...)
		state.calls[#state.calls + 1] = { name, select(2, ...) }
		local hook = state.on[name]
		if hook then hook(...) end
		local answer = state.answer[name]
		if answer then return answer(...) end
		return plain(...)
	end
end

--- Adds one recorded function to a backend, for the readers a test models itself.
function M.install(state, backend, name, answer)
	backend[name] = recorded(state, name, answer)
end

--- Runs body over a fresh capture and controlled backend, without a keymap.
--- @param body function body(capture, state, backend)
function M.with_backend(body)
	local state = { calls = {}, on = {}, answer = {}, sessions = 0, group = 0, generation = 7, groups = 2,
		identity = "controlled-map", status = "nothing", symbol = 0x61,
		rows = { a = { keycode = 30, level = 1, mods = {} } } }
	local backend = {}
	for name, plain in pairs(answers(state)) do backend[name] = recorded(state, name, plain) end
	local prior = package.loaded[CAPTURE]
	package.loaded[CAPTURE] = nil
	local called, failure = xpcall(function()
		local capture = require(CAPTURE)
		capture._set_backend(backend)
		body(capture, state, backend)
		state.on, state.answer = {}, {}
		capture._reset_backend()
	end, debug.traceback)
	package.loaded[CAPTURE] = prior
	if not called then error(failure, 0) end
end

--- with_backend over a loaded keymap; the calls of the load are forgotten.
function M.with_session(body)
	M.with_backend(function(capture, state, backend)
		helpers.assert_eq(capture.load("keymap", "C"), true)
		state.calls = {}
		body(capture, state, backend)
	end)
end

--- How often the backend function `name` was called.
function M.count(state, name)
	local found = 0
	for _, call in ipairs(state.calls) do if call[1] == name then found = found + 1 end end
	return found
end

--- A function that raises `message` as it is.
function M.raise(message)
	return function() error(message, 0) end
end

--- Replaces one backend function by an equivalent one: same answers, another owner.
function M.replace_function(name)
	return function(_, _, backend)
		local original = backend[name]
		backend[name] = function(...) return original(...) end
	end
end

-- What can change under a reader: each takes (capture, state, backend). Every one
-- leaves the visible answers equal, so only the changed owner can be noticed.
M.CHANGES = {
	["the session"] = function(capture) helpers.assert_eq(capture.load("keymap", "C"), true) end,
	["the native map"] = function(_, state) state.session.identity = "another-map" end,
	["the enumerator"] = M.replace_function("inverse"),
	["the capture reader"] = M.replace_function("capture_group"),
	["the desktop reader"] = M.replace_function("source_group"),
}

--- Runs `change` inside the `nth` call of the backend function `name` from now on.
function M.during(state, name, nth, change)
	local calls = 0
	state.on[name] = function()
		calls = calls + 1
		if calls == nth then change() end
	end
end

M.helpers = helpers

return M
