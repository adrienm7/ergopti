--- tests/unit/platform/system/vision/test_screen_vision_service.lua

--- ==============================================================================
--- MODULE: Starting And Stopping Screen Vision
--- DESCRIPTION:
--- One start binds the capture of a session that has an X display and reads
--- the display's scale; a stop forgets all of it. What cannot work is named
--- with its reason, in the availability and in the red tray row of the part a
--- feature asked for, until it works.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.platform.system_files")
local Session = require("tests.support.platform.system_session")
local Vision = require("tests.support.platform.system_vision")
local Paths = require("core.fs.engine.paths")

local X11 = { DISPLAY = ":0" }

--- Starts a private service in a session and runs a body over it.
local function started(world, variables, body)
	Vision.with_service(world, function(Service, seen, log)
		helpers.assert_eq(Service.init(Vision.session(variables)), true)
		body(Service, seen, log)
	end)
end

helpers.describe("screen vision service: its start", function()
	helpers.it("binds the capture and reads the scale, once", function()
		Vision.with_service({}, function(Service, seen, log)
			local open = Files.watch({}, function() helpers.assert_eq(Service.init(Vision.session(X11, 1.5)), true) end)
			helpers.assert_eq(open, 0, "the folding table's file is closed")
			helpers.assert_eq(seen.binds, { "a transport" })
			helpers.assert_eq(Service.display_scale(), 1.5)
			helpers.assert_eq(log.levels(), "start,info,success")
			helpers.assert_eq({ log[2].text, log[3].text, log[3].tag }, { "Display scale: 1.5 (source scripted).",
				"Screen vision service started (capture ready).", "platform.system.vision.screen_vision" })
			local refusal = helpers.assert_throws(function() Service.init(Vision.session(X11)) end, "a second start")
			helpers.assert_contains(tostring(refusal), "already initialised")
			helpers.assert_eq(#seen.binds, 1)
		end)
	end)

	helpers.it("starts without an X display, or without libxcb, and says which", function()
		for _, variables in ipairs({ {}, { DISPLAY = "" } }) do
			started({}, variables, function(Service, seen)
				helpers.assert_eq(Service.availability().capture, { ok = false, reason = "capture_no_x_display" })
				helpers.assert_eq(#seen.binds, 0, "nothing to bind to, then or later")
			end)
		end
		started({ unbound = true }, X11, function(Service, _, log)
			helpers.assert_eq(Service.availability().capture, { ok = false, reason = "capture_unavailable" })
			helpers.assert_eq(log.levels(), "start,warn,info,success", "the missing library is a warning")
			helpers.assert_eq(log[4].text, "Screen vision service started (capture capture_unavailable).")
		end)
	end)

	helpers.it("reads the daemon's own session by default", function()
		Session.with_environment({ DISPLAY = ":0", GDK_SCALE = "3", WAYLAND_DISPLAY = false, XDG_SESSION_TYPE = "x11" }, function()
			Vision.with_service({}, function(Service, seen)
				Service.init()
				helpers.assert_eq(seen.binds, { "production" }, "the capture's own transport")
				helpers.assert_eq(Service.display_scale(), 3)
				helpers.assert_eq(Service.availability().region.ok, true)
			end)
		end)
		Vision.with_service({}, function(Service)
			Service.init({ getenv = function(name) return name == "GDK_SCALE" and "2" or nil end })
			helpers.assert_eq(Service.display_scale(), 2, "the scale of the session it was given")
		end)
	end)

	helpers.it("stops on a folding table that is no JSON", function()
		local path, shared = os.tmpname(), Paths.shared
		local file = assert(io.open(path, "wb"))
		file:write("{ broken")
		file:close()
		Paths.shared = function() return path end
		local ok, refusal
		Vision.with_service({}, function(Service) ok, refusal = pcall(Service.init, Vision.session(X11)) end)
		Paths.shared = shared
		os.remove(path)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(refusal), "text_fold.json is not valid JSON")
	end)
end)

helpers.describe("screen vision service: its stop", function()
	helpers.it("closes the capture and forgets the session it served", function()
		Session.with_environment({ DISPLAY = ":7", GDK_SCALE = "1", XDG_SESSION_TYPE = "wayland" }, function()
			started({}, {}, function(Service, seen, log)
				Service.stop()
				Service.stop()
				helpers.assert_eq(seen.closed, 1)
				helpers.assert_eq(log.levels(), "start,info,success,info")
				Service.init()
				helpers.assert_eq(Service.availability().capture, { ok = true }, "the display the first session lacked")
				helpers.assert_eq(Service.availability().region.reason, "capture_wayland_region", "the daemon's own session again")
			end)
		end)
	end)

	helpers.it("answers nothing before a start or after a stop", function()
		Vision.with_service({}, function(Service, seen)
			Service.stop()
			helpers.assert_eq(seen.closed, 0, "nothing to stop")
			local calls = {
				availability = {}, refresh_display_scale = {}, display_scale = {}, capture_window = { 7 }, capture_window_part = { 7, {} },
				window_frame = { 7 }, capture_region = { {} }, capture_screen = {}, match = { {}, {}, {} }, recognize_text = { {}, {} },
				recognize_file = { "/x", {} }, scan_window = { 7, {} }, find_text = { {}, {} }, import_image = { "/x", "/y" },
				report_problem = { "ocr" },
			}
			for _, state in ipairs({ "before", "after" }) do
				for name, arguments in pairs(calls) do
					local answered = false
					local refusal = helpers.assert_throws(function()
						local call = { unpack(arguments) }
						call[#call + 1] = function() answered = true end
						Service[name](unpack(call))
					end, name .. " " .. state)
					helpers.assert_contains(tostring(refusal), "the screen vision service is not initialised", name)
					helpers.assert_eq(answered, false, name .. " never says « unavailable » for it")
				end
				if state == "before" then Service.init(Vision.session(X11)); Service.stop() end
			end
		end)
	end)
end)

helpers.describe("screen vision service: what works", function()
	helpers.it("tells a window from a region of a Wayland screen", function()
		local cases = {
			{ X11, true }, { { DISPLAY = ":0", XDG_SESSION_TYPE = "x11", WAYLAND_DISPLAY = "" }, true },
			{ { DISPLAY = ":0", XDG_SESSION_TYPE = "wayland" }, false }, { { DISPLAY = ":0", WAYLAND_DISPLAY = "wayland-0" }, false },
		}
		for index, case in ipairs(cases) do
			started({}, case[1], function(Service)
				helpers.assert_eq(Service.availability(), { capture = { ok = true },
					region = { ok = case[2], reason = not case[2] and "capture_wayland_region" or nil }, ocr = { ok = true } }, "session " .. index)
			end)
		end
		started({ no_ocr = true }, { XDG_SESSION_TYPE = "wayland" }, function(Service)
			helpers.assert_eq(Service.availability(), { capture = { ok = false, reason = "capture_no_x_display" },
				region = { ok = false, reason = "capture_no_x_display" }, ocr = { ok = false, reason = "ocr_engine_missing" } },
				"without a display, that is what is missing")
		end)
	end)

	helpers.it("binds again once the library is there", function()
		started({ unbound = true }, X11, function(Service, seen, log)
			helpers.assert_eq(Service.availability().capture.ok, false)
			seen.unbound = false
			helpers.assert_eq(Service.availability().capture, { ok = true })
			helpers.assert_eq(seen.binds, { "a transport", "a transport", "a transport" })
			helpers.assert_eq(log.levels(), "start,warn,info,success,info")
			Service.availability()
			helpers.assert_eq(#seen.binds, 3, "a working capture is left alone")
		end)
	end)

	helpers.it("reads the scale again on request", function()
		local scale
		local options = Vision.session(X11)
		options.display_scale = function() return scale, "scripted" end
		Vision.with_service({}, function(Service, _, log)
			Service.init(options)
			helpers.assert_nil(Service.display_scale())
			helpers.assert_eq(log[2].text, "Display scale: unknown (source scripted).")
			scale = 2
			helpers.assert_nil(Service.display_scale(), "the last reading stands")
			helpers.assert_eq(Service.refresh_display_scale(), 2)
			helpers.assert_eq(Service.display_scale(), 2)
		end)
	end)
end)

helpers.describe("screen vision service: its red tray rows", function()
	--- Runs a body with the tray rows recorded.
	local function with_rows(body)
		local Status, rows = require("core.ui.engine.component_status"), {}
		local report = Status.report
		Status.report = function(row) rows[#rows + 1] = row; return true end
		local ok, failure = pcall(body, rows)
		Status.report = report
		if not ok then error(failure, 0) end
	end

	helpers.it("names the part a feature asked for and why it does not work", function()
		local text = require("core.i18n.engine.i18n").get
		local label, reason = "keepawake.reason.capture_unavailable", "keepawake.reason.capture_no_x_display"
		started({ no_ocr = true }, {}, function(Service, seen)
			with_rows(function(rows)
				helpers.assert_eq(Service.report_problem("capture"), true)
				helpers.assert_eq({ rows[1].code, rows[1].title, rows[1].body }, { "screen_vision_capture", text(label), text(reason) })
				helpers.assert_eq(Service.report_problem("ocr"), true)
				local missing = text("keepawake.reason.ocr_engine_missing")
				helpers.assert_eq({ rows[2].code, rows[2].title, rows[2].body }, { "screen_vision_ocr", missing, missing })
				helpers.assert_eq(rows[2].active(), true)
				seen.no_ocr = false
				helpers.assert_eq(rows[2].active(), false, "the row leaves with the problem")
				helpers.assert_eq(rows[1].active(), true, "the other stays")
				helpers.assert_eq(Service.report_problem("ocr"), false)
				helpers.assert_eq(#rows, 2, "a part that works has no row")
			end)
		end)
	end)

	helpers.it("knows its two parts only", function()
		started({}, X11, function(Service)
			local refusal = helpers.assert_throws(function() Service.report_problem("audio") end, "an unknown part")
			helpers.assert_contains(tostring(refusal), "unknown screen vision part audio")
		end)
	end)
end)
