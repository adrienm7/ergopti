--- tests/unit/platform/system/vision/test_display_scale.lua

--- ==============================================================================
--- MODULE: Display Scale Reader Tests (Linux)
--- DESCRIPTION:
--- Drives platform/system/vision/display_scale.lua through scripted ports: each
--- source answers in its order (GDK_SCALE, QT_SCALE_FACTOR, gsettings, the
--- Xft.dpi resource), a session with xrdb but no Xft.dpi is at the X default,
--- and a session where nothing answers is unknown rather than 1.
---
--- ROOT CAUSE ENCODED:
--- A library image captured at 150 % and matched on a 125 % screen needs the
--- exact ratio; reading a guessed 1 on a session whose scale could not be read
--- would resize every button wrongly and never match.
--- ==============================================================================

local helpers = require("tests.helpers")
local DisplayScale = require("platform.system.vision.display_scale")

--- Scripted ports.
--- @param env table Environment variables.
--- @param tools table Command prefix -> output, or false for a tool that fails.
local function ports(env, tools)
	return {
		getenv = function(name) return env[name] end,
		exec = function(command)
			for prefix, output in pairs(tools) do
				if command:sub(1, #prefix) == prefix then
					if output == false then return false, "" end
					return true, output
				end
			end
			return false, ""
		end,
	}
end

helpers.describe("display scale reader (Linux)", function()
	helpers.it("display scale: GDK_SCALE and QT_SCALE_FACTOR answer first", function()
		local scale, source = DisplayScale.read(ports({ GDK_SCALE = "2", QT_SCALE_FACTOR = "1.5" }, {}))
		helpers.assert_eq(scale, 2, "GDK_SCALE wins")
		helpers.assert_eq(source, "GDK_SCALE", "its source")
		scale, source = DisplayScale.read(ports({ QT_SCALE_FACTOR = "1.5" }, {}))
		helpers.assert_eq(scale, 1.5, "Qt's factor")
		helpers.assert_eq(source, "QT_SCALE_FACTOR", "its source")
		scale = DisplayScale.read(ports({ GDK_SCALE = "0", QT_SCALE_FACTOR = "1.25;1.5" },
			{ ["/usr/bin/xrdb"] = "Xft.dpi:\t120\n" }))
		helpers.assert_eq(scale, 1.25, "a zero or a per-screen list is no answer, the next source is read")
	end)

	helpers.it("display scale: gsettings gives GNOME's integer scale, 0 and 1 defer to the Xft.dpi resource", function()
		local tools = { ["/usr/bin/gsettings"] = "uint32 2\n", ["/usr/bin/xrdb"] = "Xft.dpi:\t96\n" }
		local scale, source = DisplayScale.read(ports({}, tools))
		helpers.assert_eq(scale, 2, "scaling-factor 2")
		helpers.assert_eq(source, "gsettings", "its source")
		tools["/usr/bin/gsettings"] = "uint32 0\n"
		scale, source = DisplayScale.read(ports({}, tools))
		helpers.assert_eq(scale, 1, "automatic defers to Xft.dpi")
		helpers.assert_eq(source, "Xft.dpi", "its source")
	end)

	helpers.it("display scale: Xft.dpi over 96 gives the fractional scales", function()
		for dpi, expected in pairs({ [96] = 1, [0.96] = 0.01, [120] = 1.25, [144] = 1.5, [168] = 1.75, [192] = 2, [240] = 2.5, [288] = 3 }) do
			local scale = DisplayScale.read(ports({}, { ["/usr/bin/xrdb"] = "Xft.antialias:\t1\nXft.dpi:\t" .. dpi .. "\n" }))
			helpers.assert_eq(scale, expected, "dpi " .. dpi)
		end
	end)

	helpers.it("display scale: xrdb without Xft.dpi is the X default, no source at all is unknown", function()
		local scale, source = DisplayScale.read(ports({}, { ["/usr/bin/xrdb"] = "" }))
		helpers.assert_eq(scale, 1, "96 dpi is the X default")
		helpers.assert_eq(source, "xrdb", "its source")
		scale, source = DisplayScale.read(ports({}, {}))
		helpers.assert_nil(scale, "nothing answered")
		helpers.assert_eq(source, "unknown", "it says so")
		scale = DisplayScale.read(ports({}, { ["/usr/bin/gsettings"] = "uint32 1\n", ["/usr/bin/xrdb"] = false }))
		helpers.assert_eq(scale, 1, "gsettings that answered 1 stands without xrdb")
		scale = DisplayScale.read(ports({}, { ["/usr/bin/gsettings"] = "uint32 0\n", ["/usr/bin/xrdb"] = false }))
		helpers.assert_nil(scale, "automatic without xrdb stays unknown")
	end)

	helpers.it("display scale: the reader needs its ports", function()
		helpers.assert_throws(function() DisplayScale.read({}) end, "no ports")
	end)
end)
