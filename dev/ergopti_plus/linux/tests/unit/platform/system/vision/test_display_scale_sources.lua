--- tests/unit/platform/system/vision/test_display_scale_sources.lua

--- ==============================================================================
--- MODULE: The Display Scale's Own Questions
--- DESCRIPTION:
--- The commands the scale is read with, in their order and only as far as
--- needed, the answers that count as none, and the ports that ask the real
--- session.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.system_session")
local DisplayScale = require("platform.system.vision.display_scale")

local GNOME = "/usr/bin/gsettings get org.gnome.desktop.interface scaling-factor 2>/dev/null"
local XRDB = "/usr/bin/xrdb -query 2>/dev/null"

--- Reads the scale of a session.
--- @param variables table
--- @param answers table command -> output; a command without one fails.
--- @return number|nil scale, string source, table asked The commands run, in order.
local function read(variables, answers)
	local asked = {}
	local scale, source = DisplayScale.read({
		getenv = function(name) return variables[name] end,
		exec = function(command)
			asked[#asked + 1] = command
			return answers[command] ~= nil, answers[command] or "Xft.dpi: 960\nuint32 9"
		end,
	})
	return scale, source, asked
end

helpers.describe("display scale sources", function()
	helpers.it("runs no program when the environment answers", function()
		for name, value in pairs({ GDK_SCALE = "2", QT_SCALE_FACTOR = "0.5" }) do
			local scale, source, asked = read({ [name] = value }, {})
			helpers.assert_eq({ scale, source, #asked }, { tonumber(value), name, 0 })
		end
	end)

	helpers.it("takes no scale from a value that is none", function()
		for _, value in ipairs({ "0", "-1", "", "auto" }) do
			local scale, source = read({ GDK_SCALE = value, QT_SCALE_FACTOR = value }, {})
			helpers.assert_eq({ scale, source }, { nil, "unknown" }, "the variables hold « " .. value .. " »")
		end
	end)

	helpers.it("asks GNOME, then the X resources, and believes only an answer that succeeded", function()
		local cases = {
			{ {}, nil, "unknown", { GNOME, XRDB } },
			{ { [GNOME] = "uint32 3\n" }, 3, "gsettings", { GNOME } },
			{ { [GNOME] = "uint32 2" }, 2, "gsettings", { GNOME } },
			{ { [GNOME] = "uint32 1\n" }, 1, "gsettings", { GNOME, XRDB } },
			{ { [GNOME] = "uint32 1\n", [XRDB] = "Xft.dpi:\t144\n" }, 1.5, "Xft.dpi", { GNOME, XRDB } },
			{ { [GNOME] = "no such schema\n" }, nil, "unknown", { GNOME, XRDB } },
			{ { [XRDB] = "Xft.dpi:\t115.2\nXft.hinting:\t1\n" }, 1.2, "Xft.dpi", { GNOME, XRDB } },
			{ { [XRDB] = "Xft.dpi:\t0\n" }, 1, "xrdb", { GNOME, XRDB } },
			{ { [XRDB] = "Xft.dpi:\t1.2.3\n" }, 1, "xrdb", { GNOME, XRDB } },
		}
		for index, case in ipairs(cases) do
			local scale, source, asked = read({}, case[1])
			helpers.assert_eq({ source, asked }, { case[3], case[4] }, "session " .. index)
			helpers.assert_eq(scale and math.floor(scale * 1000 + 0.5), case[2] and case[2] * 1000, "session " .. index)
		end
	end)

	helpers.it("needs both of its ports", function()
		local function port() end
		for index, ports in ipairs({ "ports", { getenv = port }, { exec = port } }) do
			local refusal = helpers.assert_throws(function() DisplayScale.read(ports) end, "ports " .. index)
			helpers.assert_contains(tostring(refusal), "the display scale reader needs getenv and exec")
		end
	end)

	helpers.it("asks the real session through its environment and checked commands", function()
		local ports = DisplayScale.native_ports()
		Session.with_environment({ GDK_SCALE = "2" }, function()
			helpers.assert_eq(DisplayScale.native_ports().getenv("GDK_SCALE"), "2")
		end)
		local answers = { [GNOME] = "uint32 2\n" }
		Session.with_programs({}, function(command) return answers[command], "exit 1" end, function(commands)
			helpers.assert_eq({ ports.exec(GNOME) }, { true, "uint32 2\n" })
			helpers.assert_eq({ ports.exec(XRDB) }, { false, "" })
			helpers.assert_eq(commands, { GNOME, XRDB })
		end)
	end)
end)
