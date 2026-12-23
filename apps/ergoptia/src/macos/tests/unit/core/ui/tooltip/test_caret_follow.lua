--- tests/unit/core/ui/tooltip/test_caret_follow.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Follow (macOS)
--- DESCRIPTION:
--- A tooltip on screen stayed where it was drawn while the caret moved on. The
--- focused field's own AXSelectedTextChanged notification now moves it. These
--- cases pin the observer's ownership (one application at a time, released when
--- tooltips stop), the bounded rate, and the move itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.tooltip_renderer_fixture")

--- Installs a native world: one field per process, recorded observers and timers.
--- @return table world
local function native_world()
	local world = { now = 1000, pid = 5151, caret_x = 400, observers = {}, timers = {}, reads = 0, refuse_stop = false }
	local fields = {}
	function world.field(pid)
		fields[pid] = fields[pid] or {
			attributeValue = function(_, name)
				world.reads = world.reads + 1
				if world.unanswered then return nil, "Messaging failed" end
				return name == "AXSelectedTextRange" and { location = 5, length = 0 } or nil
			end,
			parameterizedAttributeValue = function(_, name)
				if name ~= "AXBoundsForRange" then return nil end
				return { x = world.caret_x, y = 300, w = 0, h = 18 }
			end,
		}
		return fields[pid]
	end
	local observer_api = { new = function(pid)
		local observer = { pid = pid, running = false, stops = 0 }
		function observer:callback(fn) self.notify = fn; return self end
		function observer:addWatcher(element, name)
			if world.refuse_watch then error("notification unsupported", 0) end
			self.element, self.name = element, name
			return self
		end
		function observer:start() self.running = true; return self end
		function observer:stop()
			self.stops = self.stops + 1
			if world.refuse_stop then return false end
			self.running = false
			return self
		end
		function observer:isRunning() return self.running end
		world.observers[#world.observers + 1] = observer
		return observer
	end }
	package.loaded["hs.axuielement"] = {
		systemWideElement = function() return { attributeValue = function() return world.field(world.pid) end } end,
		applicationElementForPID = function() return { setAttributeValue = function() return nil, "unsupported" end } end,
	}
	hs.axuielement = { observer = observer_api }
	hs.application.frontmostApplication = function() return { pid = function() return world.pid end } end
	hs.application.applicationForPID = function() return { bundleID = function() return "com.apple.TextEdit" end } end
	hs.window.focusedWindow = function() return nil end
	hs.timer.absoluteTime = function() return world.now * 1e6 end
	hs.timer.doAfter = function(delay, fn)
		local timer = { delay = delay, fn = fn, stop = function(self) self.stopped = true end }
		world.timers[#world.timers + 1] = timer
		return timer
	end
	--- Fires the timers still armed.
	function world.fire()
		local due = world.timers
		world.timers = {}
		for _, timer in ipairs(due) do if not timer.stopped then timer.fn() end end
		return #due
	end
	function world.last() return world.observers[#world.observers] end
	return world
end

--- Runs one case over a fresh renderer whose canvas records its moves.
--- @param body function (renderer, world, moves, observer_module)
local function case(name, body)
	Fixture.it(name, function()
		helpers.with_stub_scope({ "hs.axuielement" }, function()
			local saved = { axuielement = hs.axuielement, frontmost = hs.application.frontmostApplication,
				for_pid = hs.application.applicationForPID, focused = hs.window.focusedWindow,
				absolute = hs.timer.absoluteTime, after = hs.timer.doAfter }
			local ok, err = pcall(function()
				local renderer = Fixture.load()
				local world = native_world()
				local moves, showing = {}, false
				local elements = setmetatable({}, { __index = function(t, k) t[k] = {}; return t[k] end })
				renderer.canvas = setmetatable({
					minimumTextSize = function() return { w = 100, h = 20 } end,
					frame = function() end,
					topLeft = function(_, at) moves[#moves + 1] = at end,
					show = function(self) showing = true; return self end,
					hide = function(self) showing = false; return self end,
					isShowing = function() return showing end,
				}, { __index = elements })
				body(renderer, world, moves, require("core.ui.adapters.ax_caret_observer"))
			end)
			hs.axuielement, hs.application.frontmostApplication = saved.axuielement, saved.frontmost
			hs.application.applicationForPID, hs.window.focusedWindow = saved.for_pid, saved.focused
			hs.timer.absoluteTime, hs.timer.doAfter = saved.absolute, saved.after
			if not ok then error(err, 0) end
		end)
	end)
end

--- Draws a tooltip at the caret.
local function draw(renderer)
	helpers.assert_eq(renderer.render({ preds = "text" }, {}, nil), true, "the tooltip is drawn")
end

helpers.describe("tooltip caret follow (caret-tooltip)", function()
	case("moves the drawn tooltip when its field announces a caret move", function(renderer, world, moves)
		draw(renderer)
		helpers.assert_eq(#world.observers, 1)
		helpers.assert_eq(world.last().name, "AXSelectedTextChanged")
		helpers.assert_eq(rawequal(world.last().element, world.field(world.pid)), true, "the field itself is watched")
		world.caret_x = 408
		world.last().notify()
		helpers.assert_eq(#moves, 0, "nothing is read inside the notification: keys go first")
		world.fire()
		helpers.assert_eq(#moves, 1)
		local first = moves[1].x
		world.caret_x, world.now = 508, world.now + 100
		world.last().notify()
		world.fire()
		helpers.assert_eq(moves[2].x - first, 100, "the tooltip follows by the caret's own distance")
	end)

	case("folds a burst of moves into one read inside the shared window", function(renderer, world, moves)
		local window = require("core.timing.engine.timings").ms("tooltip", "caret_follow_min_interval_ms")
		draw(renderer)
		world.last().notify()
		world.fire()
		local reads = world.reads
		for _ = 1, 50 do world.last().notify() end
		helpers.assert_eq(#world.timers, 1, "fifty moves arm one timer")
		helpers.assert_eq(world.timers[1].delay, window / 1000, "at the bounded rate")
		helpers.assert_eq(world.reads, reads, "and read nothing before it")
		world.fire()
		helpers.assert_eq(#moves, 2)
	end)
end)

helpers.describe("tooltip caret follow: the watched field (caret-tooltip)", function()
	case("keeps one observer across tooltips and stops it when none returns", function(renderer, world, _, observer)
		draw(renderer)
		renderer.hide()
		draw(renderer)
		helpers.assert_eq(#world.observers, 1, "a tooltip per word registers nothing again")
		renderer.hide()
		helpers.assert_eq(world.last().running, true)
		world.last().notify()
		helpers.assert_eq(renderer.follow_caret(world.pid, world.field(world.pid)), false, "nothing on screen, nothing moves")
		world.fire()
		helpers.assert_eq(world.last().running, false, "no tooltip returned: the application is released")
		helpers.assert_nil(observer.watched_pid())
	end)

	case("stops the previous application's observer before another one starts", function(renderer, world, moves, observer)
		draw(renderer)
		local first = world.last()
		world.pid = 6262
		draw(renderer)
		helpers.assert_eq(first.running, false)
		helpers.assert_eq(observer.watched_pid(), 6262)
		first.notify()
		world.fire()
		helpers.assert_eq(#moves, 0, "a late notification of the previous application moves nothing")
	end)

	case("starts no second observer while the previous one refuses to stop", function(renderer, world, _, observer)
		draw(renderer)
		world.refuse_stop, world.pid = true, 6262
		draw(renderer)
		helpers.assert_eq(#world.observers, 1)
		world.refuse_stop = false
		draw(renderer)
		helpers.assert_eq(observer.watched_pid(), 6262, "it starts once the debt is settled")
	end)

	case("asks a field that refuses the notification once", function(renderer, world, _, observer)
		world.refuse_watch = true
		draw(renderer)
		draw(renderer)
		helpers.assert_eq(#world.observers, 1, "the refusal is remembered for the field")
		helpers.assert_nil(observer.watched_pid())
	end)

	case("ends the watch at the first unanswered read", function(renderer, world, moves, observer)
		draw(renderer)
		world.unanswered = true
		world.last().notify()
		world.fire()
		helpers.assert_eq(#moves, 0)
		helpers.assert_nil(observer.watched_pid(), "an application that stopped answering is not asked again")
	end)
end)
