--- tests/unit/platform/focus/windows/test_window_info_x11.lua

--- ==============================================================================
--- MODULE: Window Information Under X11 Tests
--- DESCRIPTION:
--- The focused window and the window list of an X11 session: which route asks,
--- how a window is named, and when its identity is asked for again.
--- ==============================================================================

local helpers = require("tests.helpers")
local WindowSession = require("tests.support.platform.focus_windows.window_session")

local TAG, info = WindowSession.TAG, WindowSession.info
local EMPTY = info("", "")

--- An X server showing one window the case may change.
--- @param shown table { id, title, pid, class }
--- @return table answers
local function showing(shown)
	shown.asked = 0
	return {
		query = function() return shown.id, shown.title, shown.pid end,
		window_class = function(id)
			helpers.assert_eq(id, shown.id, "the class belongs to the focused window")
			shown.asked = shown.asked + 1
			return shown.class
		end,
	}
end

--- Levels of the lines written, in order.
local function levels(session)
	local out = {}
	for index, line in ipairs(session.lines) do
		helpers.assert_eq(line.tag, TAG)
		out[index] = line.level
	end
	return out
end

helpers.describe("window_info under X11: the native query", function()
	helpers.it("names the window by its class and starts no program", function()
		local session = WindowSession.open({ kind = "x11", x11 = showing({ id = "12", title = "Notes", pid = "77", class = "Editor" }) })
		helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("Editor", "Notes"), "x11:77:12", 77 })
		helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("Editor", "Notes"), "x11:77:12", 77 },
			"the same answer while nothing changes")
		helpers.assert_eq({ session.window.focused_snapshot() }, { info("Editor", "Notes"), "x11:77:12" })
		helpers.assert_eq(session.window.focused_identity(), "x11:77:12")
		helpers.assert_eq({ #session.ran, #session.lines }, { 0, 0 })
	end)

	helpers.it("names a window without a class by its process", function()
		for _, class in ipairs({ false, "" }) do
			local session = WindowSession.open({ kind = "x11", commands = { ["cat '/proc/77/comm'"] = "editor\n" },
				x11 = showing({ id = "12", title = "Notes", pid = "77", class = class or nil }) })
			helpers.assert_eq(session.window.getFocused(), info("editor", "Notes"))
			helpers.assert_eq(session.ran, { helpers.program("cat") .. " '/proc/77/comm'" })
		end
	end)

	helpers.it("answers nothing for no window or an untitled one, and asks no other tool", function()
		for _, shown in ipairs({ {}, { id = "12", pid = "77" }, { title = "Notes" } }) do
			local session = WindowSession.open({ kind = "x11", x11 = showing(shown), commands = { xdotool = "9\n" } })
			helpers.assert_eq({ session.window.focused_process_snapshot() }, { EMPTY })
			helpers.assert_eq(#session.ran, 0)
		end
	end)

	helpers.it("asks for the class once per window, title and owner", function()
		local shown = { id = "12", title = "Notes", pid = "77", class = "Editor" }
		local session = WindowSession.open({ kind = "x11", x11 = showing(shown) })
		for _ = 1, 3 do session.window.getFocused() end
		helpers.assert_eq(shown.asked, 1)
		for step, change in ipairs({ { id = "13" }, { title = "Letters" }, { pid = "78" } }) do
			for field, value in pairs(change) do shown[field] = value end
			shown.class = "Editor" .. step
			for _ = 1, 2 do helpers.assert_eq(session.window.getFocused().appId, "Editor" .. step, next(change)) end
			helpers.assert_eq(shown.asked, step + 1, next(change))
		end
		session.window._reset_state()
		session.window.getFocused()
		helpers.assert_eq(shown.asked, 5, "a reset forgets the window")
	end)

	helpers.it("asks again as long as the window has no name", function()
		local shown = { id = "12", title = "Notes", pid = nil }
		local session = WindowSession.open({ kind = "x11", x11 = showing(shown) })
		helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("", "Notes"), "x11::12" })
		shown.class = "Editor"
		for _ = 1, 2 do helpers.assert_eq(session.window.getFocused().appId, "Editor") end
		helpers.assert_eq(shown.asked, 2, "a window without a stated owner is remembered too")
	end)
end)

