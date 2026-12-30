--- tests/unit/platform/focus/windows/test_window_info_sources.lua

--- ==============================================================================
--- MODULE: Window Information Sources Tests
--- DESCRIPTION:
--- The desktop focus source that owns a GNOME, KDE or COSMIC session's answer,
--- and the accessibility bus that completes a window's identity: the exact text
--- control for the AI, and the privacy context of a field.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local WindowSession = require("tests.support.platform.focus_windows.window_session")

local info = WindowSession.info
local DESTINATION = "hotstrings.adapters.user_hotstring_destination"
local ATSPI = "platform.focus.atspi_focus"

--- A desktop focus module whose one source the case scripts.
--- @param source table { window, active, started, settled }
--- @return table module, table source
local function desktop_focus(source)
	source.created, source.stops = {}, 0
	local module = {
		desktop_family = function(desktop) return ({ gnome = "gnome", kde = "kde", cosmic = "cosmic" })[desktop] end,
		new = function(settings)
			source.created[#source.created + 1] = settings
			return {
				start = function() return source.started ~= false end,
				is_active = function() return source.active ~= false end,
				snapshot = function() return source.window end,
				family = function() return source.family or settings.family end,
				status = function() return "ready" end,
				script_state = function() return "loaded" end,
				extension_problem = function() return "absent" end,
				stop = function() source.stops = source.stops + 1; return source.settled ~= false end,
			}
		end,
	}
	return module, source
end

--- Starts the focus source of a session.
--- @return table session, table source, boolean started
local function started(spec, source, options)
	local session = WindowSession.open(spec)
	local module = desktop_focus(source)
	local ok = Session.with({ ["platform.focus.compositor_focus"] = module }, session.window.start_compositor_focus, options)
	return session, source, ok
end

helpers.describe("window_info: the desktop's own focus source", function()
	local GNOME = { kind = "wayland", desktop = "GNOME", programs = { niri = true }, commands = { niri = '{"id":1,"app_id":"other"}' } }

	helpers.it("names the focused window under each desktop's identity", function()
		for desktop, prefix in pairs({ GNOME = "gnome", KDE = "kwin", COSMIC = "cosmic" }) do
			local session = started({ kind = "wayland", desktop = desktop }, { window = { class = "Editor", title = "Notes", pid = 77, id = "9" } })
			helpers.assert_eq({ session.window.focused_process_snapshot() }, { info("Editor", "Notes"), prefix .. ":77:9", 77 })
			helpers.assert_eq(session.ran, {}, "the answer is already in memory")
		end
	end)

	helpers.it("names a window without a class by its process, when it has one", function()
		local session, source = started(GNOME, { window = { class = "", title = "Notes", pid = 77, id = "9" } })
		session.window._set_proc_comm_reader_for_test(function(pid) return "process " .. pid end)
		helpers.assert_eq(session.window.getFocused(), info("process 77", "Notes"))
		source.window = { class = "", title = "Notes", id = "9" }
		helpers.assert_eq(session.window.getFocused(), info("", "Notes"))
		source.window = { class = "Editor", title = "Notes", pid = 77, id = "9" }
		helpers.assert_eq(session.window.getFocused(), info("Editor", "Notes"))
	end)

	helpers.it("owns the answer while it is active, unknown included", function()
		local session, source = started(GNOME, {})
		helpers.assert_eq(session.window.getFocused(), info("", ""))
		helpers.assert_eq({ session.probed, session.lines }, { {}, {} }, "no other compositor is asked")
		source.active = false
		helpers.assert_eq(session.window.getFocused().appId, "other", "a stopped source owns nothing")
	end)

	helpers.it("refuses a family without an identity prefix", function()
		local session = started(GNOME, { family = "weston", window = { class = "a", title = "b", id = "1" } })
		helpers.assert_eq({ session.window.focused_snapshot() }, { info("", "") })
		helpers.assert_eq(session.lines[1].level, "error")
		helpers.assert_eq(session.window.getFocused(), info("", ""))
		helpers.assert_true(session.lines[2].text:find("without an identity prefix", 1, true) ~= nil, "the reason is written")
	end)
end)

helpers.describe("window_info: the life of the desktop's focus source", function()
	local KDE = { kind = "wayland", desktop = "KDE" }

	helpers.it("starts once, with the family and the caller's options", function()
		local session, source, ok = started(KDE, {}, { decode = "own decoder" })
		helpers.assert_eq({ ok, source.created }, { true, { { family = "kde", decode = "own decoder" } } })
		local accepted, failure = pcall(session.window.start_compositor_focus)
		helpers.assert_eq(accepted, false, "a second start is a caller's mistake")
		helpers.assert_true(tostring(failure):find("already started", 1, true) ~= nil, tostring(failure))
		helpers.assert_eq({ session.window.compositor_focus_status(), session.window.compositor_script_state(),
			session.window.compositor_extension_problem() }, { "ready", "loaded", "absent" })
	end)

	helpers.it("reports a source that did not start", function()
		helpers.assert_eq(select(3, started(KDE, { started = false })), false)
	end)

	helpers.it("starts none under X11 or on a desktop without one", function()
		for _, spec in ipairs({ { kind = "x11", desktop = "GNOME" }, { kind = "wayland", desktop = "sway" } }) do
			local session, source, ok = started(spec, {})
			helpers.assert_eq({ ok, #source.created }, { false, 0 })
			helpers.assert_nil(session.window.compositor_focus_status())
			helpers.assert_nil(session.window.compositor_script_state())
			helpers.assert_nil(session.window.compositor_extension_problem())
			helpers.assert_eq(session.window.stop_compositor_focus(), true, "nothing is left to stop")
		end
	end)

	helpers.it("keeps a source until it has stopped", function()
		local session, source = started(KDE, { settled = false })
		helpers.assert_eq(session.window.stop_compositor_focus(), false)
		helpers.assert_eq(session.window.compositor_focus_status(), "ready", "the worker is still owned")
		source.settled = true
		helpers.assert_eq(session.window.stop_compositor_focus(), true)
		helpers.assert_nil(session.window.compositor_focus_status())
		helpers.assert_eq(session.window.stop_compositor_focus(), true)
		helpers.assert_eq(source.stops, 2)
	end)

	helpers.it("is forgotten by a reset", function()
		local session = started(KDE, {})
		session.window._reset_state()
		helpers.assert_nil(session.window.compositor_focus_status())
	end)
end)

helpers.describe("window_info: the exact text control", function()
	--- Asks with this destination capture.
	local function asked(spec, method, capture)
		local session = WindowSession.open(spec)
		return (Session.with({ [DESTINATION] = { capture_current = capture } }, session.window[method])), session
	end
	local function control() return { bus = ":1.4", path = "/field" } end
	local SILENT = { kind = "wayland", desktop = "Weston" }

	helpers.it("is named by its accessible object, or unknown", function()
		helpers.assert_eq(asked(SILENT, "focused_text_identity", control), "atspi::1.4:/field")
		helpers.assert_nil((asked(SILENT, "focused_text_identity", function() return nil end)))
		helpers.assert_nil((asked(SILENT, "focused_text_identity", function() error("bus lost") end)))
	end)

	helpers.it("stands for a Wayland window the compositor does not name", function()
		helpers.assert_eq(asked(SILENT, "focused_identity", control), "atspi::1.4:/field")
		helpers.assert_nil((asked(SILENT, "focused_identity", function() return nil end)))
		helpers.assert_nil((asked(SILENT, "focused_identity", function() error("bus lost") end)))
	end)

	helpers.it("is not asked for a window that has an identity, or outside Wayland", function()
		local niri = { kind = "wayland", programs = { niri = true }, commands = { niri = '{"id":5,"app_id":"a"}' } }
		local asks = 0
		local function counted() asks = asks + 1; return control() end
		helpers.assert_eq(asked(niri, "focused_identity", counted), "niri::5")
		helpers.assert_nil((asked({ kind = "x11", x11 = {} }, "focused_identity", counted)))
		helpers.assert_eq(asks, 0)
	end)
end)

--- The frame the accessibility bus reports for a field.
local function frame()
	return { native_bus_name = ":1.8", native_object_path = "/field", role = 61, process_id = 77, app_id = "vault",
		window_title = "Vault", window_bus_name = ":1.9", window_object_path = "/frame" }
end

local FIELD = { bus = ":1.8", path = "/field", role = 61 }
local OWN = { app_id = "vault", title = "Vault", native_identity = "atspi::1.9:/frame" }

helpers.describe("window_info: the privacy context of a field", function()
	--- The context when the compositor reports this window.
	local function context(window, snapshot, field)
		local session = started({ kind = "wayland", desktop = "GNOME" }, { window = window })
		return session.window._privacy_context_from_snapshot(field or FIELD, snapshot or frame())
	end

	helpers.it("joins the compositor's window when process and title agree", function()
		helpers.assert_eq(context({ class = "Editor", title = "Vault", pid = 77, id = "9" }),
			{ app_id = "Editor", title = "Vault", native_identity = "gnome:77:9" })
	end)

	helpers.it("keeps the accessible frame's own words when they do not", function()
		local cases = {
			["no window"] = false, ["another process"] = { class = "Editor", title = "Vault", pid = 78, id = "9" },
			["another title"] = { class = "Editor", title = "Other", pid = 77, id = "9" },
			["no identity"] = { class = "Editor", title = "Vault", pid = 77, id = "" },
			["no name"] = { class = "", title = "Vault", pid = 77, id = "9" },
		}
		for name, window in pairs(cases) do
			local session = started({ kind = "wayland", desktop = "GNOME" }, { window = window or nil })
			session.window._set_proc_comm_reader_for_test(function() return "" end)
			helpers.assert_eq(session.window._privacy_context_from_snapshot(FIELD, frame()), OWN, name)
		end
	end)

	helpers.it("is refused for another field than the one asked about", function()
		for field, value in pairs({ native_bus_name = ":1.7", native_object_path = "/other", role = 40 }) do
			local snapshot = frame()
			snapshot[field] = value
			helpers.assert_nil(context(nil, snapshot), field)
		end
		helpers.assert_nil(context(nil, "frame"))
		helpers.assert_nil(context(nil, nil, "field"))
		for _, value in ipairs({ false, 7 }) do
			local session = started({ kind = "wayland", desktop = "GNOME" }, {})
			helpers.assert_nil(session.window._privacy_context_from_snapshot(FIELD, value), "no frame to compare")
			helpers.assert_nil(session.window._privacy_context_from_snapshot(value, frame()), "no field to compare")
		end
	end)

	helpers.it("needs a conclusive reading of the bus", function()
		local session = WindowSession.open({ kind = "unknown" })
		local reads = 0
		local function with_answer(snapshot, conclusive, field)
			return (Session.with({ [ATSPI] = { get_context_snapshot = function()
				reads = reads + 1
				return snapshot, conclusive
			end } }, session.window.focused_privacy_context, field))
		end
		helpers.assert_eq(with_answer(frame(), true, FIELD), OWN)
		helpers.assert_nil(with_answer(frame(), false, FIELD))
		helpers.assert_eq(reads, 2)
		helpers.assert_nil(with_answer(frame(), true, nil))
		helpers.assert_eq(reads, 2, "no field, no reading")
	end)

	helpers.it("is captured in the background by the accessibility reader", function()
		local session = WindowSession.open({ kind = "unknown" })
		local options, received = { owner = "case" }, nil
		local function callback() end
		local operation = Session.with({ [ATSPI] = { start_context_capture = function(...)
			received = { ... }
			return "operation"
		end } }, session.window.start_privacy_context, FIELD, options, callback)
		helpers.assert_eq(operation, "operation")
		helpers.assert_true(received[1] == FIELD and received[2] == options and received[3] == callback, "the caller's own values")
	end)
end)
