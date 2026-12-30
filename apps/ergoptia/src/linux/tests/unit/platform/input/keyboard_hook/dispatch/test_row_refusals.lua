--- tests/unit/platform/input/keyboard_hook/dispatch/test_row_refusals.lua

--- ==============================================================================
--- MODULE: Number Row Digits Refused Or Let Go Midway
--- DESCRIPTION:
--- A digit writes several keys, and its keyboard may stop qualifying between any
--- two of them. Nothing more is then written for it, its own keys go up before
--- those of the other digits, and a digit already let go is asked for nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local A = 30
local DIGITS = { 2, 3, 4, 5 }

--- From its nth look at the devices on, the keyboard is no known device.
local function unknown_from(s, nth)
	local looks = 0
	s.on.finder.physical_sources = function(list, paths)
		local rows = list(paths)
		looks = looks + 1
		if looks >= nth then rows[1].sysfs = "" end
		return rows
	end
end

--- The digits whose key went up, in order.
local function lifted(wire)
	local codes = {}
	for _, row in ipairs(wire) do
		local code, value = row:match("^(%d+):(%d)$")
		if value == "0" and code ~= "42" then codes[#codes + 1] = tonumber(code) end
	end
	return codes
end

helpers.describe("number row: a keyboard that stops qualifying as a digit is typed", function()
	helpers.it("has nothing written for the digit from then on", function()
		-- Per look from which it is refused: what is written before the capture ends.
		local written = { [6] = {}, [7] = { "42:1", "42:0" }, [8] = { "42:1", "2:1", "2:0", "42:0" } }
		for nth, expected in pairs(written) do
			Rows.session({}, function(s)
				unknown_from(s, nth)
				s.type({ 2, 1 })
				assert_eq({ s.wire, s.hook.isRunning() }, { expected, false }, "look " .. nth)
			end)
		end
	end)
end)

helpers.describe("number row: one digit refused while others are held", function()
	helpers.it("goes up before them", function()
		for _, refused in ipairs(DIGITS) do
			for _, step in ipairs({ "commit", "repeat" }) do
				Rows.session({}, function(s, rows)
					for _, code in ipairs(DIGITS) do
						if step == "repeat" or code ~= refused then s.type({ code, 1 }) end
					end
					local from = #s.wire + 1
					if step == "commit" then
						rows.on.commit = function() return nil end
						s.type({ refused, 1 })
					else
						unknown_from(s, 4)
						s.type({ refused, 2 })
					end
					local up = lifted(s.written(from))
					assert_eq({ up[1], #up, s.hook.isRunning() }, { refused, #DIGITS, false }, step .. " " .. refused)
				end)
			end
		end
	end)

	helpers.it("goes up with its Shift even when the emergency stop was replaced", function()
		for step, expected in pairs({ observe = { "42:1", "42:0" }, commit = { "42:1", "2:1", "42:0", "2:0" } }) do
			Rows.session({}, function(s, rows)
				s.hook.emergency_stop = function() end
				rows.on[step] = function() return nil end
				s.type({ 2, 1 })
				assert_eq(s.wire, expected, step)
			end)
		end
	end)
end)

helpers.describe("number row: a digit let go by a callback", function()
	helpers.it("is not said to be let go while the output was busy with it", function()
		local answers = {}
		Rows.session({}, function(s, rows)
			s.type({ 2, 1 })
			s.on_wire = function(code) if code == A then answers[#answers + 1] = s.hook.release_remapped() end end
			s.type({ A, 1 })
			s.type({ A, 0 })
			s.on_wire = nil
			assert_eq({ answers, rows.closes, s.hook.isRunning() }, { { false, false }, 0, true })
		end)
	end)

	helpers.it("goes up once when its own release lets every key go, and types again", function()
		local session
		Rows.session({ start = { onPhysical = function(_, _, _, value) if value == 0 then session.hook.release_remapped() end end } }, function(s)
			session = s
			s.type({ 2, 1 }, { 2, 0 })
			assert_eq({ s.wire, s.hook.isRunning() }, { { "42:1", "2:1", "42:0", "2:0" }, true })
			s.type({ 2, 1 }, { 2, 0 })
			assert_eq(s.written(5), { "2:1", "2:0" }, "the next press of the digit is not swallowed")
		end)
	end)

	helpers.it("ends the capture when that release leaves the digit owed", function()
		local session
		Rows.session({ start = { onPhysical = function(_, _, _, value) if value == 0 then session.hook.release_remapped() end end } }, function(s, rows)
			session = s
			rows.on.close = function() return false end
			s.type({ 2, 1 }, { 2, 0 })
			assert_eq(s.hook.isRunning(), false)
		end)
	end)
end)
