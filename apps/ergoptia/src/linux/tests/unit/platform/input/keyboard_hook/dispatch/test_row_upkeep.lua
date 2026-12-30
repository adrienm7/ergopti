--- tests/unit/platform/input/keyboard_hook/dispatch/test_row_upkeep.lua

--- ==============================================================================
--- MODULE: When A Number Row Is Built, Kept Or Replaced
--- DESCRIPTION:
--- A row is built for one capture, one order and one set of genuine keyboards.
--- It is kept while they stay, replaced once one of them changed, and never
--- built where it could not be trusted. A digit that fails half-way gives back
--- each Shift it had lifted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local KEY_1, SHIFT, RIGHT_SHIFT = 2, 42, 54

--- Lets the periodic check of the devices run once.
local function check_devices(s) for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end end

--- Gives every keyboard another name in the kernel's answers.
local function rename_keyboards(s)
	s.on.finder.physical_sources = function(base, paths)
		local answer = base(paths)
		for _, row in ipairs(answer) do row.name = "renamed keyboard" end
		return answer
	end
end

--- Makes the row want its keys without Shift, as symbols on this layout.
local function without_shift(rows)
	rows.on.desired = function(_, plan) return { code = plan.position + 1, shift = false } end
end

helpers.describe("number row: kept or replaced", function()
	helpers.it("is kept by a check of the devices that finds the same ones", function()
		Rows.session(nil, function(s, rows)
			s.type({ KEY_1, 1 })
			check_devices(s)
			assert_eq({ rows.builds, rows.closes }, { 1, 0 })
			s.type({ KEY_1, 0 })
			assert_eq(s.wire[#s.wire], "2:0", "and it still owns the digit held meanwhile")
		end)
	end)

	helpers.it("is replaced once its keyboard turns out to be another one", function()
		Rows.session(nil, function(s, rows)
			rename_keyboards(s)
			s.hook.physical_source_receipt()
			s.hook.pump()
			assert_eq({ rows.builds, rows.closes }, { 2, 1 })
		end)
	end)

	helpers.it("types the keyboard's own digits once the capture names another order", function()
		Rows.session(nil, function(s)
			s.start.numberRowMode = "symbols"
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq(s.wire, { "2:1", "2:0" })
		end)
	end)

	helpers.it("is not built again while the last one could not be closed", function()
		Rows.session(nil, function(s, rows)
			rows.on.close = function() return false end
			rows.on.drive = function() return false end
			s.hook.pump()
			rows.on.drive = nil
			check_devices(s)
			assert_eq({ rows.builds, s.hook.isRunning() }, { 1, true })
			rows.on.close = nil
		end)
	end)
end)

helpers.describe("number row: never built", function()
	--- Starts a capture that wants digits and counts what it asks of the layout.
	local function asked(options)
		local count = 0
		options.start = options.start or {}
		options.start.numberRowMode = "digits"
		options.before = function(s)
			s.writer.capture_kernel_source = function() return {} end
			s.writer.kernel_source_ports = function() return { close = function() return true end } end
			s.layout.capture_receiving_rows = function() count = count + 1; return {} end
			s.layout.receiving_row_ports = function() return nil end
		end
		Dispatch.session(options, function(s)
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq({ s.wire[1], s.hook.isRunning() }, { options.wire, true }, "the capture itself works")
		end)
		return count
	end

	helpers.it("over an output that is not the hook's own", function()
		assert_eq(asked({ wire = "2:1" }), 1, "asked for over its own output")
		assert_eq(asked({ wire = "2:1", start = { outputBroker = require("platform.input.modifier_broker").controlled() } }), 0)
	end)

	helpers.it("over a reader something else had loaded", function()
		assert_eq(asked({ wire = "2:1", warm_reader = true }), 0)
	end)
end)

helpers.describe("number row: a digit that fails under both Shifts", function()
	helpers.it("gives both back before the capture ends", function()
		Rows.session(nil, function(s, rows)
			without_shift(rows)
			s.type({ SHIFT, 1 }, { RIGHT_SHIFT, 1 })
			rows.on.observe = function() return nil end
			s.type({ KEY_1, 1 })
			local wire = s.written(3)
			table.sort(wire, function(left, right) return left:sub(-1) > right:sub(-1) or left:sub(-1) == right:sub(-1) and left < right end)
			assert_eq(wire, { "42:1", "54:1", "42:0", "42:0", "54:0", "54:0" }, "lifted, given back, then released by the end")
			assert_eq(s.hook.isRunning(), false)
		end)
	end)

	helpers.it("lifts no second Shift once the first one's keyboard changed", function()
		Rows.session(nil, function(s, rows)
			without_shift(rows)
			s.type({ SHIFT, 1 }, { RIGHT_SHIFT, 1 })
			s.on_wire = function() rows.on.input_allowed = function() return false end end
			s.type({ KEY_1, 1 })
			local lifted = 0
			for _, row in ipairs(s.written(3)) do if row == "54:0" or row == "42:0" then lifted = lifted + 1 end end
			assert_eq({ lifted, #s.written(3) }, { 3, 4 }, "one lifted and given back, then both released by the end")
		end)
	end)
end)

helpers.describe("number row: closed by a stop that starts another capture", function()
	helpers.it("leaves that capture alone", function()
		Rows.session(nil, function(s, rows)
			local restarted = false
			rows.on.close = function()
				if restarted then return true end
				restarted = true
				s.hook.emergency_stop("ended by the row")
				s.hook.start(s.start)
				return false
			end
			assert_eq({ s.hook.stop(), s.hook.isRunning() }, { false, true })
		end)
	end)
end)
