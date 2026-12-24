--- tests/hardware/clipboard/run_owner.lua

--- ==============================================================================
--- MODULE: Multi-Format Clipboard Owner Receipt
--- DESCRIPTION:
--- Proves clipboard/adapters/owner_worker.lua against a real display server:
--- the owner takes the clipboard with a text, an HTML and a 300 kB binary
--- target (above one X11 request, so INCR runs), each target reads back byte
--- for byte through the session's own clipboard tool, the snapshot file is
--- gone, and the owner exits once another client copies. A payload the driver
--- pastes also reports which format was taken: on X11 by the client that holds
--- the keyboard focus alone, never by xclip beside it. The unit tests cover
--- the adapter's save and restore; only a real server proves the protocols.
---
--- Run from the Linux driver root, inside a session of the backend named:
---     DISPLAY=:77 luajit tests/hardware/clipboard/run_owner.lua x11       (Xvfb, xclip)
---     WAYLAND_DISPLAY=wayland-1 luajit tests/hardware/clipboard/run_owner.lua wayland
---         (a data-control compositor such as sway --backend headless, wl-clipboard)
--- ==============================================================================

local Worker = dofile("clipboard/adapters/owner_worker.lua")

local backend = arg[1]
assert(backend == "x11" or backend == "wayland", "usage: run_owner.lua x11|wayland")
local soname = backend == "x11" and "libX11.so.6" or "libwayland-client.so.0"

local IMAGE = string.rep("\0\1\2\255PNG", 50000)
local TARGETS = {
	{ name = "UTF8_STRING", data = "héllo wörld" },
	{ name = "text/html", data = "<b>héllo</b>" },
	{ name = "image/png", data = IMAGE },
}

local function sh(command)
	local result = os.execute(command)
	return result == true or result == 0
end

local function read_target(name)
	local command = backend == "x11"
		and "timeout 3 xclip -selection clipboard -t '" .. name .. "' -o"
		or "timeout 3 wl-paste --no-newline --type '" .. name .. "'"
	local pipe = assert(io.popen(command))
	local bytes = pipe:read("*a")
	pipe:close()
	return bytes
end

-- The bracket keeps pgrep from matching the shell that runs it.
local function owner_running()
	return sh("pgrep -f '[c]lipboard/adapters/owner_worker.lua own' >/dev/null")
end

assert(not owner_running(), "another clipboard owner already runs: its exit would be counted as this one's")

local path = os.tmpname()
local file = assert(io.open(path, "wb"))
file:write(Worker.encode(TARGETS))
file:close()

local worker = "luajit clipboard/adapters/owner_worker.lua"
assert(sh(worker .. " probe " .. backend .. " " .. soname), "the probe passes on this session")
assert(sh(worker .. " own " .. backend .. " " .. soname .. " " .. path), "the owner takes the selection")
assert(io.open(path, "rb") == nil, "the owner removes the snapshot file once read")
for _, target in ipairs(TARGETS) do
	local bytes = read_target(target.name)
	assert(bytes == target.data, string.format("%s reads back exactly (%d of %d bytes)", target.name, #bytes, #target.data))
end
assert(owner_running(), "the owner keeps serving")
assert(sh(backend == "x11" and "printf other | xclip -selection clipboard -in" or "printf other | wl-copy"),
	"another client copies")
sh("sleep 0.5")
assert(not owner_running(), "the owner exits once another client owns the clipboard")

--- Takes the clipboard again, for a paste, and returns the report's reader.
local function own_reported()
	local snapshot, report_path = os.tmpname(), os.tmpname()
	assert(os.remove(report_path))
	local out = assert(io.open(snapshot, "wb"))
	out:write(Worker.encode(TARGETS))
	out:close()
	assert(sh(worker .. " own " .. backend .. " " .. soname .. " " .. snapshot .. " " .. report_path),
		"the owner takes the selection for a paste")
	local report = assert(io.open(report_path, "rb"), "the owner opened its report before it answered")
	os.remove(report_path)
	return function() report:seek("cur", 0); return report:read("*a") end
end

--- A client window with the keyboard focus that asks for the clipboard, as an
--- application that pastes does.
--- @return function ask(target) Returns once the answer reached the window.
local function focused_client()
	local ffi = require("ffi")
	ffi.cdef([[
		typedef struct _XDisplay PasteDisplay;
		typedef union { int type; long pad[24]; } PasteEvent;
		PasteDisplay *XOpenDisplay(const char *);
		unsigned long XDefaultRootWindow(PasteDisplay *);
		unsigned long XCreateSimpleWindow(PasteDisplay *, unsigned long, int, int, unsigned, unsigned, unsigned, unsigned long, unsigned long);
		int XMapWindow(PasteDisplay *, unsigned long);
		int XSync(PasteDisplay *, int);
		int XSetInputFocus(PasteDisplay *, unsigned long, int, unsigned long);
		unsigned long XInternAtom(PasteDisplay *, const char *, int);
		int XConvertSelection(PasteDisplay *, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long);
		int XNextEvent(PasteDisplay *, PasteEvent *);
	]])
	local x11 = ffi.load(soname)
	local display = assert(x11.XOpenDisplay(nil))
	local window = x11.XCreateSimpleWindow(display, x11.XDefaultRootWindow(display), 0, 0, 10, 10, 0, 0, 0)
	x11.XMapWindow(display, window)
	x11.XSync(display, 0)
	x11.XSetInputFocus(display, window, 0, 0)
	x11.XSync(display, 0)
	local event = ffi.new("PasteEvent[1]")
	return function(target)
		x11.XConvertSelection(display, x11.XInternAtom(display, "CLIPBOARD", 0), x11.XInternAtom(display, target, 0),
			x11.XInternAtom(display, "PASTED", 0), window, 0)
		repeat x11.XNextEvent(display, event) until event[0].type == 31 -- SelectionNotify
	end
end

local reported = own_reported()
assert(reported() == "", "nothing is taken yet")
if backend == "x11" then
	local ask = focused_client()
	assert(read_target("UTF8_STRING") == TARGETS[1].data)
	sh("sleep 0.2")
	assert(reported() == "", "a client without the keyboard focus is no paste")
	ask("UTF8_STRING")
else
	assert(read_target("UTF8_STRING") == TARGETS[1].data)
end
sh("sleep 0.2")
local taken = reported()
assert(taken == "UTF8_STRING\n", "the format taken is reported once, got: " .. taken)
assert(sh(backend == "x11" and "printf other | xclip -selection clipboard -in" or "printf other | wl-copy"))
sh("sleep 0.5")
assert(not owner_running(), "the reporting owner exits too")
io.write("clipboard owner receipts (" .. backend .. "): ok\n")
