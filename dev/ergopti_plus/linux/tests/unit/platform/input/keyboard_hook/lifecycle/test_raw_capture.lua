--- tests/unit/platform/input/keyboard_hook/lifecycle/test_raw_capture.lua

--- ==============================================================================
--- MODULE: A Capture Whose Input Rights Are Incomplete
--- DESCRIPTION:
--- A recorder without an owner may go on when one keyboard gives no lease, when
--- the reader's ports changed or when a queue is not whole yet. It then keeps no
--- partial right: a dialog, a keymap change or another keyboard works as for a
--- capture that never had any. An owned capture ends instead.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE, PAD = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7", "/dev/input/event8"
local LEFT_SLOT, RIGHT_SLOT, MOUSE_SLOT = "keyboard:" .. LEFT, "keyboard:" .. RIGHT, "pointer:" .. MOUSE
local HEARD = { onClick = function() end }

--- Runs a dialog and says whether the capture survived it, and why not.
local function dialog(w, during)
	local reason
	w.hook.while_released(function() if during then during() end end,
		{ observer = function(_, receipt) reason = receipt.reason or reason end })
	return { w.hook.isRunning(), reason }
end

--- Closes a slot and opens it again behind the hook's back.
local function reopen(w, path, slot)
	w.reader.close(slot)
	w.reader.open(path, slot)
	w.reader.grab(slot)
end

helpers.describe("raw capture: a keyboard that gives no lease", function()

	helpers.it("still survives a dialog, from its start or since a move", function()
		Session.run({ idle = true }, function(w)
			w.refused.lease[LEFT_SLOT] = true
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(dialog(w), { true })
		end)
		Session.run({}, function(w)
			w.refused.lease[RIGHT_SLOT] = true
			w.keyboards = { LEFT, RIGHT }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(dialog(w), { true })
		end)
	end)

	helpers.it("is kept when another keyboard comes, and stays without rights", function()
		for _, granted in ipairs({ false, true }) do
			Session.run({ idle = true }, function(w)
				w.refused.lease[LEFT_SLOT] = true
				w.hook.start(w.start_options)
				w.refused.lease = granted and {} or w.refused.lease
				w.keyboards = { LEFT, RIGHT }
				helpers.assert_eq(w.check(), true, "granted " .. tostring(granted))
				helpers.assert_eq(dialog(w, function() reopen(w, LEFT, LEFT_SLOT) end), { true }, "granted " .. tostring(granted))
			end)
		end
	end)

end)

helpers.describe("raw capture: a reader whose ports changed", function()

	local function replace(w)
		local release = w.reader.ungrab
		w.reader.ungrab = function(...) return release(...) end
	end

	helpers.it("survives a dialog after a move", function()
		Session.run({}, function(w)
			replace(w)
			w.keyboards = { LEFT, RIGHT }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(dialog(w), { true })
		end)
	end)

	helpers.it("keeps a keyboard somebody reopened, since nobody owns it any more", function()
		Session.run({}, function(w)
			replace(w)
			w.keyboards = { LEFT, RIGHT }
			w.on.open = function(open, path, slot)
				w.on.open = nil
				local opened = open(path, slot)
				reopen(w, RIGHT, RIGHT_SLOT)
				return opened
			end
			helpers.assert_eq(w.check(), true)
			w.keyboards = { RIGHT, LEFT }
			helpers.assert_eq({ w.check(), w.hook.isRunning() }, { true, true })
		end)
		Session.run({}, function(w)
			replace(w)
			reopen(w, LEFT, LEFT_SLOT)
			w.keyboards = { LEFT, RIGHT }
			helpers.assert_eq({ w.check(), w.hook.isRunning() }, { true, true }, "reopened before the check")
		end)
	end)

end)

