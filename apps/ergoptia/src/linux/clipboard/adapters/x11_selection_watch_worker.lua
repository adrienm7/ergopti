--- clipboard/adapters/x11_selection_watch_worker.lua

--- ==============================================================================
--- MODULE: X11 Clipboard Watch Worker (Linux)
--- DESCRIPTION:
--- A small process that asks the X server to tell each change of the CLIPBOARD
--- owner (the XFixes extension) and prints one line for each. It never asks for
--- the content.
---
--- FEATURES & RATIONALE:
--- 1. Its own process: XNextEvent waits, and a lost X connection ends the process
---    that holds it, which must never be the one that reads the keyboard.
--- 2. No polling: the server speaks, the worker sleeps.
--- 3. It dies with the driver, even killed without warning.
--- ==============================================================================

local M = {}

-- PR_SET_PDEATHSIG and SIGKILL.
local PARENT_DEATH_SIGNAL, KILL = 1, 9
-- SetSelectionOwner, SelectionWindowDestroy and SelectionClientClose. The last
-- two mean that the clipboard is empty, which nothing keeps.
local OWNER_CHANGES = 1 -- system-api: XFixesSetSelectionOwnerNotifyMask

local DECLARATIONS = [[
typedef struct _XDisplay ErgoptiClipDisplay;
typedef union { int type; long pad[24]; } ErgoptiClipEvent;
ErgoptiClipDisplay *XOpenDisplay(const char *);
int XCloseDisplay(ErgoptiClipDisplay *);
unsigned long XDefaultRootWindow(ErgoptiClipDisplay *);
unsigned long XInternAtom(ErgoptiClipDisplay *, const char *, int);
int XNextEvent(ErgoptiClipDisplay *, ErgoptiClipEvent *);
int XSync(ErgoptiClipDisplay *, int);
int XFixesQueryExtension(ErgoptiClipDisplay *, int *, int *);
void XFixesSelectSelectionInput(ErgoptiClipDisplay *, unsigned long, unsigned long, unsigned long);
int getppid(void);
int prctl(int, ...);
]]

--- What the worker prints: once when it listens, then at each change.
M.LINE = { READY = "ready", CHANGE = "change" }

--- Listens until the driver or the server goes.
--- @param x11 string The libX11 soname.
--- @param xfixes string The libXfixes soname.
--- @param parent_pid integer The driver's process id.
--- @param emit function emit(line) -> boolean written.
--- @return string reason Why it stopped.
function M.run(x11, xfixes, parent_pid, emit)
	for _, soname in ipairs({ x11, xfixes }) do
		assert(type(soname) == "string" and soname:match("^[%w_+%.%-]+$"), "invalid library name")
	end
	assert(parent_pid and parent_pid > 0 and parent_pid % 1 == 0, "invalid parent")
	-- Loaded by the worker alone: the driver only reads the lines above.
	local ffi = require("ffi")
	ffi.cdef(DECLARATIONS)
	assert(ffi.C.prctl(PARENT_DEATH_SIGNAL, ffi.cast("unsigned long", KILL), 0, 0, 0) == 0, "parent binding failed")
	assert(tonumber(ffi.C.getppid()) == parent_pid, "parent already exited")
	local x, fixes = ffi.load(x11), ffi.load(xfixes)
	local display = x.XOpenDisplay(nil)
	assert(display ~= nil, "X display unavailable")
	local base, errors = ffi.new("int[1]"), ffi.new("int[1]")
	assert(fixes.XFixesQueryExtension(display, base, errors) ~= 0, "XFixes extension unavailable")
	fixes.XFixesSelectSelectionInput(display, x.XDefaultRootWindow(display),
		x.XInternAtom(display, "CLIPBOARD", 0), OWNER_CHANGES)
	x.XSync(display, 0)
	local event = ffi.new("ErgoptiClipEvent")
	local listening = emit(M.LINE.READY)
	while listening do
		x.XNextEvent(display, event)
		-- XFixesSelectionNotify is the extension's first event.
		if event.type == base[0] then listening = emit(M.LINE.CHANGE) end
	end
	x.XCloseDisplay(display)
	return "stdout closed"
end

if type(arg) == "table" and type(arg[0]) == "string"
	and arg[0]:match("/x11_selection_watch_worker%.lua$") then
	local function emit(line)
		return io.stdout:write(line, "\n") ~= nil and io.stdout:flush() ~= nil
	end
	local _, detail = pcall(M.run, arg[1], arg[2], tonumber(arg[3]), emit)
	io.stderr:write("clipboard watch: " .. tostring(detail) .. "\n")
	os.exit(1)
end

return M
