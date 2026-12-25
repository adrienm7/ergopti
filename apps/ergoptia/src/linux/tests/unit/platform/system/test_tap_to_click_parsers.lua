--- tests/unit/platform/system/test_tap_to_click_parsers.lua

--- ==============================================================================
--- MODULE: Tap-To-Click Answers, Case By Case
--- DESCRIPTION:
--- Each desktop's answer is read on its own terms: which device of the list is
--- the pad, what a switched-off pad means, which button map its taps use, and
--- that an answer with a part missing or malformed is unknown with the reason
--- the log names, never "off".
--- ==============================================================================

local helpers = require("tests.helpers")
local Setting = require("platform.system.tap_to_click_setting")

local NODE = "/dev/input/event7"
local MENU_REASON = "platform_reason.tap_to_click_setting_unreadable"

--- Checks an unknown answer and the detail its log line carries.
local function assert_unknown(answer, detail, promise)
	helpers.assert_eq(answer, { known = false, reason = MENU_REASON, detail = detail }, promise)
end

--- Checks a known answer.
local function assert_known(answer, enabled, map, source, promise)
	helpers.assert_eq(answer, { known = true, enabled = enabled, map = map, source = source }, promise)
end

--- One device block of `xinput list-props`.
--- @param node string Its event node.
--- @param lines table Its other property lines.
local function xinput_block(node, lines)
	local out = { "Device 'Some device':" }
	for _, line in ipairs(lines) do out[#out + 1] = "\t" .. line end
	out[#out + 1] = "\tDevice Node (270):\t\"" .. node .. "\""
	return table.concat(out, "\n")
end

local ON = "libinput Tapping Enabled (302):\t1"
local OFF = "libinput Tapping Enabled (302):\t0"
local LRM = "libinput Tapping Button Mapping Enabled (308):\t1, 0"
local LMR = "libinput Tapping Button Mapping Enabled (308):\t0, 1"

helpers.describe("tap-to-click answers: xinput's device list", function()
	helpers.it("reads the pad's own block, whatever stands before and after it", function()
		local pad = xinput_block(NODE, { "Device Enabled (147):\t1", ON, LMR })
		local other = xinput_block("/dev/input/event3", { "Device Enabled (147):\t0", OFF, LRM })
		assert_known(Setting.parse_xinput(pad .. "\n" .. other, NODE), true, "lmr", "xinput", "the pad comes first")
		assert_known(Setting.parse_xinput(other .. "\n" .. pad, NODE), true, "lmr", "xinput",
			"the pad comes last, its node on a line with no newline after it")
		assert_known(Setting.parse_xinput("Device Node (270):\t\"" .. NODE .. "\"\n" .. pad, NODE), true, "lmr", "xinput",
			"a property line before any device belongs to none")
	end)

	helpers.it("keeps what a device did not say apart from what another said", function()
		local tapping = xinput_block("/dev/input/event3", { ON, LMR })
		local silent = xinput_block(NODE, { "Device Enabled (147):\t1" })
		assert_unknown(Setting.parse_xinput(tapping .. "\n" .. silent, NODE), "the X driver of " .. NODE .. " is not libinput",
			"the keyboard's tapping is not the pad's")
	end)

	helpers.it("answers for a pad that X switched off, or that does not tap", function()
		assert_known(Setting.parse_xinput(xinput_block(NODE, { "Device Enabled (147):\t0", ON, LMR }), NODE), false, "lrm", "xinput",
			"a disabled device taps nothing")
		assert_known(Setting.parse_xinput(xinput_block(NODE, { OFF, LRM }), NODE), false, "lrm", "xinput", "tapping is off")
		assert_known(Setting.parse_xinput(xinput_block(NODE, { ON }), NODE), true, "lrm", "xinput",
			"without a map line, libinput's default map")
	end)

	helpers.it("is unknown when the list does not hold the pad", function()
		assert_unknown(Setting.parse_xinput(nil, NODE), "xinput gave no answer")
		local missing = "/usr/bin/xinput lists no device on " .. NODE
		assert_unknown(Setting.parse_xinput("", NODE), missing, "an empty list")
		assert_unknown(Setting.parse_xinput(xinput_block("/dev/input/event70", { ON }), NODE), missing, "another node")
	end)
end)

helpers.describe("tap-to-click answers: KWin's properties", function()
	helpers.it("taps only when the pad is on and tapping is on", function()
		assert_known(Setting.parse_kwin("true", "false", "true"), true, "lrm", "kwin")
		assert_known(Setting.parse_kwin(" true \n", "true\n", "true\n"), true, "lmr", "kwin", "qdbus ends its answer with a newline")
		assert_known(Setting.parse_kwin("false", "true", "true"), false, "lmr", "kwin", "tapping is off")
		assert_known(Setting.parse_kwin("true", "false", "false"), false, "lrm", "kwin", "the pad is off")
	end)

	helpers.it("needs its three properties", function()
		local detail = "KWin did not report the pad's tap settings"
		assert_unknown(Setting.parse_kwin(nil, "true", "true"), detail, "no tapToClick")
		assert_unknown(Setting.parse_kwin("true", nil, "true"), detail, "no lmrTapButtonMap")
		assert_unknown(Setting.parse_kwin("true", "true", nil), detail, "no enabled")
		assert_unknown(Setting.parse_kwin("maybe", "true", "true"), detail, "a word that is no boolean")
		assert_unknown(Setting.parse_kwin("Error: true", "true", "true"), detail, "a sentence that holds one")
	end)
end)

--- A sway input list holding the named touchpad with a libinput block.
local function sway(block)
	return '[{"name":"Pad","type":"keyboard","libinput":{"tap":"disabled"}}, 3, {"name":"Other","type":"touchpad","libinput":{"tap":"disabled"}},'
		.. '{"name":"Pad","type":"touchpad","libinput":' .. block .. "}]"
end

helpers.describe("tap-to-click answers: sway's inputs", function()
	helpers.it("reads the touchpad of that name, not its namesake or its neighbour", function()
		assert_known(Setting.parse_sway(sway('{"tap":"enabled","tap_button_map":"lmr"}'), "Pad"), true, "lmr", "sway",
			"a sway that does not report send_events sends them")
		assert_known(Setting.parse_sway(sway('{"tap":"enabled","send_events":"enabled","tap_button_map":"lrm"}'), "Pad"), true, "lrm", "sway")
		assert_known(Setting.parse_sway(sway('{"tap":"disabled","send_events":"enabled"}'), "Pad"), false, "lrm", "sway", "tapping is off")
		assert_known(Setting.parse_sway(sway('{"tap":"enabled","send_events":"disabled"}'), "Pad"), false, "lrm", "sway", "the pad is off")
	end)

	helpers.it("(tap-click-external-mouse) does not decide for a pad that a plugged mouse switches off", function()
		assert_unknown(Setting.parse_sway(sway('{"tap":"enabled","send_events":"disabled_on_external_mouse"}'), "Pad"),
			"sway disables the touchpad when an external mouse is plugged in",
			"without a mouse the pad taps, so it is not off")
	end)

	helpers.it("is unknown when sway says nothing of the pad", function()
		assert_unknown(Setting.parse_sway("no JSON", "Pad"), "swaymsg -t get_inputs is not JSON")
		assert_unknown(Setting.parse_sway("3", "Pad"), "swaymsg -t get_inputs is not JSON", "a JSON number is no list")
		assert_unknown(Setting.parse_sway(sway("null"), "Pad"), "sway lists no touchpad named Pad", "no libinput block")
		assert_unknown(Setting.parse_sway("[]", nil), "sway lists no touchpad named nil", "a pad with no name")
		assert_unknown(Setting.parse_sway(sway('{"tap":"unknown"}'), "Pad"), "sway reports no tap state")
	end)
end)

helpers.describe("tap-to-click answers: Hyprland's options", function()
	helpers.it("reads the switch and the map", function()
		assert_known(Setting.parse_hyprland('{"int":1}', '{"str":"lmr"}'), true, "lmr", "hyprland")
		assert_known(Setting.parse_hyprland('{"int":1}', '{"str":"lrm"}'), true, "lrm", "hyprland")
		assert_known(Setting.parse_hyprland('{"int":0}', '{"str":""}'), false, "lrm", "hyprland", "tapping is off")
	end)

	helpers.it("is unknown when an option is missing or malformed", function()
		local no_tap = "hyprctl did not report input:touchpad:tap-to-click"
		for _, answer in ipairs({ "no such option", "1", '{"int":"1"}', "{}" }) do
			assert_unknown(Setting.parse_hyprland(answer, '{"str":""}'), no_tap, "tap-to-click answered " .. answer)
		end
		local no_map = "hyprctl did not report input:touchpad:tap_button_map"
		for _, answer in ipairs({ "no such option", "1", '{"str":1}', "{}" }) do
			assert_unknown(Setting.parse_hyprland('{"int":1}', answer), no_map, "tap_button_map answered " .. answer)
		end
		assert_unknown(Setting.parse_hyprland('{"int":1}', '{"str":"rml"}'), "unknown Hyprland tap_button_map rml")
	end)
end)

helpers.describe("tap-to-click answers: GNOME's settings", function()
	helpers.it("reads the switch, the map and whether the pad sends events", function()
		assert_known(Setting.parse_gnome("true\n", "'default'\n", "'enabled'\n"), true, "lrm", "gnome")
		assert_known(Setting.parse_gnome("true", "'lrm'", "'enabled'"), true, "lrm", "gnome")
		assert_known(Setting.parse_gnome("true", "'lmr'", "'enabled'"), true, "lmr", "gnome")
		assert_known(Setting.parse_gnome("true", nil, "'enabled'"), true, "lrm", "gnome", "a GNOME without the key")
		assert_known(Setting.parse_gnome("false", nil, "'enabled'"), false, "lrm", "gnome", "tapping is off")
		assert_known(Setting.parse_gnome("true", nil, "'disabled'"), false, "lrm", "gnome", "the pad is off")
	end)

	helpers.it("is unknown when a setting is missing or malformed", function()
		assert_unknown(Setting.parse_gnome(nil, nil, "'enabled'"), "gsettings did not report tap-to-click")
		assert_unknown(Setting.parse_gnome("perhaps", nil, "'enabled'"), "gsettings did not report tap-to-click")
		assert_unknown(Setting.parse_gnome("true", nil, nil), "gsettings did not report send-events")
		assert_unknown(Setting.parse_gnome("true", nil, "'sometimes'"), "gsettings did not report send-events")
		assert_unknown(Setting.parse_gnome("true", "'rml'", "'enabled'"), "gsettings reported an unknown tap-button-map")
		assert_unknown(Setting.parse_gnome("true", nil, "'disabled-on-external-mouse'"),
			"GNOME disables the touchpad when an external mouse is plugged in")
	end)
end)
