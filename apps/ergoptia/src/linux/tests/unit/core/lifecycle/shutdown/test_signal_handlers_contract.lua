--- tests/unit/core/lifecycle/shutdown/test_signal_handlers_contract.lua

--- ==============================================================================
--- MODULE: Native Signal Ownership Contract
--- DESCRIPTION:
--- Which signals are watched, when a callback may run, and when the handles count
--- as retired: only their own close callbacks settle an installation, a refused
--- step keeps what it acquired reachable, and a stale callback never retires a
--- later installation. The native binding is a double: no signal is sent.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.shutdown.signal_handlers"
local SHIM = "core.logger.engine.shim"

--- Runs a case over a private module and a luv double.
--- @param callback function (signals, native) -> nil. `native` records its calls
---   and answers through `native.answer[name](handle, index)` when set.
local function with_native(callback)
	local native = { handles = {}, touched = {}, answer = {}, errors = 0 }
	--- Records one handle operation and lets the case answer it.
	local function operation(name, default)
		return function(handle, ...)
			native.touched[#native.touched + 1] = name .. " " .. handle.id
			if native.answer[name] then return native.answer[name](handle, ...) end
			return default
		end
	end
	local uv = {
		new_signal = function()
			local index = #native.handles + 1
			if native.answer.new_signal then
				local handle = native.answer.new_signal(index)
				if type(handle) ~= "table" then return handle end
			end
			native.handles[index] = { id = index }
			return native.handles[index]
		end,
		signal_start = function(handle, name, ring)
			if native.answer.signal_start then
				local answer = native.answer.signal_start(handle, ring)
				if answer ~= 0 then return answer end
			end
			handle.name, handle.ring = name, ring
			return 0
		end,
		signal_stop = operation("stop", 0),
		is_closing = operation("closing", false),
		close = function(handle, closed)
			native.touched[#native.touched + 1] = "close " .. handle.id
			handle.closed = closed
		end,
	}
	native.uv = uv
	local restore = helpers.keep_loaded({ "luv", SHIM })
	package.loaded.luv = uv
	local logger = helpers.make_logger_stub()
	logger.error = function() native.errors = native.errors + 1 end
	package.loaded[SHIM] = logger
	local ok, detail = pcall(function() callback(helpers.fresh_module(MODULE), native) end)
	restore()
	if not ok then error(detail, 0) end
end

local function ignore() end
local CALLBACKS = { on_term = ignore, on_hup = ignore }

helpers.describe("signal handlers: WebKit reservation", function()
	--- Reserves through an FFI double that refuses an undeclared function.
	--- @param status number What setenv answers.
	--- @return boolean reserved
	--- @return string|nil detail
	--- @return table calls
	local function reserve(status)
		local calls, declared = {}, ""
		local restore = helpers.keep_loaded({ "ffi" })
		package.loaded.ffi = { cdef = function(text) declared = declared .. text end, C = {
			setenv = function(...)
				assert(declared:find("int setenv(", 1, true), "setenv was not declared")
				calls[#calls + 1] = { ... }
				return status
			end,
		} }
		local ok, reserved, detail = pcall(helpers.fresh_module(MODULE).reserve_webkit_gc_signal)
		restore()
		if not ok then error(reserved, 0) end
		return reserved, detail, calls
	end

	helpers.it("overwrites the collector's variable with SIGUSR2", function()
		local constants = require("luv").constants
		local reserved, _, calls = reserve(0)
		helpers.assert_eq(reserved, true)
		helpers.assert_eq(calls, { { "JSC_SIGNAL_FOR_GC", tostring(constants.SIGUSR2), 1 } })
		helpers.assert_eq(helpers.fresh_module(MODULE).RELOAD_SIGNAL, constants.SIGUSR1, "the reload signal the tool sends")
	end)

	helpers.it("refuses when the native write fails, raises or does not exist", function()
		local reserved, detail = reserve(-1)
		helpers.assert_eq(reserved, false)
		helpers.assert_contains(detail, "could not be reserved")
		helpers.assert_eq((helpers.fresh_module(MODULE).reserve_webkit_gc_signal(function() error("refused") end)), false)
		local restore, preload = helpers.keep_loaded({ "ffi" }), package.preload.ffi
		package.loaded.ffi = nil
		package.preload.ffi = function() error("no FFI") end
		local ok, without, why = pcall(helpers.fresh_module(MODULE).reserve_webkit_gc_signal)
		restore()
		package.preload.ffi = preload
		helpers.assert_eq({ ok, without }, { true, false })
		helpers.assert_contains(why, "FFI")
	end)
end)

helpers.describe("signal handlers: admission", function()
	helpers.it("rings each callback with its own signal number", function()
		with_native(function(signals, native)
			local rung = {}
			local function ring(label) return function(number) rung[#rung + 1] = label .. number end end
			helpers.assert_eq({ signals.start({ on_term = ring("term "), on_hup = ring("hup "), on_usr1 = ring("reload ") }) }, { true })
			local names = {}
			for index, handle in ipairs(native.handles) do names[index] = handle.name; handle.ring() end
			helpers.assert_eq(names, { "sigint", "sigterm", "sighup", "sigusr1" })
			helpers.assert_eq(rung, { "term 2", "term 15", "hup 1", "reload 10" })
			helpers.assert_eq({ signals.is_settled(), native.errors }, { false, 0 })
		end)
	end)

	helpers.it("watches no reload signal without a reload callback", function()
		with_native(function(signals, native)
			helpers.assert_eq(signals.start(CALLBACKS), true)
			helpers.assert_eq(#native.handles, 3)
		end)
	end)

	helpers.it("refuses incomplete callbacks and acquires nothing", function()
		with_native(function(signals, native)
			for _, opts in ipairs({ false, {}, { on_term = ignore }, { on_hup = ignore },
				{ on_term = ignore, on_hup = ignore, on_usr1 = 7 } }) do
				local admitted, why = signals.start(opts)
				helpers.assert_eq(admitted, false)
				helpers.assert_contains(why, "incomplete")
			end
			helpers.assert_eq({ #native.handles, signals.is_settled() }, { 0, true })
		end)
	end)

	helpers.it("refuses a binding that lacks a signal function, and names it", function()
		for _, name in ipairs({ "new_signal", "signal_start", "signal_stop", "is_closing", "close" }) do
			with_native(function(signals, native)
				native.uv[name] = nil
				local admitted, why = signals.start(CALLBACKS)
				helpers.assert_eq({ admitted, signals.is_settled() }, { false, true }, name)
				helpers.assert_contains(why, "unavailable: " .. name)
			end)
		end
	end)

	helpers.it("refuses a missing or malformed binding", function()
		for label, loader in pairs({ missing = function() error("no luv") end, malformed = function() return true end,
			raising = function() error({}) end }) do
			with_native(function(signals)
				local preload = package.preload.luv
				package.loaded.luv, package.preload.luv = nil, loader
				local admitted, why = signals.start(CALLBACKS)
				package.preload.luv = preload
				helpers.assert_eq({ admitted, signals.is_settled() }, { false, true }, label)
				helpers.assert_contains(why, "support is unavailable", label)
			end)
		end
	end)
end)

helpers.describe("signal handlers: delivery", function()
	helpers.it("delivers nothing before the whole set is watched, nor after the stop", function()
		with_native(function(signals, native)
			local rung = 0
			local function count() rung = rung + 1 end
			native.answer.signal_start = function(_, ring) ring(); return 0 end
			helpers.assert_eq(signals.start({ on_term = count, on_hup = count }), true)
			helpers.assert_eq(rung, 0, "a signal during the installation")
			signals.stop()
			for _, handle in ipairs(native.handles) do handle.ring() end
			helpers.assert_eq(rung, 0, "a signal while the handles retire")
		end)
	end)

	helpers.it("contains a raising callback and reports it once", function()
		with_native(function(signals, native)
			signals.start({ on_term = function() error("refused") end, on_hup = ignore })
			helpers.assert_eq(pcall(native.handles[1].ring), true, "the event loop never sees the error")
			helpers.assert_eq(native.errors, 1)
		end)
	end)
end)

helpers.describe("signal handlers: refused installation", function()
	helpers.it("retires what it acquired when a handle is refused", function()
		for label, refusal in pairs({ ["nil"] = function() return nil end, ["false"] = function() return false end }) do
			with_native(function(signals, native)
				native.answer.new_signal = function(index) if index == 2 then return refusal() end return {} end
				local admitted, why = signals.start(CALLBACKS)
				helpers.assert_eq(admitted, false, label)
				helpers.assert_contains(why, "allocation failed: sigterm")
				helpers.assert_eq(native.touched, { "closing 1", "stop 1", "close 1" })
				helpers.assert_eq(signals.is_settled(), false, "the first handle is still closing")
				native.handles[1].closed()
				helpers.assert_eq(signals.is_settled(), true)
			end)
		end
	end)

	helpers.it("settles at once when the very first handle is refused", function()
		with_native(function(signals, native)
			native.answer.new_signal = function() return nil end
			helpers.assert_eq((signals.start(CALLBACKS)), false)
			helpers.assert_eq(signals.is_settled(), true, "nothing was acquired")
			native.answer.new_signal = nil
			helpers.assert_eq(signals.start(CALLBACKS), true, "a retry is admitted")
		end)
	end)

	helpers.it("keeps an allocation that raised as an unproven claim", function()
		for _, failing in ipairs({ 1, 2 }) do
			with_native(function(signals, native)
				native.answer.new_signal = function(index) if index == failing then error("lost") end return {} end
				helpers.assert_eq((signals.start(CALLBACKS)), false)
				for _, handle in ipairs(native.handles) do handle.closed() end
				helpers.assert_eq({ signals.is_settled(), signals.stop() }, { false, false },
					"nothing proves that the raised allocation " .. failing .. " acquired no handle")
			end)
		end
	end)

	helpers.it("retires every handle when a watch is refused", function()
		for label, refusal in pairs({ ["nil"] = function() return nil end, ["false"] = function() return false end,
			raised = function() error("refused") end }) do
			with_native(function(signals, native)
				native.answer.signal_start = function(handle) if handle.id == 2 then return refusal() end return 0 end
				local admitted, why = signals.start(CALLBACKS)
				helpers.assert_eq(admitted, false, label)
				helpers.assert_contains(why, "activation failed: sigterm")
				helpers.assert_eq({ type(native.handles[1].closed), type(native.handles[2].closed) }, { "function", "function" }, label)
			end)
		end
	end)
end)

helpers.describe("signal handlers: retirement", function()
	helpers.it("is settled when nothing was ever installed", function()
		with_native(function(signals)
			helpers.assert_eq({ signals.is_settled(), signals.stop() }, { true, true })
		end)
	end)

	helpers.it("settles only once every handle confirmed its close", function()
		with_native(function(signals, native)
			signals.start(CALLBACKS)
			helpers.assert_eq(signals.stop(), false, "a requested close is no confirmation")
			for index, handle in ipairs(native.handles) do
				helpers.assert_eq(signals.is_settled(), false, "before close " .. index)
				local refused, why = signals.start(CALLBACKS)
				helpers.assert_eq(refused, false)
				helpers.assert_contains(why, "already owned")
				handle.closed()
			end
			helpers.assert_eq({ signals.is_settled(), signals.stop() }, { true, true })
		end)
	end)

	helpers.it("retries a refused close, and leaves closing and closed handles alone", function()
		with_native(function(signals, native)
			signals.start(CALLBACKS)
			signals.stop()
			native.handles[1].closed()
			native.touched = {}
			native.answer.closing = function(handle)
				if handle.id == 3 then error("no answer") end
				return true
			end
			helpers.assert_eq(signals.stop(), false)
			helpers.assert_eq(native.touched, { "closing 2", "closing 3" },
				"libuv aborts on a stop of a closing watcher, and a closed handle is freed")
			native.answer.closing = nil
			native.touched = {}
			signals.stop()
			helpers.assert_eq(native.touched, { "closing 2", "stop 2", "close 2", "closing 3", "stop 3", "close 3" })
		end)
	end)

	helpers.it("still closes a watcher whose stop raised", function()
		with_native(function(signals, native)
			signals.start(CALLBACKS)
			native.answer.stop = function() error("refused") end
			signals.stop()
			for _, handle in ipairs(native.handles) do handle.closed() end
			helpers.assert_eq(signals.is_settled(), true)
		end)
	end)

	helpers.it("never retires a later installation from a stale close", function()
		with_native(function(signals, native)
			signals.start(CALLBACKS)
			signals.stop()
			local stale = native.handles
			for _, handle in ipairs(stale) do handle.closed() end
			helpers.assert_eq(signals.start(CALLBACKS), true)
			stale[1].closed()
			helpers.assert_eq(signals.is_settled(), false)
		end)
	end)
end)
