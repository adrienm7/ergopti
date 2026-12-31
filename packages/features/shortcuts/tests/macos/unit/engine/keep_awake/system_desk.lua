--- tests/unit/shortcuts/engine/keep_awake/system_desk.lua

--- ==============================================================================
--- MODULE: System Actions Desk (macOS)
--- DESCRIPTION:
--- Loads shortcuts/engine/actions/system.lua against recording doubles of every
--- native boundary: event taps, timers, pointer, banners, synthetic input, the
--- log and the metrics journal. A test sets what the machine answers, drives the
--- public functions and reads what the user would have seen.
--- ==============================================================================

local M = {}

local SUBJECT = "shortcuts.engine.actions.system"
local JOURNAL = "metrics.engine.journal.log_manager"
local GESTURES = "gestures.engine"

local STUBBED = {
	SUBJECT, JOURNAL, GESTURES,
	"core.ui.engine.notifications", "diagnostics.adapters.event_provenance", "platform.input.key_state",
	"core.logger.engine.key_event_health", "platform.input.keyboard_geometry", "core.logger.engine.logger",
	"core.i18n.engine.i18n", "core.ui.adapters.system_accessibility", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "shortcuts.engine.actions.screenshot_save", "shortcuts.engine.actions.text",
	"hotstrings.engine.expander.control_sentinels", "keyboard.adapters.event_tap_gate",
	"onboarding.adapters.accessibility_permission", "shortcuts.engine.actions.system_pixel",
	"shortcuts.engine.actions.system_mouse",
}




-- ========================================
-- ========================================
-- ======= 1/ Recorded state ==============
-- ========================================
-- ========================================

local function copy(point)
	return point and { x = point.x, y = point.y } or nil
end

