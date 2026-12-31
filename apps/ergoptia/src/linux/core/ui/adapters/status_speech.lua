--- core/ui/adapters/status_speech.lua

--- ==============================================================================
--- MODULE: Status Messages For The Screen Reader (Linux)
--- DESCRIPTION:
--- Hands the status messages of the pages to the screen reader, as notifications
--- of their window. WebKitGTK tells it nothing when the text of a page changes:
--- Orca said neither « 12 results » nor « Saved » nor an error.
---
--- FEATURES & RATIONALE:
--- 1. The shared ui/status_speech.js finds the messages in every window alike, so no page has
---    to know the system it runs on. It runs in a world of its own: the page
---    cannot make the host speak.
--- 2. ATK carries them: « notification » since 2.50, « announcement » in 2.46. A
---    system with neither stays as silent as before, reported once.
--- 3. The signal is emitted through GObject itself. The Lua binding corrupts the
---    memory of the daemon when it emits one that carries a text.
--- 4. A polite message of a window behind another one is not said, an alert is.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local LOG = "core.ui.adapters.status_speech"

-- One name for the shared script, its message handler and the world it runs in, apart
-- from the page's own.
local HANDLER = LOG:match("[^.]+$")
local SCRIPT = HANDLER .. ".js"
-- The signals that carry a message, the best first; only the first says how urgent.
local SIGNALS = { "notification", "announcement" } -- system-api: signals of AtkObject
local ATK_LIVE_POLITE = 1 -- system-api: AtkLive
local ATK_LIVE_ASSERTIVE = 2 -- system-api: AtkLive

-- One cdef call each: a later one with a name already declared raises.
local DECLARATIONS = {
	"void g_signal_emit_by_name(void *instance, const char *detailed_signal, ...);", -- system-api: GObject
	"unsigned int g_signal_lookup(const char *name, size_t itype);", -- system-api: GObject
	"size_t g_type_from_name(const char *name);", -- system-api: GObject
}

-- { emit = fun(object, text, urgent) } once resolved, { silent = true } when ATK has no signal.
local _port = nil





-- =================================
-- =================================
-- ======= 1/ The ATK signal =======
-- =================================
-- =================================

--- Finds how this system's ATK carries a message.
--- @param native table|nil Stand-in of the GObject library (tests).
--- @return table port See _port.
local function resolve(native)
	-- Only LuaJIT has it, and a window opens in tests that run elsewhere
	local ffi = require("ffi")
	local gobject = native
	if not gobject then
		for _, declaration in ipairs(DECLARATIONS) do pcall(ffi.cdef, declaration) end
		gobject = ffi.load(require("_generated.native_runtime").network_runtime.libraries.gobject)
	end
	local atk_object = gobject.g_type_from_name("AtkObject")
	for _, name in ipairs(SIGNALS) do
		if atk_object ~= 0 and gobject.g_signal_lookup(name, atk_object) ~= 0 then
			return { emit = function(object, text, urgent)
				local instance = ffi.cast("void *", object)
				if name == SIGNALS[1] then
					local level = ffi.cast("int", urgent and ATK_LIVE_ASSERTIVE or ATK_LIVE_POLITE)
					gobject.g_signal_emit_by_name(instance, name, text, level)
				else
					gobject.g_signal_emit_by_name(instance, name, text)
				end
			end }
		end
	end
	Logger.info(LOG, "This system's ATK carries no message: the screen reader does not hear the pages' status.")
	return { silent = true }
end

--- Says one message in the name of a window.
--- @param window userdata|table The Gtk.Window.
--- @param text string
--- @param urgent boolean
--- @param native table|nil Stand-in of the GObject library (tests).
--- @return boolean said
function M.say(window, text, urgent, native)
	if not urgent and window.is_active ~= true then return false end
	-- The window's accessible object brings ATK's types, which are looked up after it
	local accessible = window:get_accessible()
	if not accessible then return false end
	_port = _port or resolve(native)
	if _port.silent then return false end
	_port.emit(accessible._native, text, urgent)
	return true
end





-- ===============================
-- ===============================
-- ======= 2/ The messages =======
-- ===============================
-- ===============================

--- Takes one message of the page script.
--- @param raw string Its JSON.
--- @param live_window fun(): userdata|nil
local function receive(raw, live_window)
	local message = Json.decode(raw)
	assert(type(message) == "table" and type(message.text) == "string" and message.text ~= "", "no text")
	local window = live_window()
	if window then M.say(window, message.text, message.urgent == true) end
end

--- Reads the page script.
--- @param ui_root string
--- @return string
local function read_script(ui_root)
	local handle = assert(io.open(ui_root .. "/" .. SCRIPT, "rb"))
	local source = handle:read("*a")
	handle:close()
	return source
end

--- Makes a window say the status messages of its page. To be called before the page
--- is loaded. A refusal leaves the window without them: it opens all the same.
--- @param lgi table The binding whose GTK has a display.
--- @param ucm userdata|table The WebKit2.UserContentManager of the page.
--- @param app_name string
--- @param ui_root string Where the shared pages and their scripts are.
--- @param live_window fun(): userdata|nil The window while it lives. It must not hold
---   the window itself: the signal keeps this function as long as the page's manager.
--- @return boolean attached
function M.attach(lgi, ucm, app_name, ui_root, live_window)
	local attached, refusal = pcall(function()
		local WebKit2 = lgi.WebKit2
		assert(ucm:register_script_message_handler_in_world(HANDLER, HANDLER), "the message handler was refused")
		ucm.on_script_message_received:connect(function(_, result)
			local taken, failure = pcall(function() receive(result:get_js_value():to_string(), live_window) end)
			if not taken then Logger.warn(LOG, "A status message of '%s' was not said: %s.", app_name, tostring(failure)) end
		end, HANDLER)
		ucm:add_script(WebKit2.UserScript.new_for_world(read_script(ui_root), WebKit2.UserContentInjectedFrames.TOP_FRAME,
			WebKit2.UserScriptInjectionTime.END, HANDLER))
	end)
	if not attached then
		Logger.warn(LOG, "The screen reader does not hear the status messages of '%s': %s.", app_name, tostring(refusal))
	end
	return attached
end

return M
