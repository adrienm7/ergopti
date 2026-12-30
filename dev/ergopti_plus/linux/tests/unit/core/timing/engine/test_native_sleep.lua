--- tests/unit/core/timing/engine/test_native_sleep.lua

--- ==============================================================================
--- MODULE: Native Interruptible Sleep Tests
--- DESCRIPTION:
--- The binding turns seconds into a timespec, resumes what an interrupted
--- nanosleep left and refuses everything else. The kernel is replaced at the
--- FFI module the caller passes in, which keeps every wait instantaneous.
--- ==============================================================================

local helpers = require("tests.helpers")
local NativeSleep = require("core.timing.engine.native_sleep")
local NumberPolicy = require("core.text.engine.number_policy")

local EINTR, EINVAL, EFAULT = 4, 22, 14

--- An FFI module whose nanosleep follows a script.
--- @param answers table[] One { result, errno, left_sec, left_nsec } per call; a call beyond the script raises.
--- @return table ffi, table calls The { sec, nsec } each call asked for.
local function kernel(answers)
	local calls, errno = {}, 0
	local ffi = {
		cdef = function() end,
		new = function(ctype)
			assert(ctype == "struct timespec[1]", "unexpected allocation " .. tostring(ctype))
			return { [0] = { tv_sec = 0, tv_nsec = 0 } }
		end,
		errno = function() return errno end,
		C = {},
	}
	ffi.C.nanosleep = function(request, remaining)
		calls[#calls + 1] = { request[0].tv_sec, request[0].tv_nsec }
		local answer = assert(answers[#calls], "nanosleep called after the wait was over")
		errno = answer[2] or 0
		remaining[0].tv_sec, remaining[0].tv_nsec = answer[3] or 0, answer[4] or 0
		return answer[1]
	end
	return ffi, calls
end

helpers.describe("native sleep", function()
	helpers.it("splits the duration into whole seconds and nanoseconds", function()
		for _, case in ipairs({
			{ 0, 0, 0 }, { 0.5, 0, 500000000 }, { 1, 1, 0 }, { 2.25, 2, 250000000 }, { 0.001, 0, 1000000 },
			-- The kernel refuses a nanosecond field that reaches a whole second.
			{ 1 - 1e-10, 0, 999999999 },
		}) do
			local ffi, calls = kernel({ { 0 } })
			NativeSleep.bind(ffi)(case[1])
			helpers.assert_eq(calls, { { case[2], case[3] } }, case[1] .. " s")
		end
	end)

	helpers.it("resumes only the remainder after each interruption", function()
		local ffi, calls = kernel({ { -1, EINTR, 2, 700 }, { -1, EINTR, 0, 30 }, { 0 } })
		NativeSleep.bind(ffi)(3.5)
		helpers.assert_eq(calls, { { 3, 500000000 }, { 2, 700 }, { 0, 30 } })
	end)

	helpers.it("raises on any other refusal, naming its errno, without a retry", function()
		for _, code in ipairs({ EINVAL, EFAULT, EINTR - 1, EINTR + 1 }) do
			local ffi, calls = kernel({ { -1, code } })
			local ok, failure = pcall(NativeSleep.bind(ffi), 1)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(failure, "nanosleep failed (errno " .. code .. ")")
			helpers.assert_eq(#calls, 1)
		end
	end)

	helpers.it("refuses a duration no native timer can hold before it reaches the kernel", function()
		local ceiling_s = NumberPolicy.MAX_TIMER_DELAY_MS / 1000
		for _, seconds in ipairs({ 0 / 0, math.huge, -math.huge, ceiling_s * 2, "1" }) do
			local ffi, calls = kernel({})
			local ok, failure = pcall(NativeSleep.bind(ffi), seconds)
			helpers.assert_eq(ok, false)
			-- No position prefix: the message is what callers log.
			helpers.assert_eq(failure:sub(1, 18), "nanosleep refused:")
			helpers.assert_contains(failure, tostring(seconds) .. " s is not finite or exceeds the timer ceiling")
			helpers.assert_eq(calls, {})
		end
	end)

	helpers.it("binds nothing without an FFI module", function()
		for _, value in ipairs({ false, "ffi", 1 }) do helpers.assert_eq(NativeSleep.bind(value), nil) end
		helpers.assert_eq(NativeSleep.bind(nil), nil)
	end)

	helpers.it("binds over a declaration another module already made, not over a broken one", function()
		local ffi, calls
		for _, message in ipairs({ "attempt to redefine 'timespec' at line 1", "redefinition of 'timespec'" }) do
			ffi, calls = kernel({ { 0 } })
			ffi.cdef = function() error(message, 0) end
			NativeSleep.bind(ffi)(1)
			helpers.assert_eq(#calls, 1, "a declared nanosleep is usable")
		end
		ffi.cdef = function() error("declaration specifier expected") end
		helpers.assert_eq(NativeSleep.bind(ffi), nil)
	end)

	helpers.it("declares the types and the function the wait uses", function()
		-- The real FFI accepts the declaration and the real kernel the call.
		local ok, ffi = pcall(require, "ffi")
		helpers.assert_eq(ok, true)
		local sleep = NativeSleep.bind(ffi)
		helpers.assert_eq(type(sleep), "function")
		helpers.assert_eq(select("#", sleep(0)), 0)
		helpers.assert_eq(ffi.sizeof("struct timespec"), 2 * ffi.sizeof("long"))
	end)
end)
