--- tests/unit/gestures/engine/actions/system/test_machine_state.lua

--- ==============================================================================
--- MODULE: Microphone, Pointer, Clipboard, Displays, Trash And Disks
--- DESCRIPTION:
--- Runs the actions that change the state of the Mac on a modeled one and reads
--- that state back. The microphone returns to the level the user had, a toggle
--- under way refuses the next one, and every refusal reaches the log, or a notice
--- when there was simply nothing to do.
--- ==============================================================================

local helpers = require("tests.helpers")
local Mac = require("tests.support.gestures.mac_host")

local PARENT = "shortcut_bindings"
local SIBLING = "gestures"

helpers.describe("the microphone", function()
	helpers.it("is muted, then gets back the level it had", function()
		Mac.run(function(System, mac)
			for _, level in ipairs({ 70, 23 }) do
				mac.input_volume, mac.log = level, {}
				helpers.assert_eq(System.mic_mute_toggle(PARENT), true)
				mac.settle()
				helpers.assert_eq(mac.input_volume, 0)
				mac.says("start", "microphone")
				mac.says("success", "Microphone muted", "level " .. level)
				mac.log = {}
				helpers.assert_eq(System.mic_mute_toggle(PARENT), true)
				mac.settle()
				helpers.assert_eq(mac.input_volume, level)
				mac.says("success", "Microphone unmuted at level " .. level)
				helpers.assert_eq({ mac.lines("warn"), mac.lines("error") }, { {}, {} })
			end
			helpers.assert_eq(mac.asked[1], { label = "Toggle the microphone", parent = PARENT })
		end)
	end)

	helpers.it("already muted by the user, comes back at the level macOS gives it", function()
		Mac.run(function(System, mac)
			System.mic_mute_toggle(PARENT)
			mac.settle()
			helpers.assert_eq(mac.input_volume, 50)
		end, { input_volume = 0 })
	end)

	helpers.it("refuses a second toggle until the first has answered", function()
		Mac.run(function(System, mac)
			System.mic_mute_toggle(PARENT)
			mac.unsettled[PARENT] = true
			for _, parent in ipairs({ PARENT, SIBLING }) do
				mac.log = {}
				helpers.assert_eq(System.mic_mute_toggle(parent), false)
				mac.says("warn", "refused while an earlier toggle")
			end
			-- Even once its process has ended: its answer still holds the level.
			mac.unsettled = {}
			helpers.assert_eq(System.mic_mute_toggle(SIBLING), false)
			helpers.assert_eq(#mac.asked, 1)
			mac.settle()
			helpers.assert_eq(System.mic_mute_toggle(SIBLING), true)
		end)
	end)
end)

helpers.describe("a microphone toggle that fails", function()
	helpers.it("a failed or unreadable toggle is told and does not block the next", function()
		for _, case in ipairs({
			{ answer = { false, "muted 23", "denied" }, says = "could not be toggled" },
			{ answer = { true, nil, "" }, says = "could not be toggled" },
			{ answer = { true, "muted loud", "" }, says = "Unexpected microphone toggle result 'muted loud'" },
			{ answer = { true, "", "" }, says = "Unexpected microphone toggle result ''" },
		}) do
			Mac.run(function(System, mac)
				mac.answers = { case.answer }
				System.mic_mute_toggle(PARENT)
				mac.settle()
				mac.says("error", case.says)
				helpers.assert_eq(mac.lines("success"), {})
				mac.answers = nil
				helpers.assert_eq(System.mic_mute_toggle(PARENT), true, "the next toggle is accepted")
				mac.settle()
				helpers.assert_eq(mac.input_volume, 50, "no level was learned from it")
			end, { input_volume = 0 })
		end
	end)

	helpers.it("a toggle that cannot start is told, and accepted once nothing is pending", function()
		for _, parent in ipairs({ PARENT, SIBLING }) do
			Mac.run(function(System, mac)
				mac.refuse_start, mac.unsettled = true, { [parent] = true }
				helpers.assert_eq(System.mic_mute_toggle(parent), false)
				mac.says("error", "microphone toggle could not start")
				mac.refuse_start = false
				helpers.assert_eq(System.mic_mute_toggle(parent), false, "its cleanup is not over")
				helpers.assert_eq(#mac.asked, 1)
				mac.unsettled = {}
				helpers.assert_eq(System.mic_mute_toggle(parent), true)
				mac.settle()
				helpers.assert_eq(mac.input_volume, 0)
			end)
		end
	end)
end)

helpers.describe("a pause while the microphone is toggled", function()
	helpers.it("of its own feature ignores the answer and waits for the process", function()
		Mac.run(function(System, mac)
			System.mic_mute_toggle(PARENT)
			mac.unsettled[PARENT] = true
			mac.pause(PARENT)
			mac.log = {}
			helpers.assert_eq(System.mic_mute_toggle(SIBLING), false)
			mac.settle()
			helpers.assert_eq(mac.lines("success"), {}, "a fenced answer says nothing")
			helpers.assert_eq(System.mic_mute_toggle(SIBLING), false)
			mac.unsettled = {}
			helpers.assert_eq(System.mic_mute_toggle(SIBLING), true, "the process is over")
		end)
	end)

	helpers.it("an answer that comes after the next toggle does not end that one", function()
		Mac.run(function(System, mac)
			System.mic_mute_toggle(PARENT)
			mac.pause(PARENT)
			local late = table.remove(mac.waiting, 1)
			helpers.assert_eq(System.mic_mute_toggle(SIBLING), true)
			mac.answers = { { true, "muted 11", "" } }
			mac.log = {}
			late()
			mac.answers = nil
			helpers.assert_eq(mac.log, {})
			helpers.assert_eq(System.mic_mute_toggle(PARENT), false, "the newer toggle still runs")
			mac.settle()
			mac.says("success", "Microphone muted", "level 70")
		end)
	end)

	helpers.it("of the other feature changes nothing", function()
		Mac.run(function(System, mac)
			mac.pause(PARENT)
			System.mic_mute_toggle(PARENT)
			mac.pause(SIBLING)
			mac.settle()
			mac.says("success", "Microphone muted")
			System.mic_mute_toggle(PARENT)
			mac.settle()
			helpers.assert_eq(mac.input_volume, 70)
		end)
	end)

	helpers.it("a toggle without a named owner is the gestures'", function()
		for _, owner in ipairs({ { nil }, { "" }, { 42 } }) do
			Mac.run(function(System, mac)
				System.mic_mute_toggle(owner[1])
				mac.pause("gestures")
				helpers.assert_eq(System.mic_mute_toggle(PARENT), true, "paused with the gestures")
			end)
		end
	end)
end)

helpers.describe("the clipboard and the pointer", function()
	helpers.it("clear_clipboard empties it, or says it could not", function()
		Mac.run(function(System, mac)
			helpers.assert_eq(System.clear_clipboard(), true)
			helpers.assert_nil(mac.clipboard)
			mac.says("info", "Clipboard cleared")
			helpers.assert_eq(mac.lines("error"), {})
		end)
		Mac.run(function(System, mac)
			helpers.assert_eq(System.clear_clipboard(), false)
			mac.says("error", "could not be cleared")
			helpers.assert_eq(mac.lines("info"), {})
		end, { refuse_clipboard = true })
	end)

	helpers.it("center_mouse goes to the middle of the screen that holds the pointer", function()
		for _, case in ipairs({
			{ screen = { x = 100, y = 50, w = 800, h = 600 }, pointer = { x = 500, y = 350 } },
			{ screen = { x = -1920, y = -200, w = 1920, h = 1080 }, pointer = { x = -960, y = 340 } },
		}) do
			Mac.run(function(System, mac)
				helpers.assert_eq(System.center_mouse(), true)
				helpers.assert_eq(mac.pointer, case.pointer)
				helpers.assert_eq(mac.log, {})
			end, { screen = case.screen })
		end
	end)

	helpers.it("center_mouse says when there is no screen or no move", function()
		Mac.run(function(System, mac)
			mac.screen = nil
			helpers.assert_eq(System.center_mouse(), false)
			helpers.assert_nil(mac.pointer)
			mac.says("error", "center_mouse", "no screen")
		end)
		Mac.run(function(System, mac)
			helpers.assert_eq(System.center_mouse(), false)
			mac.says("error", "center_mouse", "could not be moved")
		end, { refuse_pointer = true })
	end)
end)

helpers.describe("the displays, the appearance and the trash", function()
	local actions = {
		{ name = "sleep_displays", label = "Sleep the displays",
			done = function(mac) helpers.assert_eq(mac.displays, "asleep") end },
		{ name = "toggle_dark_mode", label = "Toggle dark mode",
			done = function(mac) helpers.assert_eq(mac.dark, true) end },
		{ name = "empty_trash", label = "Empty the trash", done = function(mac) helpers.assert_eq(mac.trash, {}) end },
	}
	for _, action in ipairs(actions) do
		helpers.it(action.name .. " does it and says so", function()
			Mac.run(function(System, mac)
				helpers.assert_eq(System[action.name](PARENT), true)
				mac.says("start", action.label)
				helpers.assert_eq(mac.lines("error"), {})
				mac.settle()
				action.done(mac)
				mac.says("success", action.label)
				helpers.assert_eq(mac.asked, { { label = action.label, parent = PARENT } })
			end)
		end)

		helpers.it(action.name .. " says when it failed or could not start", function()
			Mac.run(function(System, mac)
				mac.answers = { { false, "", "denied" } }
				System[action.name](PARENT)
				mac.settle()
				mac.says("error", action.label .. " failed", "denied")
				helpers.assert_eq(mac.lines("success"), {})
			end)
			Mac.run(function(System, mac)
				helpers.assert_eq(System[action.name](PARENT), false)
				mac.says("error", action.label .. " could not start")
			end, { refuse_start = true })
		end)
	end
end)

helpers.describe("ejecting the disks", function()
	helpers.it("ejects every disk that can be, and counts them", function()
		local disks = { { name = "Macintosh HD" }, { name = "USB", ejectable = true }, { name = "SD", ejectable = true } }
		Mac.run(function(System, mac)
			helpers.assert_eq(System.eject_all_disks(PARENT), true)
			mac.says("start", "Eject every disk")
			mac.settle()
			helpers.assert_eq({ disks[1].ejected, disks[2].ejected, disks[3].ejected }, { nil, true, true })
			mac.says("success", "2 disk(s) ejected")
			helpers.assert_eq({ mac.notices, mac.lines("error") }, { {}, {} })
			helpers.assert_eq(mac.asked, { { label = "Eject every disk", parent = PARENT } })
		end, { disks = disks })
	end)

	helpers.it("tells the user when there is none", function()
		Mac.run(function(System, mac)
			System.eject_all_disks(PARENT)
			mac.settle()
			helpers.assert_eq(mac.notices, { "system_actions.no_disk_to_eject" })
			helpers.assert_eq(mac.lines("warn"), {})
		end)
	end)

	helpers.it("says when a disk is in use, or when it could not start", function()
		Mac.run(function(System, mac)
			System.eject_all_disks(PARENT)
			mac.settle()
			mac.says("error", "disks could not be ejected")
			helpers.assert_eq({ mac.notices, mac.lines("success") }, { {}, {} })
		end, { disks = { { name = "USB", ejectable = true, busy = true } } })
		Mac.run(function(System, mac)
			helpers.assert_eq(System.eject_all_disks(PARENT), false)
			mac.says("error", "Ejecting the disks could not start")
		end, { refuse_start = true })
	end)

	helpers.it("a notice macOS refuses is written to the log instead", function()
		for _, answer in ipairs({ "no", 0 }) do
			Mac.run(function(System, mac)
				System.eject_all_disks(PARENT)
				mac.settle()
				mac.says("warn", "system_actions.no_disk_to_eject", "notices are off")
			end, { refuse_notices = answer })
		end
	end)
end)
