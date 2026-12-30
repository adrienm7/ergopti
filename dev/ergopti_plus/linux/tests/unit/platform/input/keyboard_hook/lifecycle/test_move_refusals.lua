--- tests/unit/platform/input/keyboard_hook/lifecycle/test_move_refusals.lua

--- ==============================================================================
--- MODULE: What Can Stop A Move To Other Devices
--- DESCRIPTION:
--- Each step of a move that is refused is named in the log, and nothing is left
--- open or let go for it: a mouse that stays is not closed with the one that
--- could not come, and a device somebody reopened is never closed for them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"
local MOUSE, PAD, BALL = "/dev/input/event7", "/dev/input/event8", "/dev/input/event9"
local HEARD = { onClick = function() end }

local function refuse() return false end
local function plain(w) return Session.engine(w, { [58] = 29 }) end

local function open_devices(w)
	local open = {}
	for slot in pairs(w.kernel) do open[#open + 1] = slot:match("event%d+$") end
	table.sort(open)
	return open
end

--- Whether one line of the log ends so.
local function said(w, ending)
	for _, line in ipairs(w.said) do if line:sub(-#ending) == ending then return true end end
	return false
end

local function retried(why) return "Could not acquire the complete keyboard source set — will retry (" .. why .. ")." end

helpers.describe("move refused: what the log names", function()
	helpers.it("says why a keyboard could not be taken", function()
		local cases = {
			["open or grab refused"] = { {}, function(w) w.refused.open["keyboard:" .. RIGHT] = true end, true },
			["opened device cannot be intercepted by the keyboard output"] = { {}, function(w) w.masks[RIGHT] = 0x120017 end },
			["original source cleanup authority refused"] = { { managed = true }, function(w) w.refused.lease["keyboard:" .. RIGHT] = true end },
			["original grabbed source authority refused"] = { { managed = true }, function(w) w.on.grab = function() return true end end },
			["original open source was replaced"] = { {}, function(w)
				w.keyboards = { RIGHT, LEFT }
				w.on.open = function(open, path, slot)
					w.on.open = nil
					w.reader.close("keyboard:" .. LEFT)
					w.reader.open(LEFT, "keyboard:" .. LEFT)
					return open(path, slot)
				end
			end },
		}
		for why, case in pairs(cases) do
			Session.run(case[1], function(w)
				w.keyboards = { LEFT, RIGHT }
				case[2](w)
				helpers.assert_eq({ w.check(), w.hook.isRunning() }, { case[3] == true, case[3] == true }, why)
				helpers.assert_true(said(w, retried(why)), why)
			end)
		end
	end)

	helpers.it("says that a departing keyboard's engine would not let go", function()
		Session.run({ keyboards = { LEFT, RIGHT }, engine = plain }, function(w)
			w.type(LEFT, { 58, 1 })
			w.on.activate, w.keyboards = refuse, { RIGHT }
			helpers.assert_eq({ w.check(), w.hook.isRunning() }, { false, false })
			helpers.assert_true(said(w, retried("departed source remapper retirement refused")))
		end)
	end)

	helpers.it("says why a named device that came back could not be read again", function()
		local cases = {
			["reconnected source remapper retirement refused"] = { 58, function(w) w.on.activate = refuse end },
			["owned source retirement refused"] = { 30, function(w) w.refused.emit["30:0"] = true end },
		}
		for why, case in pairs(cases) do
			Session.run({ start = { device = LEFT, pinned = true }, engine = plain }, function(w)
				w.type(LEFT, { case[1], 1 })
				w.refused.available[LEFT] = true
				w.check()
				w.refused.available = {}
				case[2](w)
				helpers.assert_eq({ w.check(), w.hook.isRunning() }, { false, false }, why)
				helpers.assert_true(said(w, retried(why)), why)
			end)
		end
	end)

	helpers.it("names the state that could not be restored", function()
		local cases = {
			["Cannot reset XKB state after keyboard acquisition: gone."] = { "reset_state", function() return false, "gone" end },
			["Cannot restore lock state after keyboard acquisition: no light."] = { "active_leds", function() return nil, "no light" end },
		}
		for line, case in pairs(cases) do
			Session.run({ managed = true }, function(w)
				w.on[case[1]], w.keyboards = case[2], { RIGHT }
				helpers.assert_eq(w.check(), false)
				local found = false
				for _, text in ipairs(w.said) do found = found or text:find(line:match("^(.-):"), 1, true) ~= nil end
				helpers.assert_true(found, line)
			end)
		end
		Session.run({ start = { device = LEFT, pinned = true } }, function(w)
			w.finder.is_interceptable_key_device = nil
			w.check()
			helpers.assert_true(said(w, "Pinned input capability validation is unavailable — refusing capture."))
		end)
	end)
end)

helpers.describe("move refused: a state that cannot be read or restored", function()
	helpers.it("does not take a device whose event types cannot be read, whatever the policy says", function()
		Session.run({}, function(w)
			w.finder.is_interceptable_event_mask = function() return true end
			for _, answer in ipairs({ function() return nil, "query failed" end, function() error("controlled query failure", 0) end }) do
				w.on.event_capabilities = answer
				w.keyboards = { LEFT, RIGHT }
				if not w.hook.isRunning() then w.hook.start(w.start_options) end
				w.check()
				helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), false)
			end
		end)
	end)
end)

