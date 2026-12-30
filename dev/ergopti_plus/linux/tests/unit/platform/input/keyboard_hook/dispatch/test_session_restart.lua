--- tests/unit/platform/input/keyboard_hook/dispatch/test_session_restart.lua

--- ==============================================================================
--- MODULE: What One Session Does Not Leave To The Next
--- DESCRIPTION:
--- Wanted or not, the end of a session ends its keys, its arm, its clock and the
--- engine's claims on them. A session started from inside the end of another one
--- is not ended with it, and a replayed stream leaves nothing to a real one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local A, S, CTRL, ARM = 30, 31, 29, "one_shot_shift"
local PLAIN = { has_combinations = false }
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
local ENDS = { "stop", "emergency_stop" }

local function refuse() return false end
local function taking() return Engines.new({ process = function() return {} end }, PLAIN) end

--- Ends the session one way and starts the next.
local function renew(s, how)
	s.hook[how]("ended")
	s.device.down = {}
	s.hook.start(s.start)
	assert(s.hook.isRunning(), "the next session starts")
	s.wire = {}
end

--- An engine whose combination on A arms Shift for the next key.
local function arming()
	return Engines.new({ process = function(_, code, value)
		if code ~= A then return nil end
		if value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end })
end

helpers.describe("next session: the engine's claims", function()
	helpers.it("end with the session that made them", function()
		for _, how in ipairs(ENDS) do
			Dispatch.session({ engine = taking() }, function(s)
				s.type({ A, 1 })
				renew(s, how)
				s.hook.set_remapper(nil)
				s.type({ A, 1 }, { A, 0 })
				assert_eq(s.wire, { "30:1", "30:0" }, how .. ": a key it had taken")
			end)
			Dispatch.session({ engine = taking() }, function(s)
				s.type({ A, 1 })
				s.hook.set_remapper(nil)
				renew(s, how)
				s.type({ A, 1 }, { A, 0 })
				assert_eq(s.wire, { "30:1", "30:0" }, how .. ": a key it left behind")
			end)
			Dispatch.session(nil, function(s)
				local engine = taking()
				s.type({ A, 1 })
				s.hook.set_remapper(engine)
				renew(s, how)
				s.type({ A, 1 })
				assert_eq({ s.wire, Engines.count(engine, "process") }, { {}, 1 }, how .. ": a key the hand held before it")
			end)
		end
	end)

	helpers.it("do not name the keyboard of an earlier press for a due hold", function()
		for _, how in ipairs({ "stop", "emergency_stop", "another engine" }) do
			local owed
			local function engine()
				return Engines.new({ process = function() return {} end, tick = function() local batch = owed or {}; owed = nil; return batch end })
			end
			Dispatch.session({ engine = engine(), keyboards = BOTH }, function(s)
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, S, 1 })
				s.hook.pump()
				if how == "another engine" then s.hook.set_remapper(engine()) else renew(s, how) end
				s.type({ 48, 1 })
				owed = { { code = CTRL, value = 1, owner = S, holder = "hold" } }
				s.hook.pump()
				assert_eq(s.physical[#s.physical][5]:match("/dev/input/%w+$"), Dispatch.KEYBOARD, how)
			end)
		end
	end)
end)

helpers.describe("next session: the clock and the arm", function()
	helpers.it("tells the engine no time of the last one", function()
		for _, how in ipairs(ENDS) do
			local ticks = 0
			Dispatch.session({ engine = Engines.new({ tick = function() ticks = ticks + 1; return {} end }) }, function(s)
				s.type({ A, 1, 5000 })
				renew(s, how)
				ticks = 0
				s.hook.pump()
				assert_eq(ticks, 0, how)
			end)
		end
	end)

	helpers.it("has no arm to withdraw", function()
		local ends = { stop = function(s) renew(s, "stop") end, emergency_stop = function(s) renew(s, "emergency_stop") end,
			["another engine"] = function(s) s.hook.set_remapper(Engines.new()) end,
			["a refused reconciliation"] = function(s)
				s.on.reader.ungrab = refuse
				s.hook.while_released(function() end)
				s.heal()
				s.hook.start(s.start)
			end }
		for how, finish in pairs(ends) do
			Dispatch.session({ engine = arming(), on_tap = function() return ARM end }, function(s)
				s.type({ A, 1, 5000 })
				assert(s.armed, "the combination arms Shift")
				finish(s)
				assert(s.hook.isRunning(), how)
				s.cleared = nil
				s.type({ S, 1 })
				assert_eq(s.cleared, nil, how)
			end)
		end
	end)
end)

