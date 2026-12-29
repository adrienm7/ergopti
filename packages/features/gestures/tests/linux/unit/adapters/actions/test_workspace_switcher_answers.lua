--- tests/unit/gestures/adapters/actions/test_workspace_switcher_answers.lua

--- ==============================================================================
--- MODULE: Workspace Switching, Every Tool Answer (Linux)
--- DESCRIPTION:
--- What the switcher does with each answer wmctrl, KWin, sway and Hyprland can
--- give: a normal one, an empty one, an out-of-range one and a failed command.
--- The assertions name the commands that ran, the outcome the caller gets and
--- the line a field log is read for.
--- ==============================================================================

local helpers = require("tests.helpers")
local capture = require("tests.support.logger_capture")

local SWITCHER = "gestures.adapters.workspace_switcher"
local TAG = SWITCHER
local TIMEOUT = "/usr/bin/timeout 1 "

local WMCTRL_FIRST = "0  * DG\n1  - DG\n2  - DG\n"

--- The environment as the session declares it: only the two compositor sockets
--- are scripted, everything else is the host's.
local function scripted_getenv(variables, real)
	local scripted = { HYPRLAND_INSTANCE_SIGNATURE = true, SWAYSOCK = true }
	return function(name)
		if scripted[name] then return variables[name] end
		return real(name)
	end
end

