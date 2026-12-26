--- tests/unit/platform/focus/windows/test_x11_readings.lua

--- ==============================================================================
--- MODULE: X11 Window Readings Tests
--- DESCRIPTION:
--- What the replies of the X server mean: window ids, titles, classes, owners,
--- the selection's owner, the current desktop, the cursor and the window list.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local X11 = require("tests.support.platform.focus_windows.x11_transport")

local WINDOW = 0x01020304
local text, numbers = X11.text, X11.numbers

--- Loads a module over a script.
local function open(script)
	local focus = Session.load("platform.focus.x11_focus")
	focus._set_transport(X11.new(script))
	return focus
end

--- A script whose active window holds these properties.
--- @param held table
--- @param root table|nil More properties of the root window.
--- @return table script
local function showing(held, root)
	root = root or {}
	root._NET_ACTIVE_WINDOW = root._NET_ACTIVE_WINDOW or numbers("WINDOW", WINDOW)
	return { windows = { [X11.ROOT] = root, [WINDOW] = held } }
end

helpers.describe("X11 readings: the active window", function()
	helpers.it("reads every byte of its id and of its owner", function()
		local id, title, pid = open(showing({
			_NET_WM_NAME = text("UTF8_STRING", "Notes"), _NET_WM_PID = numbers("CARDINAL", 0x05060708) })).query()
		helpers.assert_eq({ id, title, pid }, { "16909060", "Notes", "84281096" })
	end)

	helpers.it("names none for a reply that holds no window", function()
		local titled = { _NET_WM_NAME = text("UTF8_STRING", "Notes") }
		local cases = {
			["window 0"] = numbers("WINDOW", 0),
			["a cut reply"] = { type = X11.ATOMS.WINDOW, format = 32, bytes = "abc" },
			["an empty reply"] = { type = X11.ATOMS.WINDOW, format = 32, bytes = "" },
			["another format"] = { type = X11.ATOMS.WINDOW, format = 16, bytes = X11.longs(WINDOW) },
			["another type"] = numbers("CARDINAL", WINDOW),
		}
		for name, reply in pairs(cases) do
			local script = showing(titled, { _NET_ACTIVE_WINDOW = reply })
			helpers.assert_eq({ open(script).query() }, {}, name)
			helpers.assert_eq({ open(script).active_frame() }, {}, name)
		end
		helpers.assert_eq({ open({}).query() }, {}, "no reply at all")
		local ghost = showing(titled, { _NET_ACTIVE_WINDOW = numbers("WINDOW", 0) })
		ghost.windows[0] = titled
		helpers.assert_eq({ open(ghost).query() }, {}, "window 0 is no window, whatever it holds")
	end)

	helpers.it("states no owner when the window does not", function()
		local cases = {
			["no property"] = false,
			["another format"] = { type = X11.ATOMS.CARDINAL, format = 8, bytes = X11.longs(77) },
			["a cut reply"] = { type = X11.ATOMS.CARDINAL, format = 32, bytes = "ab" },
		}
		for name, reply in pairs(cases) do
			local id, _, pid = open(showing({ _NET_WM_NAME = text("UTF8_STRING", "N"), _NET_WM_PID = reply or nil })).query()
			helpers.assert_eq(id, tostring(WINDOW), name)
			helpers.assert_nil(pid, name)
		end
		local script = showing({ _NET_WM_NAME = text("UTF8_STRING", "N"), _NET_WM_PID = numbers("CARDINAL", 7) })
		script.missing = { _NET_WM_PID = false }
		helpers.assert_nil(select(3, open(script).query()), "no such atom")
	end)
end)