helpers.describe("next session: started from inside the end of another", function()
	helpers.it("is not ended by it when the number row closes", function()
		for _, how in ipairs(ENDS) do
			Rows.session(nil, function(s, rows)
				rows.on.close = function()
					rows.on.close = nil
					s.hook.stop()
					s.hook.start(s.start)
					return true
				end
				assert_eq({ s.hook[how]("ended"), s.hook.isRunning(), s.hook.last_stop() }, { false, true, nil }, how)
			end)
		end
	end)

	helpers.it("does not lose its output to the end of the last one", function()
		Dispatch.session(nil, function(s)
			local broker = require("platform.input.modifier_broker").for_channel(s.writer)
			s.type({ A, 1 })
			s.refuse = function(code, value)
				if code ~= A or value ~= 0 then return false end
				s.refuse = nil
				s.hook.stop()
				s.hook.start(s.start)
				return false
			end
			assert_eq(s.hook.emergency_stop("ended"), false)
			assert_eq({ s.hook.isRunning(), broker.output_retired() }, { true, false })
		end)
	end)
end)

helpers.describe("next session: a number row that cannot be closed", function()
	helpers.it("keeps the next one, and another engine, from being installed", function()
		Rows.session(nil, function(s, rows)
			rows.on.close = refuse
			local engine = Engines.new()
			assert_eq(s.hook.set_remapper(engine), false)
			assert_eq(s.hook.stop(), false)
			assert_eq(s.hook.last_stop().detail, "native number-row stop cleanup pending")
			s.device.grabs = {}
			assert_eq({ s.hook.start(s.start), s.hook.isRunning(), s.device.grabs }, { false, false, {} })
			rows.on.close = nil
			assert_eq({ s.hook.start(s.start), s.hook.isRunning() }, { true, true })
		end)
	end)

	helpers.it("ends a capture that has to let a keyboard or a mouse go", function()
		for _, moved in ipairs({ "keyboards", "pointers" }) do
			Rows.session({ keyboards = BOTH, pointers = { Dispatch.MOUSE }, start = { onClick = true } }, function(s, rows)
				rows.on.close = refuse
				s[moved] = moved == "keyboards" and { Dispatch.KEYBOARD } or {}
				for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
				rows.on.close = nil
				assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "capture_retired" }, moved)
			end)
		end
	end)
end)

