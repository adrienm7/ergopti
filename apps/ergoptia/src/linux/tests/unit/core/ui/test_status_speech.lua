--- tests/unit/core/ui/test_status_speech.lua

--- ==============================================================================
--- MODULE: Status Messages For The Screen Reader (Linux)
--- DESCRIPTION:
--- WebKitGTK tells Orca nothing when the text of a page changes, so the host says
--- the status messages. These cases drive the adapter over a stand-in ATK and
--- WebKit: which signal carries a message, how urgent it is, which window may
--- speak, and that a refusal costs the window nothing. The script that finds the
--- messages is tested in a browser (linux-status-speech.playwright.cjs), the real
--- WebKit and ATK by tests/hardware/desktop/run_status_speech.lua.
--- ==============================================================================

local h = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local MODULE = "core.ui.adapters.status_speech"
local UI_ROOT = require("core.ui.ui.webkit_host").resolve_ui_root(".")
local restore_loaded = h.keep_loaded({ MODULE, "core.logger.engine.shim" })

--- Loads the adapter with a log of its own.
--- @return table module, table log
local function load()
	local log = {}
	local function level(name) return function(_, text, ...) log[#log + 1] = name .. ": " .. string.format(text, ...) end end
	package.loaded["core.logger.engine.shim"] = { info = level("info"), warn = level("warn") }
	package.loaded[MODULE] = nil
	return require(MODULE), log
end

--- GObject with these ATK signals.
--- @return table native, table emitted
local function gobject(...)
	local ids, emitted = {}, {}
	for index, name in ipairs({ ... }) do ids[name] = index end
	return {
		g_type_from_name = function(name) return name == "AtkObject" and 7 or 0 end,
		g_signal_lookup = function(name, owner) return owner == 7 and ids[name] or 0 end,
		g_signal_emit_by_name = function(_, name, text, level)
			emitted[#emitted + 1] = name .. " « " .. text .. " » " .. tostring(level and tonumber(level))
		end,
	}, emitted
end

--- A window, in front of the others or behind them.
local function window(is_active)
	return { is_active = is_active, get_accessible = function() return { _native = require("ffi").new("int[1]") } end }
end

--- WebKit with a page manager that may refuse its message handler.
--- @return table lgi, table ucm, function post Sends a message of the page.
local function webkit(refuses)
	local ucm, receiver = { scripts = {} }, nil
	ucm.register_script_message_handler_in_world = function(_, name, world)
		ucm.handler = name .. "@" .. world
		return not refuses
	end
	ucm.on_script_message_received = { connect = function(_, callback, detail) receiver, ucm.detail = callback, detail end }
	ucm.add_script = function(_, script) ucm.scripts[#ucm.scripts + 1] = script end
	local lgi = { WebKit2 = {
		UserScript = { new_for_world = function(source, frames, time, world)
			return { source = source, where = table.concat({ frames, time, world }, " ") }
		end },
		UserContentInjectedFrames = { TOP_FRAME = "top" }, UserScriptInjectionTime = { END = "end" },
	} }
	return lgi, ucm, function(raw)
		receiver(ucm, { get_js_value = function() return { to_string = function() return raw end } end })
	end
end

--- Opens an app and returns its window.
--- @param native table
--- @param app string
--- @return table window
local function open(native, app)
	Double.bridge(native, app)
	h.assert_eq(native.manager.show(app, "fr"), true, app .. " opens")
	return native.windows[#native.windows]
end

h.describe("status messages for the screen reader (linux-status-speech)", function()
	h.it("(linux-status-speech) a status is polite, an error is not", function()
		local module = load()
		local native, emitted = gobject("announcement", "notification")
		h.assert_true(module.say(window(true), "Saved", false, native))
		h.assert_true(module.say(window(true), "Refused", true, native))
		h.assert_eq(table.concat(emitted, "|"), "notification « Saved » 1|notification « Refused » 2")
	end)

	h.it("(linux-status-speech) an older ATK announces it, without how urgent it is", function()
		local module = load()
		local native, emitted = gobject("announcement")
		h.assert_true(module.say(window(true), "Saved", false, native))
		h.assert_eq(table.concat(emitted, "|"), "announcement « Saved » nil")
	end)

	h.it("(linux-status-speech) an ATK without either stays silent and says so once", function()
		local module, log = load()
		local native, emitted = gobject()
		h.assert_eq(module.say(window(true), "Saved", false, native), false)
		h.assert_eq(module.say(window(true), "Saved again", false, native), false)
		h.assert_eq(#emitted, 0)
		h.assert_eq(#log, 1, table.concat(log, "\n"))
	end)

	h.it("(linux-status-speech) behind another window only an error is said", function()
		local module = load()
		local native, emitted = gobject("notification")
		h.assert_eq(module.say(window(false), "12 results", false, native), false)
		h.assert_true(module.say(window(false), "Refused", true, native))
		h.assert_eq(table.concat(emitted, "|"), "notification « Refused » 2")
	end)
end)

h.describe("status messages taken from a page (linux-status-speech)", function()
	h.it("(linux-status-speech) the page's own scripts are kept away from it", function()
		local module = load()
		local lgi, ucm = webkit()
		h.assert_true(module.attach(lgi, ucm, "emoji_picker", UI_ROOT, function() return nil end))
		h.assert_eq(ucm.handler, "status_speech@status_speech")
		h.assert_eq(ucm.detail, "status_speech")
		h.assert_eq(#ucm.scripts, 1)
		h.assert_eq(ucm.scripts[1].where, "top end status_speech")
		h.assert_true(ucm.scripts[1].source:find("messageHandlers.status_speech", 1, true) ~= nil, "the shared script")
	end)

	h.it("(linux-status-speech) a message goes to the window that lives, or nowhere", function()
		local module, log = load()
		local said, live = {}, {}
		module.say = function(target, text, urgent) said[#said + 1] = { target, text, urgent } end
		local lgi, ucm, post = webkit()
		module.attach(lgi, ucm, "emoji_picker", UI_ROOT, function() return live end)
		post('{"text":"Refused","urgent":true}')
		post('{"text":"12 results","urgent":false}')
		h.assert_eq(#said, 2)
		h.assert_true(said[1][1] == live and said[1][2] == "Refused" and said[1][3] == true)
		h.assert_true(said[2][2] == "12 results" and said[2][3] == false)
		live = nil
		post('{"text":"too late"}')
		h.assert_eq(#said, 2, "a closed window says nothing")
		h.assert_eq(#log, 0)
	end)

	h.it("(linux-status-speech) a message that is none is logged, without its words", function()
		local module, log = load()
		local lgi, ucm, post = webkit()
		module.attach(lgi, ucm, "emoji_picker", UI_ROOT, function() return window(true) end)
		for _, raw in ipairs({ "secret", "{}", '{"text":""}', '{"text":5}' }) do post(raw) end
		h.assert_eq(#log, 4)
		h.assert_nil(table.concat(log, "\n"):find("secret", 1, true), "the words of a page stay out of the log")
	end)

	h.it("(linux-status-speech) a refusal is logged and the window goes on", function()
		local module, log = load()
		local lgi, ucm = webkit(true)
		h.assert_eq(module.attach(lgi, ucm, "emoji_picker", UI_ROOT, function() return nil end), false)
		h.assert_eq(#ucm.scripts, 0)
		h.assert_eq(#log, 1)
	end)
end)

h.describe("a window that says the status messages of its page (linux-status-speech)", function()
	h.it("lets a page's status messages be said by its window, while it lives (linux-status-speech)", function()
		Double.with(nil, function(manager, native)
			local window = open(native, "metrics_typing")
			local speech = native.speech
			h.assert_true(rawequal(speech.lgi, native.lgi) and rawequal(speech.ucm, native.ucms[1]))
			h.assert_eq(speech.app_name, "metrics_typing")
			local script = io.open(speech.ui_root .. "/status_speech.js", "rb")
			h.assert_true(script ~= nil and script:close(), "where the page script is")
			h.assert_eq(speech.loaded, false, "before the page, which could speak at once")
			h.assert_true(rawequal(speech.live_window(), window))
			manager.hide("metrics_typing")
			h.assert_nil(speech.live_window(), "a closed window says nothing")
			local again = open(native, "metrics_typing")
			h.assert_nil(speech.live_window(), "nor does the page before for the window after")
			h.assert_true(rawequal(native.speech.live_window(), again))
		end)
	end)
end)

restore_loaded()
