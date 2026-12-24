--- tests/support/layouts/adapters/x11_worker_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for the X11 worker children
--- DESCRIPTION:
--- Runs a worker file against a controlled native side: libX11 and the libc
--- calls answer what a case names, and every one of them is recorded in order.
---
--- FEATURES & RATIONALE:
--- 1. The doubles keep the real FFI's rules a case depends on: a function the
---    worker never declared cannot be called, and an absent display is a NULL
---    pointer, which is truthy in Lua although it equals nil.
--- 2. A worker is loaded from its own file, as the daemon starts it, so its
---    command-line half (arg, exit status, standard streams) is driven too.
--- ==============================================================================

local helpers = require("tests.helpers")
local native_ffi = require("ffi")

local M = {}

M.NULL = native_ffi.cast("void *", nil)
M.DISPLAY = "display"
M.PARENT = 4242
M.SONAME = "libX11-test.so.9"

-- What os.exit throws here, so nothing after it runs in the test process.
local EXIT = {}

--- Builds the native double of one case.
--- @param answers table Function name -> fn(...) answering in place of the
---   library; a name left out answers as a healthy native side does.
--- @return table ffi The double of require("ffi").
--- @return table trace One "name arg arg…" line per native call, in order.
function M.native(answers)
	local trace, declared = {}, ""
	local defaults = {
		prctl = function() return 0 end,
		getppid = function() return M.PARENT end,
		XOpenDisplay = function() return M.DISPLAY end,
		XCloseDisplay = function() return 0 end,
		XSync = function() return 0 end,
	}
	local function library(prefix)
		return setmetatable({}, { __index = function(_, name)
			if not declared:find("[%s%*]" .. name .. "%(") then error("undeclared function " .. name, 2) end
			return function(...)
				local words = { prefix .. name }
				for index = 1, select("#", ...) do
					local value = select(index, ...)
					words[#words + 1] = type(value) == "table" and "out" or tostring(value)
				end
				trace[#trace + 1] = table.concat(words, " ")
				local answer = answers[name] or defaults[name]
				if answer == nil then error("the case names no answer for " .. name, 2) end
				return answer(...)
			end
		end })
	end
	local double = {
		C = library("C."),
		cdef = function(text) declared = declared .. text end,
		load = function(soname)
			trace[#trace + 1] = "load " .. soname
			if soname ~= M.SONAME then error(soname .. ": cannot open shared object file", 2) end
			return library("")
		end,
		cast = function(ctype, value) return "(" .. ctype .. ")" .. tostring(value) end,
		new = function(ctype, value)
			-- Poisoned: a field the library did not fill never reads as an answer.
			if ctype == "int[1]" then return { [0] = value or 77 } end
			if ctype == "ErgoptiXkbState[1]" then return { [0] = { group = 77, locked_group = 77 } } end
			if ctype == "XEvent" then return { type = 77 } end
			error("undeclared type " .. ctype, 2)
		end,
	}
	return double, trace
end

--- Loads a worker file as Lua starts it, over a native double.
--- @param name string File name under layouts/adapters.
--- @param double table The require("ffi") double.
--- @param argv any The global `arg` the file sees.
--- @return table|nil module What the file returned; nil when it exited.
--- @return integer|nil status The status it exited with.
function M.start(name, double, argv)
	local chunk = assert(loadfile(helpers.driver_root() .. "/layouts/adapters/" .. name))
	local old_ffi, old_arg, old_exit = package.loaded.ffi, rawget(_G, "arg"), os.exit
	local status
	package.loaded.ffi = double
	rawset(_G, "arg", argv)
	os.exit = function(code)
		status = code
		error(EXIT, 0)
	end
	local ok, result = pcall(chunk)
	package.loaded.ffi, os.exit = old_ffi, old_exit
	rawset(_G, "arg", old_arg)
	if not ok and result ~= EXIT then error(result, 0) end
	return ok and result or nil, status
end

--- Checks that a file only required never runs: no native call, no exit.
--- @param name string Worker file name.
function M.assert_inert(name)
	for label, argv in pairs({
		none = false, number = 5, unnamed = {}, numeric_name = { [0] = 5, M.SONAME },
		other = { [0] = "/driver/ergopti_hotstrings.lua" }, longer = { [0] = "/driver/" .. name .. ".bak" },
	}) do
		local double, trace = M.native({})
		if argv == false then argv = nil end
		local module, status = M.start(name, double, argv)
		helpers.assert_eq(status, nil, label .. ": requiring the file must not exit its caller")
		helpers.assert_eq(trace, {}, label)
		helpers.assert_type(module.run, "function", label)
	end
end

--- Checks that a call is refused with a named reason.
--- @param needle string Text the reason must contain.
--- @param fn function
function M.assert_refused(needle, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "expected a refusal naming " .. needle)
	helpers.assert_contains(tostring(err), needle)
end

M.BINDING = { "C.prctl 1 (unsigned long)9 0 0 0", "C.getppid", "load " .. M.SONAME, "XOpenDisplay nil" }

--- The calls of a run that got past the parent binding.
--- @param rest table The calls after the display was asked for.
--- @return table
function M.after_binding(rest)
	local all = {}
	for _, line in ipairs(M.BINDING) do all[#all + 1] = line end
	for _, line in ipairs(rest) do all[#all + 1] = line end
	return all
end

return M