helpers.describe("move refused: a mouse that cannot come", function()

	helpers.it("closes the ones opened for the move and keeps the others", function()
		Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
			w.refused.open["pointer:" .. LEFT] = true
			w.pointers = { MOUSE, PAD, BALL, LEFT }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(open_devices(w), { "event1", "event7" })
		end)
	end)

	helpers.it("leaves a capture that then owns no complete set", function()
		Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
			w.refused.open["pointer:" .. PAD] = true
			w.pointers = { MOUSE, PAD }
			helpers.assert_eq(w.check(), true)
			w.hook.while_released(function()
				w.reader.close("keyboard:" .. LEFT)
				w.reader.open(LEFT, "keyboard:" .. LEFT)
			end)
			helpers.assert_eq(w.hook.isRunning(), true)
		end)
	end)

	helpers.it("ends the capture when one it had was reopened meanwhile", function()
		for _, keyboards in ipairs({ { LEFT }, {}, { LEFT, RIGHT } }) do
			for _, managed in ipairs({ true, false }) do
				Session.run({ pointers = { MOUSE }, start = HEARD, managed = managed }, function(w)
					w.keyboards, w.pointers = keyboards, { PAD, MOUSE }
					w.on.open = function(open, path, slot)
						if path ~= PAD then return open(path, slot) end
						w.on.open = nil
						w.reader.close("pointer:" .. MOUSE)
						w.reader.open(MOUSE, "pointer:" .. MOUSE)
						return open(path, slot)
					end
					helpers.assert_eq({ w.check(), w.hook.isRunning() }, { false, false }, #keyboards .. " keyboards")
				end)
			end
		end
	end)

end)

helpers.describe("move refused: a device reopened as the finder looked", function()

	helpers.it("ends the capture and leaves that device to whoever opened it", function()
		local cases = {
			{ "keyboard:" .. LEFT, LEFT, function(w) w.keyboards = { RIGHT } end },
			{ "pointer:" .. MOUSE, MOUSE, function(w) w.pointers = { PAD } end },
			{ "pointer:" .. MOUSE, MOUSE, function(w) w.keyboards, w.pointers = {}, { PAD } end },
		}
		for index, case in ipairs(cases) do
			Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
				case[3](w)
				local find = w.finder.find_devices
				w.finder.find_devices = function()
					w.reader.close(case[1])
					w.reader.open(case[2], case[1])
					return find()
				end
				helpers.assert_eq({ w.check(), w.hook.isRunning(), w.reader.is_open(case[1]) }, { false, false, true }, "case " .. index)
			end)
		end
	end)

	helpers.it("does not close it for the next session either", function()
		for _, how in ipairs({ "stop", "emergency_stop" }) do
			Session.run({ warm_reader = true, pointers = { MOUSE }, start = HEARD }, function(w)
				w.hook[how]("ended")
				w.reader.open(LEFT, "keyboard:" .. LEFT)
				w.reader.open(MOUSE, "pointer:" .. MOUSE)
				w.keyboards, w.pointers = { RIGHT }, { PAD }
				helpers.assert_eq(w.hook.start(w.start_options), true)
				helpers.assert_eq(open_devices(w), { "event1", "event2", "event7", "event8" }, how)
			end)
		end
	end)

end)
