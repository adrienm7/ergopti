--- tests/unit/core/ui/engine/test_display_server_answers.lua

--- ==============================================================================
--- MODULE: What The Display Server Module Answers And Tells
--- DESCRIPTION:
--- The exact answers its consumers compare with, where the desktop's name comes
--- from, how a refresh renews both, and that the log names the server once and
--- then only when it changes. Which server each environment means is
--- tests/unit/core/lifecycle/test_display_server.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.engine.display_server"

--- Runs a body over a fresh module reading a controlled environment.
--- @param vars table Name → value; the body may change it.
--- @param body function Receives (server, told): told holds the info lines as { tag, text }.
local function with_env(vars, body)
	local restore = helpers.keep_loaded({ MODULE, "core.logger.engine.shim" })
	local getenv = os.getenv
	local told = {}
	local logger = helpers.make_logger_stub()
	logger.info = function(tag, text, ...) told[#told + 1] = { tag = tag, text = string.format(text, ...) } end
	local ok, err = pcall(function()
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded[MODULE] = nil
		local server = require(MODULE)
		os.getenv = function(name) return vars[name] end
		body(server, told)
	end)
	os.getenv = getenv
	restore()
	if not ok then error(err, 0) end
end

helpers.describe("display_server: its answers", function()
	helpers.it("names the three answers as the rest of the driver spells them", function()
		for _, case in ipairs({ { { WAYLAND_DISPLAY = "wayland-0" }, "wayland" }, { { DISPLAY = ":0" }, "x11" }, { {}, "unknown" } }) do
			with_env(case[1], function(server)
				helpers.assert_eq(server.kind(), case[2])
				helpers.assert_eq(server.refresh(), case[2])
			end)
		end
	end)

	helpers.it("believes a Wayland label over the DISPLAY XWayland sets", function()
		with_env({ XDG_SESSION_TYPE = "wayland", DISPLAY = ":0" }, function(server)
			helpers.assert_eq(server.kind(), "wayland")
		end)
	end)

	helpers.it("each predicate asks on its own, without a first kind()", function()
		with_env({ DISPLAY = ":0" }, function(server) helpers.assert_eq(server.is_x11(), true) end)
		with_env({ WAYLAND_DISPLAY = "w" }, function(server) helpers.assert_eq(server.is_wayland(), true) end)
		with_env({ XDG_CURRENT_DESKTOP = "KDE" }, function(server) helpers.assert_eq(server.desktop(), "kde") end)
	end)
end)

helpers.describe("display_server: the desktop's name", function()
	helpers.it("prefers XDG_CURRENT_DESKTOP, and an empty one is none", function()
		with_env({ XDG_CURRENT_DESKTOP = "Hyprland", DESKTOP_SESSION = "plasma" }, function(server)
			helpers.assert_eq(server.desktop(), "hyprland")
		end)
		with_env({ XDG_CURRENT_DESKTOP = "", DESKTOP_SESSION = "plasma" }, function(server)
			helpers.assert_eq(server.desktop(), "plasma")
		end)
	end)

	helpers.it("is there whichever server runs", function()
		for _, session in ipairs({ { WAYLAND_DISPLAY = "w" }, { XDG_SESSION_TYPE = "wayland" }, { DISPLAY = ":0" }, {} }) do
			session.XDG_CURRENT_DESKTOP = "Sway"
			with_env(session, function(server) helpers.assert_eq(server.desktop(), "sway") end)
		end
	end)

	helpers.it("is recognised by any whole part of it, read literally", function()
		with_env({ XDG_CURRENT_DESKTOP = "ubuntu:GNOME" }, function(server)
			for _, case in ipairs({ { "gnome", true }, { "ubuntu", true }, { "kde", false }, { "ubuntu.gnome", false },
				{ "", false }, { nil, false }, { 1, false } }) do
				helpers.assert_eq(server.desktop_is(case[1]), case[2], tostring(case[1]))
			end
		end)
	end)

	helpers.it("a forced answer replaces the environment's, nil clears it", function()
		with_env({ DISPLAY = ":0", XDG_CURRENT_DESKTOP = "GNOME" }, function(server)
			server._set_for_test("wayland", "Sway")
			helpers.assert_eq({ server.kind(), server.desktop() }, { "wayland", "sway" })
			server._set_for_test("x11", nil)
			helpers.assert_eq({ server.kind(), server.desktop() }, { "x11", "" })
			server._set_for_test(nil, nil)
			helpers.assert_eq({ server.kind(), server.desktop() }, { "x11", "gnome" })
		end)
	end)
end)

helpers.describe("display_server: a session that changes", function()
	helpers.it("a refresh renews the desktop with the server", function()
		local vars = { DISPLAY = ":0", XDG_CURRENT_DESKTOP = "XFCE" }
		with_env(vars, function(server)
			helpers.assert_eq({ server.kind(), server.desktop() }, { "x11", "xfce" })
			vars.WAYLAND_DISPLAY, vars.XDG_CURRENT_DESKTOP = "wayland-0", "sway"
			helpers.assert_eq(server.desktop(), "xfce", "kept until asked to look again")
			server.refresh()
			helpers.assert_eq({ server.kind(), server.desktop() }, { "wayland", "sway" })
		end)
	end)

	helpers.it("tells the server and the desktop once", function()
		with_env({ DISPLAY = ":0", XDG_CURRENT_DESKTOP = "XFCE" }, function(server, told)
			server.kind()
			server.kind()
			helpers.assert_eq(#told, 1)
			helpers.assert_eq(told[1].tag, MODULE)
			helpers.assert_contains(told[1].text, "x11")
			helpers.assert_contains(told[1].text, "XFCE")
		end)
		with_env({ DISPLAY = ":0" }, function(server, told)
			server.kind()
			helpers.assert_contains(told[1].text, "desktop=unknown")
		end)
	end)

	helpers.it("tells a refresh only when it found another server", function()
		local vars = { DISPLAY = ":0" }
		with_env(vars, function(server, told)
			server.refresh()
			helpers.assert_eq(#told, 0, "a first look is no change")
			server.refresh()
			helpers.assert_eq(#told, 0, "the same server")
			vars.WAYLAND_DISPLAY = "wayland-0"
			server.refresh()
			helpers.assert_eq(#told, 1)
			helpers.assert_true(told[1].text:find("x11.*wayland") ~= nil, told[1].text)
		end)
	end)
end)
