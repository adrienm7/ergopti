--- tests/unit/shortcuts/adapters/physical_shortcut_hook_world.lua

--- ==============================================================================
--- MODULE: Physical shortcut hook world (test support)
--- DESCRIPTION:
--- Models the event tap, timers, input-source broker and provenance around the
--- real hook and the real physical-slot model over the canonical key registry.
--- Each case sets `w.settings` to refuse, raise or reenter one port.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Slots = require("shortcuts.engine.physical_slots")

local M = {}

M.SLOT = "physical_none_KeyJ"
M.CODE = 38

local NAMES = { "shortcuts.adapters.physical_shortcut_hook", "diagnostics.adapters.event_provenance",
	"core.events.timer_scheduler", "layouts.adapters.input_source_broker", "core.logger.engine.logger",
	"keyboard.adapters.event_tap_gate" }

local function registry()
	local file = assert(io.open(helpers.shared("layouts/data/keycodes/physical_keys.json"), "rb"))
	local decoded = Json.decode(file:read("*a"))
	file:close()
	return decoded
end

local function refuse(w, name)
	if w.settings[name] == "raise" then error(name .. " raised") end
	return w.settings[name]
end

local function timer_port(w)
	return {
		after = function(delay, fn)
			local timer = { fn = fn, delay = delay }
			if refuse(w, "after") == "nil" then return nil, true end
			if w.settings.after == "false" then return false, true end
			w.timers[#w.timers + 1] = timer
			if w.settings.early then fn() end
			if w.hooks.after then w.hooks.after() end
			return timer, not w.settings.arm_refused
		end,
		onSettled = function(timer, fn)
			w.observed = w.observed + 1
			timer.settled = fn
			if refuse(w, "observe") then return false end
			return true
		end,
		cancel = function(timer)
			w.cancelled = w.cancelled + 1
			if refuse(w, "cancel") then return false end
			timer.dead = true
			if timer.settled and not w.settings.silent_cancel then timer.settled() end
			return true
		end,
	}
end

local function broker_port(w)
	return {
		subscribe = function(consumer, fn)
			w.consumer, w.source_changed = consumer, fn
			if w.hooks.subscribe then w.hooks.subscribe() end
			if refuse(w, "subscribe") then return false end
			return true
		end,
		unsubscribe = function(consumer)
			w.unsubscribed[#w.unsubscribed + 1] = consumer
			if refuse(w, "unsubscribe") then return false end
			return true
		end,
	}
end

local function gate_port(w)
	return { new = function(types, callback)
		w.constructed = w.constructed + 1
		w.types = types
		if w.hooks.construct then w.hooks.construct() end
		if refuse(w, "construct") == "nil" then return nil end
		if w.settings.construct == "false" then return false end
		w.callback = callback
		local tap = { active = false }
		tap.start = function(self)
			self.active = true
			if w.hooks.start then w.hooks.start() end
			if refuse(w, "start") == "other" then return {} end
			return self
		end
		tap.stop = function(self)
			w.stops = w.stops + 1
			if refuse(w, "stop") == "other" then self.active = false return {} end
			if not w.settings.stay_enabled then self.active = false end
			return self
		end
		tap.isEnabled = function(self)
			if refuse(w, "enabled") then return "yes" end
			return self.active
		end
		w.tap = tap
		return tap
	end }
end

local function provenance_port()
	return {
		STATUS_FOREIGN = "foreign",
		classify_with_fence = function(event, consumer)
			assert(consumer == "shortcuts.physical", "one consumer name")
			if event.raise then error("classification") end
			return event.provenance, event.status or "foreign", event.fence
		end,
	}
end

--- The options of one start, every port counting and answering from w.settings.
local function options(w, assignments)
	return {
		assignments = assignments or { [M.SLOT] = "send_text" },
		admitted = function(receipt)
			w.admissions = w.admissions + 1
			if w.hooks.admitted then w.hooks.admitted(w.admissions) end
			if refuse(w, "admitted") then return false end
			return true, receipt or w.receipt
		end,
		action = function(slot)
			w.action_calls = w.action_calls + 1
			if w.hooks.action then w.hooks.action() end
			refuse(w, "action")
			if w.settings.action ~= nil then return w.settings.action or nil end
			return (assignments or { [M.SLOT] = "send_text" })[slot]
		end,
		conflicts = function(slot, mods, native)
			w.conflict_query = { slot, mods, native }
			if w.hooks.conflicts then w.hooks.conflicts() end
			refuse(w, "conflicts")
			if w.settings.conflict ~= nil then return w.settings.conflict end
			return false
		end,
		execute = function(slot, action, receipt)
			w.executed[#w.executed + 1] = { slot, action, rawequal(receipt, w.receipt) }
			if w.hooks.execute then w.hooks.execute() end
			refuse(w, "execute")
			if w.settings.execute == "false" then return false end
			return true
		end,
	}
end

--- A keyDown event as the tap hands it.
function M.event(flags, extra)
	local value = { getKeyCode = function() return M.CODE end, getFlags = function() return flags or {} end }
	for key, entry in pairs(extra or {}) do value[key] = entry end
	return value
end

local function helpers_of(w)
	--- Runs every queued turn, then settles it.
	function w.run()
		local jobs = w.timers
		w.timers = {}
		for _, timer in ipairs(jobs) do
			if not timer.dead then
				timer.fn()
				if timer.settled then timer.settled() end
			end
		end
	end
	function w.start(assignments)
		w.options = options(w, assignments)
		return w.owner.start(w.options)
	end
	function w.press(flags, extra) return w.callback(M.event(flags, extra)) end
end

--- Runs a body over a freshly loaded hook, then restores every module.
function M.run(body)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name] end
	local previous = rawget(_G, "hs")
	local w = { settings = {}, hooks = {}, timers = {}, executed = {}, unsubscribed = {}, errors = {}, tags = {},
		admissions = 0, action_calls = 0, observed = 0, cancelled = 0, constructed = 0, stops = 0, receipt = {} }
	package.loaded["diagnostics.adapters.event_provenance"] = provenance_port()
	package.loaded["core.events.timer_scheduler"] = timer_port(w)
	package.loaded["layouts.adapters.input_source_broker"] = broker_port(w)
	package.loaded["core.logger.engine.logger"] = { error = function(tag, message, ...)
		w.tags[#w.tags + 1] = tag
		w.errors[#w.errors + 1] = message:format(...)
	end }
	package.loaded["keyboard.adapters.event_tap_gate"] = gate_port(w)
	rawset(_G, "hs", { eventtap = { event = { types = { keyDown = 10 } } } })
	package.loaded["shortcuts.adapters.physical_shortcut_hook"] = nil
	local ok, reason = pcall(function()
		w.factory = require("shortcuts.adapters.physical_shortcut_hook")
		w.model = Slots.new(registry())
		w.owner = w.factory.new(w.model)
		helpers_of(w)
		body(w)
	end)
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	rawset(_G, "hs", previous)
	if not ok then error(reason, 0) end
end

return M