helpers.describe("window_info under X11: xdotool", function()
	local ANSWERS = { ["/usr/bin/xdotool getactivewindow"] = "12\n", ["/usr/bin/xdotool getwindowname '12'"] = "Notes\n",
		["/usr/bin/xdotool getwindowpid '12'"] = "77\n", ["/proc/77/comm"] = "editor\n" }

	--- The answers without one of them.
	local function without(part)
		local out = {}
		for key, value in pairs(ANSWERS) do if not key:find(part, 1, true) then out[key] = value end end
		return out
	end

	helpers.it("answers when no transport is bound", function()
		local session = WindowSession.open({ kind = "x11", commands = ANSWERS })
		helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("editor", "Notes"), "x11:77:12", 77 })
		helpers.assert_eq(#session.ran, 4)
		for index = 1, 3 do helpers.assert_contains(session.ran[index], " 2>/dev/null") end
		helpers.assert_eq(session.lines, {}, "this is the normal route here")
	end)

	helpers.it("answers for a server in trouble, whose class is not asked, and says so", function()
		local session = WindowSession.open({ kind = "x11", commands = ANSWERS,
			x11 = { query = function() return nil, nil, nil, "connection retry pending" end } })
		helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("editor", "Notes"), "x11:77:12", 77 })
		helpers.assert_eq(levels(session), { "debug" })
	end)

	helpers.it("answers nothing when xdotool names no window or no title", function()
		for part, count in pairs({ getactivewindow = 1, getwindowname = 2 }) do
			local session = WindowSession.open({ kind = "x11", commands = without(part) })
			helpers.assert_eq({ session.window.focused_process_snapshot() }, { EMPTY }, part)
			helpers.assert_eq(#session.ran, count, part .. ": nothing more is asked")
		end
	end)

	helpers.it("keeps the window when only its process is unknown", function()
		local session = WindowSession.open({ kind = "x11", commands = without("getwindowpid") })
		helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("", "Notes"), "x11::12" })
	end)
end)

