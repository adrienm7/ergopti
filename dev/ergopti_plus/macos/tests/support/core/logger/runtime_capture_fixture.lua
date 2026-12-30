--- tests/support/core/logger/runtime_capture_fixture.lua

--- ==============================================================================
--- MODULE: Logger Runtime Capture Fixture
--- DESCRIPTION:
--- Installs the runtime capture of the real logger over scripted timers, shell,
--- clock, heap and files, so a hold of any length takes no time to test.
--- ==============================================================================

local helpers = require("tests.helpers")

local MS = 1000000
local OWNERS = {
	"core.logger.engine.logger", "core.logger.engine", "core.logger.adapters.log_transport",
	"metrics.engine.perf.phase_stats", "hs", "tests.stubs.hs",
}

--- Replaces the phase statistics and the transport by recorders.
--- @param f table The fixture that keeps what they received.
local function install_doubles(f)
	package.loaded["metrics.engine.perf.phase_stats"] = {
		count = function(name) f.phases[#f.phases + 1] = name end,
		add = function(name, ns) f.phases[#f.phases + 1] = { name, ns / MS } end,
		recent_since = function(since) f.asked_since = since return f.recent end,
	}
	package.loaded["core.logger.adapters.log_transport"] = {
		start = function() return true end,
		enqueue = function(line, variant)
			if f.enqueue then return f.enqueue() end
			f.enqueued[#f.enqueued + 1] = variant .. " " .. line:sub(25)
			return {}
		end,
		status = function() return {} end,
	}
end

--- Builds the native table the capture patches.
--- @param f table The fixture that keeps what it received.
--- @return table native
local function native_table(f)
	-- Each native constructor records its arguments and answers its own handle.
	local function constructor(name)
		return function(...)
			f.built[#f.built + 1] = { name = name, ... }
			return "handle " .. name, name
		end
	end
	return {
		fs = {}, timer = {
			absoluteTime = function() return f.clock and f.clock() or f.now end,
			doAfter = constructor("doAfter"), new = constructor("new"), doEvery = constructor("doEvery"),
			delayed = { new = constructor("delayed") },
		},
		execute = function(...)
			f.executed = { ... }
			f.now = f.now + 45 * MS
			return "out", nil, "exit", 3
		end,
	}
end

--- Installs the capture of the real logger over scripted native constructors.
--- @param callback function Receives the logger and the fixture.
--- @param prepare function|nil Changes the native table before the capture is installed; its
---   initial_level field selects the log level of the installation.
local function with_capture(callback, prepare)
	helpers.with_stub_scope(OWNERS, function()
		local f = { now = 5000 * MS, heap_kb = 2048, lines = {}, phases = {}, built = {}, printed = {}, writes = {},
			enqueued = {} }
		install_doubles(f)
		local logger = helpers.load_with_stubs("core.logger.engine.logger")
		local native = native_table(f)
		if prepare then prepare(native) end
		_G.hs = native
		local original = { print = _G.print, collect = _G.collectgarbage, open = io.open }
		_G.print = function(...) f.printed[#f.printed + 1] = table.pack(...) end
		_G.collectgarbage = function(option)
			assert(option == "count", "the capture only measures the heap")
			return f.heap_kb
		end
		io.open = function()
			return {
				write = function(self, text) f.writes[#f.writes + 1] = text return self end,
				flush = function(self) return self end, close = function() return true end,
			}
		end
		f.timer = native.timer
		f.native = native
		f.collect = original.collect
		--- Runs a callback through a guarded doAfter, holding the thread hold_ms.
		function f.hold(hold_ms, callback_fn)
			local fn = callback_fn or function() end
			f.timer.doAfter(0, function(...)
				f.now = f.now + math.floor(hold_ms * MS)
				return fn(...)
			end)
			f.built[#f.built][2]()
		end
		--- Takes the lines written so far.
		function f.take()
			local taken = f.lines
			f.lines = {}
			return taken
		end
		local ok, err = xpcall(function()
			logger.set_level(native.initial_level or "DEBUG")
			logger.set_sink(function(line) f.lines[#f.lines + 1] = line:sub(25) end)
			logger.install_runtime_error_capture()
			f.installed = f.take()
			f.printed = {}
			callback(logger, f)
		end, debug.traceback)
		_G.print, _G.collectgarbage, io.open = original.print, original.collect, original.open
		if not ok then error(err, 0) end
	end)
end

return { with_capture = with_capture, MS = MS }
