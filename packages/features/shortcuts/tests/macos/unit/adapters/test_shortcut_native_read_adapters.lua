--- tests/unit/shortcuts/adapters/test_shortcut_native_read_adapters.lua

--- ==============================================================================
--- MODULE: The small native readers of the shortcuts (macOS)
--- DESCRIPTION:
--- What each thin adapter answers from a modeled Hammerspoon: the auto-click
--- ports, the Option key masks, the sequence host and the lifecycle event
--- classifier. An unavailable native value stays unavailable, never a guess.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs the body over a modeled global hs and freshly loaded adapters.
local function with_hs(native, body)
	local previous = rawget(_G, "hs")
	rawset(_G, "hs", native)
	local ok, reason = pcall(body)
	rawset(_G, "hs", previous)
	if not ok then error(reason, 0) end
end

--- Loads one adapter anew.
local function load(name)
	local previous = package.loaded[name]
	package.loaded[name] = nil
	local module = require(name)
	package.loaded[name] = previous
	return module
end

helpers.describe("auto-click native reads", function()
	helpers.it("(native-reads) names the frontmost window and its application", function()
		local app = { bundleID = function() return "test.app" end }
		local window = { application = function() return app end, id = function() return 77 end }
		with_hs({ window = { frontmostWindow = function() return window end } }, function()
			helpers.assert_eq(load("shortcuts.adapters.auto_click_native").frontmost(), { window = 77, app_id = "test.app" })
		end)
	end)

	helpers.it("(native-reads) keeps the window when its application cannot be read", function()
		for _, application in ipairs({ function() error("gone") end, function() return nil end }) do
			local window = { application = application, id = function() return 5 end }
			with_hs({ window = { frontmostWindow = function() return window end } }, function()
				helpers.assert_eq(load("shortcuts.adapters.auto_click_native").frontmost(), { window = 5 })
			end)
		end
	end)

	helpers.it("(native-reads) answers nothing without a window", function()
		with_hs({ window = { frontmostWindow = function() return nil end } }, function()
			helpers.assert_eq(load("shortcuts.adapters.auto_click_native").frontmost(), nil)
		end)
	end)

	helpers.it("(native-reads) passes the session, pointer, clock and languages through", function()
		local properties, point, moved = { CGSSessionScreenIsLocked = true }, { x = 1, y = 2 }, {}
		local languages = { "fr-FR" }
		with_hs({
			caffeinate = { sessionProperties = function() return properties end },
			mouse = { absolutePosition = function(target)
				if target == nil then return point end
				moved[#moved + 1] = target
			end },
			timer = { absoluteTime = function() return 123456 end },
			host = { locale = { preferredLanguages = function() return languages end } },
		}, function()
			local Native = load("shortcuts.adapters.auto_click_native")
			helpers.assert_true(rawequal(Native.session_properties(), properties))
			helpers.assert_true(rawequal(Native.mouse_position(), point))
			Native.set_mouse_position({ x = 3, y = 4 })
			helpers.assert_eq(moved, { { x = 3, y = 4 } })
			helpers.assert_eq(Native.absolute_time_ns(), 123456)
			helpers.assert_true(rawequal(Native.preferred_languages(), languages))
		end)
	end)
end)

helpers.describe("Option key flag masks", function()
	local function masks(native)
		local answer
		with_hs(native, function() answer = load("shortcuts.adapters.modifier_flag_masks").option() end)
		return answer
	end

	helpers.it("(native-reads) gives the right and left Option bits", function()
		helpers.assert_eq(masks({ eventtap = { event = { rawFlagMasks = {
			deviceRightAlternate = 64, deviceLeftAlternate = 32 } } } }), { right_option = 64, left_option = 32 })
		helpers.assert_eq(masks({ eventtap = { event = { rawFlagMasks = {} } } }), { right_option = 0, left_option = 0 })
	end)

	helpers.it("(native-reads) answers unknown when any level is missing", function()
		for _, native in ipairs({ false, {}, { eventtap = {} }, { eventtap = { event = {} } },
			{ eventtap = { event = { rawFlagMasks = 3 } } } }) do
			helpers.assert_eq(masks(native or nil), nil)
		end
		helpers.assert_eq(masks({ eventtap = "not a table" }), nil)
		helpers.assert_eq(masks({ eventtap = { event = "not a table" } }), nil)
	end)
end)

helpers.describe("sequence host reads", function()
	helpers.it("(native-reads) counts whole milliseconds, names keys and tells a repeat", function()
		local autorepeat = {}
		with_hs({
			timer = { absoluteTime = function() return 5000000999999 end },
			keycodes = { map = { [8] = "c" } },
			eventtap = { event = { properties = { keyboardEventAutorepeat = autorepeat } } },
		}, function()
			local Host = load("shortcuts.adapters.sequence_host")
			helpers.assert_eq(Host.now_ms(), 5000000)
			helpers.assert_eq(Host.key_name(8), "c")
			helpers.assert_eq(Host.key_name(9), nil)
			local function event(value)
				return { getProperty = function(_, property)
					helpers.assert_true(rawequal(property, autorepeat))
					return value
				end }
			end
			helpers.assert_eq(Host.is_repeat(event(1)), true)
			helpers.assert_eq(Host.is_repeat(event(0)), false)
		end)
	end)
end)

helpers.describe("physical lifecycle event classifier", function()
	local Observation = require("metrics.engine.capture.physical_lifecycle_observation")
	local watcher = {}
	for index, name in ipairs({ "screensDidSleep", "screensDidWake", "screensDidLock", "screensDidUnlock",
		"systemWillSleep", "systemDidWake", "sessionDidResignActive", "sessionDidBecomeActive" }) do
		watcher[name] = 100 + index
	end

	helpers.it("(native-reads) classifies with the native constants, or as unknown without them", function()
		local Lifecycle = load("shortcuts.adapters.physical_lifecycle_event")
		for _, event in pairs(watcher) do
			with_hs({ caffeinate = { watcher = watcher } }, function()
				helpers.assert_eq(Lifecycle.classify(event), Observation.system_event(watcher, event))
			end)
		end
		helpers.assert_true(Observation.system_event(watcher, 101).event
			~= Observation.system_event(nil, 101).event, "the constants decide the answer")
		for _, native in ipairs({ false, {}, { caffeinate = {} } }) do
			with_hs(native or nil, function()
				helpers.assert_eq(Lifecycle.classify(101), Observation.system_event(nil, 101))
			end)
		end
	end)
end)
