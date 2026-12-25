--- tests/unit/core/ui/adapters/test_caret_adapter_reports.lua

--- ==============================================================================
--- MODULE: Caret Adapter Edges And Reports
--- DESCRIPTION:
--- Proves the smallest caret boxes that count, the bounds of the two sets of
--- applications already met, what a caret watch leaves behind when it stops, and
--- the lines each adapter writes under its own tag.
---
--- WHY:
--- These lines are the only trace of a tooltip placed at the wrong spot in an
--- application the maintainer does not have, and a flush kept after a stop mutes
--- every later caret move.
--- ==============================================================================

local helpers = require("tests.helpers")

local UNANSWERED = "Messaging failed"
local MODULES = {
	"core.ui.adapters.ax_caret", "core.ui.adapters.ax_caret_observer", "core.ui.adapters.ax_caret_text",
	"core.ui.adapters.ax_web_accessibility", "core.logger.engine.logger", "core.timing.engine.timings",
	"onboarding.adapters.accessibility_permission", "hs.axuielement",
}

--- Runs a scenario over an element whose reads are the entries of f.reads.
local function with_element(body)
	helpers.with_stub_scope(MODULES, function()
		local f = { reads = {}, logs = {}, timers = {}, marked = {}, bundles = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "trace", "done", "debug", "info", "error" }) do
			logger[level] = function(tag, message, ...)
				f.logs[#f.logs + 1] = { level, tag, string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = {
			ms = function() return 40 end, sec = function() return 30 end, count = function() return 3 end,
		}
		package.loaded["onboarding.adapters.accessibility_permission"] = { UNANSWERED_ERROR = UNANSWERED,
			mark_unanswered = function(pid) f.marked[#f.marked + 1] = pid end }
		local function read(_, name, param)
			local value = f.reads[name]
			if type(value) == "function" then return value(param) end
			return value
		end
		f.element = { attributeValue = read, parameterizedAttributeValue = read }
		package.loaded["hs.axuielement"] = {
			systemWideElement = function() return { attributeValue = function() return f.element end } end,
			applicationElementForPID = function() return f.application end,
		}
		_G.hs = {
			timer = {
				absoluteTime = function() return 5e8 end,
				doAfter = function(_, fn)
					local timer = { fn = fn, stop = function() end }
					f.timers[#f.timers + 1] = timer
					return timer
				end,
			},
			axuielement = { observer = { new = function() return f.observer end } },
			application = { applicationForPID = function(pid) return { bundleID = function() return f.bundles[pid] end } end },
		}
		--- The lines of the levels named, "level: text", after proving their tag.
		function f.lines(tag)
			local lines = {}
			for index, line in ipairs(f.logs) do
				helpers.assert_eq(line[2], tag)
				lines[index] = line[1] .. ": " .. line[3]
			end
			f.logs = {}
			return lines
		end
		body(f)
	end)
end

--- An observer that starts.
local function observer()
	local native = { running = false }
	function native:callback(fn) self.notify = fn end
	function native:addWatcher() end
	function native:start() self.running = true end
	function native:isRunning() return self.running end
	function native:stop() self.running = false; return self end
	return native
end

helpers.describe("ax_caret: the smallest boxes and the longest list", function()
	helpers.it("takes a previous character without a width at its own left edge", function()
		with_element(function(f)
			f.reads.AXSelectedTextRange = { location = 4, length = 0 }
			f.reads.AXStringForRange = "a"
			f.reads.AXBoundsForRange = function(range)
				if range.length == 1 and range.location == 3 then return { x = 30, y = 40, h = 18 } end
				return nil
			end
			helpers.assert_eq(require("core.ui.adapters.ax_caret").resolve(nil, 100),
				{ x = 30, y = 40, h = 18, type = "caret" })
		end)
	end)

	helpers.it("takes an insertion line of any height above nothing", function()
		for height, found in pairs({ [0] = false, [0.5] = true, [1] = true }) do
			with_element(function(f)
				f.reads.AXInsertionPointLineNumber = 2
				f.reads.AXRangeForLine = { location = 0, length = 9 }
				f.reads.AXBoundsForRange = { x = 1, y = 2, h = height }
				local anchor = require("core.ui.adapters.ax_caret").resolve(nil, 100)
				helpers.assert_eq(anchor ~= nil, found, tostring(height))
			end)
		end
	end)

	helpers.it("names each application without a caret once, and starts its list again after 64", function()
		with_element(function(f)
			f.reads.AXFrame = { x = 0, y = 0, w = 10, h = 10 }
			local caret = require("core.ui.adapters.ax_caret")
			local function met(first, last)
				for pid = first, last do caret.resolve(pid, 100) end
				return f.lines("ax_caret")
			end
			-- The accessibility switch of each application is asked first and says nothing here.
			local first = met(1, 64)
			helpers.assert_eq(#first, 64)
			helpers.assert_contains(first[1], "PID 1;")
			helpers.assert_eq(met(1, 64), {})
			helpers.assert_eq(#met(65, 128), 64)
			helpers.assert_eq(met(65, 65), {}, "the second list holds as many as the first")
			helpers.assert_eq(#met(129, 129), 1)
			helpers.assert_eq(#met(65, 65), 1)
		end)
	end)
end)

helpers.describe("caret observer: what a stop leaves", function()
	helpers.it("follows the next field after a stop with a move pending, and drops that move", function()
		with_element(function(f)
			local watcher, moves = require("core.ui.adapters.ax_caret_observer"), {}
			local function on_move(pid) moves[#moves + 1] = pid end
			f.observer = observer()
			helpers.assert_eq(watcher.watch(1, f.element, on_move), true)
			f.observer.notify()
			helpers.assert_eq(watcher.stop(), true)
			f.timers[1].fn()
			helpers.assert_eq({ moves, f.lines("ax_caret_observer") }, { {}, { "trace: Watching the caret of PID 1…",
				"done: Caret of PID 1 watched.", "done: Caret observer of PID 1 stopped." } })
			f.observer = observer()
			watcher.watch(2, f.element, on_move)
			f.observer.notify()
			helpers.assert_eq(#f.timers, 2)
			f.timers[2].fn()
			helpers.assert_eq(moves, { 2 })
			helpers.assert_eq(f.lines("ax_caret_observer"),
				{ "trace: Watching the caret of PID 2…", "done: Caret of PID 2 watched." })
		end)
	end)

	helpers.it("reports why an application announces no move", function()
		with_element(function(f)
			local watcher = require("core.ui.adapters.ax_caret_observer")
			local function refusal(pid)
				helpers.assert_eq(watcher.watch(pid, f.element, function() end), false)
				return f.lines("ax_caret_observer")[2]
			end
			helpers.assert_contains(refusal(1), "debug: PID 1 announces no caret move")
			f.logs = {}
			helpers.assert_contains(refusal(2), "no observer was created)")
			f.observer = observer()
			f.observer.start = function() end
			helpers.assert_contains(refusal(3), "the observer did not start")
			helpers.assert_eq(f.marked, {})
			f.observer.start = function() error(UNANSWERED, 0) end
			refusal(4)
			helpers.assert_eq(f.marked, { 4 }, "the native text alone is enough")
		end)
	end)

	helpers.it("says what a watch needs", function()
		with_element(function()
			local ok, err = pcall(require("core.ui.adapters.ax_caret_observer").watch, nil, {}, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "a caret watch needs a process, an element and a listener")
		end)
	end)
end)

helpers.describe("caret text and web content", function()
	helpers.it("reads the text by its range and says that one character was left out", function()
		with_element(function(f)
			f.reads.AXSelectedTextRange, f.reads.AXNumberOfCharacters = { location = 3, length = 0 }, 3
			f.reads.AXStringForRange = "bc"
			helpers.assert_eq(require("core.ui.adapters.ax_caret_text").read(2),
				{ selected = false, before = "bc", after = "", cut_before = true, cut_after = false })
		end)
	end)

	helpers.it("turns the tree on through a native element, naming the application", function()
		with_element(function(f)
			local asked = {}
			local native = debug.upvalueid(function() return asked end, 1)
			local previous = debug.getmetatable(native)
			debug.setmetatable(native, { __index = { setAttributeValue = function(self, name)
				asked[#asked + 1] = name
				return self
			end } })
			f.application, f.bundles[7] = native, "com.example.Notes"
			local switch = require("core.ui.adapters.ax_web_accessibility")
			local ok, err = pcall(function()
				helpers.assert_eq({ switch.ensure(7, UNANSWERED), switch.ensure(8, UNANSWERED) }, { "manual", "manual" })
				helpers.assert_eq(#asked, 2)
				local lines = f.lines("ax_web_accessibility")
				helpers.assert_contains(lines[1], "tree of com.example.Notes turned on")
				helpers.assert_contains(lines[2], "tree of 8 turned on")
				-- Three applications fill the set: the fourth starts it again, itself in it.
				for pid = 9, 12 do switch.ensure(pid, UNANSWERED) end
				helpers.assert_eq(switch.ensure(10, UNANSWERED), "asked_before")
			end)
			debug.setmetatable(native, previous)
			if not ok then error(err, 0) end
		end)
	end)
end)

return true
