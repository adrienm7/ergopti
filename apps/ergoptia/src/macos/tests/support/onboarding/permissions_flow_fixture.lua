--- tests/support/onboarding/permissions_flow_fixture.lua

--- ==============================================================================
--- MODULE: Permissions Flow Fixture
--- DESCRIPTION:
--- A fresh permissions flow over recording ports, shared by the exact-behaviour
--- cases of the assistant.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "onboarding.permissions"
local MODULES = { "core.logger.engine.logger", "onboarding.engine.permissions", "core.timing.engine.timings" }

-- A distinct duration per timing key, so a swapped key is visible.
local SECONDS = {
	permissions_assistant_poll_ms = 2,
	permissions_assistant_done_close_ms = 3,
	permissions_assistant_check_timeout_ms = 17,
	permissions_assistant_request_grace_ms = 5,
}

--- The ports of the flow, each recording its call on the harness.
local function make_ports(h)
	local function event(text) h.events[#h.events + 1] = text end
	local function timer(kind, seconds, callback)
		h.handles = h.handles + 1
		local handle = kind .. h.handles
		h.timers[#h.timers + 1] = { kind = kind, seconds = seconds, fn = callback, handle = handle }
		event(kind .. ":" .. seconds)
		return handle
end
return {
	applicable = function(id)
		if h.applicable_raises == id then error("no runtime") end
		return h.applies[id]
	end,
	read = function(id, done)
		event("read:" .. id)
		if h.read_raises == id then error("read broke") end
		h.reads[id] = done
	end,
	request = function(id, done)
		event("request:" .. id)
		if h.request_raises then error("request broke") end
		h.requests[id] = done
		if h.request_sync then done(true) end
		if h.request_result ~= nil then return h.request_result end
		return true
	end,
	open_pane = function(id)
		event("pane:" .. id)
		if h.pane_raises then error("pane broke") end
		if h.pane_result ~= nil then return h.pane_result end
		return true
	end,
	show_window = function(view, floating)
		event("window")
		h.views[#h.views + 1] = view
		h.floating[#h.floating + 1] = floating
		if h.window_raises then error("window broke") end
		if h.window_result ~= nil then return h.window_result end
		return true
	end,
	update_window = function(view) event("update"); h.views[#h.views + 1] = view end,
	raise_window = function() event("raise") end,
	close_window = function() event("close_window") end,
	relaunch = function()
		event("relaunch")
		if h.relaunch_raises then error("relaunch broke") end
		return h.relaunch_result
	end,
	every = function(seconds, callback)
		if h.every_raises then error("every broke") end
		return timer("every", seconds, callback), h.every_committed ~= false and true or "maybe"
	end,
	after = function(seconds, callback)
		if h.after_raises == seconds then error("after broke") end
		local handle = timer("after", seconds, callback)
		if h.after_refused == seconds then return handle, "maybe" end
		return handle, true
	end,
	cancel = function(handle) event("cancel:" .. tostring(handle)) end,
}
end

--- Adds the queries and the answering of reads to the harness.
local function add_queries(h, Flow)
	--- Answers the pending reads, in catalogue order.
	function h.answer(statuses)
		for _, def in ipairs(Flow.PERMISSIONS) do
			local status = statuses[def.id]
			if status then
				local done = assert(h.reads[def.id], "no pending read for " .. def.id)
				h.reads[def.id] = nil
				done(status)
			end
		end
end
function h.count(text)
	local n = 0
	for _, e in ipairs(h.events) do if e == text then n = n + 1 end end
	return n
end
--- The last timer armed for a duration.
function h.timer(seconds)
	for i = #h.timers, 1, -1 do if h.timers[i].seconds == seconds then return h.timers[i] end end
	return nil
end
function h.view() return h.views[#h.views] end
function h.row(id)
	for _, row in ipairs(h.view().rows) do if row.id == id then return row end end
	return nil
end
function h.clear()
	for i = #h.events, 1, -1 do h.events[i] = nil end
	for i = #h.lines, 1, -1 do h.lines[i] = nil end
end
end

--- Runs a case against a fresh flow module over recording ports.
--- @param fn function Receives the harness.
local function with_flow(fn)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = {
			sec = function(category, key)
				assert(category == "ui", "unexpected timing category " .. tostring(category))
				return assert(SECONDS[key], "unexpected timing key " .. tostring(key))
			end,
		}
		local Flow = require("onboarding.engine.permissions")
		local h = { Flow = Flow, lines = lines, events = {}, reads = {}, views = {}, timers = {}, requests = {},
			handles = 0, floating = {},
			applies = { accessibility = true, input_monitoring = true, screen_recording = true } }
		h.ports = make_ports(h)
		h.flow = Flow.new(h.ports)
		add_queries(h, Flow)
		fn(h)
	end)
end

local ALL_MISSING = { accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" }
local ALL_GRANTED = { accessibility = "granted", input_monitoring = "granted", screen_recording = "granted" }
local function line(level, text) return level .. "|" .. TAG .. "|" .. text end
local function row(id, status, required, focused, drag)
	return { id = id, status = status, required = required, focused = focused or false, drag = drag or false }
end

return {
	with_flow = with_flow, line = line, row = row,
	ALL_MISSING = ALL_MISSING, ALL_GRANTED = ALL_GRANTED,
}
