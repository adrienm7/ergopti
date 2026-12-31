--- tests/hardware/core/run_desktop_actions_live.lua

--- ==============================================================================
--- MODULE: Desktop Actions, Executed for Real
--- DESCRIPTION:
--- Run by run_desktop_actions_live.sh on Xvfb with a private session bus and a
--- throwaway HOME. Each action goes through the gesture manager's public
--- executor (gestures/engine/manager.lua execute_action), the one the
--- gestures and keyboard shortcuts call, and its effect is read back from the
--- desktop itself:
---   1. empty_trash, whose question is cancelled, leaves a real gio trash as
---      it was; confirmed, it empties it (files trashed with `gio trash`);
---   2. center_mouse moves the real X pointer to the centre of its monitor;
---   3. the window actions place, raise and minimize a real window, which
---      then receives every click and wheel notch of the pointer actions;
---   4. toggle_dark_mode flips the real GSettings color-scheme key, and two
---      overlapping toggles end where they started (LDS-002 serialization).
--- Exit 0 = every check held.
--- ==============================================================================

local uv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Shell = require("core.process.adapters.shell_runner")

for _, program in ipairs({ "gio", "xdotool", "gsettings", "luajit", "wmctrl", "xprop", "xwininfo", "xev",
	"stdbuf" }) do
	assert(Shell.exec_checked("command -v " .. program), program .. " is required")
end

local checks, failures = 0, 0
local function check(condition, text)
	checks = checks + 1
	if not condition then failures = failures + 1 end
	print((condition and "  ok   " or "  FAIL ") .. text)
	return condition
end

local function output(command)
	local ok, text = Shell.exec_checked(command)
	return ok and type(text) == "string" and text or ""
end

--- Polls until the predicate holds or the deadline passes. The predicate runs
--- shell reads, which drive the loop themselves: never from a callback.
local function settle(predicate, seconds)
	local deadline = uv.hrtime() + seconds * 1e9
	repeat
		uv.run("nowait")
		if predicate() then return true end
		uv.sleep(50)
	until uv.hrtime() > deadline
	return predicate()
end

require("core.i18n.engine.i18n").init()
local Manager = require("gestures.engine.manager")
local BackgroundCommands = require("gestures.engine.background_commands")
-- The daemon defers the result collector through its own event-loop adapter;
-- this host runs a bare luv loop, so it collects in the predicate.
local function idle()
	BackgroundCommands._collect_now()
	return BackgroundCommands.pending_count() == 0
end

print("=== desktop actions, executed for real ===")

-- 1) empty_trash
local trash = (os.getenv("XDG_DATA_HOME") or (os.getenv("HOME") .. "/.local/share")) .. "/Trash/files"
local work = assert(uv.fs_mkdtemp(os.getenv("HOME") .. "/trashed-XXXXXX"))
for index = 1, 3 do
	local fh = assert(io.open(work .. "/file-" .. index .. ".txt", "wb")); fh:write("trashed ", index, "\n"); fh:close()
end
check(Shell.run("gio trash " .. Shell.quote(work .. "/file-1.txt") .. " " .. Shell.quote(work .. "/file-2.txt")
	.. " " .. Shell.quote(work .. "/file-3.txt")), "three files are in the real trash")
local function trashed() return #output("ls -A " .. Shell.quote(trash) .. " 2>/dev/null"):gsub("%s+$", "") end
check(trashed() > 0, "the trash folder holds them")
-- empty_trash asks first (catalogue confirm): its question is the product's
-- own GTK dialog host, answered here as a user would, from the keyboard.
local WindowTitles = require("core.ui._generated.window_titles")
local title = WindowTitles.compose(require("core.i18n.engine.i18n").get("dialog.confirm_action.title"))
-- xdotool search --name does not match this UTF-8 title: compare each
-- visible window's name exactly.
local function answer(keys)
	return Shell.run("(t=" .. Shell.quote(title) .. "; w=; for i in $(seq 120); do"
		.. " for c in $(xdotool search --onlyvisible --name '' 2>/dev/null); do"
		.. " [ \"$(xdotool getwindowname \"$c\" 2>/dev/null)\" = \"$t\" ] && w=$c && break; done;"
		.. " [ -n \"$w\" ] && break; sleep 0.25; done; [ -n \"$w\" ] || exit 1; sleep 1;"
		.. " xdotool windowactivate --sync \"$w\"; xdotool windowfocus --sync \"$w\"; sleep 0.5; xdotool key " .. keys
		.. ") >/dev/null 2>&1 &")
end
answer("Escape")
check(Manager.execute_action("empty_trash", "phys"), "empty_trash is dispatched, its question cancelled")
check(settle(idle, 30) and trashed() > 0, "a cancelled question leaves the trash as it was")
answer("Tab Return")
check(Manager.execute_action("empty_trash", "phys"), "empty_trash is dispatched, its question confirmed")
check(settle(function() return idle() and trashed() == 0 end, 30), "the trash is empty afterwards")