--- Runs `body` against one scripted session and returns the lines it logged.
--- @param session table { kind, desktop, env, tools, answers, fail_switch }
--- @param body function Receives (switcher, commands, pressed, press).
--- @return table lines
local function in_session(session, body)
	local Display = require("core.ui.engine.display_server")
	local Shell = require("core.process.adapters.shell_runner")
	local commands, pressed = {}, {}
	local function press(combo) pressed[#pressed + 1] = combo end
	local function respond(cmd)
		commands[#commands + 1] = cmd
		for needle, answer in pairs(session.answers or {}) do
			if cmd:find(needle, 1, true) then return answer end
		end
		return session.fail_switch ~= true
	end
	local function installed(tool, question)
		if question == "has" then return (session.tools or {})[tool] == true end
		return nil
	end
	local real_getenv = os.getenv
	os.getenv = scripted_getenv(session.env or {}, real_getenv)
	Display._set_for_test(session.kind, session.desktop or "")
	Shell._set_runner(respond)
	local ok, result = pcall(helpers.with_available_programs, installed, function()
		return capture(function() body(helpers.load_module(SWITCHER), commands, pressed, press) end)
	end)
	Shell._reset_runner()
	Display._set_for_test(nil, nil)
	os.getenv = real_getenv
	if not ok then error(result, 0) end
	return result
end

--- The only lines of one level.
local function at(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " then out[#out + 1] = line:sub(#level + #TAG + 3) end
	end
	return out
end

local function x11(listing, extra)
	local session = { kind = "x11", tools = { wmctrl = true }, answers = { ["wmctrl -d"] = listing } }
	for key, value in pairs(extra or {}) do session[key] = value end
	return session
end

local function kde(current, count, tool)
	return { kind = "wayland", desktop = "kde", tools = { [tool or "qdbus6"] = true },
		answers = { ["KWin.currentDesktop"] = current, ["VirtualDesktopManager.count"] = count } }
end

local function sway(answer)
	return { kind = "wayland", desktop = "sway", tools = { swaymsg = true }, answers = { get_workspaces = answer } }
end

local function hyprland(active, workspaces)
	return { kind = "wayland", desktop = "hyprland", tools = { hyprctl = true },
		answers = { ["-j activeworkspace"] = active, ["-j workspaces"] = workspaces } }
end

--- A failed listing presses the plain shortcut and says why.
local function falls_back(session, reason, direction, combo)
	local lines = in_session(session, function(Switcher, _, pressed, press)
		helpers.assert_eq(Switcher.switch(direction or "next", false, press), "pressed")
		helpers.assert_eq(pressed, { combo or "ctrl+alt+Right" })
	end)
	local warnings = at(lines, "warn")
	helpers.assert_eq(#warnings, 1)
	helpers.assert_contains(warnings[1], reason)
	helpers.assert_contains(warnings[1], "— pressing " .. (combo or "ctrl+alt+Right") .. " instead.")
end





-- ===============================
-- ===============================
-- ======= 1/ X11 wmctrl =========
-- ===============================
-- ===============================

helpers.describe("workspace switcher answers: wmctrl", function()
	helpers.it("lists and switches with one bounded command each, and logs both ends", function()
		local lines = in_session(x11(WMCTRL_FIRST), function(Switcher, commands, _, press)
			helpers.assert_eq(Switcher.switch("next", false, press), "switched")
			helpers.assert_eq(commands, {
				TIMEOUT .. "/usr/bin/wmctrl -d 2>/dev/null",
				TIMEOUT .. "/usr/bin/wmctrl -s '1' >/dev/null 2>&1",
			})
			helpers.assert_eq(Switcher.switch("prev", false, press), "stayed")
			helpers.assert_eq(Switcher.detect().name, "wmctrl")
		end)
		helpers.assert_eq(at(lines, "debug"), {
			"wmctrl switched from workspace 1 to 2 of 3.",
			"Workspace 1 of 3 is an edge — the plain step stays.",
		})
		helpers.assert_eq(at(lines, "warn"), {})
	end)

	helpers.it("a single workspace stays even when wrapping", function()
		local lines = in_session(x11("0  * DG\n"), function(Switcher, commands, pressed, press)
			helpers.assert_eq(Switcher.switch("next", true, press), "stayed")
			helpers.assert_eq(#commands, 1)
			helpers.assert_eq(pressed, {})
		end)
		helpers.assert_eq(at(lines, "debug"), { "Workspace 1 of 1 is an edge — the wrapping step stays." })
	end)

	helpers.it("an unconfirmed switch says no second command was sent", function()
		local lines = in_session(x11(WMCTRL_FIRST, { fail_switch = true }), function(Switcher, _, _, press)
			helpers.assert_eq(Switcher.switch("next", false, press), "unconfirmed")
		end)
		helpers.assert_eq(at(lines, "warn"), { "wmctrl did not confirm the workspace switch; no second command was sent." })
	end)

end)

helpers.describe("workspace switcher answers: wmctrl failures and misuse", function()
	helpers.it("a failed or empty listing presses the desktop's shortcut with its reason", function()
		falls_back(x11(false), "(/usr/bin/wmctrl -d failed: simulated command failure)")
		falls_back(x11(""), "(wmctrl -d listed no desktop)", "prev", "ctrl+alt+Left")
	end)

	helpers.it("reads leading spaces and desktop numbers of several digits", function()
		local Switcher = helpers.load_module(SWITCHER)
		helpers.assert_eq(Switcher.parse_wmctrl("  9  - DG\r\n 10  * DG\n\n"), { ids = { "9", "10" }, index = 1 })
		local ok, err = pcall(Switcher.parse_wmctrl, "0  * DG\nx 1  - DG\n")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, "unexpected wmctrl -d line: x 1  - DG")
		-- These reasons reach the log as they are, without a source position.
		for listing, reason in pairs({
			["0  - a\n"] = "wmctrl -d marks no current desktop",
			["0  * a\n1  * b\n"] = "wmctrl -d marks two current desktops",
		}) do
			helpers.assert_eq({ pcall(Switcher.parse_wmctrl, listing) }, { false, reason })
		end
	end)

	helpers.it("without wmctrl only a wrapping step warns that it cannot wrap", function()
		local lines = in_session({ kind = "x11" }, function(Switcher, _, pressed, press)
			helpers.assert_eq(Switcher.switch("next", false, press), "pressed")
			helpers.assert_eq(Switcher.switch("prev", true, press), "pressed")
			helpers.assert_eq(pressed, { "ctrl+alt+Right", "ctrl+alt+Left" })
		end)
		helpers.assert_eq(at(lines, "warn"), {
			"This session cannot list its workspaces (tool:wmctrl) — moving one workspace without wrapping.",
		})
	end)

	helpers.it("a misuse is reported at the caller's line", function()
		in_session(x11(WMCTRL_FIRST), function(Switcher, commands, _, press)
			for _, case in ipairs({
				{ "up", false, press, "unknown direction 'up'" },
				{ "next", "yes", press, "needs a boolean wrap and a combo presser" },
				{ "next", true, "not a presser", "needs a boolean wrap and a combo presser" },
			}) do
				local ok, err = pcall(function() Switcher.switch(case[1], case[2], case[3]); return nil end)
				helpers.assert_eq(ok, false, case[4])
				helpers.assert_true(tostring(err):find("test_workspace_switcher_answers%.lua:%d+: workspace_switcher:") ~= nil,
					tostring(err))
				helpers.assert_contains(tostring(err), case[4])
			end
			helpers.assert_eq(commands, {})
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ KDE through KWin =======
-- ===================================
-- ===================================

helpers.describe("workspace switcher answers: KWin", function()
	helpers.it("asks and sets the desktop with the exact D-Bus calls", function()
		local lines = in_session(kde(" 2 \n", "3\n"), function(Switcher, commands, _, press)
			helpers.assert_eq(Switcher.switch("next", false, press), "switched")
			helpers.assert_eq(commands, {
				TIMEOUT .. "qdbus6 org.kde.KWin /KWin org.kde.KWin.currentDesktop 2>/dev/null",
				TIMEOUT .. "qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.count 2>/dev/null",
				TIMEOUT .. "qdbus6 org.kde.KWin /KWin org.kde.KWin.setCurrentDesktop '3' >/dev/null 2>&1",
			})
		end)
		helpers.assert_eq(at(lines, "debug"), { "KWin switched from workspace 2 to 3 of 3." })
	end)

	helpers.it("takes whichever D-Bus client is installed, qdbus6 first", function()
		for _, tool in ipairs({ "qdbus6", "qdbus-qt6", "qdbus", "qdbus-qt5" }) do
			in_session(kde("1", "2", tool), function(Switcher)
				helpers.assert_eq(Switcher.detect().binary, tool)
			end)
		end
		local all = { kind = "wayland", desktop = "kde",
			tools = { ["qdbus6"] = true, ["qdbus-qt6"] = true, qdbus = true, ["qdbus-qt5"] = true } }
		in_session(all, function(Switcher)
			helpers.assert_eq(Switcher.detect().binary, "qdbus6")
			helpers.assert_eq(Switcher.QDBUS_BINARIES, { "qdbus6", "qdbus-qt6", "qdbus", "qdbus-qt5" })
		end)
	end)

	helpers.it("accepts the first and last desktop of the largest plausible count only", function()
		local Switcher = helpers.load_module(SWITCHER)
		helpers.assert_eq(Switcher.parse_kwin("1", "1"), { ids = { 1 }, index = 0 })
		local state = Switcher.parse_kwin("4096", "4096")
		helpers.assert_eq({ #state.ids, state.ids[1], state.ids[4096], state.index }, { 4096, 1, 4096, 4095 })
		for _, case in ipairs({ { "1", "4097" }, { "1", "0" }, { "0", "3" }, { "4", "3" } }) do
			local ok, err = pcall(Switcher.parse_kwin, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "KWin's current desktop " .. case[1] .. " is outside its " .. case[2] .. " desktop(s)")
		end
	end)

	helpers.it("refuses an answer that is not a number, naming what KWin said", function()
		local Switcher = helpers.load_module(SWITCHER)
		for _, case in ipairs({ { "", "3" }, { "2", "" }, { "x2", "3" }, { "2", "3x" }, { "2 3", "3" } }) do
			local ok, err = pcall(Switcher.parse_kwin, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "KWin answered '" .. case[1] .. "' / '" .. case[2] .. "'")
		end
	end)

	helpers.it("a failed query presses the shortcut", function()
		falls_back(kde(false, "3"), "qdbus6 org.kde.KWin /KWin org.kde.KWin.currentDesktop failed")
		falls_back(kde("1", false), "VirtualDesktopManager.count failed")
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ sway and Hyprland =======
-- ====================================
-- ====================================

helpers.describe("workspace switcher answers: sway", function()
	helpers.it("lists with one JSON query and switches by name", function()
		local listing = '[{"name":"a","focused":true,"output":"o"},{"name":"b","focused":false,"output":"o"}]'
		local lines = in_session(sway(listing), function(Switcher, commands, _, press)
			helpers.assert_eq(Switcher.switch("next", false, press), "switched")
			helpers.assert_eq(commands, {
				TIMEOUT .. "/usr/bin/swaymsg -t get_workspaces -r 2>/dev/null",
				TIMEOUT .. "/usr/bin/swaymsg -- 'workspace \"b\"' >/dev/null 2>&1",
			})
		end)
		helpers.assert_eq(at(lines, "debug"), { "sway switched from workspace 1 to 2 of 2." })
	end)

	helpers.it("an empty, unreadable or unfocused listing presses the shortcut", function()
		falls_back(sway(""), "/usr/bin/swaymsg -t get_workspaces is not JSON: ")
		falls_back(sway("42"), "(/usr/bin/swaymsg -t get_workspaces is not JSON: 42)")
		falls_back(sway('"text"'), '(/usr/bin/swaymsg -t get_workspaces is not JSON: "text")')
		falls_back(sway("[]"), "(sway reports no focused workspace)")
		falls_back(sway('[{"name":"a","focused":false,"output":"o"}]'), "(sway reports no focused workspace)")
		falls_back(sway(false), "get_workspaces -r failed")
	end)

	helpers.it("a workspace without a usable name is refused", function()
		for _, name in ipairs({ '""', "7", "null" }) do
			falls_back(sway('[{"name":' .. name .. ',"focused":true,"output":"o"}]'),
				"(sway reports a workspace without a name)")
		end
	end)

	helpers.it("is found by its socket, and an empty socket variable is none", function()
		in_session({ kind = "wayland", desktop = "i3", env = { SWAYSOCK = "/run/s" }, tools = { swaymsg = true } },
			function(Switcher) helpers.assert_eq(Switcher.detect().name, "sway") end)
		in_session({ kind = "wayland", desktop = "gnome", env = { SWAYSOCK = "" }, tools = { swaymsg = true } },
			function(Switcher) helpers.assert_eq({ Switcher.detect() }, { nil, "unsupported" }) end)
		in_session({ kind = "wayland", desktop = "sway" }, function(Switcher)
			helpers.assert_eq({ Switcher.detect() }, { nil, "tool:swaymsg" })
		end)
	end)
end)

helpers.describe("workspace switcher answers: Hyprland", function()
	local ACTIVE = '{"id":1,"monitor":"DP-1"}'
	local ROW = '[{"id":2,"monitor":"DP-1"},{"id":1,"monitor":"DP-1"}]'

	helpers.it("lists with two JSON queries and dispatches by id", function()
		local lines = in_session(hyprland(ACTIVE, ROW), function(Switcher, commands, _, press)
			helpers.assert_eq(Switcher.switch("next", false, press), "switched")
			helpers.assert_eq(commands, {
				TIMEOUT .. "/usr/bin/hyprctl -j activeworkspace 2>/dev/null",
				TIMEOUT .. "/usr/bin/hyprctl -j workspaces 2>/dev/null",
				TIMEOUT .. "/usr/bin/hyprctl dispatch workspace '2' >/dev/null 2>&1",
			})
		end)
		helpers.assert_eq(at(lines, "debug"), { "Hyprland switched from workspace 1 to 2 of 2." })
	end)

	helpers.it("an empty, unreadable or unlisted answer presses the shortcut", function()
		falls_back(hyprland("", ROW), "/usr/bin/hyprctl activeworkspace is not JSON: ")
		falls_back(hyprland(ACTIVE, ""), "/usr/bin/hyprctl workspaces is not JSON: ")
		falls_back(hyprland('{"monitor":"DP-1"}', ROW), "(Hyprland reports no active workspace)")
		falls_back(hyprland('{"id":1}', ROW), "(Hyprland reports no active workspace)")
		falls_back(hyprland('{"id":7,"monitor":"DP-1"}', ROW), "(Hyprland's active workspace 7 is not a listed one)")
		falls_back(hyprland(false, ROW), "-j activeworkspace failed")
	end)

	helpers.it("leaves out the zero, special, unnumbered and other monitors' workspaces", function()
		local Switcher = helpers.load_module(SWITCHER)
		local state = Switcher.parse_hyprland({ id = 3, monitor = "a" }, {
			{ id = 3, monitor = "a" }, { id = 0, monitor = "a" }, { id = -98, monitor = "a" },
			{ id = "2", monitor = "a" }, { id = 2, monitor = "b" }, { id = 1, monitor = "a" },
		})
		helpers.assert_eq(state, { ids = { 1, 3 }, index = 1 })
	end)

	helpers.it("is found by its signature, and an empty variable is none", function()
		in_session({ kind = "wayland", desktop = "x", env = { HYPRLAND_INSTANCE_SIGNATURE = "s" }, tools = { hyprctl = true } },
			function(Switcher) helpers.assert_eq(Switcher.detect().name, "Hyprland") end)
		in_session({ kind = "wayland", desktop = "gnome", env = { HYPRLAND_INSTANCE_SIGNATURE = "" }, tools = { hyprctl = true } },
			function(Switcher) helpers.assert_eq({ Switcher.detect() }, { nil, "unsupported" }) end)
		in_session({ kind = "wayland", desktop = "hyprland" }, function(Switcher)
			helpers.assert_eq({ Switcher.detect() }, { nil, "tool:hyprctl" })
		end)
	end)
end)