helpers.describe("window_info under X11: the window list", function()
	helpers.it("lists the server's windows, each process read once", function()
		local session = WindowSession.open({ kind = "x11", x11 = { clients = function()
			return { { title = "Notes", pid = 1, class = "Editor" }, { title = "a", pid = 1 }, { title = "b", pid = 1, class = "" },
				{ title = "c", pid = 0 }, { title = "" } }
		end } })
		local read = {}
		session.window._set_proc_comm_reader_for_test(function(pid) read[#read + 1] = pid; return "init" end)
		helpers.assert_eq(session.window.getAll(),
			{ info("Editor", "Notes"), info("init", "a"), info("init", "b"), info("", "c"), info("", "") })
		helpers.assert_eq(read, { 1 }, "neither a named window nor process 0 is read")
		helpers.assert_eq({ #session.ran, #session.lines, session.probed }, { 0, 0, {} })
	end)

	helpers.it("asks wmctrl under a deadline when the server cannot answer, and says so", function()
		local session = WindowSession.open({ kind = "x11", programs = { wmctrl = true },
			commands = { ["wmctrl -lp"] = "0x01  0 0  host Notes\nnot a window\n" },
			x11 = { clients = function() return nil, "no server" end } })
		helpers.assert_eq(session.window.getAll(), { info("", "Notes") })
		helpers.assert_eq(session.ran, { "/usr/bin/timeout 1 /usr/bin/wmctrl -lp 2>/dev/null" })
		helpers.assert_eq(levels(session), { "debug", "warn" }, "the route, then the line that is no window")
		helpers.assert_contains(session.lines[2].text, "not a window")
	end)

	helpers.it("warns again about a missing wmctrl only after a reset", function()
		local session = WindowSession.open({ kind = "x11" })
		for _ = 1, 2 do helpers.assert_eq(session.window.getAll(), {}) end
		session.window._reset_state()
		session.window.getAll()
		helpers.assert_eq(levels(session), { "warn", "warn" })
		helpers.assert_eq({ session.probed, #session.ran }, { { wmctrl = 3 }, 0 })
	end)

	helpers.it("is empty, with an error, when wmctrl fails or the server's answer breaks", function()
		local failed = WindowSession.open({ kind = "x11", programs = { wmctrl = true },
			commands = { wmctrl = { ok = false, output = "0x01  0 0  host Notes\n", error = "exit 1" } } })
		helpers.assert_eq(failed.window.getAll(), {}, "a failed command's output is no list")
		helpers.assert_eq(levels(failed), { "error" })
		local broken = WindowSession.open({ kind = "x11", x11 = { clients = function() error("lost", 0) end } })
		helpers.assert_eq(broken.window.getAll(), {})
		helpers.assert_eq(levels(broken), { "error" })
	end)

	helpers.it("is empty outside X11 and asks nothing", function()
		for _, kind in ipairs({ "wayland", "unknown" }) do
			local session = WindowSession.open({ kind = kind, programs = { wmctrl = true },
				x11 = { clients = function() return { { title = "Notes", class = "Editor" } } end } })
			helpers.assert_eq({ session.window.getAll(), session.probed }, { {}, {} }, kind)
		end
	end)
end)

helpers.describe("window_info under X11: parsing the window list", function()
	helpers.it("reads each window line and reports the others", function()
		local session = WindowSession.open({ kind = "x11" })
		local parse = session.window._parse_wmctrl_list
		helpers.assert_eq(parse("0x0a -1 12 host \n0x0b  3 0   N/A  two  spaces\r\n\n"),
			{ { id = "0x0a", pid = 12, title = "" }, { id = "0x0b", pid = 0, title = " two  spaces" } })
		helpers.assert_eq({ parse(""), parse(nil), #session.lines }, { {}, {}, 0 })
		helpers.assert_eq(parse("0x0a 0 none host x"), {})
		helpers.assert_eq(levels(session), { "warn" })
	end)
end)

helpers.describe("window_info under X11: a process's name", function()
	--- The name the list gives to a window of this process, over a scripted /proc file.
	local function name_of(open_file)
		local session = WindowSession.open({ kind = "x11", x11 = { clients = function() return { { title = "t", pid = 4242 } } end } })
		local original, asked = io.open, nil
		io.open = function(path, mode) asked = { path, mode }; return open_file() end
		local ok, windows = pcall(session.window.getAll)
		io.open = original
		assert(ok, windows)
		helpers.assert_eq(asked, { "/proc/4242/comm", "rb" })
		helpers.assert_eq(session.lines, {}, "a process may end at any moment")
		return windows[1].appId
	end

	--- A file handle with these answers.
	local function handle(read, closed)
		return function() return { read = function(_, what) return what == "*a" and read or nil end, close = function() return closed end } end
	end

	helpers.it("is read whole, without the kernel's last line feed only", function()
		helpers.assert_eq(name_of(handle("my app\n", true)), "my app")
		helpers.assert_eq(name_of(handle("a\nb\n\n", true)), "a\nb\n")
	end)

	helpers.it("is unknown for a process that is gone, before, while or after it is read", function()
		helpers.assert_eq(name_of(function() return nil, "No such file" end), "")
		helpers.assert_eq(name_of(handle(nil, true)), "")
		helpers.assert_eq(name_of(handle("app\n", nil)), "")
	end)

	helpers.it("comes from the injected reader until the next reset", function()
		local session = WindowSession.open({ kind = "x11", x11 = { clients = function() return { { title = "t", pid = 2147483000 } } end } })
		session.window._set_proc_comm_reader_for_test(function() return "injected" end)
		helpers.assert_eq(session.window.getAll()[1].appId, "injected")
		session.window._reset_state()
		helpers.assert_eq(session.window.getAll()[1].appId, "", "no such process here")
	end)
end)

helpers.describe("window_info under X11: binding the server", function()
	helpers.it("says which route the focus queries take", function()
		for level, answer in pairs({ info = { true }, warn = { false, "libxcb is not installed" } }) do
			local session = WindowSession.open({ kind = "x11", x11 = { use_xcb = function() return answer[1], answer[2] end } })
			helpers.assert_eq(session.window.use_native_x11(), answer[1])
			helpers.assert_eq(levels(session), { level })
		end
	end)

	helpers.it("offers the server's readings to the metrics on a native X11 session only", function()
		local readings = { pointer_position = function() end, current_desktop = function() end, active_topology = function() end }
		helpers.assert_eq(WindowSession.open({ kind = "x11", x11 = readings }).window.metrics_sources(),
			{ pointer = readings.pointer_position, desktop = readings.current_desktop, topology = readings.active_topology })
		helpers.assert_eq(WindowSession.open({ kind = "wayland", x11 = readings }).window.metrics_sources(), {})
		helpers.assert_eq(WindowSession.open({ kind = "x11" }).window.metrics_sources(), {})
	end)
end)
