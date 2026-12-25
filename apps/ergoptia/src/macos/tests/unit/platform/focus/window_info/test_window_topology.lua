--- tests/unit/platform/focus/window_info/test_window_topology.lua

--- ==============================================================================
--- MODULE: Focused Window Topology Tests
--- DESCRIPTION:
--- Which state, frame and screen the metrics record for the focused window, and
--- the list of running bundle identifiers read beside it. Neither ever raises.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.window_info"
local SCREEN = { x = 100, y = 200, w = 1440, h = 900 }
local object, raises, nothing = World.object, World.raises, World.nothing

--- The frame of the screen, changed edge by edge.
local function frame(changes)
	local copy = {}
	for edge, value in pairs(SCREEN) do copy[edge] = value + ((changes or {})[edge] or 0) end
	return copy
end

--- Reads the topology of one focused window described by its differences from
--- a normal window in the middle of the screen.
local function topology(answers)
	local complete = { id = 9, frame = { x = 300, y = 300, w = 640, h = 480 }, isMinimized = false, isFullScreen = false,
		screen = object({ frame = SCREEN, getUUID = "DISPLAY-1" }) }
	for name, answer in pairs(answers) do complete[name] = answer end
	local result
	World.with_adapter(MODULE, { native = { window = { focusedWindow = function() return object(complete) end } } },
		function(info) result = { info.focused_topology() } end)
	return result[1]
end

helpers.describe("window topology: the frame and its screen", function()
	helpers.it("records whole points, the window and the screen's identity", function()
		helpers.assert_eq(topology({ frame = { x = 300.9, y = -20.5, w = 640.7, h = 480.2 } }),
			{ window = 9, x = 300, y = -21, w = 640, h = 480, state = "normal", monitor = { id = "DISPLAY-1", width = 1440 } },
			"a normal window")
	end)

	helpers.it("records no screen that cannot be identified", function()
		for _, screen in ipairs({ nothing, object({ frame = SCREEN, getUUID = "" }), object({ frame = SCREEN, getUUID = 7 }),
			object({ frame = SCREEN, getUUID = nothing }), object({ frame = nothing, getUUID = "DISPLAY-1" }) }) do
			local seen = topology({ screen = type(screen) == "function" and screen or function() return screen end })
			helpers.assert_eq(seen.window, 9, "the window is still recorded")
			helpers.assert_eq(seen.state, "normal", "its state is still recorded")
			helpers.assert_nil(seen.monitor, "an unknown screen has no identity")
		end
	end)

	helpers.it("records nothing for a window without an identifier or a surface", function()
		local cases = { { id = nothing }, { frame = nothing }, { frame = { x = 0, y = 0, w = 0, h = 10 } },
			{ frame = { x = 0, y = 0, w = 10, h = 0 } }, { frame = { x = 0, y = 0, w = -1, h = 10 } },
			{ frame = { x = 0, y = 0, h = 10 } }, { frame = raises } }
		for index, answers in ipairs(cases) do helpers.assert_nil(topology(answers), "case " .. index) end
		helpers.assert_eq(topology({ frame = { x = 0, y = 0, w = 1, h = 1 } }).w, 1, "one point is a surface")
	end)

	helpers.it("records nothing when no window has the focus", function()
		for _, focused in ipairs({ nothing, raises }) do
			World.with_adapter(MODULE, { native = { window = { focusedWindow = focused } } }, function(info, reported)
				helpers.assert_nil(info.focused_topology(), "no focused window")
				helpers.assert_eq(reported(), {}, "an absent window is no incident")
			end)
		end
	end)
end)

helpers.describe("window topology: the state of the window", function()
	helpers.it("calls a window maximized when it is within four points of the screen on every edge", function()
		for _, edge in ipairs({ "x", "y", "w", "h" }) do
			for change, state in pairs({ [0] = "maximized", [4] = "maximized", [-4] = "maximized", [5] = "normal", [-5] = "normal" }) do
				helpers.assert_eq(topology({ frame = frame({ [edge] = change }) }).state, state, edge .. " moved by " .. change)
			end
		end
	end)

	helpers.it("calls a full screen window maximized on any screen", function()
		helpers.assert_eq(topology({ isFullScreen = true }).state, "maximized", "a window smaller than the screen")
		helpers.assert_eq(topology({ isFullScreen = true, screen = nothing }).state, "maximized", "an unknown screen")
	end)

	helpers.it("calls a minimized window minimized whatever its frame", function()
		helpers.assert_eq(topology({ isMinimized = true, isFullScreen = true, frame = frame() }).state, "minimized",
			"minimized comes first")
	end)
end)

helpers.describe("window info: the running bundle identifiers", function()
	helpers.it("lists every readable identifier in the system's order", function()
		local running = { object({ bundleID = "com.example.one" }), object({ bundleID = raises }), object({ bundleID = nothing }),
			object({ bundleID = "" }), object({ bundleID = 7 }), object({ bundleID = "com.example.two" }) }
		World.with_adapter(MODULE, { native = { application = { runningApplications = function() return running end } } },
			function(info)
				helpers.assert_eq(info.running_bundle_ids(), { "com.example.one", "com.example.two" }, "the named ones")
			end)
	end)

	helpers.it("tells an empty list from an unreadable one", function()
		World.with_adapter(MODULE, { native = { application = { runningApplications = nothing } } }, function(info)
			helpers.assert_eq(info.running_bundle_ids(), {}, "nothing listed")
		end)
		World.with_adapter(MODULE, { native = { application = { runningApplications = raises } } }, function(info)
			helpers.assert_nil(info.running_bundle_ids(), "an unreadable list is unknown")
		end)
	end)
end)
