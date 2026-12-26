--- tests/support/hotstrings/injector_a_world.lua

--- ==============================================================================
--- MODULE: Injector World (Linux suite)
--- DESCRIPTION:
--- Loads the real injector and output transaction over recording ports: the
--- uinput channel, the layout, the clipboard, the keyboard hook, the Broker,
--- the logger and the counters. Every port can act on the world when it is
--- called, so one admission can be retired at a chosen boundary.
--- ==============================================================================

local M = {}

local PORTS = {
	"hotstrings.engine.injector", "hotstrings.engine.output_transaction", "core.logger.engine.shim",
	"core.logger.engine.perf_counters", "layouts.adapters.keyboard_layout", "layouts.adapters.xkb_capture",
	"clipboard.adapters.clipboard", "clipboard.adapters.owed_restore", "platform.input.keyboard_hook",
	"platform.input.modifier_broker", "platform.input.uinput_writer", "core.timing.engine.native_sleep", "luv",
}
local LEVELS = { "trace", "done", "debug", "info", "start", "success", "warn", "error" }
local KEYS = {
	a = { keycode = 30, mods = {} }, b = { keycode = 48, mods = {} }, c = { keycode = 46, mods = {} },
	B = { keycode = 48, mods = { "shift" } },
	D = { keycode = 46, mods = { "shift", "altgr" } }, ["."] = { keycode = 52, mods = {} },
}
local PASTE_KEY = 47

--- Runs a one-shot or persistent reaction the case registered under `name`.
local function at(world, name, ...)
	local hook = world.on[name]
	if hook then return hook(...) end
end

local function count(world, name)
	world.calls[name] = (world.calls[name] or 0) + 1
end

