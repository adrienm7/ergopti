--- tests/unit/layouts/adapters/test_group_worker_without_display.lua

--- ==============================================================================
--- MODULE: X11 Group Worker Without A Display
--- DESCRIPTION:
--- XOpenDisplay answers NULL when no X server can be reached. NULL is a true
--- value in LuaJIT, so the worker went on and locked the group of no display.
--- ==============================================================================

local helpers = require("tests.helpers")
if not pcall(require, "ffi") then return end
local real = require("ffi")

helpers.describe("X11 group worker: no display", function()
	helpers.it("(null-pointer-refusal) refuses before it touches the keyboard", function()
		local calls = {}
		local library = setmetatable({ XOpenDisplay = function() return real.cast("void *", 0) end }, { __index = function(_, name)
			return function() calls[#calls + 1] = name; return 1 end
		end })
		local restore = helpers.keep_loaded({ "ffi" })
		package.loaded.ffi = setmetatable({ cdef = function() end, load = function() return library end,
			C = { prctl = function() return 0 end, getppid = function() return 42 end } }, { __index = real })
		local loaded, worker = pcall(helpers.fresh_module, "layouts.adapters.input_source_group_worker")
		restore()
		assert(loaded, worker)
		local ok, reason = pcall(worker.run, { "42", "libX11.so.6" })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(reason), "X display unavailable")
		helpers.assert_eq(calls, {})
	end)
end)
