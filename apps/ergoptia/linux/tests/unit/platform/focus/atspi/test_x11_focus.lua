--- tests/unit/platform/focus/atspi/test_x11_focus.lua

--- ==============================================================================
--- MODULE: X11 Focus Query Tests
--- DESCRIPTION:
--- The focused-window identity is read from the X server in this process
--- instead of forking xdotool twice per poll (eight forks a second at idle).
--- The protocol logic is driven here through a scripted transport; the libxcb
--- transport itself is checked against a real X server by
--- tests/hardware/run_x11_focus_receipt.lua. The window_info cases pin that the
--- native route spawns nothing and that transport trouble degrades to xdotool.
--- ==============================================================================

local helpers = require("tests.helpers")

local ATOM_STRING, ATOM_WM_NAME, ATOM_WM_CLASS = 31, 39, 67

--- A scripted transport over a table of windows.
--- @param state table { active = id|nil, windows = { [id] = { title, wm_name, pid, wm_name_type } }, ... }
--- @return table transport
local function scripted(state)
	local atoms = { _NET_ACTIVE_WINDOW = 301, _NET_WM_NAME = 302, UTF8_STRING = 303, _NET_WM_PID = 304, _NET_CLIENT_LIST = 305,
		_NET_CURRENT_DESKTOP = 306 }
	state.connects, state.interns, state.disconnects = 0, 0, 0
	local function le32(value)
		return string.char(value % 256, math.floor(value / 256) % 256,
			math.floor(value / 65536) % 256, math.floor(value / 16777216) % 256)
	end
	return {
		connect = function()
			state.connects = state.connects + 1
			if state.refuse then return false, "no server" end
			return true
		end,
		disconnect = function() state.disconnects = state.disconnects + 1 end,
		healthy = function() return not state.broken end,
		root = function() return 1 end,
		geometry = function(window)
			local frame = state.frames and state.frames[window]
			if frame then return frame[1], frame[2], frame[3], frame[4] end
			return nil
		end,
		pointer = function()
			if not state.pointer then return nil end
			return state.pointer[1], state.pointer[2]
		end,
		selection_owner = function(selection) return selection == 1 and state.primary_owner or nil end,
		client_window_mask = function() return 0x1fffff end,
		intern = function(name) state.interns = state.interns + 1; return atoms[name] end,
		property = function(window, property)
			if window == 1 and property == atoms._NET_ACTIVE_WINDOW then
				if not state.active then return nil end
				return { type = 33, format = 32, bytes = le32(state.active) }
			end
			if window == 1 and property == atoms._NET_CURRENT_DESKTOP then
				if not state.desktop then return nil end
				return { type = 6, format = 32, bytes = le32(state.desktop) }
			end
			if window == 1 and property == atoms._NET_CLIENT_LIST then
				if not state.clients then return nil end
				local packed = {}
				for _, id in ipairs(state.clients) do packed[#packed + 1] = le32(id) end
				return { type = 33, format = 32, bytes = table.concat(packed) }
			end
			local entry = state.windows[window]
			if not entry then return nil end
			if property == atoms._NET_WM_NAME and entry.title then
				return { type = atoms.UTF8_STRING, format = 8, bytes = entry.title }
			elseif property == atoms._NET_WM_NAME then
				return { type = 0, format = 0, bytes = "" }
			elseif property == ATOM_WM_NAME and entry.wm_name then
				return { type = entry.wm_name_type or ATOM_STRING, format = 8, bytes = entry.wm_name }
			elseif property == atoms._NET_WM_PID and entry.pid then
				return { type = 6, format = 32, bytes = le32(entry.pid) }
			elseif property == ATOM_WM_CLASS and entry.wm_class then
				return { type = ATOM_STRING, format = 8, bytes = entry.wm_class }
			end
			return nil
		end,
	}
end

--- Loads a fresh module bound to a scripted transport.
--- @param state table
--- @return table focus
local function bound(state)
	local focus = helpers.load_module("platform.focus.x11_focus")
	focus._set_transport(scripted(state))
	return focus
end

helpers.describe("x11_focus: what the server is asked and how it is read", function()
	helpers.it("reads the active window, its UTF-8 title and its owner", function()
		local state = { active = 77, windows = { [77] = { title = "Brouillon \195\169t\195\169", pid = 4242 } } }
		local id, title, pid, reason = bound(state).query()
		helpers.assert_eq(id, "77", "decimal, as xdotool prints it")
		helpers.assert_eq(title, "Brouillon \195\169t\195\169")
		helpers.assert_eq(pid, "4242")
		helpers.assert_nil(reason)
	end)

	helpers.it("falls back to WM_NAME and converts its Latin-1 bytes to UTF-8", function()
		local state = { active = 5, windows = { [5] = { wm_name = "caf\233" } } }
		local _, title, pid = bound(state).query()
		helpers.assert_eq(title, "caf\195\169")
		helpers.assert_nil(pid, "a window that states no owner has none")
	end)

	helpers.it("keeps only the first line of a title", function()
		local state = { active = 5, windows = { [5] = { title = "first\nsecond" } } }
		helpers.assert_eq(select(2, bound(state).query()), "first")
	end)

	helpers.it("answers nothing, without a reason, for no window or an untitled one", function()
		local focus = bound({ active = nil, windows = {} })
		helpers.assert_nil(focus.query())
		local untitled = bound({ active = 9, windows = { [9] = { pid = 1 } } })
		local id, _, _, reason = untitled.query()
		helpers.assert_nil(id)
		helpers.assert_nil(reason, "an untitled window is an answer, not a transport failure")
	end)

	helpers.it("knows whether the active window's application published the selection", function()
		local own, other = 0x04400000, 0x04600000
		for owner, expected in pairs({ [own + 0x2a] = true, [other + 0x2a] = false, [0] = false }) do
			local focus = bound({ active = own + 7, windows = {}, primary_owner = owner })
			helpers.assert_eq(focus.active_window_owns_primary(), expected, string.format("owner %x", owner))
		end
		helpers.assert_eq(bound({ active = nil, windows = {}, primary_owner = own }).active_window_owns_primary(), false)
	end)

	helpers.it("interns each atom once per connection", function()
		local state = { active = 5, windows = { [5] = { title = "t", pid = 1 } } }
		local focus = bound(state)
		focus.query()
		local after_first = state.interns
		focus.query(); focus.query()
		helpers.assert_eq(state.interns, after_first, "polls after the first intern nothing")
	end)
end)

helpers.describe("x11_focus: the frames the preview is placed by (preview-no-fork)", function()
	helpers.it("reads the screen and the active window in this process", function()
		local focus = bound({ active = 7, windows = {}, frames = { [1] = { 0, 0, 1920, 1080 }, [7] = { -5, 40, 800, 600 } } })
		helpers.assert_eq(focus.screen_frame(), { x = 0, y = 0, w = 1920, h = 1080 })
		helpers.assert_eq(focus.active_frame(), { x = -5, y = 40, w = 800, h = 600 })
	end)

	helpers.it("answers nothing without a reason when no window is active or it is gone", function()
		local frame, reason = bound({ windows = {}, frames = {} }).active_frame()
		helpers.assert_nil(frame)
		helpers.assert_nil(reason, "no active window is an answer, not transport trouble")
		frame, reason = bound({ active = 7, windows = {}, frames = {} }).active_frame()
		helpers.assert_nil(frame)
		helpers.assert_nil(reason)
	end)

	helpers.it("gives a reason only for transport trouble, so the caller may ask xdotool", function()
		local focus = bound({ windows = {}, refuse = true })
		focus.RECONNECT_MS = 0
		local _, screen_reason = focus.screen_frame()
		helpers.assert_contains(screen_reason, "no server")
		local _, frame_reason = focus.active_frame()
		helpers.assert_contains(frame_reason, "no server")
		local _, unbound = helpers.load_module("platform.focus.x11_focus").screen_frame()
		helpers.assert_contains(unbound, "no X transport")
	end)
end)

helpers.describe("x11_focus: connection lifecycle", function()
	helpers.it("reports a refused connection as a reason and retries only after the delay", function()
		local state = { active = 5, windows = { [5] = { title = "t" } }, refuse = true }
		local focus = bound(state)
		focus.RECONNECT_MS = 60000
		local id, _, _, reason = focus.query()
		helpers.assert_nil(id)
		helpers.assert_contains(reason, "no server")
		helpers.assert_eq(state.connects, 1)
		local _, _, _, again = focus.query()
		helpers.assert_contains(again, "retry pending")
		helpers.assert_eq(state.connects, 1, "no second attempt inside the delay")
		focus.RECONNECT_MS = 0
		state.refuse = false
		helpers.assert_eq(focus.query(), "5", "a later attempt connects")
		helpers.assert_eq(state.connects, 2)
	end)

	helpers.it("drops a broken connection and reconnects on the next query", function()
		local state = { active = 5, windows = { [5] = { title = "t" } } }
		local focus = bound(state)
		focus.RECONNECT_MS = 0
		helpers.assert_eq(focus.query(), "5")
		state.broken = true
		-- The broken connection is closed and reopened inside the same query.
		helpers.assert_eq(focus.query(), "5")
		helpers.assert_true(state.disconnects >= 1, "the broken connection was closed")
		helpers.assert_true(state.connects >= 2, "and opened again")
	end)

	helpers.it("answers with a reason when no transport is bound", function()
		local focus = helpers.load_module("platform.focus.x11_focus")
		local _, _, _, reason = focus.query()
		helpers.assert_contains(reason, "no X transport")
	end)
end)

helpers.describe("window_info: the native X11 route", function()
	--- window_info on X11 with a scripted transport and a recording shell.
	local function under(state, shell_answers)
		local display = helpers.load_module("core.ui.engine.display_server")
		display._set_for_test(display.X11, "x11 focus fixture")
		package.loaded["core.ui.engine.display_server"] = display
		local shell = helpers.load_module("core.process.adapters.shell_runner")
		local commands = {}
		shell._set_runner(function(command)
			commands[#commands + 1] = command
			for pattern, answer in pairs(shell_answers or {}) do
				if command:find(pattern, 1, true) then return answer end
			end
			return ""
		end)
		local focus = helpers.load_module("platform.focus.x11_focus")
		focus._set_transport(scripted(state))
		package.loaded["platform.focus.x11_focus"] = focus
		local window = helpers.load_module("platform.focus.window_info")
		window._reset_state()
		return window, commands, shell
	end

	helpers.it("spawns nothing to poll an unchanged window", function()
		local state = { active = 12, windows = { [12] = { title = "Notes", pid = 1337 } } }
		local window, commands, shell = under(state, { ["/proc/1337/comm"] = "editor\n" })
		local info, identity = window.focused_snapshot()
		helpers.assert_eq(info.appId, "editor")
		helpers.assert_eq(info.windowTitle, "Notes")
		helpers.assert_eq(identity, "x11:1337:12")
		local after_first = #commands
		for _ = 1, 20 do window.focused_snapshot() end
		helpers.assert_eq(#commands, after_first, "twenty polls of the same window spawned " .. (#commands - after_first))
		shell._reset_runner()
	end)

	helpers.it("never starts xdotool while the server answers", function()
		local state = { active = 12, windows = { [12] = { title = "Notes", pid = 1337 } } }
		local window, commands, shell = under(state, { ["/proc/1337/comm"] = "editor\n" })
		window.focused_snapshot()
		for _, command in ipairs(commands) do
			helpers.assert_true(not command:find("xdotool", 1, true), "unexpected: " .. command)
		end
		shell._reset_runner()
	end)

	helpers.it("treats no window as no answer without asking xdotool", function()
		local state = { active = nil, windows = {} }
		local window, commands, shell = under(state)
		local info = window.focused_snapshot()
		helpers.assert_eq(info.appId, "")
		helpers.assert_eq(#commands, 0)
		shell._reset_runner()
	end)

	helpers.it("degrades to xdotool when the server cannot be reached", function()
		local state = { active = 12, windows = {}, refuse = true }
		local window, commands, shell = under(state, {
			["xdotool getactivewindow"] = "0x5\n", ["xdotool getwindowname"] = "Fallback\n",
			["xdotool getwindowpid"] = "77\n", ["/proc/77/comm"] = "term\n" })
		local info = window.focused_snapshot()
		helpers.assert_eq(info.windowTitle, "Fallback")
		helpers.assert_eq(info.appId, "term")
		local asked = false
		for _, command in ipairs(commands) do if command:find("xdotool getactivewindow", 1, true) then asked = true end end
		helpers.assert_true(asked, "the tools were asked when the server was unreachable")
		shell._reset_runner()
	end)
end)

-- ADD-3 (decided by the maintainer on 2026-11-11): one Linux application
-- identity under X11 and Wayland. X11 reports the WM_CLASS class, the name
-- sway's window_properties.class and the desktop compositors report; the
-- kernel's 15-byte /proc/<pid>/comm is only the fallback.
helpers.describe("window_info: the X11 identity is the WM class (add3-app-identity)", function()
	local function under(state, comm)
		local display = helpers.load_module("core.ui.engine.display_server")
		display._set_for_test(display.X11, "x11 identity fixture")
		package.loaded["core.ui.engine.display_server"] = display
		local shell = helpers.load_module("core.process.adapters.shell_runner")
		shell._set_runner(function(command)
			if command:find("/comm", 1, true) then return comm end
			return ""
		end)
		local focus = helpers.load_module("platform.focus.x11_focus")
		focus._set_transport(scripted(state))
		package.loaded["platform.focus.x11_focus"] = focus
		local window = helpers.load_module("platform.focus.window_info")
		window._reset_state()
		window._set_proc_comm_reader_for_test(function() return (comm:gsub("\n$", "")) end)
		return window, shell
	end

	helpers.it("names the focused window by its WM_CLASS class, not its cut process name (add3-app-identity)", function()
		local state = { active = 12, clients = { 12 }, windows = {
			[12] = { title = "Terminal", pid = 1337, wm_class = "gnome-terminal-server\0Gnome-terminal\0" } } }
		local window, shell = under(state, "gnome-terminal-\n")
		local info = window.focused_snapshot()
		helpers.assert_eq(info.appId, "Gnome-terminal", "the X11 identity must be the class, as on Wayland")
		helpers.assert_eq(window.getAll()[1].appId, "Gnome-terminal", "the window list names it the same way")
		shell._reset_runner()
	end)

	helpers.it("falls back to the process name for a window without WM_CLASS (add3-app-identity)", function()
		local state = { active = 12, clients = { 12 }, windows = { [12] = { title = "Notes", pid = 1337 } } }
		local window, shell = under(state, "editor\n")
		helpers.assert_eq(window.focused_snapshot().appId, "editor")
		helpers.assert_eq(window.getAll()[1].appId, "editor")
		shell._reset_runner()
	end)
end)

helpers.describe("x11_focus: the managed window list", function()
	helpers.it("(linux-open-apps) lists every managed window with its title and owner, in this process", function()
		local state = { clients = { 21, 22 }, windows = {
			[21] = { title = "Notes", pid = 100 }, [22] = { title = "Terminal", pid = 200 } } }
		local windows, reason = bound(state).clients()
		helpers.assert_nil(reason)
		helpers.assert_eq(#windows, 2)
		helpers.assert_eq(windows[1], { id = 21, title = "Notes", pid = 100 })
		helpers.assert_eq(windows[2], { id = 22, title = "Terminal", pid = 200 })
	end)

	helpers.it("(linux-open-apps) answers an empty list, not a failure, when the window manager publishes none", function()
		local windows, reason = bound({ windows = {} }).clients()
		helpers.assert_eq(windows, {})
		helpers.assert_nil(reason)
	end)

	helpers.it("(linux-open-apps) answers a reason when the server cannot be reached", function()
		local windows, reason = bound({ refuse = true, windows = {} }).clients()
		helpers.assert_nil(windows)
		helpers.assert_contains(reason, "no server")
	end)

	helpers.it("(linux-open-apps) answers a reason when no transport is bound", function()
		local windows, reason = helpers.load_module("platform.focus.x11_focus").clients()
		helpers.assert_nil(windows)
		helpers.assert_contains(reason, "no X transport")
	end)
end)

helpers.describe("window_info and the diagnostic snapshot: the open applications", function()
	local function session(kind, state, shell_answers)
		local display = helpers.load_module("core.ui.engine.display_server")
		display._set_for_test(kind, "x11 clients fixture")
		package.loaded["core.ui.engine.display_server"] = display
		local shell = helpers.load_module("core.process.adapters.shell_runner")
		local commands = {}
		shell._set_runner(function(command)
			commands[#commands + 1] = command
			for pattern, answer in pairs(shell_answers or {}) do
				if command:find(pattern, 1, true) then return answer end
			end
			return ""
		end)
		local focus = helpers.load_module("platform.focus.x11_focus")
		focus._set_transport(scripted(state))
		package.loaded["platform.focus.x11_focus"] = focus
		local window = helpers.load_module("platform.focus.window_info")
		window._reset_state()
		-- The process names come from /proc, which a fixture pid does not have.
		window._set_proc_comm_reader_for_test(function(pid) return pid == 100 and "editor" or "term" end)
		package.loaded["platform.focus.window_info"] = window
		return display, commands, shell
	end

	local STATE = function()
		return { clients = { 21, 22, 23 }, windows = {
			[21] = { title = "Notes", pid = 100 }, [22] = { title = "Other notes", pid = 100 },
			[23] = { title = "Shell", pid = 200 } } }
	end
	local COMM = { ["/proc/100/comm"] = "editor\n", ["/proc/200/comm"] = "term\n" }

	helpers.it("(linux-open-apps) window_info lists windows from the server and never forks wmctrl", function()
		local display, commands, shell = session("x11", STATE(), COMM)
		local infos = package.loaded["platform.focus.window_info"].getAll()
		helpers.assert_eq(#infos, 3)
		for _, command in ipairs(commands) do
			helpers.assert_true(not command:find("wmctrl", 1, true), "unexpected: " .. command)
		end
		shell._reset_runner()
		display._set_for_test(display.X11, "restored")
	end)

	helpers.it("(linux-open-apps) the snapshot lists one entry per open application on X11, with details only", function()
		local display, _, shell = session("x11", STATE(), COMM)
		local Bridge = helpers.load_module("diagnostics.ui.healthcheck.bridge")
		helpers.assert_nil(Bridge.build_snapshot({}, false).sections.system.running_apps,
			"the open applications are opt-in")
		helpers.assert_eq(Bridge.build_snapshot({}, true).sections.system.running_apps, { "editor", "term" })
		shell._reset_runner()
		display._set_for_test(display.X11, "restored")
	end)

	helpers.it("(linux-open-apps) the snapshot omits the field on Wayland instead of reporting an empty list", function()
		local display, _, shell = session("wayland", STATE(), COMM)
		local Bridge = helpers.load_module("diagnostics.ui.healthcheck.bridge")
		helpers.assert_nil(Bridge.build_snapshot({}, true).sections.system.running_apps)
		shell._reset_runner()
		display._set_for_test(display.X11, "restored")
	end)
end)

helpers.describe("window_info native process-name records", function()
	for _, case in ipairs({ { "ordinary", "owned" }, { "embedded LF", "owned\nother" },
		{ "leading LF", "\nowned" }, { "trailing LF", "owned\n" }, { "CR", "owned\r" },
		{ "boundary spaces", " owned " } }) do
		helpers.it("(window-native-comm) preserves focused and listed kernel names with " .. case[1], function()
			local ffi = require("ffi")
			ffi.cdef("int prctl(int option, ...);")
			local names = { "core.process.adapters.shell_runner", "platform.focus.window_info", "platform.focus.x11_focus", "core.ui.engine.display_server" }
			local previous = {}
			for _, name in ipairs(names) do previous[name] = package.loaded[name] end
			local file = assert(io.open("/proc/self/comm", "rb"))
			local original = assert(file:read("*a")):gsub("\n$", "")
			assert(file:close())
			local function rename(value)
				assert(ffi.C.prctl(15, ffi.cast("const char *", value), 0, 0, 0) == 0)
			end
			local called, detail = pcall(function()
				rename(case[2])
				local pid = require("luv").os_getpid()
				local shell = helpers.load_module("core.process.adapters.shell_runner")
				package.loaded["core.process.adapters.shell_runner"] = shell
				local display = helpers.load_module("core.ui.engine.display_server")
				display._set_for_test("x11", "owned")
				package.loaded["core.ui.engine.display_server"] = display
				package.loaded["platform.focus.x11_focus"] = bound({ active = 77, clients = { 77 }, windows = { [77] = { title = "Owned", pid = pid } } })
				local window = helpers.load_module("platform.focus.window_info")
				local focused = window.getFocused()
				local listed = window.getAll()
				helpers.assert_eq(#listed, 1, "The native X11 inventory contains the exact owned process")
				helpers.assert_eq({ focused = focused.appId, listed = listed[1].appId },
					{ focused = case[2], listed = case[2] }, "Both actual procfs consumers must preserve the same native name")
			end)
			rename(original)
			for _, name in ipairs(names) do package.loaded[name] = previous[name] end
			if not called then error(detail, 0) end
		end)
	end
end)

helpers.describe("x11_focus: metrics readings of the root window", function()
	helpers.it("linux-space-change: reads the EWMH current desktop, and says when there is none", function()
		local state = { windows = {}, desktop = 3 }
		local focus = bound(state)
		helpers.assert_eq(focus.current_desktop(), 3)
		state.desktop = nil
		local desktop, reason = focus.current_desktop()
		helpers.assert_nil(desktop)
		helpers.assert_contains(reason, "no current desktop")
	end)

	helpers.it("pointer-distance-pixels: reads the cursor in screen pixels on the root window", function()
		local state = { windows = {}, pointer = { 640, 360 } }
		local focus = bound(state)
		local x, y = focus.pointer_position()
		helpers.assert_eq({ x, y }, { 640, 360 })
		state.pointer = nil
		local none, reason = focus.pointer_position()
		helpers.assert_nil(none)
		helpers.assert_contains(reason, "another screen")
	end)
end)
