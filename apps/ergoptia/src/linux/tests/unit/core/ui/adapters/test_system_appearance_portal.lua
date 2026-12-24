--- tests/unit/core/ui/adapters/test_system_appearance_portal.lua

--- ==============================================================================
--- MODULE: Following the Settings Portal (Linux)
--- DESCRIPTION:
--- The daemon holds the keyboard while it asks the desktop for its appearance,
--- so the answers must land on a private main context and be taken a few at a
--- time. These cases drive the adapter over a stand-in session bus that answers
--- only what the portal's interface publishes: what is asked, on which context,
--- when the daemon looks again and when it stops, and what a refusal leaves.
--- ==============================================================================

local h = require("tests.helpers")
local RecordingLogger = require("tests.support.core.ui.recording_logger")

local MODULE = "core.ui.adapters.system_appearance"
local LOGGER = "core.logger.engine.shim"
local restore_loaded = h.keep_loaded({ MODULE, LOGGER })
local Canvas = require("_generated.page_canvas")

-- The bus address of the setting, as the portal's specification gives it.
local PORTAL = { "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Settings" }

--- A GLib.Variant of type "u", "v" or "(v)"; reading it as another type aborts.
--- @param kind string
--- @param inner any The number, or the variant inside.
--- @return table
local function variant(kind, inner)
	--- A reader of this variant for one type only.
	local function reader(wanted)
		return function(_, index)
			assert(kind == wanted and (index or 0) == 0, "GLib aborts: " .. kind .. " read as " .. wanted)
			return inner
		end
	end
	local asked = 0
	return { get_type_string = function()
			-- Reading one variant without end would hold the daemon, and this suite.
			asked = asked + 1
			assert(asked < 10, "the same variant is read again and again")
			return kind
		end, get_uint32 = reader("u"),
		get_variant = reader("v"), get_child_value = reader("(v)") }
end

--- A portal's reply for one color-scheme.
local function scheme(value) return variant("(v)", variant("v", variant("u", value))) end

