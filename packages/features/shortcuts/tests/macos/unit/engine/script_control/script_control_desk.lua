--- tests/unit/shortcuts/engine/script_control/script_control_desk.lua

--- ==============================================================================
--- MODULE: Script Control Desk
--- DESCRIPTION:
--- Loads the real script-control module over recording doubles of everything it
--- owns or calls: the subsystems it pauses, the native remapper, the event tap,
--- the timers, the synthetic-input fence, the notifications and the logger. A
--- scenario sets failures on the desk and reads what the module did.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.MODULE = "shortcuts.engine.script_control"

-- Every module a scenario may replace; the scope restores them all.
local OWNED = {
	M.MODULE,
	"core.logger.engine.logger",
	"core.logger.engine.key_event_health",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"core.events.timer_scheduler",
	"platform.input.keycodes",
	"platform.input.key_state",
	"platform.input.synthetic_input",
	"diagnostics.adapters.event_provenance",
	"gestures.engine.engine",
	"gestures.engine.actions",
	"keyboard.adapters.event_tap_gate",
	"keyboard.engine.runtime.onboarding",
	"keyboard.engine.runtime.watchers",
	"shortcuts.adapters.modifier_flag_masks",
	"shortcuts.adapters.physical_observation_clock",
	"ai.engine.api.mlx",
	"ai.engine.api.ollama",
	"ai.engine.api.remote",
	"ai.engine.local_servers.warmup_controller",
	"metrics.engine",
	"metrics.ui.wpm.menubar",
	"metrics.ui.wpm.widget",
	"core.ui.ui.tooltip",
}

M.SENTINEL = {
	script_altgr_enter = 0x6A,
	script_altgr_backspace = 0x6B,
	script_altgr_escape = 0x6C,
	script_altgr_delete = 0x4F,
}
M.PHYSICAL = {
	script_altgr_enter = 36,
	script_altgr_backspace = 51,
	script_altgr_delete = 117,
	script_altgr_escape = 53,
}
M.RIGHT_OPTION = 0x40
M.LEFT_OPTION = 0x20
M.KEY_DOWN = 10
M.FLAGS_CHANGED = 12

