--- tests/unit/platform/system/adapters/test_environment_probes.lua

--- ==============================================================================
--- MODULE: Environment Probe Tests
--- DESCRIPTION:
--- Each probe of the boot diagnostic answers its one fact, and nil when macOS
--- does not say it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.system.info"
local raises, nothing = World.raises, World.nothing

--- Asserts that a probe answers one value over a native namespace.
local function assert_probe(native, probe, wanted, promise)
	World.with_adapter(MODULE, { native = native }, function(info) helpers.assert_eq(info[probe](), wanted, promise) end)
end

local function answers(value) return function() return value end end

helpers.describe("environment probes: facts macOS states", function()
	helpers.it("reads the system, the runtime and its architecture", function()
		assert_probe({ host = { operatingSystemVersionString = answers("Version 26.1") } }, "os_version", "Version 26.1", "macOS")
		local process = { processInfo = { version = "1.1.1", arch = "arm64" } }
		assert_probe(process, "runtime_version", "1.1.1", "the runtime")
		assert_probe(process, "arch", "arm64", "its architecture")
	end)

	helpers.it("counts the screens and reads the main one's scale", function()
		local function screen(mode) return World.object({ currentMode = mode }) end
		assert_probe({ screen = { allScreens = answers({ screen({}), screen({}) }) } }, "monitor_count", 2, "two screens")
		assert_probe({ screen = { mainScreen = answers(screen({ scale = 2 })) } }, "main_screen_scale", 2, "a Retina screen")
		assert_probe({ screen = { mainScreen = answers(screen({})) } }, "main_screen_scale", nil, "a mode without a scale")
		assert_probe({ screen = { mainScreen = answers(screen(nothing)) } }, "main_screen_scale", nil, "a screen without a mode")
	end)

	helpers.it("names the input source, by its layout where macOS gives no identifier", function()
		assert_probe({ keycodes = { currentSourceID = answers("com.example.layout"), currentLayout = answers("Example") } },
			"keyboard_layout", "com.example.layout", "the identifier first")
		assert_probe({ keycodes = { currentLayout = answers("Example") } }, "keyboard_layout", "Example", "the layout's name")
	end)

	helpers.it("answers nil for every probe macOS refuses", function()
		local refused = { host = { operatingSystemVersionString = raises, idleTime = raises }, processInfo = false,
			screen = { allScreens = raises, mainScreen = raises }, keycodes = { currentSourceID = raises },
			fs = { pathToAbsolute = raises } }
		for _, probe in ipairs({ "os_version", "runtime_version", "arch", "monitor_count", "main_screen_scale",
			"keyboard_layout", "time_zone", "input_idle_seconds" }) do
			assert_probe(refused, probe, nil, probe)
		end
	end)
end)

helpers.describe("environment probes: the time zone and the idle time", function()
	helpers.it("names the zone below the zoneinfo folder", function()
		local cases = {
			{ "/var/db/timezone/zoneinfo/Europe/Paris", "Europe/Paris" }, { "/usr/share/zoneinfo/UTC", "UTC" },
			{ "/etc/localtime", nil }, { "/usr/share/zoneinfo/", nil }, { false, nil },
		}
		for _, case in ipairs(cases) do
			assert_probe({ fs = { pathToAbsolute = function(path) return path == "/etc/localtime" and case[1] or nil end } },
				"time_zone", case[2], "zone of " .. tostring(case[1]))
		end
	end)

	helpers.it("answers only a number of seconds", function()
		for _, case in ipairs({ { 12.5, 12.5 }, { "12", nil }, { false, nil } }) do
			assert_probe({ host = { idleTime = answers(case[1]) } }, "input_idle_seconds", case[2], "idle " .. tostring(case[1]))
		end
	end)
end)

helpers.describe("environment probes: the account", function()
	helpers.it("reads the home folder and whether the account is root", function()
		local cases = {
			{ { USER = "root", HOME = "/var/root" }, "true", "/var/root" },
			{ { USER = "alex", HOME = "/Users/alex" }, "false", "/Users/alex" },
			{ { USER = "" }, nil, nil }, { {}, nil, nil },
		}
		for _, case in ipairs(cases) do
			World.with_adapter(MODULE, {}, function(info)
				World.with_environment(case[1], function()
					helpers.assert_eq(info.elevated(), case[2], "root for user " .. tostring(case[1].USER))
					helpers.assert_eq(info.home(), case[3], "the home folder")
				end)
			end)
		end
	end)
end)
