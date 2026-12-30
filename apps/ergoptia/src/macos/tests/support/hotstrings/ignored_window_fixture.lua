--- tests/support/hotstrings/ignored_window_fixture.lua

--- ==============================================================================
--- MODULE: Ignored-Window Cache Fixture
--- DESCRIPTION:
--- Loads the expander utilities over a scheduler, a focused window and watchers
--- the test drives by hand, and counts every read and every watcher.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

--- Builds a TimerScheduler double whose timers fire only when a test says so.
--- @return table scheduler
local function make_scheduler()
	local scheduler = {
		timers = {},
		cancel_results = {},
	}

	function scheduler.after(delay, fn)
		local handle = {
			delay = delay,
			fn = fn,
			running = true,
			fired = false,
			cancel_calls = 0,
		}
		function handle:fire()
			if not self.running then return end
			self.running = false
			self.fired = true
			self.fn()
		end
		scheduler.timers[#scheduler.timers + 1] = handle
		return handle, true
	end

	function scheduler.cancel(handle)
		if not handle or handle.fired or not handle.running then return true end
		handle.cancel_calls = handle.cancel_calls + 1
		local result = table.remove(scheduler.cancel_results, 1)
		if result == nil then result = true end
		if result == true then handle.running = false end
		return result
	end

	-- The probe times its stages through the scheduler clock (L23).
	function scheduler.now_ns() return 0 end

	function scheduler.running_count(delay)
		local count = 0
		for _, handle in ipairs(scheduler.timers) do
			if handle.running and (delay == nil or handle.delay == delay) then
				count = count + 1
			end
		end
		return count
	end

	function scheduler.fire_all(delay)
		-- Snapshot the current tail: a callback that arms follow-up work must not
		-- have that new work executed recursively by the same test helper call.
		local last = #scheduler.timers
		for index = 1, last do
			local handle = scheduler.timers[index]
			if handle.running and (delay == nil or handle.delay == delay) then
				handle:fire()
			end
		end
	end

	return scheduler
end


--- The switches and counters of one fixture.
--- @return table state
local function new_state()
	return {
		now = 100,
		window_id = 42,
		app_name = "Test Editor",
		title = "Normal Editor",
		secure = false,
		ax_reads = 0,
		secure_reads = 0,
		filter_default_reads = 0,
		app_watcher_starts = 0,
		focus_watcher_starts = 0,
		title_watcher_starts = 0,
		secure_watcher_starts = 0,
		app_watcher_stops = 0,
		focus_watcher_stops = 0,
		title_watcher_stops = 0,
		secure_watcher_stops = 0,
		app_watcher_active = false,
		focus_watcher_active = false,
		title_watcher_active = false,
		secure_watcher_active = false,
	}
end

--- Builds the secure-field detector double.
--- @param state table Fixture state.
--- @return table detector
local function secure_field_detector(state)
	return {
		isSecureApp = function() return state.secure_app == true end,
		inspectFocusedElementWithReceipt = function()
			state.secure_reads = state.secure_reads + 1
			if state.secure_read_fail then return nil, "secure read refused" end
			return state.secure, nil, state.element or {}
		end,
		inspectFocusedElement = function()
			state.secure_reads = state.secure_reads + 1
			if state.secure_read_fail then return nil, "secure read refused" end
			return state.secure
		end,
		watchFocusedElementChanges = function(_app, callback)
			if state.secure_watcher_fail then return nil, "secure watcher refused" end
			state.secure_watcher_starts = state.secure_watcher_starts + 1
			state.secure_callback = callback
			state.secure_watcher_active = true
			local observer = {
				stop = function(self)
					if state.secure_watcher_stop_fail then error("secure watcher stop failed") end
					state.secure_watcher_stops = state.secure_watcher_stops + 1
					state.secure_watcher_active = false
					return self
				end,
			}
			if state.secure_watcher_cleanup_debt then
				state.secure_watcher_stops = 1
				return observer, "synthetic observer cleanup debt", false
			end
			return observer, nil, true
		end,
	}
end

--- Builds one application, focus or title watcher double.
--- @param state table Fixture state.
--- @param kind string "app", "focus" or "title".
--- @param callback function What the watcher reports to.
--- @return table watcher
local function make_ui_watcher(state, kind, callback)
	return {
		start = function(self)
			state[kind .. "_watcher_starts"] = state[kind .. "_watcher_starts"] + 1
			state[kind .. "_callback"] = callback
			state[kind .. "_watcher_active"] = true
			if state[kind .. "_watcher_start_raises_after_activation"] then
				error(kind .. " watcher start failed after activation")
			end
			return self
		end,
		stop = function(self)
			state[kind .. "_watcher_stops"] = state[kind .. "_watcher_stops"] + 1
			if state[kind .. "_watcher_stops"]
				<= (state[kind .. "_watcher_stop_refusals"] or 0) then
				error(kind .. " watcher stop failed")
			end
			state[kind .. "_watcher_active"] = false
			return self
		end,
	}
end

--- Puts the clock, the focused window and its watchers into the Hammerspoon stub.
--- @param hs_stub table
--- @param state table Fixture state.
local function install_window(hs_stub, state)
	hs_stub.application.watcher.new = function(callback)
		return make_ui_watcher(state, "app", callback)
	end

	hs_stub.axuielement = { applicationElementForPID = function()
		return { attributeValue = function() return {} end }
	end }
	hs_stub.timer.secondsSinceEpoch = function() return state.now end
	hs_stub.window.focusedWindow = function()
		state.ax_reads = state.ax_reads + 1
		return {
			id = function() return state.window_id end,
			newWatcher = function(_self, callback)
				if state.title_watcher_fail then error("title watcher unavailable") end
				return make_ui_watcher(state, "title", callback)
			end,
			application = function()
				return {
					pid = function() return 9001 end,
					name = function() return state.app_name end,
					newWatcher = function(_self, callback)
						if state.focus_watcher_fail then error("focus watcher unavailable") end
						return make_ui_watcher(state, "focus", callback)
					end,
				}
			end,
			title = function() return state.title end,
		}
	end

	hs_stub.window.filter = setmetatable({
		windowFocused = "windowFocused",
		windowTitleChanged = "windowTitleChanged",
	}, {
		__index = function(_self, key)
			if key == "default" then
				state.filter_default_reads = state.filter_default_reads + 1
				error("global window enumeration is forbidden")
			end
			return nil
		end,
	})
end

--- Loads fresh utilities over the doubles.
--- @return table fixture `{ Utils, hs, scheduler, state, titles, patterns }`.
function M.new()
	package.loaded["hotstrings.engine.expander.utils"] = nil
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	local scheduler, state = make_scheduler(), new_state()
	package.loaded["core.events.timer_scheduler"] = scheduler
	package.loaded["platform.focus.secure_field_detector"] = secure_field_detector(state)
	local Utils = helpers.load_with_stubs("hotstrings.engine.expander.utils")
	install_window(_G.hs, state)
	return {
		Utils = Utils,
		hs = _G.hs,
		scheduler = scheduler,
		state = state,
		titles = { ["Sensitive Entry"] = true },
		patterns = {},
	}
end


return M