--- Records one call and applies the failure a scenario asked for this name.
--- A failure is "false", "nil" or "throw"; a hook runs before it.
--- @param desk table
--- @param name string
--- @return function operation
local function operation(desk, name)
	return function(...)
		desk.calls[#desk.calls + 1] = name
		desk.args[name] = table.pack(...)
		if desk.hooks[name] then desk.hooks[name](...) end
		local failure = desk.fail[name]
		if failure == "throw" then error(name .. " exploded", 0) end
		if failure == "false" then return false, name .. " refused" end
		if failure == "nil" then return nil end
		return true
	end
end

local function recording_logger(desk)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			desk.logs[#desk.logs + 1] = { level = level, text = string.format(format, ...) }
		end
	end
	logger.callback = function(_, label, fn, ...)
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			desk.logs[#desk.logs + 1] = { level = "callback", text = label .. ": " .. tostring(results[2]) }
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- The default pausable surfaces. A scenario edits them before start().
local function surfaces(desk)
	local function op(name) return operation(desk, name) end
	local function reader(name)
		return function()
			local failure = desk.fail[name]
			if failure == "throw" then error(name .. " exploded", 0) end
			if failure == "nil" then return nil end
			return desk.state[name]
		end
	end
	desk.state = {
		["shortcuts.is_bindings_started"] = true,
		["shortcuts.has_bindings_pause_debt"] = false,
		["gestures.is_enabled"] = true,
		["wpm_menubar.is_running"] = true,
		["wpm_widget.is_running"] = true,
	}
	desk.keymap = {
		pause_processing = op("keymap.pause"),
		resume_processing = op("keymap.resume"),
		reset_predictions = op("keymap.reset"),
		reset_predictions_for_pause = op("keymap.reset_for_pause"),
	}
	desk.shortcuts = {
		is_bindings_started = reader("shortcuts.is_bindings_started"),
		has_bindings_pause_debt = reader("shortcuts.has_bindings_pause_debt"),
		pause_bindings = op("shortcuts.pause_bindings"),
		resume_bindings = op("shortcuts.resume_bindings"),
		resume_bindings_after_pause = op("shortcuts.resume_after_pause"),
		release_bindings_pause_claim = op("shortcuts.release_claim"),
		pause_layer_wheel = op("shortcuts.pause_wheel"),
		resume_layer_wheel = op("shortcuts.resume_wheel"),
		stop = op("shortcuts.stop"),
		start = op("shortcuts.start"),
	}
	desk.gestures = {
		is_enabled = reader("gestures.is_enabled"),
		suspend = op("gestures.suspend"),
		resume = op("gestures.resume"),
		disable_all = op("gestures.disable_all"),
		enable_all = op("gestures.enable_all"),
	}
	desk.modules = {
		["ai.engine.api.mlx"] = {
			pause_warmup = op("mlx.pause"), stop_warmup = op("mlx.stop"), resume_warmup = op("mlx.resume"),
		},
		["ai.engine.local_servers.warmup_controller"] = {
			pause_warmup = op("warmup.pause"), stop = op("warmup.stop"),
			resume_warmup = op("warmup.resume"), schedule_warmup_with_retry = op("warmup.schedule"),
		},
		["ai.engine.api.ollama"] = {
			pause_warmup = op("ollama.pause"), stop_warmup = op("ollama.stop"), resume_warmup = op("ollama.resume"),
		},
		["ai.engine.api.remote"] = {
			pause_warmup = op("remote.pause"), stop_warmup = op("remote.stop"), resume_warmup = op("remote.resume"),
			pause_local_discovery = op("discovery.pause"), resume_local_discovery = op("discovery.resume"),
		},
		["metrics.ui.wpm.menubar"] = {
			is_running = reader("wpm_menubar.is_running"), stop = op("menubar.stop"),
			start = op("menubar.start"), resume_after_pause = op("menubar.resume"),
		},
		["metrics.ui.wpm.widget"] = {
			is_running = reader("wpm_widget.is_running"), stop = op("widget.stop"),
			start = op("widget.start"), resume_after_pause = op("widget.resume"),
		},
		["keyboard.engine.runtime.onboarding"] = { stop = op("onboarding.stop") },
		["keyboard.engine.runtime.watchers"] = { end_capsword_for_pause = op("capsword.end") },
		["metrics.engine"] = {
			close_app_interval_for_pause = op("keystats.close"),
			resync_context = op("keystats.resync"),
			log_shortcut = function(label, app) desk.shortcut_log[#desk.shortcut_log + 1] = { label, app } end,
		},
		["core.ui.ui.tooltip"] = { hide_forced = op("tooltip.hide") },
	}
end

--- The native remapper double: it keeps every callback for the scenario to fire.
local function remapper(desk)
	local function request(name)
		return function(callback)
			desk.calls[#desk.calls + 1] = "remapper." .. name
			local mode = desk.fail["remapper." .. name]
			if mode == "throw" then error("remapper " .. name .. " exploded", 0) end
			desk.native[#desk.native + 1] = { name = name, done = callback }
			if desk.sync_callback then callback(desk.sync_callback.ok, desk.sync_callback.reason) end
			if mode == "false" then return false end
			return true
		end
	end
	return {
		get_enabled = function()
			if desk.fail["remapper.get_enabled"] == "throw" then error("enabled state exploded", 0) end
			return desk.enabled
		end,
		pause = request("pause"),
		resume = request("resume"),
		regenerate = function(callback)
			if desk.fail["remapper.regenerate"] == "throw" then error("regenerate exploded", 0) end
			desk.regenerations[#desk.regenerations + 1] = callback
			return true
		end,
	}
end

local function input_double(desk)
	return {
		when_idle = function(callback)
			if desk.fail["input.when_idle"] == "throw" then error("drain exploded", 0) end
			if desk.defer_idle then desk.idle[#desk.idle + 1] = callback else callback() end
			return desk.fail["input.when_idle"] ~= "false"
		end,
		acquire_admission_fence = function(owner)
			desk.fence_owners[#desk.fence_owners + 1] = owner
			if desk.fail["input.acquire"] == "throw" then error("acquire exploded", 0) end
			if desk.fail["input.acquire"] == "nil" or desk.fence then return nil end
			desk.fence = { serial = #desk.fence_owners }
			return desk.fence
		end,
		release_admission_fence = function(token)
			desk.releases = desk.releases + 1
			if desk.fail["input.release"] == "throw" then error("release exploded", 0) end
			if desk.fail["input.release"] == "false" or token ~= desk.fence then return false end
			desk.fence = nil
			return true
		end,
		defer_after_callback = function(label, callback)
			desk.deferred[#desk.deferred + 1] = { label = label, run = callback }
			return true
		end,
	}
end

local function scheduler_double(desk)
	return {
		every = function(seconds, callback)
			if desk.fail["timer.every"] == "throw" then error("every exploded", 0) end
			local handle = { seconds = seconds, callback = callback }
			desk.watchdogs[#desk.watchdogs + 1] = handle
			return handle, desk.fail["timer.every"] ~= "false"
		end,
		after = function(seconds, callback)
			if desk.fail["timer.after"] == "throw" then error("after exploded", 0) end
			local handle = { seconds = seconds, callback = callback }
			desk.later[#desk.later + 1] = handle
			return handle, desk.fail["timer.after"] ~= "false"
		end,
		cancel = function(handle)
			if desk.fail["timer.cancel"] == "throw" then error("cancel exploded", 0) end
			if desk.fail["timer.cancel"] == "false" then return false end
			handle.cancelled = true
			return true
		end,
	}
end

local function tap_double(desk)
	return {
		new = function(types, callback)
			if desk.fail["tap.new"] == "throw" then error("tap constructor exploded", 0) end
			if desk.fail["tap.new"] == "nil" then return nil end
			local tap = { types = types, fn = callback, enabled = false, starts = 0, stops = 0 }
			if desk.fail["tap.no_start"] ~= "true" then
				function tap.start()
					tap.starts = tap.starts + 1
					if desk.fail["tap.start"] == "throw" then error("start exploded", 0) end
					if desk.fail["tap.start"] == "false" then return false end
					if desk.fail["tap.start"] ~= "disabled" then tap.enabled = true end
					return tap
				end
			end
			if desk.fail["tap.no_query"] ~= "true" then
				function tap.isEnabled()
					if desk.fail["tap.query"] == "throw" then error("query exploded", 0) end
					return tap.enabled
				end
			end
			if desk.fail["tap.no_stop"] ~= "true" then
				function tap.stop()
					tap.stops = tap.stops + 1
					if desk.fail["tap.stop"] == "throw" then error("stop exploded", 0) end
					if desk.fail["tap.stop"] == "false" then return false end
					tap.enabled = false
					return tap
				end
			end
			desk.tap = tap
			desk.taps[#desk.taps + 1] = tap
			return tap
		end,
		on_change = function(name, listener)
			desk.gate_listener, desk.gate_name = listener, name
		end,
	}
end

local function new_desk()
	local desk = {
		calls = {}, args = {}, logs = {}, fail = {}, hooks = {}, native = {}, regenerations = {},
		notifications = {}, shortcut_log = {}, fence_owners = {}, releases = 0, idle = {},
		deferred = {}, watchdogs = {}, later = {}, taps = {}, executed = {}, published = {},
		enabled = true,
	}
	surfaces(desk)
	desk.karabiner = remapper(desk)

	--- How many times one operation ran.
	function desk.count(name)
		local n = 0
		for _, call in ipairs(desk.calls) do if call == name then n = n + 1 end end
		return n
	end
	--- Forgets the calls seen so far.
	function desk.clear() for i = #desk.calls, 1, -1 do desk.calls[i] = nil end end
	--- Whether a record of this level contains the text.
	function desk.logged(level, needle)
		for _, record in ipairs(desk.logs) do
			if record.level == level and record.text:find(needle, 1, true) then return true end
		end
		return false
	end
	--- Forgets the records seen so far.
	function desk.forget_logs() for i = #desk.logs, 1, -1 do desk.logs[i] = nil end end
	--- Titles of the notifications shown, "title/kind" each.
	function desk.shown()
		local out = {}
		for _, item in ipairs(desk.notifications) do out[#out + 1] = item.title .. "/" .. item.kind end
		return table.concat(out, ",")
	end
	--- Runs the zero-delay native transition timers.
	function desk.turn()
		for _, timer in ipairs(hs.timer.__timers) do
			if timer.delay == 0 and timer.running then timer:fire() end
		end
	end
	--- Runs the work deferred out of the event tap.
	function desk.run_deferred()
		local results = {}
		while #desk.deferred > 0 do results[#results + 1] = table.remove(desk.deferred, 1).run() end
		return results
	end
	--- Answers the last remapper request.
	function desk.answer(ok, reason) desk.native[#desk.native].done(ok, reason) end
	--- Delivers one event to the live tap.
	function desk.send(event) return desk.tap.fn(event) end
	--- Presses a slot's sentinel as the remapper emits it.
	function desk.sentinel(slot)
		local consumed = desk.send(M.key(M.SENTINEL[slot], { ctrl = true, shift = true }))
		desk.run_deferred()
		return consumed
	end
	--- A keyDown the right Option path reads: it takes only a real event, which
	--- is userdata, so one file handle wears the event's methods for the scenario.
	function desk.real_key(code, flags, raw)
		if not desk.userdata then
			desk.userdata = assert(io.tmpfile())
			desk.metatable = debug.getmetatable(desk.userdata)
			desk.backing = {}
			debug.setmetatable(desk.userdata, { __index = desk.backing })
		end
		local backing = desk.backing
		backing.getKeyCode = function() return code end
		backing.getFlags = function() return flags or { alt = true } end
		backing.rawFlags = function() return raw or M.RIGHT_OPTION end
		backing.getProperty = function() return 0 end
		return desk.userdata
	end
	--- Releases then presses right Option, without a key.
	function desk.arm()
		desk.send(M.flags(0))
		desk.send(M.flags(M.RIGHT_OPTION))
	end
	--- Presses right Option, then a key, as the system receives them.
	function desk.chord(code, flags, raw)
		desk.arm()
		return desk.send(desk.real_key(code, flags, raw))
	end
	--- Starts the module with the desk's siblings.
	function desk.start(without_remapper)
		return desk.sc.start(desk.keymap, desk.shortcuts, desk.gestures,
			not without_remapper and desk.karabiner or nil)
	end
	--- Drives a pause through the remapper to its end.
	function desk.pause()
		desk.sc.pause_all()
		desk.turn()
		desk.answer(true, "paused")
	end
	--- Drives a resume through the remapper to its end.
	function desk.resume()
		desk.sc.resume_all()
		desk.turn()
		desk.answer(true, "resumed")
	end
	return desk
end

--- A keyDown event double.
function M.key(code, flags, raw)
	return {
		getType = function() return M.KEY_DOWN end,
		getKeyCode = function() return code end,
		getFlags = function() return flags or {} end,
		rawFlags = function() return raw or 0 end,
		getProperty = function() return 0 end,
	}
end

--- A flagsChanged event double.
function M.flags(raw)
	return {
		getType = function() return M.FLAGS_CHANGED end,
		rawFlags = function() return raw end,
		getKeyCode = function() return 61 end,
		getFlags = function() return {} end,
		getProperty = function() return 0 end,
	}
end

--- Runs a scenario over a freshly loaded module, then restores every module.
--- @param scenario function Receives the desk.
--- @param prepare function|nil Edits the desk before the module loads.
function M.run(scenario, prepare)
	return helpers.with_stub_scope(OWNED, function()
		local desk = new_desk()
		desk.provenance = { nil, "hardware", nil }
		desk.right_altgr = false
		if prepare then prepare(desk) end
		local preload = {}
		package.loaded["core.logger.engine.logger"] = recording_logger(desk)
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, _, kind)
				desk.notifications[#desk.notifications + 1] = { title = title, kind = kind }
			end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["core.events.timer_scheduler"] = scheduler_double(desk)
		package.loaded["platform.input.keycodes"] = {
			F13_KARABINER_RETURN = 0x6A,
			F14_KARABINER_BACKSPACE = 0x6B,
			F15_KARABINER_ESCAPE = 0x6C,
			F18_KARABINER_DELETE = 0x4F,
			SCRIPT_CHORD_SENTINELS = require("platform.input.keycodes.core").SCRIPT_CHORD_SENTINELS,
		}
		package.loaded["platform.input.key_state"] = {
			is_right_altgr_held = function() return desk.right_altgr end,
			describe_held_modifiers = function() return "held-modifiers" end,
		}
		package.loaded["platform.input.synthetic_input"] = input_double(desk)
		package.loaded["diagnostics.adapters.event_provenance"] = {
			STATUS_UNREADABLE = "unreadable",
			classify_with_fence = function() return table.unpack(desk.provenance, 1, 3) end,
		}
		package.loaded["gestures.engine.engine"] = {}
		package.loaded["gestures.engine.actions"] = {
			SG_NAMES = desk.sg_names or { "-", "--", "#header", "none", "script_reload", 7 },
			get_label = function(name) return "label:" .. tostring(name) end,
			execute_single = function(action, binding)
				desk.executed[#desk.executed + 1] = { action, binding }
				if desk.fail.execute == "throw" then error("action exploded", 0) end
				return desk.fail.execute ~= "false"
			end,
		}
		package.loaded["keyboard.adapters.event_tap_gate"] = tap_double(desk)
		for name, value in pairs(desk.modules) do package.loaded[name] = value end
		for name, raiser in pairs(desk.unloadable or {}) do
			preload[name] = package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = raiser
		end
		package.loaded["core.logger.engine.key_event_health"] = {
			passes_late_event = function() return desk.late == true end,
		}
		package.loaded["shortcuts.adapters.physical_observation_clock"] = { now = function() return 1000 end }
		package.loaded["shortcuts.adapters.modifier_flag_masks"] = nil

		local ok, err = xpcall(function()
			desk.sc = helpers.load_with_stubs(M.MODULE, {
				application = {
					frontmostApplication = function()
						if desk.no_front_app then return nil end
						return { title = function() return "Front" end }
					end,
				},
			})
			hs.eventtap.event.rawFlagMasks = {
				deviceRightAlternate = M.RIGHT_OPTION, deviceLeftAlternate = M.LEFT_OPTION,
			}
			desk.sc.set_on_pause_change(function(paused) desk.published[#desk.published + 1] = paused end)
			scenario(desk)
		end, debug.traceback)
		for name in pairs(desk.unloadable or {}) do package.preload[name] = preload[name] end
		if desk.userdata then
			debug.setmetatable(desk.userdata, desk.metatable)
			desk.userdata:close()
		end
		if not ok then error(err, 0) end
	end)
end

return M