--- @return table The layout port: a fixed keymap with a receipt per plan.
local function layout_port(world)
	local receipts, layout = {}, {}
	local function copy(plan)
		local out = {}
		for index, step in ipairs(plan) do out[index] = { keycode = step.keycode, mods = step.mods } end
		return out
	end
	function layout.is_ready()
		count(world, "ready")
		local answer = at(world, "ready")
		if answer ~= nil then return answer end
		return world.ready
	end
	function layout.plan(text)
		count(world, "plan")
		local plan = {}
		for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			if not KEYS[char] then
				at(world, "plan", text)
				return nil, char
			end
			plan[#plan + 1] = KEYS[char]
		end
		local receipt = { text = text }
		receipts[receipt] = copy(plan)
		at(world, "plan", text, receipt)
		return copy(plan), nil, receipt
	end
	function layout.plan_current(receipt, cached)
		count(world, cached and "current_cached" or "current_live")
		local answer = at(world, "plan_current", receipt, cached)
		if answer ~= nil then return answer end
		return true
	end
	function layout.plan_view(receipt)
		count(world, "view")
		local answer = at(world, "view", receipt)
		if answer ~= nil then return answer or nil end
		return receipts[receipt] and copy(receipts[receipt]) or nil
	end
	function layout.shortcut_keycode(_, fallback) return fallback end
	return layout
end

--- @return table The clipboard port: a direct paste and a prepared stage.
local function clipboard_port(world)
	local clipboard = {}
	function clipboard.is_available()
		count(world, "available")
		at(world, "available")
		return world.clipboard_available
	end
	function clipboard.paste_text(text, channel, pause, admission)
		count(world, "paste_text")
		world.pasted[#world.pasted + 1] = text
		if world.on.paste_text then return world.on.paste_text(channel, pause, admission) end
		if world.paste_refused then return false end
		return channel.emit(PASTE_KEY, 1) == true and channel.emit(PASTE_KEY, 0) == true
	end
	function clipboard.paste_keycode()
		count(world, "paste_keycode")
		at(world, "paste_keycode")
		return PASTE_KEY
	end
	function clipboard.new_paste_stage(text, _, key, admission)
		count(world, "new_stage")
		local stage = { text = text, key = key, admission = admission }
		function stage.prepare()
			count(world, "stage_prepare")
			if world.on.stage_prepare then return world.on.stage_prepare(admission) end
			return true
		end
		function stage.paste(channel)
			count(world, "stage_paste")
			if world.on.stage_paste then return world.on.stage_paste(admission, channel) end
			return channel.emit(key, 1) == true and channel.emit(key, 0) == true
		end
		function stage.close(delivered)
			count(world, "stage_close")
			world.closed_with[#world.closed_with + 1] = delivered == true
			if world.on.stage_close then return world.on.stage_close() end
			return true
		end
		at(world, "new_stage", stage)
		return stage
	end
	return clipboard
end

local function logger_port(world)
	local logger = {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(source, format, ...)
			world.logs[#world.logs + 1] = level .. " " .. tostring(source) .. " " .. string.format(format, ...)
		end
	end
	return logger
end

local function perf_port(world)
	local perf = {}
	function perf.count(name) world.perf.counts[name] = (world.perf.counts[name] or 0) + 1 end
	function perf.clock() return "clock" end
	function perf.trace(name) return "trace:" .. name end
	function perf.span(name, started) world.perf.spans[#world.perf.spans + 1] = name .. " " .. tostring(started) end
	function perf.done(name, started, detail)
		world.perf.done[#world.perf.done + 1] = name .. " " .. tostring(started) .. " " .. tostring(detail)
	end
	return perf
end

--- @return table The Broker registry; `world.broker` installs an owner.
local function broker_port(world)
	return {
		for_channel = function()
			if not world.broker then return nil end
			return world.broker, world.binding
		end,
		attach = function() count(world, "attach"); return world.attaches end,
		detach = function() count(world, "detach"); world.broker = nil end,
	}
end

--- @return table A uinput channel appending "code:value" to `world.events`.
function M.channel(world)
	local channel = {}
	channel.is_open = function() at(world, "open"); return world.open end
	channel.emit = function(code, value)
		local event = code .. ":" .. value
		at(world, event)
		if world.fail[event] then
			world.fail[event] = nil
			return false
		end
		world.events[#world.events + 1] = event
		return true
	end
	return channel
end

--- Installs an owner whose transaction forwards to the world's channel.
function M.broker(world)
	local channel = world.channel
	world.broker = {
		output_current = function()
			count(world, "output_current")
			local answer = at(world, "output_current")
			if answer ~= nil then return answer end
			return true
		end,
		begin = function()
			return { is_open = function() return true end, finish = function() return true end,
				emit = function(code, value) return channel.emit(code, value) end,
				neutralize = function(code) return channel.emit(code, 0) end,
				restore = function(code) return channel.emit(code, 1) end }
		end,
	}
	local owner = world.broker
	world.binding = function(exact) return exact == owner end
	return owner
end

--- A retained destination whose two fences the case flips.
--- @return table publication
function M.publication(world)
	world.field = { current = true, cached = true }
	local function fence(kind)
		return function()
			count(world, "publication_" .. kind)
			local answer = at(world, "publication_" .. kind)
			if answer ~= nil then return answer end
			return world.field[kind]
		end
	end
	return { current = fence("current"), cached = fence("cached") }
end

local function new_world()
	return {
		events = {}, pauses = {}, logs = {}, calls = {}, on = {}, fail = {}, pasted = {}, closed_with = {},
		perf = { counts = {}, spans = {}, done = {} }, held = { text = {}, shortcut = {}, forwarded = {} },
		ready = true, open = true, caps = false, clipboard_available = true, attaches = true, settles = 0,
		stops = {},
	}
end

--- Runs `body(world)` with a freshly loaded injector, then puts every port back.
--- @param options table|nil `ports` overrides a module (false makes it unloadable);
---   `bare` leaves the injector without a channel.
--- @param body function
function M.with(options, body)
	options = options or {}
	local loaded, preload = {}, {}
	for _, name in ipairs(PORTS) do
		loaded[name], preload[name] = package.loaded[name], package.preload[name]
		package.loaded[name] = nil
	end
	local world = new_world()
	world.layout = layout_port(world)
	world.clipboard = clipboard_port(world)
	package.loaded["core.logger.engine.shim"] = logger_port(world)
	package.loaded["core.logger.engine.perf_counters"] = perf_port(world)
	package.loaded["layouts.adapters.keyboard_layout"] = world.layout
	package.loaded["layouts.adapters.xkb_capture"] = { caps_locked = function() return world.caps end }
	package.loaded["clipboard.adapters.clipboard"] = world.clipboard
	package.loaded["clipboard.adapters.owed_restore"] = { settle = function()
		world.settles = world.settles + 1
		local owed = world.owed
		world.owed = nil
		if owed then owed() end
	end }
	world.hook = {
		held_text_modifier_codes = function() count(world, "held_text"); return world.held.text end,
		held_shortcut_modifier_codes = function() return world.held.shortcut end,
		held_forwarded_keys = function() return world.held.forwarded end,
		emergency_stop = function(reason) world.stops[#world.stops + 1] = reason end,
	}
	package.loaded["platform.input.keyboard_hook"] = world.hook
	world.brokers = broker_port(world)
	package.loaded["platform.input.modifier_broker"] = world.brokers
	for name, port in pairs(options.ports or {}) do
		package.loaded[name] = port or nil
		if port == false then package.preload[name] = function() error("absent in this case", 0) end end
	end
	local ok, failure = pcall(function()
		local injector = require("hotstrings.engine.injector")
		world.injector = injector
		world.channel = M.channel(world)
		if not options.bare then injector._set_uinput(world.channel) end
		injector._set_nanosleep_for_test(function(seconds)
			world.pauses[#world.pauses + 1] = seconds
			at(world, "sleep")
		end)
		body(world, injector)
	end)
	for _, name in ipairs(PORTS) do
		package.loaded[name], package.preload[name] = loaded[name], preload[name]
	end
	if not ok then error(failure, 0) end
end

--- The first logged line holding `fragment`, or nil.
function M.logged(world, fragment)
	for _, line in ipairs(world.logs) do
		if line:find(fragment, 1, true) then return line end
	end
	return nil
end

return M
