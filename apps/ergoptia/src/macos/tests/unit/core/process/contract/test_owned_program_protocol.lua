--- tests/unit/core/process/contract/test_owned_program_protocol.lua

--- ==============================================================================
--- MODULE: Owned Program Protocol
--- DESCRIPTION:
--- Each line the supervisor may write, at its bounds and in its order, and what
--- the owner does with every other one.
---
--- WHY:
--- The lines are the only proof that a program ended with all its children. One
--- read too loosely frees the action while the program still types.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.owned_program_world")

--- Whether a started program settles once these lines came and the helper ended.
local function settles(lines, code)
	local settled, results, log
	World.with(function(f)
		local handle = f.started()
		f.write(lines)
		f.exit(code or 0)
		settled, results, log = handle.isSettled(), f.results, f.take()
	end)
	return settled, results, log
end

helpers.describe("owned program protocol: a normal run", function()
	helpers.it("is activated once, and ends with the status after the helper", function()
		World.with(function(f)
			local handle = f.started()
			local released = {}
			helpers.assert_eq(handle.onSettled(function() released[#released + 1] = #f.results end), true)
			helpers.assert_eq(handle.onSettled("text"), false)
			helpers.assert_eq(f.write("V1 HELD\nV1 AC"), true)
			helpers.assert_eq({ f.took(), f.asked }, { { "set_input ACTIVATE\n" }, 2 })
			f.write("TIVE\nV1 RETIRED 0\n")
			helpers.assert_eq({ handle.isSettled(), handle.hasCleanupDebt(), f.results }, { false, false, {} })
			f.exit(0)
			helpers.assert_eq({ handle.isSettled(), handle.hasCleanupDebt(), released }, { true, false, { 1 } })
			helpers.assert_eq({ f.results[1][1], f.results[1][2], next(f.runner._active_tasks) }, { true, 0, nil })
			f.write("V1 JUNK\n"); f.exit(0); f.native_settled()
			local late = 0
			helpers.assert_eq({ handle.onSettled(function() late = late + 1 end), late }, { true, 1 })
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq({ #f.results, #released, f.took(), f.take() }, { 1, 1, {}, {} })
		end)
	end)

	helpers.it("may end in the last bytes of the helper, and needs no terminal callback", function()
		World.with(function(f)
			local handle = f.spawn({ terminal = "none" })
			handle.start()
			f.write(nil); f.write("")
			f.exit(0, "V1 HELD\nV1 ACTIVE\nV1 RETIRED 3\n", "")
			helpers.assert_eq(handle.isSettled(), true)
		end)
	end)

	helpers.it("is a success only for status 0 of a program that ran", function()
		for _, case in ipairs({ { "V1 HELD\nV1 ACTIVE\nV1 RETIRED 0\n", true, 0 }, { "V1 HELD\nV1 ACTIVE\nV1 RETIRED 1\n", false, 1 },
			{ "V1 HELD\nV1 RETIRED 0\n", false, 0 }, { "V1 REFUSED 22\n", false, nil }, { "V1 HELD\nV1 ACTIVE\nV1 PENDING 4\nV1 RETIRED 0\n", false, 0 } }) do
			local settled, results, log = settles(case[1])
			helpers.assert_eq({ settled, #results, results[1][1], results[1][2] }, { true, 1, case[2], case[3] }, case[1])
			helpers.assert_eq(log, {})
		end
	end)
end)

helpers.describe("owned program protocol: a number", function()
	helpers.it("is taken up to its bound, in one spelling only", function()
		for _, case in ipairs({
			{ "V1 RETIRED 255\n", true }, { "V1 RETIRED 256\n", false }, { "V1 RETIRED 007\n", false }, { "V1 RETIRED -1\n", false },
			{ "V1 REFUSED 2147483647\n", true }, { "V1 REFUSED 2147483648\n", false }, { "V1 REFUSED 01\n", false },
			{ "V1 PENDING 2147483647\nV1 RETIRED 0\n", true }, { "V1 PENDING 2147483648\nV1 RETIRED 0\n", false },
			{ "V1 PENDING 01\nV1 RETIRED 0\n", false }, { "V1 PENDING 99999999999999999999\nV1 RETIRED 0\n", false },
		}) do
			local settled, results, log = settles(case[1])
			helpers.assert_eq({ settled, #results }, { case[2], case[2] and 1 or 0 }, case[1])
			helpers.assert_eq(log, case[2] and {} or { World.REFUSED }, case[1])
		end
	end)
end)

helpers.describe("owned program protocol: any other line", function()
	helpers.it("is refused once, closes the helper's input and never settles", function()
		for _, lines in ipairs({
			"V1 JUNK\n", "\n", "V1 ACTIVE\n", "V1 HELD\nV1 HELD\n", "V1 HELD\nV1 ACTIVE\nV1 ACTIVE\n", "V1 HELD\nV1 REFUSED 5\n",
			"V1 PENDING 1\nV1 REFUSED 5\n", "V1 PENDING 1\nV1 PENDING 1\n", "V1 RETIRED 0\nV1 RETIRED 0\n", "V1 REFUSED 5\nV1 HELD\n", string.rep("x", 65),
		}) do
			World.with(function(f)
				local handle = f.started()
				f.write(lines)
				helpers.assert_eq(f.take(), { World.REFUSED }, lines)
				local closes = 0
				for _, call in ipairs(f.took()) do if call == "close_input" then closes = closes + 1 end end
				helpers.assert_eq(closes >= 1, true, lines)
				helpers.assert_eq(handle.hasCleanupDebt(), true)
				for _, later in ipairs({ "V1", "V1 RETIRED 0\n" }) do
					f.write(later)
					helpers.assert_eq({ f.took(), f.take() }, { { "close_input" }, {} }, "each later text closes it again")
				end
				f.exit(0)
				helpers.assert_eq({ handle.isSettled(), handle.hasCleanupDebt(), f.results }, { false, true, {} }, lines)
			end)
		end
	end)

	helpers.it("is refused before it is logged: a stop asked by the log finds no finished program", function()
		World.with(function(f)
			local handle, asked = f.started(), 0
			require("core.logger.engine.logger").error = function()
				asked = asked + 1
				handle.terminate()
			end
			f.exit(0, "", "")
			f.write("V1 RETIRED 0\nJUNK\n")
			helpers.assert_eq(asked, 1)
			helpers.assert_eq({ #f.results, handle.isSettled(), handle.hasCleanupDebt() }, { 0, false, true })
		end)
	end)

	helpers.it("may be cut short for as long as a line can be", function()
		World.with(function(f)
			local handle = f.started()
			f.write(string.rep("x", 64))
			helpers.assert_eq(f.take(), {})
			f.exit(0)
			helpers.assert_eq(handle.isSettled(), false, "a line not ended is no proof")
		end)
		World.with(function(f)
			f.started()
			f.write("V1 RETIRED 0\nV1")
			f.exit(0)
			helpers.assert_eq({ f.results, f.take() }, { {}, {} })
		end)
	end)

	helpers.it("is an error text of the helper, or an answer that is no text", function()
		for _, write in ipairs({ { "", "warning" }, { 5 }, { "V1 HELD\n", "warning" } }) do
			World.with(function(f)
				local handle = f.started()
				f.write(write[1], write[2])
				helpers.assert_eq({ f.take(), f.took(), handle.hasCleanupDebt() }, { { World.REFUSED }, { "close_input" }, true })
			end)
		end
	end)

	helpers.it("proves nothing when the helper itself failed", function()
		World.with(function(f)
			local handle = f.started()
			f.write("V1 HELD\nV1 ACTIVE\nV1 RETIRED 0\n")
			f.exit(1)
			helpers.assert_eq({ handle.isSettled(), handle.hasCleanupDebt(), f.results }, { false, true, {} })
		end)
	end)
end)

helpers.describe("owned program protocol: before a start", function()
	helpers.it("no line is expected", function()
		for _, line in ipairs({ "V1 HELD\n", "V1 PENDING 1\n", "V1 REFUSED 1\n", "V1 RETIRED 0\n" }) do
			World.with(function(f)
				local handle = f.spawn()
				f.write(line)
				helpers.assert_eq({ f.take(), f.took() }, { { World.REFUSED }, { "terminate" } }, line)
				helpers.assert_eq({ handle.start(), handle.isSettled() }, { false, false })
			end)
		end
	end)

	helpers.it("a line written while the task is built is refused without a task to stop", function()
		World.with(function(f)
			f.on.transport = function(raw) f.write("V1 HELD\n"); return raw end
			local handle = f.spawn()
			helpers.assert_eq({ f.take(), f.took(), handle.start() }, { { World.REFUSED }, {}, false })
		end)
	end)
end)

return true
