--- tests/unit/core/process/contract/test_owned_program_cancellation.lua

--- ==============================================================================
--- MODULE: Owned Program Cancellation
--- DESCRIPTION:
--- What a termination, a refused start and an admission withdrawn at each point
--- do to the supervisor, and what the handle answers meanwhile.
---
--- WHY:
--- A program is stopped by closing its supervisor's input, never by a signal: the
--- signal would end the supervisor and leave the program running alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.owned_program_world")

local function no() return false end
local function boom() error("boom", 0) end

helpers.describe("owned program: a termination", function()
	helpers.it("closes the input of a running program, and says what is still owed", function()
		World.with(function(f)
			local handle = f.started()
			helpers.assert_eq({ handle.terminate() }, { true, "pending" })
			helpers.assert_eq({ f.took(), handle.hasCleanupDebt() }, { { "close_input" }, true })
			f.on.close_input = no
			helpers.assert_eq({ handle.terminate() }, { false, "refused" })
			f.write("V1 HELD\n")
			helpers.assert_eq(f.took(), { "close_input", "close_input" }, "a held program is closed, not activated")
			f.write("V1 RETIRED 137\n")
			f.exit(0)
			helpers.assert_eq({ handle.isSettled(), f.results[1][1], f.results[1][2] }, { true, false, 137 })
			helpers.assert_eq({ f.took(), f.take() }, { {}, {} })
		end)
	end)

	helpers.it("ends a program never started with its task", function()
		World.with(function(f)
			local handle, released = f.spawn(), 0
			handle.onSettled(function() released = released + 1 end)
			f.on.terminate = function() f.settled = true; return true end
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq({ f.took(), released, handle.isSettled(), handle.start() }, { { "terminate" }, 1, true, false })
			helpers.assert_eq({ #f.results, f.results[1][1], f.results[1][2] }, { 1, false, nil })
		end)
		World.with(function(f)
			local handle = f.spawn()
			f.on.terminate = no
			helpers.assert_eq({ handle.terminate() }, { false, "refused" })
			helpers.assert_eq({ handle.hasCleanupDebt(), handle.isSettled() }, { true, false })
			f.exit(9)
			helpers.assert_eq(handle.isSettled(), true, "its own end settles it, whatever the code")
		end)
	end)

	helpers.it("has nothing left to close once the helper ended", function()
		World.with(function(f)
			local handle = f.started()
			f.native_settled()
			helpers.assert_eq({ handle.hasCleanupDebt(), handle.terminate() }, { true, false, "refused" })
			helpers.assert_eq(f.took(), {})
		end)
	end)
end)

helpers.describe("owned program: a start", function()
	helpers.it("happens once, and only while it is admitted", function()
		World.with(function(f)
			local handle = f.started()
			helpers.assert_eq({ handle.start(), f.took(), f.asked }, { false, {}, 1 })
		end)
		for _, admitted in ipairs({ no, boom, function() return 1 end }) do
			World.with(function(f)
				local handle = f.spawn({ admitted = admitted })
				helpers.assert_eq({ handle.start(), f.took() }, { false, { "terminate" } })
			end)
		end
		World.with(function(f)
			local handle
			handle = f.spawn({ admitted = function() handle.terminate(); return true end })
			helpers.assert_eq({ handle.start(), f.took() }, { false, { "terminate", "terminate" } })
		end)
	end)

	helpers.it("that the system refuses closes the input, and accepts only the helper's last word", function()
		World.with(function(f)
			local handle = f.spawn()
			f.on.start = function() f.write("V1 RETIRED 0\n"); return false end
			helpers.assert_eq({ handle.start(), f.took(), f.take() }, { false, { "start", "close_input" }, {} })
			f.exit(0)
			helpers.assert_eq({ handle.isSettled(), f.results[1][1] }, { true, false })
		end)
	end)

	helpers.it("keeps what the helper writes meanwhile, up to the protocol's bound", function()
		World.with(function(f)
			local limit = f.runner.MAX_PROTOCOL_BYTES
			for _, case in ipairs({ { limit, 1 }, { limit + 1, 0 } }) do
				local handle, during = f.spawn(), nil
				f.on.start = function()
					f.write(string.rep("x", case[1] - 1)); f.write("x")
					during = f.take()
					return true
				end
				helpers.assert_eq({ handle.start(), f.took() }, { false, { "start", "close_input", "close_input" } })
				-- Kept text is judged once the start returned; text past the bound at once.
				helpers.assert_eq({ during, f.take() }, case[2] == 1 and { {}, { World.REFUSED } } or { { World.REFUSED }, {} })
			end
		end)
		World.with(function(f)
			local handle = f.spawn()
			f.on.start = function() f.write("V1 REFU"); f.write("SED 5\n"); f.exit(0); return true end
			f.on.set_input = no
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq({ handle.isSettled(), f.took(), f.take() }, { true, { "start", "set_input REQUEST\n" }, {} })
		end)
	end)

	helpers.it("closes the input when its request cannot be written, or when it was ended meanwhile", function()
		World.with(function(f)
			local handle = f.spawn()
			f.on.set_input = no
			helpers.assert_eq({ handle.start(), f.took() }, { false, { "start", "set_input REQUEST\n", "close_input" } })
		end)
		World.with(function(f)
			local handle
			handle = f.spawn()
			f.on.set_input = function() handle.terminate(); return true end
			helpers.assert_eq({ handle.start(), handle.hasCleanupDebt() }, { false, true })
		end)
	end)
end)

helpers.describe("owned program: an activation", function()
	helpers.it("is withheld when the program is no longer admitted", function()
		for _, answer in ipairs({ no, boom, function() return 1 end }) do
			World.with(function(f)
				local asked = 0
				local handle = f.spawn({ admitted = function() asked = asked + 1; if asked == 1 then return true end; return answer() end })
				handle.start(); f.took()
				f.write("V1 HELD\n")
				helpers.assert_eq({ f.took(), handle.hasCleanupDebt() }, { { "close_input" }, true })
				f.write("V1 ACTIVE\n")
				helpers.assert_eq(f.take(), { World.REFUSED })
			end)
		end
		World.with(function(f)
			local handle, asked = nil, 0
			handle = f.spawn({ admitted = function() asked = asked + 1; if asked == 2 then handle.terminate() end; return true end })
			handle.start(); f.took()
			f.write("V1 HELD\n")
			helpers.assert_eq(f.took(), { "close_input", "close_input" })
		end)
	end)

	helpers.it("that cannot be written closes the input", function()
		World.with(function(f)
			f.started()
			f.on.set_input = no
			f.write("V1 HELD\n")
			helpers.assert_eq(f.took(), { "set_input ACTIVATE\n", "close_input" })
		end)
	end)
end)

return true
