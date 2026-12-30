--- tests/unit/platform/system/test_tap_to_click_desktops.lua

--- ==============================================================================
--- MODULE: Which Tool Each Desktop Is Asked With
--- DESCRIPTION:
--- The reader asks the one interface that holds the setting of the running
--- desktop, with the trusted program and a deadline, and says which tool is
--- missing or which question failed when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Display = require("core.ui.engine.display_server")
local Session = require("tests.support.platform.system_session")
local Setting = require("platform.system.tap_to_click_setting")

local PAD = { path = "/dev/input/event7", name = "Pad" }
local BOUND, QUIET = "/usr/bin/timeout 1 ", " 2>/dev/null"

--- Reads the pad's setting in a scripted session.
--- @param session table { kind, desktop, env, tools, answers = { [command without its bound] = output },
---   device = the pad unless given }
--- @return table setting, table commands
local function read(session)
	local env = { HYPRLAND_INSTANCE_SIGNATURE = false, SWAYSOCK = false }
	for name, value in pairs(session.env or {}) do env[name] = value end
	local setting, ran
	local function answer(command)
		local question = command:sub(1, #BOUND) == BOUND and command:sub(-#QUIET) == QUIET and command:sub(#BOUND + 1, -#QUIET - 1)
		local output = question and (session.answers or {})[question]
		if output then return output end
		return nil, "exit 7"
	end
	Display._set_for_test(session.kind, session.desktop or "")
	local ok, failure = pcall(Session.with_environment, env, function()
		Session.with_programs(session.tools or {}, answer, function(commands)
			setting, ran = Setting.read(session.device or PAD), commands
		end)
	end)
	Display._set_for_test(nil, nil)
	if not ok then error(failure, 0) end
	return setting, ran
end

--- Checks the detail of an unknown answer.
local function assert_detail(session, detail, promise)
	local setting = read(session)
	helpers.assert_eq(setting.known, false, promise)
	helpers.assert_eq(setting.detail, detail, promise)
end

local HYPR_TAP = "/usr/bin/hyprctl -j getoption input:touchpad:tap-to-click"
local HYPR_MAP = "/usr/bin/hyprctl -j getoption input:touchpad:tap_button_map"
local SWAY = "/usr/bin/swaymsg -t get_inputs -r"
local GNOME = "/usr/bin/gsettings %s org.gnome.desktop.peripherals.touchpad"
local GNOME_KEYS, GNOME_GET = GNOME:format("list-keys"), GNOME:format("get") .. " "

helpers.describe("tap-to-click reader: X11", function()
	helpers.it("asks xinput for every device's properties, under one deadline", function()
		local question = "/bin/sh -c 'for id in $(/usr/bin/xinput list --id-only); do /usr/bin/xinput list-props \"$id\"; done'"
		local setting, commands = read({ kind = "x11", tools = { "xinput" }, answers = {
			[question] = "Device 'Pad':\n\tlibinput Tapping Enabled (302):\t1\n\tDevice Node (270):\t\"/dev/input/event7\"\n",
		} })
		helpers.assert_eq(setting, { known = true, enabled = true, map = "lrm", source = "xinput" })
		helpers.assert_eq(commands, { BOUND .. question .. QUIET })
		assert_detail({ kind = "x11", tools = { "xinput" } }, question .. " failed: exit 7", "a failed question is named")
	end)
end)

helpers.describe("tap-to-click reader: Hyprland and sway", function()
	helpers.it("knows Hyprland by its socket or by its desktop name", function()
		local answers = { [HYPR_TAP] = '{"int":1}', [HYPR_MAP] = '{"str":"lmr"}' }
		local expected = { known = true, enabled = true, map = "lmr", source = "hyprland" }
		helpers.assert_eq(read({ kind = "wayland", env = { HYPRLAND_INSTANCE_SIGNATURE = "a" }, tools = { "hyprctl" }, answers = answers }), expected)
		helpers.assert_eq(read({ kind = "wayland", desktop = "Hyprland", tools = { "hyprctl" }, answers = answers }), expected)
	end)

	helpers.it("names what Hyprland could not answer", function()
		assert_detail({ kind = "wayland", desktop = "Hyprland" }, "hyprctl is not installed")
		assert_detail({ kind = "wayland", desktop = "Hyprland", tools = { "hyprctl" } }, HYPR_TAP .. " failed: exit 7")
		assert_detail({ kind = "wayland", desktop = "Hyprland", tools = { "hyprctl" }, answers = { [HYPR_TAP] = '{"int":1}' } },
			HYPR_MAP .. " failed: exit 7")
	end)

	helpers.it("knows sway by its socket or by its desktop name", function()
		local answers = { [SWAY] = '[{"name":"Pad","type":"touchpad","libinput":{"tap":"enabled"}}]' }
		local expected = { known = true, enabled = true, map = "lrm", source = "sway" }
		helpers.assert_eq(read({ kind = "wayland", env = { SWAYSOCK = "/run/sway.sock" }, tools = { "swaymsg" }, answers = answers }), expected)
		helpers.assert_eq(read({ kind = "wayland", desktop = "sway", tools = { "swaymsg" }, answers = answers }), expected)
		assert_detail({ kind = "wayland", desktop = "sway" }, "swaymsg is not installed")
		assert_detail({ kind = "wayland", desktop = "sway", tools = { "swaymsg" } }, SWAY .. " failed: exit 7")
	end)

	helpers.it("takes an empty variable as no variable", function()
		local env = { HYPRLAND_INSTANCE_SIGNATURE = "", SWAYSOCK = "" }
		assert_detail({ kind = "wayland", desktop = "weston", env = env, tools = { "hyprctl", "swaymsg" } },
			"this Wayland compositor exposes no tap setting")
	end)
end)

--- KWin's three answers, asked with the given program.
local function kwin(program)
	local question = program .. " org.kde.KWin /org/kde/KWin/InputDevice/event7 org.kde.KWin.InputDevice."
	return { [question .. "tapToClick"] = "true\n", [question .. "lmrTapButtonMap"] = "false\n", [question .. "enabled"] = "true\n" }
end

helpers.describe("tap-to-click reader: KDE Plasma", function()
	helpers.it("(tap-click-trusted-qdbus) asks KWin with the first trusted qdbus the machine has", function()
		local expected = { known = true, enabled = true, map = "lrm", source = "kwin" }
		for _, program in ipairs({ "qdbus6", "qdbus-qt6", "qdbus", "qdbus-qt5" }) do
			local setting, commands = read({ kind = "wayland", desktop = "KDE", tools = { program }, answers = kwin("/usr/bin/" .. program) })
			helpers.assert_eq(setting, expected, program .. " runs by its trusted path, not PATH's")
			helpers.assert_eq(#commands, 3, "one question per property")
		end
		helpers.assert_eq(read({ kind = "wayland", desktop = "KDE", tools = { "qdbus", "qdbus6" }, answers = kwin("/usr/bin/qdbus6") }),
			expected, "Qt 6's comes first")
	end)

	helpers.it("needs an event node and a qdbus", function()
		assert_detail({ kind = "wayland", desktop = "KDE", tools = { "qdbus6" }, device = { path = "/dev/input/mouse0" } },
			"not an event node: /dev/input/mouse0")
		assert_detail({ kind = "wayland", desktop = "KDE" }, "no qdbus binary is installed")
	end)
end)

helpers.describe("tap-to-click reader: GNOME", function()
	--- GNOME's answers, with the given list of keys.
	local function answers(keys, map)
		return { [GNOME_KEYS] = keys, [GNOME_GET .. "tap-to-click"] = "true\n", [GNOME_GET .. "send-events"] = "'enabled'\n",
			[GNOME_GET .. "tap-button-map"] = map }
	end

	helpers.it("asks for the button map only when GNOME has the key", function()
		for _, keys in ipairs({ "tap-button-map\nsend-events\n", "send-events\ntap-button-map", "a\ntap-button-map \nb\n" }) do
			local setting = read({ kind = "wayland", desktop = "GNOME", tools = { "gsettings" }, answers = answers(keys, "'lmr'\n") })
			helpers.assert_eq(setting, { known = true, enabled = true, map = "lmr", source = "gnome" }, "the key among " .. keys)
		end
		local setting, commands = read({ kind = "wayland", desktop = "GNOME", tools = { "gsettings" },
			answers = answers("old-tap-button-map\ntap-button-map-old\n", "'lmr'\n") })
		helpers.assert_eq(setting.map, "lrm", "another key's name holds that text")
		helpers.assert_eq(#commands, 3, "the absent key is not asked for")
	end)

	helpers.it("names what GNOME could not answer", function()
		assert_detail({ kind = "wayland", desktop = "GNOME" }, "gsettings is not installed")
		assert_detail({ kind = "wayland", desktop = "GNOME", tools = { "gsettings" } }, GNOME_KEYS .. " failed: exit 7")
		assert_detail({ kind = "wayland", desktop = "GNOME", tools = { "gsettings" }, answers = answers("tap-button-map\n", nil) },
			"gsettings did not report tap-button-map")
		assert_detail({ kind = "wayland", desktop = "GNOME", tools = { "gsettings" }, answers = { [GNOME_KEYS] = "tap-to-click\n" } },
			"gsettings did not report tap-to-click")
	end)
end)

helpers.describe("tap-to-click reader: no known interface", function()
	helpers.it("runs nothing where nothing can answer", function()
		local setting, commands = read({ kind = "unknown", desktop = "GNOME", tools = { "gsettings", "xinput" } })
		helpers.assert_eq(setting.detail, "no display server is known")
		helpers.assert_eq(#commands, 0)
	end)

	helpers.it("is asked for one device node", function()
		for _, device in ipairs({ "/dev/input/event7", { name = "Pad" }, { path = 7 } }) do
			local refusal = helpers.assert_throws(function() Setting.read(device) end, "a device needs its node")
			helpers.assert_contains(tostring(refusal), "the tap setting is read for one device node")
		end
	end)
end)
