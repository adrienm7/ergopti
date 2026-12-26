--- tests/unit/keyboard/engine/watchers_input/layout_world.lua

--- ==============================================================================
--- MODULE: Layout Watcher World
--- DESCRIPTION:
--- The input-source watcher over doubles a case drives by hand: the broker that
--- notifies it, the poll timer, the debounce timers, the `defaults` reads and
--- the watchdog of each read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.unit.keyboard.engine.watchers_input.doubles")

local M = {}

--- What `defaults` prints for one selected KeyboardLayout Name.
--- @param name string
--- @return string stdout
function M.selected(name)
	return '({ "KeyboardLayout Name" = "' .. name .. '"; })'
end





-- ========================================
-- ========================================
-- ======= 1/ Native Doubles ==============
-- ========================================
-- ========================================

--- The broker: it keeps the callback, and answers what the case sets in
--- w.on_subscribe and w.on_unsubscribe.
local function broker(w)
	return {
		subscribe = function(id, callback)
			w.subscriber, w.notify = id, callback
			if w.on_subscribe then return w.on_subscribe(callback) end
			return true
		end,
		unsubscribe = function(id)
			w.unsubscribed[#w.unsubscribed + 1] = id
			if w.on_unsubscribe then return w.on_unsubscribe() end
			return true
		end,
	}
end

--- One `defaults` read. A termination is accepted at once unless the case says
--- otherwise; w.exit(read) delivers a native exit.
local function new_read(w, path, args, callback)
	local read = { path = path, args = args, callback = callback, terminations = 0, settled = false, observers = {} }
	function read.isSettled() return read.settled end
	function read.onSettled(observer)
		read.observers[#read.observers + 1] = observer
		return true
	end
	function read.start()
		if w.on_read_start then return w.on_read_start(read) end
		return true
	end
	function read.terminate()
		read.terminations = read.terminations + 1
		if w.on_terminate then return w.on_terminate(read) end
		read.settle()
		return true
	end
	function read.settle()
		read.settled = true
		for _, observer in ipairs(read.observers) do observer() end
	end
	--- Ends the read as the native task does: settled, then its answer.
	function read.answer(exit_code, stdout)
		read.settle()
		read.callback(exit_code, stdout, "")
	end
	return read
end

--- The two native timer constructors: the poll (new) and the debounce (doAfter).
local function native_timers(w)
	return {
		new = function(seconds, callback)
			local poll = Doubles.stoppable({ seconds = seconds, callback = callback, live = false })
			function poll:start() self.live = true return self end
			function poll:running() return self.live end
			w.polls[#w.polls + 1] = poll
			if w.on_poll_new then return w.on_poll_new(poll) end
			return poll
		end,
		doAfter = function(seconds, callback)
			local debounce = Doubles.stoppable({ seconds = seconds, callback = callback, live = true })
			w.debounces[#w.debounces + 1] = debounce
			return debounce
		end,
	}
end





-- ===================================
-- ===================================
-- ======= 2/ The World ==============
-- ===================================
-- ===================================

--- Adds the gestures of a case: one poll tick, one answered read, one start.
local function add_drivers(w)
	--- One poll tick of a Mac somebody just touched.
	function w.tick()
		w.idle = 0
		w.polls[#w.polls].callback()
	end
	--- Answers the newest read with a layout name.
	function w.answer(name) w.reads[#w.reads].answer(0, M.selected(name)) end
	--- Lets the newest debounce elapse.
	function w.debounce() w.debounces[#w.debounces].callback() end
	--- Starts the watcher; the layouts it reports land in w.changes.
	function w.start()
		return w.watchers.start_input_source_watcher(function(name)
			w.changes[#w.changes + 1] = name
			if w.on_change then w.on_change(name) end
		end)
	end
	--- Starts the watcher and adopts `name` as its baseline, with a clean log.
	function w.running(name)
		helpers.assert_eq(w.start(), true, "the watcher starts")
		w.tick()
		w.answer(name or "ABC")
		w.take()
		return w
	end
end

--- Runs one case.
--- @param body function body(w)
function M.run(body)
	Doubles.run(function(w)
		w.localized, w.idle = "ABC", 0
		w.changes, w.reads, w.polls, w.debounces, w.unsubscribed = {}, {}, {}, {}, {}
		add_drivers(w)
		package.loaded["layouts.adapters.input_source_broker"] = broker(w)
		package.loaded["platform.system.info"] = {
			input_idle_seconds = function()
				w.idle_reads = (w.idle_reads or 0) + 1
				return w.idle
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(path, args, callback)
				local read = new_read(w, path, args, callback)
				w.reads[#w.reads + 1] = read
				if w.on_spawn then return w.on_spawn(read) end
				return read
			end,
		}
		return {
			keycodes = {
				inputSourceChanged = function() end,
				map = { f17 = 64 },
				currentLayout = function()
					if w.localized_error then error(w.localized_error, 0) end
					return w.localized
				end,
			},
			timer = native_timers(w),
		}
	end, body)
end

return M
