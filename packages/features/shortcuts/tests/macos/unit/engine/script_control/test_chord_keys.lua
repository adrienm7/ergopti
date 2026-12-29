--- tests/unit/shortcuts/engine/script_control/test_chord_keys.lua

--- ==============================================================================
--- MODULE: Script Control Chord Keys
--- DESCRIPTION:
--- Which key presses the script tap takes from the system, what each one runs
--- after the tap returned, and what it leaves alone: tagged sentinels, the right
--- Option sequence, stray function keys and events it cannot read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local function started(scenario, prepare)
	Desk.run(function(desk)
		desk.enabled = false
		desk.start()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end, prepare)
end

local SLOTS = {
	{ id = "script_altgr_enter", action = "script_reload", label = "Alt+Enter" },
	{ id = "script_altgr_backspace", action = "script_quit", label = "Alt+Backspace" },
	{ id = "script_altgr_delete", action = "open_personal_shortcuts", label = "Alt+Delete" },
	{ id = "script_altgr_escape", action = "open_config", label = "Alt+Escape" },
}

local function assign(desk)
	for _, slot in ipairs(SLOTS) do
		helpers.assert_eq(desk.sc.set_shortcut_action(slot.id, slot.action), true)
	end
end

local function ran(desk)
	local out = {}
	for _, call in ipairs(desk.executed) do out[#out + 1] = call[1] .. "@" .. call[2] end
	return table.concat(out, " ")
end

helpers.describe("script control: sentinel chords", function()
	helpers.it("runs each slot's action after the tap returned, under the slot's binding", function()
		started(function(desk)
			assign(desk)
			for _, slot in ipairs(SLOTS) do
				desk.executed, desk.shortcut_log = {}, {}
				local consumed = desk.send(Desk.key(Desk.SENTINEL[slot.id], { ctrl = true, shift = true }))
				helpers.assert_eq(consumed, true, slot.id)
				helpers.assert_eq(#desk.executed, 0, "nothing runs inside the tap")
				helpers.assert_eq(desk.deferred[1].label, "script control " .. slot.id)
				helpers.assert_eq(desk.run_deferred()[1], true)
				helpers.assert_eq(ran(desk), slot.action .. "@script__" .. slot.id)
				helpers.assert_eq(desk.shortcut_log[1][1], slot.label)
				helpers.assert_eq(desk.shortcut_log[1][2], "Front")
				helpers.assert_true(desk.logged("info", "Script chord sentinel (" .. slot.id .. ") — dispatching '"
					.. slot.action .. "'."))
				helpers.assert_true(desk.logged("debug", "Dispatching centralized action: " .. slot.action))
			end
		end)
	end)

	helpers.it("names an unknown front application", function()
		started(function(desk)
			desk.no_front_app = true
			desk.sentinel("script_altgr_backspace")
			helpers.assert_eq(desk.shortcut_log[1][2], "Unknown")
		end)
	end)
end)

helpers.describe("script control: sentinels the tap refuses or delays", function()
	helpers.it("takes a sentinel only with the remapper's tag or a held right AltGr", function()
		started(function(desk)
			assign(desk)
			local code = Desk.SENTINEL.script_altgr_escape
			for _, flags in ipairs({ {}, { ctrl = true }, { shift = true } }) do
				helpers.assert_eq(desk.send(Desk.key(code, flags)), false)
				desk.run_deferred()
			end
			local unreadable = Desk.key(code)
			unreadable.getFlags = function() error("unreadable flags") end
			helpers.assert_eq(desk.send(unreadable), false)
			unreadable.getFlags = nil
			helpers.assert_eq(desk.send(unreadable), false)
			desk.run_deferred()
			helpers.assert_eq(#desk.executed, 0)
			desk.right_altgr = true
			helpers.assert_eq(desk.send(Desk.key(code)), true)
			desk.run_deferred()
			helpers.assert_eq(#desk.executed, 1)
		end)
	end)

	helpers.it("logs a rejected sentinel after the tap returned", function()
		started(function(desk)
			local code = Desk.SENTINEL.script_altgr_escape
			desk.send(Desk.key(code))
			helpers.assert_eq(desk.logged("info", "seen without"), false, "no log inside the tap")
			helpers.assert_eq(desk.deferred[1].label, "rejected script-control sentinel")
			desk.run_deferred()
			helpers.assert_true(desk.logged("info", "script_altgr_escape sentinel (" .. code
				.. ") seen without an authoritative Ergopti modifier — passing through (held-modifiers)."))
		end)
	end)

	helpers.it("lets a chord seen too late pass", function()
		started(function(desk)
			desk.late = true
			helpers.assert_eq(desk.sentinel("script_altgr_backspace"), false)
			helpers.assert_eq(desk.chord(Desk.PHYSICAL.script_altgr_backspace), false)
			desk.run_deferred()
			helpers.assert_eq(#desk.executed, 0)
		end)
	end)

	helpers.it("drops a chord whose slot changed before its action ran", function()
		started(function(desk)
			desk.send(Desk.key(Desk.SENTINEL.script_altgr_backspace, { ctrl = true, shift = true }))
			desk.sc.set_shortcut_action("script_altgr_backspace", "none")
			helpers.assert_eq(desk.run_deferred()[1], false)
			helpers.assert_eq(#desk.executed, 0)
			helpers.assert_true(desk.logged("info",
				"Script slot 'script_altgr_backspace' no longer runs 'none'; the chord does nothing."))
		end)
	end)
end)

helpers.describe("script control: the right Option chord", function()
	helpers.it("runs each slot with its own key", function()
		started(function(desk)
			assign(desk)
			for _, slot in ipairs(SLOTS) do
				desk.executed = {}
				helpers.assert_eq(desk.chord(Desk.PHYSICAL[slot.id]), true, slot.id)
				desk.run_deferred()
				helpers.assert_eq(ran(desk), slot.action .. "@script__" .. slot.id)
				helpers.assert_true(desk.logged("info",
					"Right Option + " .. slot.id .. " — dispatching '" .. slot.action .. "'."))
			end
		end)
	end)

	helpers.it("leaves other modifiers, the left Option and other keys alone", function()
		started(function(desk)
			local code = Desk.PHYSICAL.script_altgr_backspace
			for _, flags in ipairs({ { alt = true, cmd = true }, { alt = true, ctrl = true },
				{ alt = true, shift = true }, {} }) do
				helpers.assert_eq(desk.chord(code, flags), false)
			end
			helpers.assert_eq(desk.chord(code, nil, Desk.LEFT_OPTION), false)
			helpers.assert_eq(desk.chord(code, nil, Desk.LEFT_OPTION + Desk.RIGHT_OPTION), false)
			helpers.assert_eq(desk.chord(code, nil, "raw"), false)
			helpers.assert_eq(desk.chord(0x01), false, "a key without a slot")
			local broken = desk.real_key(code)
			desk.backing.getFlags = function() error("unreadable") end
			desk.arm()
			helpers.assert_eq(desk.send(broken), false)
			desk.backing.getFlags = function() return "flags" end
			desk.arm()
			helpers.assert_eq(desk.send(broken), false)
			desk.backing.getFlags = function() return { alt = true } end
			desk.backing.rawFlags = function() error("unreadable") end
			desk.arm()
			helpers.assert_eq(desk.send(broken), false)
			desk.backing.getFlags = nil
			desk.arm()
			helpers.assert_eq(desk.send(broken), false)
			desk.arm()
			helpers.assert_eq(desk.send(Desk.key(code, { alt = true }, Desk.RIGHT_OPTION)), false,
				"a table is not a system event")
			desk.run_deferred()
			helpers.assert_eq(#desk.executed, 0)
		end)
	end)

	helpers.it("refuses the chord when the Option sides cannot be told apart", function()
		for _, masks in ipairs({ false, {}, { deviceLeftAlternate = Desk.LEFT_OPTION } }) do
			started(function(desk)
				desk.arm()
				hs.eventtap.event.rawFlagMasks = masks or nil
				helpers.assert_eq(desk.send(desk.real_key(Desk.PHYSICAL.script_altgr_backspace)), false)
				desk.arm()
				hs.eventtap.event.rawFlagMasks = { deviceRightAlternate = Desk.RIGHT_OPTION }
				helpers.assert_eq(desk.send(desk.real_key(Desk.PHYSICAL.script_altgr_backspace)), false,
					"a modifier change read without masks opens no sequence")
			end)
		end
	end)
end)

helpers.describe("script control: the right Option sequence", function()
	helpers.it("treats a key typed first, a release or a lost reading as text", function()
		started(function(desk)
			local code = Desk.PHYSICAL.script_altgr_backspace
			desk.arm()
			helpers.assert_eq(desk.send(desk.real_key(0x01)), false)
			helpers.assert_eq(desk.send(desk.real_key(code)), false, "a symbol was typed first")
			desk.arm()
			desk.send(Desk.flags(0))
			helpers.assert_eq(desk.send(desk.real_key(code)), false, "released")
			desk.arm()
			desk.send(desk.real_key(0x01))
			desk.send(Desk.flags(Desk.RIGHT_OPTION + 2))
			helpers.assert_eq(desk.send(desk.real_key(code)), false, "still held is no new press")
			for _, raw in ipairs({ "text", false }) do
				desk.arm()
				local lost = Desk.flags(raw)
				if not raw then lost.rawFlags = function() error("unreadable") end end
				desk.send(lost)
				helpers.assert_eq(desk.send(desk.real_key(code)), false)
			end
			helpers.assert_eq(desk.send(Desk.flags(0)), false, "a modifier change always passes")
		end)
	end)

	helpers.it("starts a new tap and a paused gate with no sequence open", function()
		started(function(desk)
			local code = Desk.PHYSICAL.script_altgr_backspace
			desk.arm()
			helpers.assert_eq(desk.gate_name, "script control tap")
			desk.gate_listener()
			helpers.assert_eq(desk.send(desk.real_key(code)), false)
			-- The release the gate hid must not keep the next press from counting.
			desk.send(Desk.flags(Desk.RIGHT_OPTION))
			desk.gate_listener()
			desk.send(Desk.flags(Desk.RIGHT_OPTION))
			helpers.assert_eq(desk.send(desk.real_key(code)), true)
			desk.arm()
			desk.sc.stop()
			desk.start()
			helpers.assert_eq(desk.send(desk.real_key(code)), false, "a new tap saw no press")
			desk.send(Desk.flags(Desk.RIGHT_OPTION))
			helpers.assert_eq(desk.send(desk.real_key(code)), true)
		end)
	end)

	helpers.it("leaves a slot that runs nothing to the system", function()
		started(function(desk)
			desk.sc.set_shortcut_action("script_altgr_backspace", "none")
			helpers.assert_eq(desk.chord(Desk.PHYSICAL.script_altgr_backspace), false)
		end)
	end)
end)

helpers.describe("script control: events the tap may not read", function()
	helpers.it("obeys the provenance fence", function()
		started(function(desk)
			local press = Desk.key(Desk.SENTINEL.script_altgr_backspace, { ctrl = true, shift = true })
			local queued = { "echo" }
			desk.provenance = { nil, "hardware", { consume_original = true, events = queued } }
			local consumed, events = desk.send(press)
			helpers.assert_eq(consumed, true)
			helpers.assert_eq(events, queued)
			helpers.assert_eq(#desk.deferred, 0)
			desk.provenance = { nil, "hardware", { events = queued } }
			consumed, events = desk.send(press)
			helpers.assert_eq(consumed, true)
			helpers.assert_eq(events, queued)
			helpers.assert_eq(#desk.deferred, 1)
			desk.deferred = {}
			for _, provenance in ipairs({ { "synthetic", "synthetic", nil }, { nil, "unreadable", nil } }) do
				desk.provenance = provenance
				helpers.assert_eq(desk.send(press), false)
				helpers.assert_eq(#desk.deferred, 0)
			end
		end)
	end)

	helpers.it("passes a key it cannot name", function()
		started(function(desk)
			local press = Desk.key(0)
			press.getKeyCode = function() return "A" end
			helpers.assert_eq(desk.send(press), false)
			press.getKeyCode = function() error("unreadable") end
			helpers.assert_eq(desk.send(press), false)
			press.getType = function() error("unreadable") end
			helpers.assert_eq(desk.send(press), false)
			helpers.assert_eq(desk.logged("callback", "Script-control eventtap"), false)
		end)
	end)

	helpers.it("passes a key when its own handling raises", function()
		started(function(desk)
			hs.eventtap.event.rawFlagMasks = nil
			desk.sc.get_shortcut_actions()
			desk.provenance = setmetatable({}, { __index = function() error("classifier exploded") end })
			helpers.assert_eq(desk.send(Desk.key(0)), false)
		end)
	end)

	helpers.it("is inert once stopped", function()
		started(function(desk)
			local stale = desk.tap.fn
			helpers.assert_eq(desk.sc.stop(), true)
			helpers.assert_eq(stale(Desk.key(Desk.SENTINEL.script_altgr_backspace, { ctrl = true, shift = true })), false)
			helpers.assert_eq(#desk.deferred, 0)
		end)
	end)
end)

helpers.describe("script control: what a chord may run", function()
	helpers.it("toggles the pause from its chord", function()
		started(function(desk)
			desk.sc.set_shortcut_action("script_altgr_enter", "script_pause_toggle")
			desk.sentinel("script_altgr_enter")
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(#desk.executed, 0)
			desk.sentinel("script_altgr_enter")
			helpers.assert_eq(desk.sc.is_paused(), false)
		end)
	end)

	helpers.it("reports the programmatic toggle", function()
		started(function(desk)
			helpers.assert_eq(desk.sc.toggle(), true)
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_true(desk.logged("debug", "Programmatic pause toggle requested."))
		end)
	end)

	helpers.it("runs a registered extra when the action registry does not handle the action", function()
		for _, mode in ipairs({ "false", "throw" }) do
			started(function(desk)
				desk.sc.set_shortcut_action("script_altgr_backspace", "open_config")
				local opened = 0
				desk.sc.set_extras({ open_config = function() opened = opened + 1 end })
				desk.fail.execute = mode
				desk.send(Desk.key(Desk.SENTINEL.script_altgr_backspace, { ctrl = true, shift = true }))
				helpers.assert_eq(desk.run_deferred()[1], true)
				helpers.assert_eq(opened, 1, mode)
			end)
		end
	end)

	helpers.it("answers false when nothing handled the action", function()
		started(function(desk)
			desk.sc.set_shortcut_action("script_altgr_backspace", "open_config")
			desk.fail.execute = "false"
			local press = Desk.key(Desk.SENTINEL.script_altgr_backspace, { ctrl = true, shift = true })
			desk.send(press)
			helpers.assert_eq(desk.run_deferred()[1], false)
			helpers.assert_true(desk.logged("debug", "Action 'open_config' has no registered handler in extras."))
			desk.sc.set_extras({ open_config = function() return false end })
			desk.send(press)
			helpers.assert_eq(desk.run_deferred()[1], false)
			desk.sc.set_extras({ open_config = function() error("extra exploded") end })
			desk.send(press)
			helpers.assert_eq(desk.run_deferred()[1], false)
			helpers.assert_true(desk.logged("callback", "Script-control extra 'open_config'"))
		end)
	end)

	helpers.it("runs nothing for a placeholder assignment", function()
		started(function(desk)
			desk.sc.set_shortcut_action("script_altgr_backspace", "--")
			desk.send(Desk.key(Desk.SENTINEL.script_altgr_backspace, { ctrl = true, shift = true }))
			helpers.assert_eq(desk.run_deferred()[1], false)
			helpers.assert_eq(#desk.executed, 0)
		end)
	end)

	helpers.it("while paused, runs only the script-management actions", function()
		started(function(desk)
			assign(desk)
			desk.sc.pause_all()
			for _, slot in ipairs(SLOTS) do
				desk.sentinel(slot.id)
			end
			helpers.assert_eq(ran(desk), "script_reload@script__script_altgr_enter "
				.. "script_quit@script__script_altgr_backspace "
				.. "open_personal_shortcuts@script__script_altgr_delete")
			helpers.assert_true(desk.logged("info",
				"Script slot 'script_altgr_escape' no longer runs 'open_config'; the chord does nothing."))
		end)
	end)
end)
