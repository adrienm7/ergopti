--- tests/unit/platform/input/keyboard/test_event_tap_gate_reports.lua

--- ==============================================================================
--- MODULE: Event Tap Gate Report Tests
--- DESCRIPTION:
--- What the gate answers its owners and writes in the log: how many taps moved,
--- why one did not, and what it refuses. The taps are native doubles.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

local GATE = "keyboard.adapters.event_tap_gate"
local WAITING = "Event taps wait for the Accessibility permission (%s); %d released."

--- One native tap double; its flags say what macOS refuses.
local function native_tap(name, started)
	local native = { name = name, enabled = false }
	function native:start()
		if self.start_error then error(self.start_error, 0) end
		if not self.refuses_start then
			self.enabled = true
			started[#started + 1] = self.name
		end
		return self
	end
	function native:stop()
		if self.stop_error then error(self.stop_error, 0) end
		if self.stop_answer ~= nil then return self.stop_answer end
		self.enabled = false
		return self
	end
	function native:isEnabled()
		if self.state_error then error(self.state_error, 0) end
		return self.enabled
	end
	return native
end

--- Runs `body` over a newly loaded gate, never reset by a test.
--- @param body function body(gate, logger, mac): mac.tap(name, options) answers tap, native.
local function with_gate(body)
	local mac = { started = {} }
	local hs_double = { eventtap = { new = function(types)
		mac.native = native_tap(types.name, mac.started)
		return mac.native
	end } }
	World.with_adapter(GATE, { hs = hs_double }, function(gate, logger)
		function mac.tap(name, options)
			local tap = gate.new({ name = name }, function() end, options)
			return tap, mac.native
		end
		mac.hs = hs_double
		body(gate, logger, mac)
	end)
end

local function line(level, text, ...)
	return { level = level, tag = "keyboard.event_tap_gate", text = string.format(text, ...) }
end

helpers.describe("event tap gate: closing (event-tap-gate-reports)", function()
	helpers.it("counts the taps it released and closes once", function()
		with_gate(function(gate, logger, mac)
			local heard = {}
			gate.on_change("reader", function(open) heard[#heard + 1] = open end)
			helpers.assert_eq(gate.is_open(), true)
			for _, name in ipairs({ "keys", "clicks" }) do mac.tap(name):start() end
			mac.tap("never started")
			helpers.assert_eq(gate.close("removed"), true)
			helpers.assert_eq(gate.is_open(), false)
			helpers.assert_eq(gate.close("again"), false)
			helpers.assert_eq(logger.lines, { line("warn", WAITING, "removed", 2) })
			helpers.assert_eq(heard, { false }, "a gate already closed tells nobody again")
		end)
	end)

	helpers.it("reports each tap macOS did not release, and counts the others", function()
		with_gate(function(gate, logger, mac)
			local raising, native_raising = mac.tap("raising")
			local kept, native_kept = mac.tap("kept")
			raising:start(); kept:start(); mac.tap("free"):start()
			native_raising.stop_error, native_kept.stop_answer = "stop raised", "still held"
			gate.close("removed")
			helpers.assert_eq(logger.lines, {
				line("error", "An event tap could not be released: stop raised."),
				line("error", "An event tap could not be released: still held."),
				line("warn", WAITING, "removed", 1),
			})
		end)
	end)

	helpers.it("does not trust a stop that raised after the tap went down", function()
		with_gate(function(gate, logger, mac)
			local tap, native = mac.tap("keys")
			tap:start()
			native.enabled, native.stop_error = false, "lost"
			gate.close("removed")
			helpers.assert_eq(logger.lines, {
				line("error", "An event tap could not be released: lost."), line("warn", WAITING, "removed", 0),
			})
		end)
	end)

	helpers.it("records the starts meanwhile and answers the tap to its owner", function()
		with_gate(function(gate, _, mac)
			gate.close("boot")
			local idle, native_idle = mac.tap("idle")
			local asked, native_asked = mac.tap("asked")
			helpers.assert_eq(idle:isEnabled(), false, "nobody asked for it")
			helpers.assert_true(rawequal(asked:start(), asked), "a recorded start answers as a native one")
			helpers.assert_eq(asked:isEnabled(), true)
			helpers.assert_eq(native_asked.enabled, false)
			gate.open("granted")
			helpers.assert_eq(native_asked.enabled, true)
			helpers.assert_eq(native_idle.enabled, false)
		end)
	end)

	helpers.it("ends a tap that serves one action, and keeps one with other options", function()
		with_gate(function(gate, _, mac)
			local click, native_click = mac.tap("click", { waits = false })
			click:start()
			local rows = { { "waits", { waits = true } }, { "no choice", {} }, { "no table", "late" } }
			local natives = {}
			for index, row in ipairs(rows) do
				local tap, native = mac.tap(row[1], row[2])
				tap:start()
				natives[index] = native
			end
			gate.close("removed")
			helpers.assert_eq(native_click.enabled, false)
			gate.open("granted")
			helpers.assert_eq(native_click.enabled, false)
			for index, native in ipairs(natives) do helpers.assert_eq(native.enabled, true, rows[index][1]) end
		end)
	end)
end)

helpers.describe("event tap gate: opening (event-tap-gate-reports)", function()
	helpers.it("starts many taps in the order they were asked for", function()
		with_gate(function(gate, logger, mac)
			gate.close("boot")
			local taps, expected = {}, {}
			for index = 1, 60 do taps[index] = mac.tap("tap " .. index) end
			-- 7 and 60 share no factor, so this visits every tap once, out of order.
			for step = 0, 59 do
				local index = step * 7 % 60 + 1
				taps[index]:start()
				expected[#expected + 1] = "tap " .. index
			end
			helpers.assert_eq(gate.open("granted"), true)
			helpers.assert_eq(mac.started, expected)
			helpers.assert_eq(logger.lines[2], line("info", "Event taps started (granted): 60 of 60."))
			helpers.assert_eq(#logger.lines, 2)
		end)
	end)

	helpers.it("names why a tap did not start, then tries it again", function()
		with_gate(function(gate, logger, mac)
			local heard = {}
			gate.on_change("reader", function(open) heard[#heard + 1] = open end)
			gate.close("boot")
			local raising, native_raising = mac.tap("raising")
			local refused, native_refused = mac.tap("refused")
			local running = mac.tap("running")
			raising:start(); refused:start(); running:start()
			native_raising.start_error, native_refused.refuses_start = "start raised", true
			helpers.assert_eq(gate.retry_refused(), 0, "nothing is tried while the gate is closed")
			helpers.assert_eq(gate.open("granted"), true)
			helpers.assert_eq(gate.open("again"), false)
			helpers.assert_eq(heard, { false, true })
			local again = "An event tap did not start after the grant (%s); it is tried again."
			helpers.assert_eq({ table.unpack(logger.lines, 2) }, {
				line("error", again, "start raised"), line("error", again, "macOS did not enable it"),
				line("info", "Event taps started (granted): 1 of 3."),
			})
			helpers.assert_eq(gate.retry_refused(), 2)
			helpers.assert_eq(#logger.lines, 4, "a tap still refused is not reported again")
			native_raising.start_error = nil
			helpers.assert_eq(gate.retry_refused(), 1)
			helpers.assert_eq(mac.started, { "running", "raising" }, "a tap that runs is not started again")
			helpers.assert_eq({ table.unpack(logger.lines, 5) },
				{ line("info", "An event tap refused at the grant now runs.") })
			native_refused.enabled = true
			helpers.assert_eq(gate.retry_refused(), 0)
			helpers.assert_eq(#mac.started, 2, "a tap macOS enabled meanwhile needs no start")
			helpers.assert_eq(#logger.lines, 6)
			helpers.assert_eq(gate.retry_refused(), 0)
			helpers.assert_eq(#logger.lines, 6, "each recovery is reported once")
		end)
	end)

	helpers.it("asks nothing of a closed gate's refused taps", function()
		with_gate(function(gate, _, mac)
			gate.close("boot")
			local tap, native = mac.tap("keys")
			tap:start()
			native.refuses_start = true
			gate.open("granted")
			gate.close("removed")
			native.refuses_start = false
			helpers.assert_eq(gate.retry_refused(), 0)
			helpers.assert_eq(native.enabled, false, "the permission is missing again")
		end)
	end)

	helpers.it("counts a tap whose state cannot be read as not started", function()
		with_gate(function(gate, logger, mac)
			gate.close("boot")
			local tap, native = mac.tap("keys")
			tap:start()
			native.state_error = "gone"
			gate.open("granted")
			helpers.assert_eq(logger.lines[3], line("info", "Event taps started (granted): 0 of 1."))
			helpers.assert_eq(gate.retry_refused(), 1)
		end)
	end)
end)

helpers.describe("event tap gate: its contract (event-tap-gate-reports)", function()
	helpers.it("hands the owner a native answer that is not the tap", function()
		with_gate(function(_, _, mac)
			local tap, native = mac.tap("keys")
			native.stop_answer = "refused"
			helpers.assert_eq(tap:stop(), "refused")
			native.start = function() return "not started" end
			helpers.assert_eq(tap:start(), "not started")
		end)
	end)

	helpers.it("gates a native userdata as it does a table", function()
		with_gate(function(gate, _, mac)
			local native = io.tmpfile()
			local file_metatable, enabled = debug.getmetatable(native), false
			debug.setmetatable(native, { __index = {
				start = function(self) enabled = true; return self end,
				stop = function(self) enabled = false; return self end,
				isEnabled = function() return enabled end,
			} })
			mac.hs.eventtap.new = function() return native end
			local tap = gate.new({}, function() end)
			tap:start()
			helpers.assert_eq(enabled, true)
			gate.close("removed")
			helpers.assert_eq(enabled, false, "a live tap could hold the user's keys")
			debug.setmetatable(native, file_metatable)
			native:close()
		end)
	end)
end)

helpers.describe("event tap gate: its listeners and records (event-tap-gate-reports)", function()
	helpers.it("never keeps a dropped tap, from the first load on", function()
		with_gate(function(gate, logger, mac)
			gate.close("boot")
			local weak = setmetatable({ (mac.tap("dropped")) }, { __mode = "v" })
			weak[1]:start()
			collectgarbage(); collectgarbage()
			helpers.assert_nil(weak[1])
			gate.open("granted")
			helpers.assert_eq(logger.lines[2], line("info", "Event taps started (granted): 0 of 0."))
		end)
	end)

	helpers.it("reports a listener that raises and still calls the others in order", function()
		with_gate(function(gate, logger)
			local heard = {}
			gate.on_change("first", function(open) heard[#heard + 1] = "first " .. tostring(open) end)
			gate.on_change("broken", function() error("listener raised") end)
			gate.on_change("last", function(open) heard[#heard + 1] = "last " .. tostring(open) end)
			gate.close("removed")
			helpers.assert_eq(heard, { "first false", "last false" })
			helpers.assert_eq(#logger.lines, 2)
			local report = logger.lines[2]
			helpers.assert_eq({ report.level, report.tag }, { "error", "keyboard.event_tap_gate" })
			helpers.assert_contains(report.text, "Event tap gate listener 'broken' failed: ")
			helpers.assert_contains(report.text, "listener raised")
			helpers.assert_contains(report.text, "stack traceback")
		end)
	end)

	helpers.it("refuses a listener without a name or a callback", function()
		with_gate(function(gate)
			local function callback() end
			local rows = {
				{ nil, callback, "a listener name" }, { 7, callback, "a listener name" },
				{ "", callback, "a listener name" }, { "reader", nil, "a callback" }, { "reader", "call", "a callback" },
			}
			for index, row in ipairs(rows) do
				local ok, detail = pcall(gate.on_change, row[1], row[2])
				helpers.assert_eq(ok, false, "case " .. index)
				helpers.assert_contains(tostring(detail), "event_tap_gate.on_change needs " .. row[3])
			end
		end)
	end)

	helpers.it("forgets its taps and listeners on a test reset", function()
		with_gate(function(gate, logger, mac)
			local heard = 0
			gate.on_change("reader", function() heard = heard + 1 end)
			local tap = mac.tap("keys")
			tap:start()
			gate.close("removed")
			gate._reset_for_test()
			helpers.assert_eq(gate.is_open(), true)
			gate.close("again")
			helpers.assert_eq(heard, 1)
			helpers.assert_eq(logger.lines[2], line("warn", WAITING, "again", 0))
			helpers.assert_eq(tap:isEnabled(), true, "its owner still asks for it")
			gate._reset_for_test()
			gate.close("third")
			local dropped = setmetatable({ (mac.tap("dropped")) }, { __mode = "v" })
			collectgarbage(); collectgarbage()
			helpers.assert_nil(dropped[1])
		end)
	end)
end)
