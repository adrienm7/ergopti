--- tests/unit/core/lifecycle/runtime/test_libuv_receipts.lua

--- ==============================================================================
--- MODULE: Native Libuv Receipts
--- DESCRIPTION:
--- How the driver reads two native answers: the exit code and signal of a child,
--- and the acceptance or absence of a signalled process group. The backend is
--- always a double: no real process is signalled here.
--- ==============================================================================

local helpers = require("tests.helpers")
local Exit = require("core.lifecycle.engine.shutdown.libuv_exit")
local Group = require("core.lifecycle.engine.libuv_process_group")

helpers.describe("libuv exit status", function()
	helpers.it("reports the code of an ordinary exit and a non-zero status otherwise", function()
		for _, case in ipairs({
			{ 0, 0, 0 }, { 3, 0, 3 }, { 0, nil, 0 },
			{ 0, 1, 129 }, { 0, 15, 143 }, { 5, 9, 137 }, { nil, 15, 143 },
			{ nil, 0, -1 }, { "unknown", nil, -1 },
		}) do
			helpers.assert_eq(Exit.status(case[1], case[2]), case[3],
				"code " .. tostring(case[1]) .. ", signal " .. tostring(case[2]))
		end
	end)
end)

helpers.describe("libuv process group", function()
	--- A backend answering each kill in turn, as luv does: 0, or nil, message, code.
	--- @param answers table[] One { accepted, message, code } or { raises = true } per call.
	--- @return table backend
	--- @return table calls { { pid, signal } }
	local function backend(answers)
		local calls = {}
		return { kill = function(pid, signal)
			calls[#calls + 1] = { pid, signal }
			local answer = assert(answers[#calls], "unexpected signal")
			if answer.raises then error("refused") end
			return answer[1], answer[2], answer[3]
		end }, calls
	end
	local ACCEPTED, ABSENT = { 0 }, { nil, "ESRCH: no such process", "ESRCH" }
	local DENIED, RAISED = { nil, "EPERM: denied", "EPERM" }, { raises = true }

	helpers.it("signals the whole group and tells acceptance, absence and refusal apart", function()
		for label, case in pairs({
			accepted = { ACCEPTED, true, false }, absent = { ABSENT, true, true },
			denied = { DENIED, false, false }, raised = { RAISED, false, false },
			["false receipt"] = { { false, "refused", "ESRCH" }, false, false },
		}) do
			local native, calls = backend({ case[1] })
			helpers.assert_eq({ Group.signal(native, 40, "sigterm") }, { case[2], case[3] }, label)
			helpers.assert_eq(calls, { { -40, "sigterm" } }, "a negative pid names the group")
		end
	end)

	helpers.it("accepts the lowest group leader", function()
		local native, calls = backend({ ACCEPTED })
		helpers.assert_eq({ Group.signal(native, 1, "sigterm") }, { true, false })
		helpers.assert_eq(calls, { { -1, "sigterm" } })
	end)

	helpers.it("sends nothing without a native binding and a whole positive pid", function()
		-- kill(0) and kill of a fraction would reach another group than the owned one.
		for _, pid in ipairs({ 0, -40, 40.5, 0.5, "40", false }) do
			local native, calls = backend({ ACCEPTED })
			helpers.assert_eq({ Group.signal(native, pid, "sigterm") }, { false, false }, tostring(pid))
			helpers.assert_eq(calls, {}, tostring(pid))
		end
		helpers.assert_eq({ Group.signal(nil, 40, "sigterm") }, { false, false })
		helpers.assert_eq({ Group.signal({}, 40, "sigterm") }, { false, false })
	end)

	helpers.it("forces the exit of descendants only after an accepted request", function()
		local both = { { -40, "sigterm" }, { -40, "sigkill" } }
		for label, case in pairs({
			accepted = { { ACCEPTED, ACCEPTED }, true, both },
			["gone in between"] = { { ACCEPTED, ABSENT }, true, both },
			["force denied"] = { { ACCEPTED, DENIED }, false, both },
			["already absent"] = { { ABSENT }, true, { both[1] } },
			denied = { { DENIED }, false, { both[1] } },
		}) do
			local native, calls = backend(case[1])
			helpers.assert_eq({ Group.terminate(native, 40) }, { case[2] }, label)
			helpers.assert_eq(calls, case[3], label)
		end
	end)
end)