helpers.describe("next session: a digit the number row held", function()
	helpers.it("types again", function()
		for _, how in ipairs(ENDS) do
			Rows.session(nil, function(s)
				s.type({ 2, 1 })
				renew(s, how)
				s.type({ 2, 1 })
				assert(#s.wire > 0, how .. ": the digit was swallowed")
			end)
		end
	end)
end)

helpers.describe("next session: a kept press of the last one", function()
	helpers.it("closes the keyboard the next one opened, with or without a lease", function()
		for _, leased in ipairs({ true, false }) do
			for _, how in ipairs(ENDS) do
				local engine = Engines.new({ process = function(own, code, value, at_ms)
					if value == 1 then package.loaded["platform.input.keyboard_hook"].capture_buffered_input(own, code, at_ms) end
					return {}
				end })
				Dispatch.session({ engine = engine }, function(s)
					s.type({ A, 1 })
					s.hook[how]("ended")
					if not leased then s.on.reader.capture_source_owner = function() return nil end end
					assert_eq(s.hook.start(s.start), true)
					s.hook.stop()
					assert_eq(next(s.slots), nil, how)
				end)
			end
		end
	end)
end)

helpers.describe("next session: a start ended while its number row is built", function()
	helpers.it("does not say it runs, nor takes its layout family", function()
		for _, renewed in ipairs({ false, true }) do
			Rows.session(nil, function(s)
				s.hook.stop()
				local capture = s.writer.capture_kernel_source
				s.writer.capture_kernel_source = function()
					s.writer.capture_kernel_source = capture
					s.hook.stop()
					if renewed then
						s.start.layout = nil
						assert_eq(s.hook.start(s.start), true)
					end
					return nil
				end
				s.start.layout = "azerty"
				assert_eq({ s.hook.start(s.start), s.hook.isRunning(), s.hook.get_layout() }, { false, renewed, "qwerty" }, tostring(renewed))
			end)
		end
	end)

	helpers.it("builds the row again after a dialog, or at the next check when it failed", function()
		Rows.session(nil, function(s, rows)
			s.hook.while_released(function() end)
			assert_eq(rows.builds, 2)
			pcall(s.hook.while_released, function() error("the dialog failed", 0) end)
			assert_eq(rows.builds, 2)
			for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
			assert_eq(rows.builds, 3)
		end)
	end)
end)

helpers.describe("next session: after a replayed stream", function()
	helpers.it("reads its own layout, clock and devices", function()
		local ticks = 0
		Dispatch.session({ idle = true, engine = Engines.new({ tick = function() ticks = ticks + 1; return {} end }) }, function(s)
			local reset = 0
			s.on.reader._reset_backend = function(base) reset = reset + 1; return base() end
			s.hook._test_drive({ { type = 1, code = A, value = 1, at_ms = 77000 } }, { captureEvent = function() return "x", "x" end }, true)
			assert_eq(reset, 1, "the replay's reader is put back")
			s.hook.start(s.start)
			s.wire, ticks = {}, 0
			s.hook.pump()
			assert_eq(ticks, 0, "no time was heard yet")
			local heard = {}
			s.hook.set_remapper(Engines.new({ process = function(_, _, _, at_ms) heard[#heard + 1] = at_ms end }))
			s.type({ S, 1 })
			assert_eq({ s.wire, s.first(s.chars), heard }, { { "31:1" }, { "s" }, { s.now } })
		end)
	end)

	helpers.it("leaves no press for a due hold to name", function()
		local owed
		local engine = Engines.new({ process = function(_, code) if code == A then return {} end end,
			tick = function() local batch = owed or {}; owed = nil; return batch end })
		Dispatch.session({ idle = true, engine = engine }, function(s)
			local replayed = {}
			local function note(code, _, _, value, source) replayed[#replayed + 1] = code .. ":" .. value .. " " .. source:match("/dev/input/%w+$") end
			owed = { { code = CTRL, value = 1, holder = "hold" } }
			s.hook._test_drive({ { type = 1, code = A, value = 1, at_ms = 1 } }, { onPhysical = note, onEmitRaw = s.writer.emit }, true)
			assert_eq(replayed, { "29:1 /dev/input/test" })
			s.hook.start(s.start)
			s.type({ S, 1 })
			owed = { { code = CTRL, value = 0, owner = A, holder = "later" } }
			s.hook.pump()
			assert_eq(s.physical[#s.physical][5]:match("/dev/input/%w+$"), Dispatch.KEYBOARD)
		end)
	end)

	helpers.it("reads a stream apart from the session before it, and relays its tilts", function()
		Dispatch.session(nil, function(s)
			s.type({ CTRL, 1 })
			s.hook.emergency_stop("ended")
			local chars, tilts = {}, {}
			s.hook._test_drive({ { type = 1, code = A, value = 1 }, { type = 2, code = 6, value = 1 } }, {
				onChar = function(char) chars[#chars + 1] = char end, onEmitRaw = function() return true end,
				captureEvent = function(_, value) if value == 1 then return "a", "a" end end,
				onEmitRelative = function(axis, value) tilts[#tilts + 1] = axis .. ":" .. value; return true end }, true)
			assert_eq({ chars, tilts }, { { "a" }, { "6:1" } })
		end)
	end)
end)