helpers.describe("X11 readings: titles", function()
	--- The title query() reads from a window's properties.
	local function title_of(held, missing)
		local script = showing(held)
		script.missing = missing
		return (select(2, open(script).query()))
	end

	helpers.it("prefers the UTF-8 name and falls back to the older one", function()
		local older = text("STRING", "older")
		helpers.assert_eq(title_of({ _NET_WM_NAME = text("UTF8_STRING", "n\195\169w"), WM_NAME = older }), "n\195\169w")
		helpers.assert_eq(title_of({ _NET_WM_NAME = text("UTF8_STRING", ""), WM_NAME = older }), "older", "an empty name")
		helpers.assert_eq(title_of({ _NET_WM_NAME = text("UTF8_STRING", "n") }), "n", "one letter is a title")
		helpers.assert_eq(title_of({ _NET_WM_NAME = { type = X11.ATOMS.UTF8_STRING, format = 32, bytes = "wide" }, WM_NAME = older }),
			"older", "a name that is not text")
		for _, atom in ipairs({ "UTF8_STRING", "_NET_WM_NAME" }) do
			helpers.assert_eq(title_of({ _NET_WM_NAME = text("UTF8_STRING", "new"), WM_NAME = older }, { [atom] = false }), "older",
				"a server without " .. atom)
		end
	end)

	helpers.it("converts the older name only when it is Latin-1", function()
		helpers.assert_eq(title_of({ WM_NAME = text("STRING", "\128 \191 \192 \255 ~") }),
			"\194\128 \194\191 \195\128 \195\191 ~")
		helpers.assert_eq(title_of({ WM_NAME = text("UTF8_STRING", "caf\195\169") }), "caf\195\169", "already UTF-8")
	end)

	helpers.it("has none for an unusable older name", function()
		helpers.assert_nil(title_of({ WM_NAME = text("STRING", "") }), "empty")
		helpers.assert_eq(title_of({ WM_NAME = text("STRING", "x") }), "x", "one letter is a title")
		helpers.assert_nil(title_of({ WM_NAME = { type = X11.ATOMS.STRING, format = 16, bytes = "ab" } }), "not text")
		helpers.assert_nil(title_of({}), "absent")
	end)

	helpers.it("keeps the first line only, and an empty one is no title", function()
		for _, ending in ipairs({ "\n", "\r", "\r\n" }) do
			helpers.assert_eq(title_of({ _NET_WM_NAME = text("UTF8_STRING", "first" .. ending .. "second") }), "first")
			helpers.assert_nil(title_of({ _NET_WM_NAME = text("UTF8_STRING", ending .. "second") }))
			helpers.assert_eq(title_of({ WM_NAME = text("STRING", "first" .. ending .. "second") }), "first")
			helpers.assert_eq(title_of({ WM_NAME = text("UTF8_STRING", "first" .. ending .. "second") }), "first")
		end
	end)

	helpers.it("reads sixteen kilobytes of a title and no more", function()
		local long = ("x"):rep(16384)
		helpers.assert_eq(#title_of({ _NET_WM_NAME = text("UTF8_STRING", long .. "more") }), 16384)
		helpers.assert_eq(#title_of({ WM_NAME = text("STRING", long .. "more") }), 16384)
	end)
end)

helpers.describe("X11 readings: the application class", function()
	--- The class of a window with this WM_CLASS.
	local function class_of(property)
		return open({ windows = { [9] = { WM_CLASS = property } } }).window_class(9)
	end

	helpers.it("is the second name, or the first when the second is empty", function()
		local cases = { ["term\0Terminal\0"] = "Terminal", ["term\0\0"] = "term", ["term\0"] = "term", ["\0Terminal\0"] = "Terminal",
			["term\0Caf\233\0"] = "Caf\195\169", ["a\0b"] = "b" }
		for bytes, expected in pairs(cases) do
			helpers.assert_eq(class_of(text("STRING", bytes)), expected, string.format("%q", bytes))
		end
	end)

	helpers.it("is unknown for a window that states none", function()
		helpers.assert_nil(class_of(nil))
		for _, bytes in ipairs({ "", "\0", "\0\0", "unended" }) do
			helpers.assert_nil(class_of(text("STRING", bytes)), string.format("%q", bytes))
		end
		helpers.assert_nil(class_of({ type = X11.ATOMS.STRING, format = 32, bytes = "a\0b\0" }), "not text")
		helpers.assert_nil(class_of(text("UTF8_STRING", "a\0b\0")), "the class is a STRING property")
	end)

	helpers.it("is asked by the id in digits or as a number, and never of window 0", function()
		local held = { WM_CLASS = text("STRING", "a\0App\0") }
		local script = { windows = { [0] = held, [1] = held, [9] = held } }
		local focus = open(script)
		helpers.assert_eq({ focus.window_class("9"), focus.window_class(9), focus.window_class(1) }, { "App", "App", "App" })
		for _, id in ipairs({ 0, "0", "none" }) do helpers.assert_nil(focus.window_class(id), tostring(id)) end
		helpers.assert_nil(focus.window_class(nil))
		local unasked = { windows = script.windows }
		focus = open(unasked)
		focus.window_class(0)
		focus.window_class("none")
		helpers.assert_eq(unasked.connects, 0, "a question about no window does not reach the server")
	end)
end)

helpers.describe("X11 readings: who published the selection", function()
	--- Whether the active window's client owns the selection.
	local function owns(active, owner, mask)
		return open({ windows = { [X11.ROOT] = { _NET_ACTIVE_WINDOW = active and numbers("WINDOW", active) } },
			owner = owner, mask = mask }).active_window_owns_primary()
	end

	helpers.it("compares the ids outside the bits a client numbers itself", function()
		helpers.assert_eq(owns(0x4000ff, 0x400000, 0xff), true, "the last id of the client's range")
		helpers.assert_eq(owns(0x400100, 0x4000ff, 0xff), false, "the next client starts one id later")
		helpers.assert_eq(owns(0x4000ff, 0x400100, 0xff), false)
		helpers.assert_eq(owns(0x100, 0x1ff, 0xff), true)
	end)

	helpers.it("does not know without a window, an owner or the client's bits", function()
		helpers.assert_eq(owns(nil, 0x400000, 0xff), false)
		helpers.assert_eq(owns(0x400000, nil, 0xff), false)
		helpers.assert_eq(owns(0x400000, 0x400000, nil), false)
		helpers.assert_eq(owns(1, 0, 0xff), false, "0 is no owner, even beside a low window id")
	end)

	helpers.it("does not know with a transport that cannot read selections", function()
		local script = { windows = {}, mask = 0xff }
		local transport = X11.new(script)
		transport.selection_owner = nil
		local focus = open(script)
		focus._set_transport(transport)
		script.connects = 0
		helpers.assert_eq(focus.active_window_owns_primary(), false)
		helpers.assert_eq(script.connects, 0, "the server is not asked")
	end)
end)

helpers.describe("X11 readings: the desktop and the cursor", function()
	helpers.it("reads the current desktop, the first one being 0", function()
		for _, desktop in ipairs({ 0, 1, 7 }) do
			local focus = open({ windows = { [X11.ROOT] = { _NET_CURRENT_DESKTOP = numbers("CARDINAL", desktop) } } })
			helpers.assert_eq({ focus.current_desktop() }, { desktop })
		end
	end)

	helpers.it("says when the window manager publishes no desktop", function()
		local replies = { false, { type = X11.ATOMS.CARDINAL, format = 8, bytes = X11.longs(3) } }
		for _, reply in ipairs(replies) do
			local desktop, reason = open({ windows = { [X11.ROOT] = { _NET_CURRENT_DESKTOP = reply or nil } } }).current_desktop()
			helpers.assert_nil(desktop)
			helpers.assert_contains(reason, "no current desktop")
		end
		local script = { windows = { [X11.ROOT] = { _NET_CURRENT_DESKTOP = numbers("CARDINAL", 3) } },
			missing = { _NET_CURRENT_DESKTOP = false } }
		local desktop, reason = open(script).current_desktop()
		helpers.assert_nil(desktop)
		helpers.assert_contains(reason, "no current desktop")
	end)

	helpers.it("reads the cursor, or says why it cannot", function()
		helpers.assert_eq({ open({ pointer = { -3, 0 } }).pointer_position() }, { -3, 0 })
		for _, half in ipairs({ { 5 }, { nil, 5 }, {} }) do
			local x, reason = open({ pointer = half }).pointer_position()
			helpers.assert_nil(x, "half a position is none")
			helpers.assert_contains(reason, "another screen")
		end
		local transport = X11.new({})
		transport.pointer = nil
		local focus = open({})
		focus._set_transport(transport)
		local x, reason = focus.pointer_position()
		helpers.assert_nil(x)
		helpers.assert_contains(reason, "cannot read the pointer")
	end)
end)

helpers.describe("X11 readings: the managed windows", function()
	--- The windows a client list of these ids names.
	local function listed(reply, windows, missing)
		windows = windows or {}
		windows[X11.ROOT] = { _NET_CLIENT_LIST = reply }
		return open({ windows = windows, missing = missing }).clients()
	end

	helpers.it("lists each window with what it states about itself", function()
		helpers.assert_eq(listed(numbers("WINDOW", 5, 0, WINDOW), {
			[5] = { _NET_WM_NAME = text("UTF8_STRING", "Notes"), _NET_WM_PID = numbers("CARDINAL", 42),
				WM_CLASS = text("STRING", "notes\0Notes\0") },
			[WINDOW] = {},
		}), { { id = 5, title = "Notes", pid = 42, class = "Notes" }, { id = WINDOW, title = "" } }, "0 is no window")
	end)

	helpers.it("ignores a cut last entry", function()
		local reply = { type = X11.ATOMS.WINDOW, format = 32, bytes = X11.longs(5, 6):sub(1, 7) }
		helpers.assert_eq(listed(reply), { { id = 5, title = "" } })
	end)

	helpers.it("lists none when the window manager publishes no list", function()
		helpers.assert_eq(listed(nil), {})
		helpers.assert_eq(listed({ type = X11.ATOMS.WINDOW, format = 8, bytes = X11.longs(5) }), {})
		helpers.assert_eq(listed(numbers("WINDOW", 5), nil, { _NET_CLIENT_LIST = false }), {})
	end)

	helpers.it("lists at most 1024 windows", function()
		local ids = {}
		for index = 1, 1025 do ids[index] = X11.longs(index + 1) end
		local windows = listed({ type = X11.ATOMS.WINDOW, format = 32, bytes = table.concat(ids) })
		helpers.assert_eq({ #windows, windows[1024].id }, { 1024, 1025 })
	end)
end)
