--- tests/unit/shortcuts/caps_word/test_auto_off_kinds.lua

--- ==============================================================================
--- MODULE: CapsWord Kinds And What The Session Is Told
--- DESCRIPTION:
--- The kinds of pointer and key the CapsWord submenu lists, the kind of each
--- native event, and the actions and chords the keyboard hook never sees, which
--- the settings pass on to the running session.
--- ==============================================================================

local helpers = require("tests.helpers")
local Config = require("tests.unit.shortcuts.caps_word.auto_off_config")
local Codes = require("platform.input.evdev_codes")

local POINTER_SECTION = "shortcuts.caps_word.pointer"
local POINTER_KINDS = { "gesture", "pointer_motion", "left_click", "right_click", "middle_click", "other_buttons" }
local KEY_KINDS = { "navigation", "shortcut", "tap_action", "other_key", "deletion" }

--- A pointer row only another OS declares.
local function foreign_row(id)
	return { path = POINTER_SECTION .. "." .. id, section = POINTER_SECTION, id = id, type = "boolean", default = true,
		recommended = true, platforms = { "hs" }, description_key = "label." .. id, reason_key = "reason." .. id }
end

local function kept(entry) return entry end

helpers.describe("CapsWord kinds of the submenu", function()
	helpers.it("lists the kinds in the declared order, each with its label", function()
		Config.with(nil, function(case)
			helpers.assert_eq(case.auto_off.pointer_kinds(), POINTER_KINDS)
			helpers.assert_eq(case.auto_off.key_kinds(), KEY_KINDS)
			local keys, pointers = {}, {}
			for index, kind in ipairs(KEY_KINDS) do keys[index] = { kind = kind, label_key = "menu.caps_word.keys." .. kind } end
			for index, kind in ipairs(POINTER_KINDS) do
				pointers[index] = { kind = kind, label_key = "menu.caps_word.pointer." .. kind, available = true }
			end
			helpers.assert_eq(case.auto_off.key_kind_rows(), keys)
			helpers.assert_eq(case.auto_off.pointer_kind_rows(), pointers)
		end)
	end)
	helpers.it("shows a kind of another OS with its reason, and never reads it", function()
		local everywhere = foreign_row("force_click")
		everywhere.platforms = nil
		local manifest = Config.manifest(kept, { foreign_row("trackpad_swipe"), everywhere })
		Config.with({ manifest = manifest, source = "[shortcuts.caps_word.pointer]\ntrackpad_swipe = true\n" }, function(case)
			helpers.assert_eq(case.auto_off.pointer_kinds(), POINTER_KINDS)
			local rows = case.auto_off.pointer_kind_rows()
			helpers.assert_eq(#rows, #POINTER_KINDS + 2)
			helpers.assert_eq(rows[#rows - 1], { kind = "trackpad_swipe", label_key = "label.trackpad_swipe", available = false,
				reason_key = "reason.trackpad_swipe" })
			helpers.assert_eq(rows[#rows].available, false, "a row that names no OS is not one of this driver")
			helpers.assert_eq(case.auto_off.settings().pointer.trackpad_swipe, nil)
			helpers.assert_eq(case.auto_off.set_pointer("trackpad_swipe", true), false)
		end)
	end)
	helpers.it("shows no reason on a kind this driver has", function()
		local manifest = Config.manifest(function(entry)
			if entry.section == POINTER_SECTION then
				entry.reason_key = "reason.unused"
				entry.platforms = { "ahk", "linux", "hs" }
			end
			return entry
		end)
		Config.with({ manifest = manifest }, function(case)
			helpers.assert_eq(case.auto_off.pointer_kinds(), POINTER_KINDS)
			for _, row in ipairs(case.auto_off.pointer_kind_rows()) do
				helpers.assert_eq({ row.available, row.reason_key }, { true, nil }, row.kind)
			end
		end)
	end)
	helpers.it("refuses to start on a declaration this driver cannot follow", function()
		local linux_row = foreign_row("wheel")
		linux_row.platforms = { "linux" }
		for message, manifest in pairs({
			["the Linux pointer map cannot see the declared CapsWord kind wheel"] = Config.manifest(kept, { linux_row }),
			["the Linux pointer map names the undeclared CapsWord kind left_click"] = Config.manifest(function(entry)
				if entry.section ~= POINTER_SECTION or entry.id ~= "left_click" then return entry end
			end),
			["the manifest declares no CapsWord pointer kind for Linux"] = Config.manifest(function(entry)
				if entry.section ~= POINTER_SECTION then return entry end
			end),
			["pointer kind gesture must be a boolean feature"] = Config.manifest(function(entry)
				if entry.section == POINTER_SECTION and entry.id == "gesture" then entry.type = "number" end
				return entry
			end),
		}) do
			Config.with({ manifest = manifest }, function(case)
				local ok, problem = pcall(case.auto_off.pointer_kinds)
				helpers.assert_eq(ok, false, message)
				helpers.assert_eq(tostring(problem):match("([^:]*)$"):match("^%s*(.*)$"), message)
			end)
		end
	end)
end)




helpers.describe("CapsWord kinds of native events", function()
	helpers.it("names the kind of each evdev code at the edge of its range", function()
		Config.with(nil, function(case)
			local kind = case.auto_off.pointer_kind_of_button
			for _, row in ipairs({ { Codes.BTN_LEFT, "left_click" }, { Codes.BTN_RIGHT, "right_click" }, { Codes.BTN_MIDDLE, "middle_click" },
				{ 0x100, "other_buttons" }, { 0x11f, "other_buttons" }, { 0xff }, { 0x120 }, { Codes.BTN_DIGI_FIRST - 1 },
				{ Codes.BTN_DIGI_FIRST, "gesture" }, { Codes.BTN_DIGI_LAST, "gesture" }, { Codes.BTN_DIGI_LAST + 1 }, { "272" }, {} }) do
				helpers.assert_eq(kind(row[1]), row[2], "code " .. tostring(row[1]))
			end
			helpers.assert_eq(case.auto_off.pointer_kind_of_contact(), "gesture")
			helpers.assert_eq(case.auto_off.pointer_kind_of_motion(), "pointer_motion")
		end)
	end)
end)




helpers.describe("CapsWord session told what the hook cannot see", function()
	helpers.it("passes on an action and a chord", function()
		local told = {}
		local manager = {
			caps_word_observe_action = function(action) told[#told + 1] = action end,
			caps_word_observe_control = function(kind, details) told[#told + 1] = { kind, details } end,
		}
		Config.with({ manager = manager }, function(case)
			case.auto_off.tell_action("delete_line_end")
			case.auto_off.tell_chord({ "super", "shift" })
			case.auto_off.tell_chord({})
			helpers.assert_eq(told, { "delete_line_end", { "shortcut", { mods = { meta = true, shift = true } } },
				{ "shortcut", { mods = {} } } })
		end)
	end)
	helpers.it("says nothing when no session can hear it", function()
		for label, manager in pairs({ ["no manager"] = false, ["a manager without these entries"] = {},
			["a manager with values there"] = { caps_word_observe_action = true, caps_word_observe_control = true } }) do
			Config.with(nil, function(case)
				package.loaded[Config.MANAGER] = manager
				helpers.assert_eq(pcall(case.auto_off.tell_action, "copy"), true, label)
				helpers.assert_eq(pcall(case.auto_off.tell_chord, { "ctrl" }), true, label)
			end)
		end
	end)
end)
