--- tests/unit/platform/input/keyboard_hook/lifecycle/test_partial_loss.lua

--- ==============================================================================
--- MODULE: One Of Two Keyboards Is Gone And Cannot Come Back Yet
--- DESCRIPTION:
--- A keyboard plugged in again may not be readable at once. While the hook waits
--- for it, the other one must go on typing: it is still grabbed, so a pump that
--- stopped reading it would leave the user without any keyboard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"

--- Makes the next read of one keyboard find it unplugged.
local function lose(w, path)
	w.on.read_event = function(read, slot)
		if slot ~= "keyboard:" .. path then return read(slot) end
		w.on.read_event = nil
		w.reader.close(slot)
		return nil, "fatal", "no such device"
	end
	w.hook.pump()
end

--- What reached the desktop of one press on a keyboard.
local function typed(w, path)
	w.happened()
	w.type(path, { 30, 1 }, { 30, 0 })
	local keys = {}
	for _, step in ipairs(w.happened()) do if step:find("^emit") then keys[#keys + 1] = step end end
	return keys
end

helpers.describe("keyboard hook: one of two keyboards cannot be opened again", function()

	helpers.it("goes on typing with the other one, and takes it back when it can", function()
		for _, port in ipairs({ "open", "grab" }) do
			for _, lost in ipairs({ LEFT, RIGHT }) do
				local kept = lost == LEFT and RIGHT or LEFT
				Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
					lose(w, lost)
					w.refused[port]["keyboard:" .. lost] = true
					for _ = 1, 2 do
						helpers.assert_eq(w.check(), true, port)
						helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { true, true }, port .. " of " .. lost)
						helpers.assert_eq(typed(w, kept), { "emit 30:1", "emit 30:0" }, port .. " of " .. lost)
					end
					w.refused[port] = {}
					helpers.assert_eq({ w.check(), w.hook.isRunning(), w.hook.isRecovering() }, { true, true, false })
					helpers.assert_eq(typed(w, lost), { "emit 30:1", "emit 30:0" })
				end)
			end
		end
	end)

	helpers.it("waits when the pinned keyboard is back and cannot be opened", function()
		Session.run({ keyboards = { RIGHT }, start = { device = LEFT, pinned = true } }, function(w)
			w.refused.available[LEFT] = true
			helpers.assert_eq({ w.check(), w.hook.isRunning() }, { true, true }, "its descriptor is still open")
			w.refused.available = {}
			w.refused.open["keyboard:" .. LEFT] = true
			helpers.assert_eq({ w.check(), w.hook.isRunning(), w.hook.isRecovering() }, { true, false, true })
			w.refused.open = {}
			helpers.assert_eq({ w.check(), w.hook.isRunning(), w.hook.isRecovering() }, { true, true, false })
			helpers.assert_eq(typed(w, LEFT), { "emit 30:1", "emit 30:0" })
		end)
	end)

	helpers.it("only waits when no keyboard is left", function()
		Session.run({}, function(w)
			lose(w, LEFT)
			w.refused.open["keyboard:" .. LEFT] = true
			helpers.assert_eq({ w.check(), w.hook.isRunning(), w.hook.isRecovering() }, { true, false, true })
		end)
	end)

end)