--- GTK's settings, recording what is written to them.
--- @param desktop table Its `writes` receives them.
--- @param own boolean|nil GTK's initial setting.
local function add_settings(desktop, own)
	local dark = own
	desktop.settings = setmetatable({}, {
		__index = function(_, key)
			assert(key == "gtk_application_prefer_dark_theme", "GTK has no setting " .. key)
			return dark
		end,
		__newindex = function(_, key, value)
			assert(key == "gtk_application_prefer_dark_theme", "GTK has no setting " .. key)
			dark = value
			desktop.writes[#desktop.writes + 1] = value
		end,
	})
	--- Whether GTK's windows are dark.
	function desktop.dark() return dark end
end

--- The session bus, and the portal behind it.
--- @param desktop table Its `asked` receives the questions.
--- @param reply table|nil The portal's answer; nil when no portal answers.
--- @param answer function Queues an answer on the current context.
--- @return table
local function session_bus(desktop, reply, answer)
	return {
		signal_subscribe = function(_, sender, interface, member, path, first_argument, flags, callback)
			desktop.asked.signal = { sender, path, interface, member, first_argument, flags }
			--- Delivers one SettingChanged.
			desktop.change = function(key, value)
				local parts = { { get_string = function() return key end }, value }
				answer(function()
					callback(nil, nil, nil, nil, nil, { get_child_value = function(_, index) return parts[index] end })
				end)
			end
		end,
		call = function(self, name, path, interface, method, arguments, reply_type, flags, timeout, cancellable, callback)
			desktop.asked.call = { name, path, interface, method, arguments, flags, timeout }
			h.assert_eq({ reply_type == nil, cancellable == nil }, { true, true })
			answer(function() callback(self, "reply") end)
		end,
		call_finish = function(_, result)
			assert(result == "reply", "another call's result")
			return reply, not reply and "no such interface" or nil
		end,
	}
end

--- The GLib main context the answers land on.
--- @param desktop table
--- @return table
local function main_context(desktop)
	return {
		push_thread_default = function() desktop.pushed = desktop.pushed + 1 end,
		pop_thread_default = function() desktop.pushed = desktop.pushed - 1 end,
		iteration = function(_, may_block)
			h.assert_eq({ may_block, desktop.pushed }, { false, 1 }, "the daemon never waits, and reads its own context")
			desktop.iterations = desktop.iterations + 1
			local step = table.remove(desktop.queue, 1)
			if step then step() end
			return step ~= nil
		end,
	}
end

--- The lgi namespaces of a desktop.
--- @param desktop table
--- @param options table See load_desktop.
--- @return table
local function namespaces(desktop, options)
	--- Queues one answer on the context that is the thread's default now; one
	--- asked outside the private context would never be seen by the poll.
	local function answer(callback)
		if desktop.pushed == 1 then desktop.queue[#desktop.queue + 1] = callback end
	end
	local bus, context = session_bus(desktop, options.reply, answer), main_context(desktop)
	desktop.held = setmetatable({ bus = bus }, { __mode = "v" })
	return {
		Gtk = { Settings = { get_default = function() return not options.no_settings and desktop.settings or nil end } },
		GLib = {
			MainContext = { new = function() return context end },
			Variant = function(kind, value) return { kind, value } end,
		},
		Gio = {
			BusType = { SESSION = "session" }, DBusSignalFlags = { NONE = "signal none" }, DBusCallFlags = { NONE = "call none" },
			bus_get = function(kind, cancellable, callback)
				h.assert_eq({ kind, cancellable == nil }, { "session", true })
				if options.bus_get_fails then error("GIO refused") end
				answer(function() callback(nil, "bus") end)
			end,
			bus_get_finish = function(result)
				assert(result == "bus", "another call's result")
				if options.no_bus then return nil, "no session bus here" end
				-- GIO keeps no reference of its own to the bus it hands over.
				local given = bus
				bus = nil
				return given
			end,
		},
	}
end

--- Loads the adapter over a stand-in desktop, without starting it.
--- @param options table { own?, reply?, no_bus?, no_settings?, bus_get_fails?, per_poll? }
--- @return table desktop
local function load_desktop(options)
	local desktop = { queue = {}, deferred = {}, writes = {}, asked = {}, pushed = 0, iterations = 0,
		reports = RecordingLogger.install(MODULE) }
	package.loaded[MODULE] = nil
	desktop.module = require(MODULE)
	add_settings(desktop, options.own)
	desktop.lgi = namespaces(desktop, options)
	desktop.loop = { defer = function(callback, delay_ms)
		desktop.deferred[#desktop.deferred + 1] = { callback = callback, delay_ms = delay_ms }
		return true
	end }
	local timings = { ["ui.system_appearance_poll_ms"] = 70, ["ui.system_appearance_events_per_poll"] = options.per_poll or 5 }
	desktop.timings = {
		ms = function(section, key) return assert(key:find("_ms$") and timings[section .. "." .. key]) end,
		count = function(section, key) return assert(not key:find("_ms$") and timings[section .. "." .. key]) end,
	}
	--- Starts the adapter over this desktop.
	function desktop.start() return desktop.module.ensure_started(desktop.lgi, desktop.loop, desktop.timings) end
	--- Runs the oldest deferred turn and tells the delay it asked for.
	function desktop.turn()
		local entry = assert(table.remove(desktop.deferred, 1), "no turn is waiting")
		entry.callback()
		return entry.delay_ms
	end
	return desktop
end

h.describe("the settings portal is asked without waiting", function()
	h.it("(linux-system-appearance) asks the portal for the color scheme and its changes", function()
		local desktop = load_desktop({ own = false, reply = scheme(1) })
		h.assert_eq(desktop.start(), true)
		h.assert_eq(desktop.pushed, 0, "the daemon's own context is back once the question is asked")
		h.assert_eq(desktop.start(), false, "it already follows")
		h.assert_eq({ #desktop.deferred, desktop.iterations }, { 1, 0 }, "nothing is read before the loop's next turn")
		h.assert_nil(desktop.turn(), "the first look comes at once")
		h.assert_eq(desktop.asked.signal, { PORTAL[1], PORTAL[2], PORTAL[3], "SettingChanged", "org.freedesktop.appearance", "signal none" })
		h.assert_eq(desktop.asked.call, { PORTAL[1], PORTAL[2], PORTAL[3], "Read",
			{ "(ss)", { "org.freedesktop.appearance", "color-scheme" } }, "call none", -1 })
		h.assert_eq(desktop.pushed, 0)
		h.assert_eq({ desktop.dark(), #desktop.deferred }, { true, 0 }, "answered: the daemon stops looking")
		h.assert_eq({ #desktop.reports, desktop.reports[1].level }, { 1, "info" })
		h.assert_true(desktop.reports[1].text:find("dark", 1, true) ~= nil, desktop.reports[1].text)
	end)

	h.it("(linux-system-appearance) keeps the bus it listens on, or the changes would stop coming", function()
		local desktop = load_desktop({ own = false, reply = scheme(1) })
		desktop.start()
		desktop.turn()
		collectgarbage()
		collectgarbage()
		h.assert_true(desktop.held.bus ~= nil, "GIO closes a connection nothing holds")
	end)

	h.it("(linux-system-appearance) looks again after the poll period until the portal has answered", function()
		-- One event per look: the bus on the first, the portal's reply on the second.
		local desktop = load_desktop({ own = true, reply = scheme(2), per_poll = 1 })
		desktop.start()
		desktop.turn()
		h.assert_eq({ desktop.iterations, desktop.dark(), #desktop.deferred }, { 1, true, 1 })
		h.assert_eq(desktop.turn(), 70)
		h.assert_eq({ desktop.iterations, desktop.dark(), #desktop.deferred }, { 2, false, 0 })
		h.assert_true(desktop.reports[1].text:find("light", 1, true) ~= nil, desktop.reports[1].text)
	end)

	h.it("(linux-system-appearance) a look ends when nothing is waiting, or at its share of events", function()
		local desktop = load_desktop({ own = false, reply = scheme(1), per_poll = 3 })
		desktop.start()
		desktop.module.poll()
		h.assert_eq(desktop.iterations, 3, "the bus, the reply, then nothing")
		desktop.module.poll()
		h.assert_eq(desktop.iterations, 4, "an empty context is asked once")
		desktop.pushed = 1
		for _ = 1, 5 do desktop.change("color-scheme", variant("v", variant("u", 2))) end
		desktop.pushed = 0
		desktop.module.poll()
		h.assert_eq({ desktop.iterations, #desktop.queue }, { 7, 2 }, "a flood is taken by shares")
	end)
end)

h.describe("the portal's answers", function()
	h.it("(linux-system-appearance) a value means dark, light or GTK's own", function()
		local module = load_desktop({}).module
		for _, own in ipairs({ true, false }) do
			h.assert_eq(module.is_dark(1, own), true)
			h.assert_eq(module.is_dark(2, own), false)
			for _, value in ipairs({ 0, 3 }) do h.assert_eq(module.is_dark(value, own), own, "value " .. value) end
		end
	end)

	h.it("(linux-system-appearance) tells GTK of a change only, and of that setting only", function()
		local desktop = load_desktop({ own = false, reply = scheme(2) })
		desktop.start()
		desktop.module.poll()
		h.assert_eq({ desktop.writes, #desktop.reports }, { {}, 0 }, "already light: every window would redraw for nothing")
		desktop.pushed = 1
		desktop.change("contrast", variant("v", variant("u", 1)))
		desktop.change("color-scheme", variant("v", variant("u", 1)))
		desktop.change("color-scheme", variant("v", variant("u", 1)))
		desktop.pushed = 0
		desktop.module.poll()
		h.assert_eq({ desktop.writes, #desktop.reports }, { { true }, 1 })
		h.assert_eq(desktop.module.canvas(), Canvas.dark)
	end)

	h.it("(linux-system-appearance) an answer that is no color scheme changes nothing and is reported", function()
		for name, reply in pairs({
			["a text"] = variant("(v)", variant("v", variant("s", "dark"))),
			["an empty box"] = variant("v", nil),
		}) do
			local desktop = load_desktop({ own = true, reply = reply })
			desktop.start()
			desktop.turn()
			h.assert_eq({ desktop.writes, #desktop.deferred }, { {}, 0 }, name)
			h.assert_eq({ #desktop.reports, desktop.reports[1].level }, { 1, "warn" }, name)
		end
	end)

	h.it("(linux-system-appearance) an unset GTK setting is light", function()
		local desktop = load_desktop({ own = nil, reply = scheme(0) })
		desktop.start()
		desktop.module.poll()
		h.assert_eq(desktop.writes, { false }, "no preference gives back light, never an unset value")
	end)
end)

h.describe("a desktop that refuses", function()
	h.it("(linux-system-appearance) keeps GTK's own appearance, says why and stops looking", function()
		for why, options in pairs({
			["no such interface"] = { own = true },
			["no session bus here"] = { own = true, no_bus = true },
		}) do
			local desktop = load_desktop(options)
			h.assert_eq(desktop.start(), true, why)
			desktop.turn()
			h.assert_eq({ desktop.dark(), desktop.writes, #desktop.deferred }, { true, {}, 0 }, why)
			h.assert_eq({ #desktop.reports, desktop.reports[1].level }, { 1, "info" }, why)
			h.assert_true(desktop.reports[1].text:find(why, 1, true) ~= nil, desktop.reports[1].text)
			h.assert_eq(desktop.start(), false, why .. ": a desktop is asked once")
		end
	end)

	h.it("(linux-system-appearance) a question that cannot be asked leaves nothing behind", function()
		for why, options in pairs({
			["GTK has no settings"] = { no_settings = true },
			["GIO refused"] = { own = true, bus_get_fails = true },
		}) do
			local desktop = load_desktop(options)
			h.assert_eq(desktop.start(), false, why)
			h.assert_eq({ desktop.pushed, #desktop.deferred }, { 0, 0 }, why .. ": the daemon's context is its own again")
			h.assert_eq({ #desktop.reports, desktop.reports[1].level }, { 1, "warn" }, why)
			h.assert_true(desktop.reports[1].text:find(why, 1, true) ~= nil, desktop.reports[1].text)
			desktop.module.poll()
			h.assert_eq(desktop.iterations, 0, why .. ": nothing is followed")
			h.assert_eq(desktop.module.canvas(), Canvas.light, why)
			options.no_settings, options.bus_get_fails = nil, nil
			h.assert_eq(desktop.start(), true, why .. ": a later window may ask again")
		end
	end)
end)

h.describe("the colour a window waits in", function()
	--- Paints a view's canvas and tells the colour the view got.
	--- @param desktop table
	--- @param parses boolean Whether GDK takes the colour.
	--- @return string|nil
	local function painted(desktop, parses)
		local given = nil
		desktop.module.paint_canvas({ Gdk = { RGBA = function()
			return { parse = function(self, text) self.text = text; return parses end }
		end } }, { set_background_color = function(_, colour) given = colour.text end })
		return given
	end

	h.it("(linux-system-appearance) is the page's own canvas, light until something says dark", function()
		local desktop = load_desktop({ own = true, reply = scheme(1) })
		h.assert_eq({ desktop.module.canvas(), painted(desktop, true) }, { Canvas.light, Canvas.light }, "nothing is followed yet")
		desktop.start()
		h.assert_eq({ desktop.module.canvas(), painted(desktop, true) }, { Canvas.dark, Canvas.dark })
		h.assert_eq(#desktop.reports, 0)
		h.assert_nil(painted(desktop, false), "a colour GDK refused is not used")
		h.assert_eq({ #desktop.reports, desktop.reports[1].level }, { 1, "warn" })
		h.assert_true(desktop.reports[1].text:find("GDK refused", 1, true) ~= nil, desktop.reports[1].text)
	end)
end)

restore_loaded()