-- 2) center_mouse
Shell.run("xdotool mousemove 7 9")
check(Manager.execute_action("center_mouse", "phys"), "center_mouse is dispatched")
local geometry = output("xdotool getdisplaygeometry")
local width, height = geometry:match("(%d+)%s+(%d+)")
width, height = tonumber(width), tonumber(height)
local function at_centre()
	local x, y = output("xdotool getmouselocation --shell"):match("X=(%d+)%s+Y=(%d+)")
	x, y = tonumber(x), tonumber(y)
	return x ~= nil and width ~= nil and math.abs(x - math.floor(width / 2)) <= 1 and math.abs(y - math.floor(height / 2)) <= 1
end
check(settle(function() return idle() and at_centre() end, 20), "the X pointer sits at the monitor centre: "
	.. output("xdotool getmouselocation --shell"):gsub("\n", " "))

-- 3) The window and pointer actions, on a real window under a real window
-- manager. xev prints each button it receives and takes any size.
local events = os.getenv("HOME") .. "/xev.log"
Shell.run("(stdbuf -oL xev -name ergopti-live -geometry 300x200+120+90 -event button >" .. Shell.quote(events) .. " 2>&1 &)")
local window = nil
check(settle(function()
	window = output("xdotool search --onlyvisible --name '^ergopti-live$' 2>/dev/null"):match("%d+")
	return window ~= nil
end, 20), "the test window is shown")
Shell.run("xdotool windowactivate --sync " .. window)

--- What the user sees of the window: xwininfo measures inside the title bar,
--- whose size the window manager publishes.
local function seen()
	local text = output("xwininfo -id " .. window)
	local x, y = text:match("Absolute upper%-left X:%s+(%-?%d+)"), text:match("Absolute upper%-left Y:%s+(%-?%d+)")
	local w, h = text:match("\n%s*Width:%s+(%d+)"), text:match("\n%s*Height:%s+(%d+)")
	local left, right, top, bottom = output("xprop -id " .. window .. " _NET_FRAME_EXTENTS")
		:match("= (%d+), (%d+), (%d+), (%d+)")
	if not (x and h and left) then return "unreadable" end
	return string.format("%d,%d,%d,%d", x - left, y - top, w + left + right, h + top + bottom)
end
local function area_text(x, y, w, h) return string.format("%d,%d,%d,%d", x, y, w, h) end
local half_w, half_h = math.floor(width / 2), math.floor(height / 2)
for _, case in ipairs({
	{ "snap_top_left", area_text(0, 0, half_w, half_h) },
	{ "snap_bottom_right", area_text(half_w, half_h, width - half_w, height - half_h) },
	{ "snap_bottom", area_text(0, half_h, width, height - half_h) },
}) do
	Manager.execute_action(case[1], "phys")
	check(settle(function() return seen() == case[2] end, 10), case[1] .. " fills " .. case[2] .. ": " .. seen())
end
Shell.run("wmctrl -i -r " .. window .. " -b add,maximized_vert,maximized_horz")
settle(function() return output("xprop -id " .. window .. " _NET_WM_STATE"):find("MAXIMIZED", 1, true) ~= nil end, 10)
Manager.execute_action("snap_top", "phys")
check(settle(function() return seen() == area_text(0, 0, width, half_h) end, 10),
	"snap_top places a maximized window too: " .. seen())
Manager.execute_action("always_on_top_toggle", "phys")
check(settle(function() return output("xprop -id " .. window .. " _NET_WM_STATE"):find("ABOVE", 1, true) ~= nil end, 10),
	"always_on_top_toggle keeps the window above")

local x, y, w, h = seen():match("(%-?%d+),(%-?%d+),(%d+),(%d+)")
Shell.run(string.format("xdotool mousemove %d %d", x + w / 2, y + h / 2))
for _, action in ipairs({ "left_click", "middle_click", "right_click", "double_click",
	"scroll_up", "scroll_down", "scroll_left", "scroll_right" }) do Manager.execute_action(action, "phys") end
local function pressed()
	local out = {}
	local fh = io.open(events, "rb")
	if not fh then return "" end
	for block in fh:read("*a"):gmatch("ButtonPress event.-\n\n") do out[#out + 1] = block:match("button (%d+)") end
	fh:close()
	return table.concat(out, " ")
end
local expected = "1 2 3 1 1 4 4 4 5 5 5 6 6 6 7 7 7"
check(settle(function() return pressed() == expected end, 10), "the window received every click and wheel notch: " .. pressed())

Manager.execute_action("minimize_window", "phys")
check(settle(function() return output("xwininfo -id " .. window):find("IsUnMapped", 1, true) ~= nil end, 10),
	"minimize_window hides the window")
Shell.run("xdotool windowkill " .. window)

-- 4) toggle_dark_mode
local KEY = "org.gnome.desktop.interface color-scheme"
local function scheme() return output("gsettings get " .. KEY):gsub("%s+$", "") end
Shell.run("gsettings set " .. KEY .. " default")
check(Manager.execute_action("toggle_dark_mode", "phys"), "toggle_dark_mode is dispatched")
check(settle(function() return idle() and scheme() == "'prefer-dark'" end, 20), "the real key reads prefer-dark: " .. scheme())
Manager.execute_action("toggle_dark_mode", "phys")
Manager.execute_action("toggle_dark_mode", "phys")
settle(idle, 20)
check(scheme() == "'prefer-dark'", "two overlapping toggles end where they started: " .. scheme())

print(string.format("%d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