helpers.describe("raw capture: a queue that is not whole", function()

	helpers.it("ends an owned capture only", function()
		for _, managed in ipairs({ false, true }) do
			for _, pointers in ipairs({ { MOUSE }, { MOUSE, PAD } }) do
				Session.run({ managed = managed, pointers = { MOUSE }, start = HEARD }, function(w)
					w.kernel[LEFT_SLOT].synchronized = false
					w.pointers = pointers
					local label = (managed and "owned" or "raw") .. " with " .. #pointers .. " mice"
					helpers.assert_eq({ w.check(), w.hook.isRunning() }, { not managed, not managed }, label)
				end)
			end
		end
	end)

	helpers.it("does not cost a raw capture the rights it had", function()
		Session.run({}, function(w)
			w.kernel[LEFT_SLOT].synchronized = false
			helpers.assert_eq(w.check(), true)
			w.kernel[LEFT_SLOT].synchronized = true
			helpers.assert_eq(dialog(w, function() reopen(w, LEFT, LEFT_SLOT) end), { false, "original_open_replaced" })
		end)
	end)

	helpers.it("lets the keymap change over a keyboard somebody reopened", function()
		Session.run({}, function(w)
			reopen(w, LEFT, LEFT_SLOT)
			helpers.assert_eq(w.hook.refresh_capture("azerty", function() w.map = w.map + 1; return w.hook.set_layout("azerty") end,
				function() return true end), true)
			helpers.assert_eq(dialog(w), { true })
		end)
	end)

end)

helpers.describe("owned capture: a mouse the layer gave back", function()

	local function renumber(w) w.kernel[MOUSE_SLOT].generation = w.kernel[MOUSE_SLOT].generation + 1 end

	helpers.it("is still its mouse, whatever moves", function()
		for label, change in pairs({
			["nothing"] = function() end,
			["another mouse"] = function(w) w.pointers = { MOUSE, PAD } end,
			["another keyboard"] = function(w) w.keyboards = { LEFT, RIGHT } end,
		}) do
			for _, during in ipairs({ false, true }) do
				Session.run({ managed = true, pointers = { MOUSE }, start = HEARD }, function(w)
					change(w)
					if during then
						local find = w.finder.find_devices
						w.finder.find_devices = function() renumber(w); return find() end
					else renumber(w) end
					helpers.assert_eq({ w.check(), w.hook.isRunning() }, { true, true }, label)
				end)
			end
		end
	end)

end)

-- What can happen to one device while the finder looks at the machine.
local MEANWHILE = {
	["the keyboard was let go and taken again"] = function(w) w.reader.ungrab(LEFT_SLOT); w.reader.grab(LEFT_SLOT) end,
	["the keyboard lost events"] = function(w) w.kernel[LEFT_SLOT].synchronized = false end,
	["the keyboard was reopened"] = function(w) reopen(w, LEFT, LEFT_SLOT) end,
	["the mouse was reopened"] = function(w) w.reader.close(MOUSE_SLOT); w.reader.open(MOUSE, MOUSE_SLOT) end,
}

helpers.describe("owned capture: a device that changed during the check", function()

	--- The check's answer, and what it opened, when `change` runs inside it.
	local function check(options, change, moved)
		options.managed, options.pointers, options.start = true, { MOUSE }, { onClick = HEARD.onClick }
		local answer
		Session.run(options, function(w)
			local find = w.finder.find_devices
			w.finder.find_devices = function() change(w); w.happened(); return find() end
			if moved then w.keyboards = { RIGHT, LEFT } end
			answer = { w.check(), w.hook.isRunning() }
			for _, step in ipairs(w.happened()) do if step:find("^open") then answer[3] = step end end
		end)
		return answer
	end

	helpers.it("ends the capture, whether anything else moved or not", function()
		for label, change in pairs(MEANWHILE) do
			for _, moved in ipairs({ false, true }) do
				local answer = check({}, change, moved)
				helpers.assert_eq({ answer[1], answer[2] }, { false, false }, label .. ", moved " .. tostring(moved))
				if label ~= "the keyboard lost events" then
					helpers.assert_eq(answer[3], nil, label .. ": no other keyboard is taken for it")
				end
			end
		end
	end)

	helpers.it("ends one that only observes when its keyboard is another opening", function()
		local renumbered = function(w) w.kernel[LEFT_SLOT].generation = w.kernel[LEFT_SLOT].generation + 1 end
		for _, change in ipairs({ renumbered, MEANWHILE["the keyboard was reopened"], MEANWHILE["the mouse was reopened"] }) do
			helpers.assert_eq(check({ observe = true }, change), { false, false })
		end
	end)

	helpers.it("ends before it opens anything when the engine was replaced", function()
		helpers.assert_eq(check({ engine = function(w) return Session.engine(w, { [58] = 29 }, true) end },
			function(w) w.hook.set_remapper(nil) end, true), { false, false })
	end)

end)