local function new_desk(options)
	local desk = {
		logs = {}, taps = {}, tap_plans = {}, timers = {}, timer_plans = {}, queue = {},
		moves = {}, strokes = {}, canceled = {}, shown = {}, closed = {}, spoken = {}, notices = {},
		shots = {}, wraps = {}, passive = {}, focus = {}, listeners = {}, system_keys = {},
		epoch = 1000, awake = 50, pointer = { x = 500, y = 400 }, random_edge = "low",
		seeds = {}, declared = 0, selection_reads = 0, app_name = "Editor",
		screen = nil, alert_id = "banner",
	}
	for key, value in pairs(options) do desk[key] = value end

	--- Every log line of one level, joined.
	function desk:log_text(level)
		local out = {}
		for _, line in ipairs(self.logs) do
			if line.level == level then out[#out + 1] = line.tag .. ": " .. line.text end
		end
		return table.concat(out, "\n")
	end

	--- Runs every queued post-callback action and returns what each answered.
	function desk:run_deferred()
		local results, queue = {}, self.queue
		self.queue = {}
		for index, entry in ipairs(queue) do results[index] = entry.run() end
		return results
	end

	--- Fires one timer as a one-shot does: its native timer is gone first.
	function desk:fire(index, keep_native)
		local handle = assert(self.timers[index], "no timer " .. index)
		if not keep_native then handle.timer = nil end
		handle.fn()
		return handle
	end

	--- An event as the taps read it; fields override the physical defaults.
	function desk:event(fields)
		local event = {}
		for key, value in pairs(fields or {}) do event[key] = value end
		local function read(field, fallback)
			return function()
				if event["raise_" .. field] then error("unreadable " .. field, 0) end
				if event[field] == nil then return fallback end
				return event[field]
			end
		end
		event.getType = read("type", self.types.keyDown)
		event.getKeyCode = read("keycode", 0)
		event.getFlags = read("flags", {})
		event.getCharacters = read("chars", "")
		event.location = read("pos", { x = 0, y = 0 })
		event.getProperty = function(_, property) return (event.properties or {})[property] or 0 end
		return event
	end

	return desk
end




-- ========================================
-- ========================================
-- ======= 2/ Native doubles ==============
-- ========================================
-- ========================================

local function native_tap(desk, types, callback)
	local index = #desk.taps + 1
	local plan = desk.tap_plans[index] or {}
	desk.tap_plans[index] = plan
	if plan.construct_raise then error("construction refused", 0) end
	local tap = { types = types, callback = callback, enabled = false, stops = 0, plan = plan }
	function tap:start()
		self.enabled = plan.enabled ~= false
		if plan.deliver_on_start then plan.early_answer = callback(plan.deliver_on_start) end
		return self
	end
	function tap:stop()
		self.stops = self.stops + 1
		if not plan.stays_enabled then self.enabled = false end
		if plan.stop_false then return false end
		return self
	end
	function tap:isEnabled() return self.enabled end
	if plan.no_stop then tap.stop = nil end
	if plan.no_probe then tap.isEnabled = nil end
	desk.taps[index] = tap
	return tap
end

local function eventtap_double(desk)
	desk.types = {
		scrollWheel = 22, leftMouseDown = 1, rightMouseDown = 3, otherMouseDown = 25, leftMouseUp = 2,
		rightMouseUp = 4, otherMouseUp = 26, mouseMoved = 5, keyDown = 10,
	}
	for name, value in pairs(desk.gesture_types or {}) do desk.types[name] = value end
	desk.properties = {
		scrollWheelEventDeltaAxis1 = "axis1", scrollWheelEventDeltaAxis2 = "axis2",
		keyboardEventAutorepeat = "autorepeat",
	}
	return {
		event = {
			types = desk.types,
			properties = desk.properties,
			newSystemKeyEvent = function(key, is_down)
				local plan = desk.system_key_plan or {}
				if plan.construct_raise then error("no system key", 0) end
				if plan.no_event then return plan.event_value end
				return { post = function()
					desk.system_keys[#desk.system_keys + 1] = key .. (is_down and "+" or "-")
					if plan.post_raise then error("post refused", 0) end
					if plan.post_false then return false end
					if plan.post_nil then return nil end
					return true
				end }
			end,
		},
	}
end

local function hs_double(desk)
	return {
		eventtap = eventtap_double(desk),
		pasteboard = {},
		timer = { secondsSinceEpoch = function() return desk.epoch end },
		mouse = {
			absolutePosition = function(point)
				if desk.mouse_raises then error("pointer unreadable", 0) end
				if point then
					desk.moves[#desk.moves + 1] = copy(point)
					return
				end
				return copy(desk.pointer)
			end,
			getCurrentScreen = function() return desk.screen end,
		},
		screen = { mainScreen = function() return desk.main_screen end },
		caffeinate = { declareUserActivity = function() desk.declared = desk.declared + 1 end },
		application = { frontmostApplication = function()
			if not desk.app_name then return nil end
			return { name = function() return desk.app_name end }
		end },
		alert = {
			show = function(message, duration)
				if desk.alert_raises then error("no banner", 0) end
				desk.shown[#desk.shown + 1] = { message = message, duration = duration }
				return desk.alert_id
			end,
			closeSpecific = function(id, fade) desk.closed[#desk.closed + 1] = { id = id, fade = fade } end,
			closeAll = function(fade) desk.closed[#desk.closed + 1] = { all = true, fade = fade } end,
		},
		window = { frontmostWindow = function()
			if desk.window_raises then error("no window server", 0) end
			return desk.window
		end },
	}
end

local function scheduler_double(desk)
	return {
		after = function(delay, fn)
			local index = #desk.timers + 1
			local plan = desk.timer_plans[index] or {}
			if plan.raise then
				desk.timers[index] = { delay = delay, fn = fn, raised = true }
				error("timer construction refused", 0)
			end
			local handle = { timer = {}, delay = delay, fn = fn, refuse = plan.refuse }
			desk.timers[index] = handle
			return handle, plan.committed ~= false
		end,
		-- The real scheduler's contract: anything without a live native timer is settled.
		cancel = function(handle)
			if type(handle) ~= "table" or not handle.timer then return true end
			if handle.raise_cancel then error("cancel refused", 0) end
			if handle.refuse then return false end
			handle.timer = nil
			desk.canceled[#desk.canceled + 1] = handle
			return true
		end,
		awake_time = function() return desk.awake end,
	}
end

local function synthetic_double(desk)
	return {
		begin = function(owner, effect)
			if desk.begin_raises then error("no transaction", 0) end
			return { owner = owner, effect = effect }
		end,
		emit_key_stroke = function(mods, key, delay, transaction)
			desk.strokes[#desk.strokes + 1] = { mods = mods, key = key, delay = delay, transaction = transaction }
			return desk.emit_refused ~= true
		end,
		seal = function() return desk.seal_refused ~= true end,
		cancel = function(transaction)
			desk.canceled_transactions = (desk.canceled_transactions or 0) + 1
			desk.canceled_transaction = transaction
			return true
		end,
		defer_after_callback = function(label, fn, ...)
			if desk.defer_refused then return false end
			local args = table.pack(...)
			desk.queue[#desk.queue + 1] = { label = label, run = function()
				return fn(table.unpack(args, 1, args.n))
			end }
			return true
		end,
	}
end




-- ========================================
-- ========================================
-- ======= 3/ Driver doubles ==============
-- ========================================
-- ========================================

local function logger_double(desk)
	local logger = require("tests.helpers").make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			desk.logs[#desk.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	return logger
end

local function journal_double(desk)
	return {
		log_passive_period = function(kind, ms)
			if desk.journal_raises then error("journal closed", 0) end
			desk.passive[#desk.passive + 1] = { kind = kind, ms = ms }
		end,
		tag_awake_focus = function(app, ms) desk.focus[#desk.focus + 1] = { app = app, ms = ms } end,
	}
end

local function driver_doubles(desk)
	return {
		["core.ui.engine.notifications"] = { notify = function(message, _, kind)
			desk.notices[#desk.notices + 1] = { message = message, kind = kind }
		end },
		["diagnostics.adapters.event_provenance"] = {
			STATUS_FOREIGN = "foreign", STATUS_UNREADABLE = "unreadable",
			classify_with_fence = function(event, consumer)
				desk.consumer = consumer
				return event.metadata, event.status or "foreign", event.fence
			end,
		},
		["platform.input.key_state"] = { toggle_capslock = function() return true end },
		["core.logger.engine.key_event_health"] = { passes_late_event = function(event) return event.late == true end },
		["platform.input.keyboard_geometry"] = { event_type = function() return "iso" end },
		["core.logger.engine.logger"] = logger_double(desk),
		["core.i18n.engine.i18n"] = { get = function(key) return "text:" .. key end },
		["core.ui.adapters.system_accessibility"] = {
			announce_event = function(text) desk.spoken[#desk.spoken + 1] = text end,
		},
		["platform.input.synthetic_input"] = synthetic_double(desk),
		["core.events.timer_scheduler"] = scheduler_double(desk),
		["shortcuts.engine.actions.screenshot_save"] = { save = function(args, kind, parent)
			desk.shots[#desk.shots + 1] = { args = args, kind = kind, parent = parent }
			return true
		end },
		["shortcuts.engine.actions.text"] = {
			DEFAULT_WRAP_PAIRS = { ["("] = { left = "(", right = ")" } },
			read_ax_selection = function()
				desk.selection_reads = desk.selection_reads + 1
				return desk.selection
			end,
			wrap_selection = function(selection, left, right, parent)
				desk.wraps[#desk.wraps + 1] = { selection = selection, left = left, right = right, parent = parent }
				if desk.on_wrap then desk.on_wrap() end
				if desk.wrap_raises then error("wrap broke", 0) end
				return desk.wrap_refused ~= true
			end,
		},
		["hotstrings.engine.expander.control_sentinels"] = {
			NAV_LAYER_ENTERED = "entered", NAV_LAYER_EXITED = "exited", ONE_SHOT_SHIFT = "shift",
			set_listener = function(name, fn) desk.listeners[name] = fn end,
		},
		["keyboard.adapters.event_tap_gate"] = { new = function(types, callback)
			return native_tap(desk, types, callback)
		end },
		["onboarding.adapters.accessibility_permission"] = { is_trusted = function()
			if desk.trust_raises then error("no permission probe", 0) end
			return desk.trusted, desk.trust_detail
		end },
		["shortcuts.engine.actions.system_pixel"] = {},
		["shortcuts.engine.actions.system_mouse"] = {},
	}
end




-- ========================================
-- ========================================
-- ======= 4/ Scope =======================
-- ========================================
-- ========================================

local function install(desk)
	for name, double in pairs(driver_doubles(desk)) do package.loaded[name] = double end
	package.loaded[JOURNAL] = nil
	if desk.journal == false then
		package.preload[JOURNAL] = function() error("no journal", 0) end
	else
		package.loaded[JOURNAL] = desk.journal or journal_double(desk)
	end
	package.loaded[GESTURES] = desk.gestures or {}
	if desk.gestures == false then
		package.loaded[GESTURES] = nil
		package.preload[GESTURES] = function() error("no gestures", 0) end
	end
	_G.hs = hs_double(desk)
	math.random = function(low, high)
		if low == nil then return 0.5 end
		return desk.random_edge == "low" and low or high
	end
	math.randomseed = function(seed) desk.seeds[#desk.seeds + 1] = seed end
end

--- Runs one scenario on a freshly loaded module, then restores every global.
--- @param options table|nil What the machine answers from the start.
--- @param body function Receives the desk; desk.system is the module under test.
function M.with(options, body)
	local saved = {}
	for _, name in ipairs(STUBBED) do saved[name] = package.loaded[name] end
	local saved_hs, random, seed = rawget(_G, "hs"), math.random, math.randomseed
	local preload_journal, preload_gestures = package.preload[JOURNAL], package.preload[GESTURES]
	local desk = new_desk(options or {})
	-- Read with the suite's own hs: these load shared files from the driver root.
	require("core.timing.engine.timings")
	require("platform.input.keycodes")
	require("settings._generated.keys")
	local ok, err = xpcall(function()
		install(desk)
		package.loaded[SUBJECT] = nil
		desk.system = require(SUBJECT)
		body(desk)
	end, debug.traceback)
	math.random, math.randomseed = random, seed
	_G.hs = saved_hs
	package.preload[JOURNAL], package.preload[GESTURES] = preload_journal, preload_gestures
	for _, name in ipairs(STUBBED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

return M
