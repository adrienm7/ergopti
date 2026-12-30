--- tests/unit/platform/input/adapters/test_keyboard_hook_events.lua

--- ==============================================================================
--- MODULE: Keyboard Hook Events
--- DESCRIPTION:
--- What each keyboard event delivers: a printable character goes to onChar, any
--- other key to onKey, a raw consumer decides alone, and the application identity
--- that goes with them survives an application that cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")
local EventTap = require("tests.support.platform.input_adapters_eventtap")

--- An application answering its identity and its window's title.
local function application(bundle, title)
	return {
		bundleID = function() return bundle end,
		focusedWindow = function() return { title = function() return title end } end,
	}
end

--- Runs a case with a started hook.
--- @param options table Options of start().
--- @param callback function Receives { hook, fire, front, logger, tap }.
local function with_hook(options, callback)
	local eventtap = EventTap.make()
	local world = { front = application("com.example.editor", "Notes") }
	World.with_adapter("platform.input.keyboard_hook", { hs = {
		eventtap = eventtap,
		application = { frontmostApplication = function()
			if type(world.front) == "function" then return world.front() end
			return world.front
		end },
		timer = { secondsSinceEpoch = function() return 12.5 end },
	} }, function(hook, logger)
		world.hook, world.logger = hook, logger
		helpers.assert_eq(hook.start(options), true)
		world.tap = eventtap.taps[1]
		world.fire = function(characters, keycode)
			return world.tap.handler({
				getCharacters = type(characters) == "function" and characters or function() return characters end,
				getKeyCode = type(keycode) == "function" and keycode or function() return keycode end,
			})
		end
		callback(world)
	end)
end

--- Options recording both kinds of deliveries.
local function recorder()
	local seen = { chars = {}, keys = {} }
	return {
		onChar = function(record) seen.chars[#seen.chars + 1] = record end,
		onKey = function(record) seen.keys[#seen.keys + 1] = record end,
	}, seen
end

helpers.describe("keyboard hook: a character or a key", function()
	for _, case in ipairs({
		{ "a", true, "a letter" }, { " ", true, "a space" }, { "é", true, "an accented letter" }, { "~", true, "the last ASCII character" },
		{ "\u{A0}", true, "a no-break space" }, { "😀", true, "an emoji" }, { "\u{F8FF}", true, "the Apple logo" },
		{ "\u{F6FF}", true, "the scalar before the function keys" },
		{ "\u{F700}", false, "the first function-key scalar" }, { "\u{F8FE}", false, "the last function-key scalar" },
		{ "\u{1F}", false, "the last ASCII control" }, { "\u{7F}", false, "Delete" }, { "\u{9F}", false, "the last C1 control" },
		{ "", false, "no character" }, { "ab", false, "two characters" }, { "\xC3", false, "a broken character" },
		{ nil, false, "no answer" }, { 7, false, "an answer that is no text" },
		{ function() error("event gone") end, false, "a character that cannot be read" },
	}) do
		helpers.it("delivers " .. case[3] .. " as a " .. (case[2] and "character" or "key"), function()
			local options, seen = recorder()
			with_hook(options, function(world)
				helpers.assert_eq(world.fire(case[1], 51), false, "the event always passes")
				if case[2] then
					helpers.assert_eq(seen.chars,
						{ { char = case[1], timestamp = 12500, appId = "com.example.editor" } })
					helpers.assert_eq(seen.keys, {})
				else
					helpers.assert_eq(seen.keys, { { key = "51", timestamp = 12500, appId = "com.example.editor" } })
					helpers.assert_eq(seen.chars, {})
				end
			end)
		end)
	end

	helpers.it("delivers a key whose code cannot be read under an empty name", function()
		local options, seen = recorder()
		with_hook(options, function(world)
			world.fire("", function() error("event gone") end)
			helpers.assert_eq(seen.keys[1].key, "")
		end)
	end)

	helpers.it("gives nothing to a consumer of the other kind", function()
		local options, seen = recorder()
		with_hook({ onKey = options.onKey }, function(world)
			helpers.assert_eq(world.fire("a", 0), false)
			helpers.assert_eq(seen.keys, {}, "a character is no key")
			helpers.assert_eq(world.logger.count("error"), 0, "an absent consumer is not called")
		end)
		with_hook({ onChar = options.onChar }, function(world)
			helpers.assert_eq(world.fire("", 51), false)
			helpers.assert_eq(seen.chars, {}, "a key is no character")
			helpers.assert_eq(world.logger.count("error"), 0, "an absent consumer is not called")
		end)
	end)

	helpers.it("ignores callbacks that are no function", function()
		with_hook({ onChar = "a", onKey = {}, onEvent = true }, function(world)
			helpers.assert_eq(world.fire("a", 0), false)
			helpers.assert_eq(world.fire("", 51), false)
			helpers.assert_eq(world.logger.count("error"), 0, "they are never called")
		end)
	end)
end)

helpers.describe("keyboard hook: a raw consumer", function()
	for _, case in ipairs({
		{ true, nil, true, "consumes" }, { false, nil, false, "lets pass" }, { nil, nil, false, "gives no decision" },
		{ "yes", nil, false, "answers something else than true" }, { true, { "echo" }, true, "consumes and posts events" },
	}) do
		helpers.it("decides alone when it " .. case[4], function()
			local options, seen = recorder()
			options.onEvent = function() return case[1], case[2] end
			with_hook(options, function(world)
				local consumed, events = world.fire("a", 0)
				helpers.assert_eq(consumed, case[3])
				helpers.assert_eq(events, case[2])
				helpers.assert_eq(seen, { chars = {}, keys = {} }, "the other callbacks stay silent")
				helpers.assert_eq(world.logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("drops and reports posted events that are no list", function()
		with_hook({ onEvent = function() return true, "echo" end }, function(world)
			local consumed, events = world.fire("a", 0)
			helpers.assert_eq(consumed, true, "the decision still counts")
			helpers.assert_nil(events)
			helpers.assert_eq(world.logger.count("error"), 1)
		end)
	end)

	helpers.it("lets the event pass when the consumer raises", function()
		with_hook({ onEvent = function() error("consumer raised") end }, function(world)
			local consumed, events = world.fire("a", 0)
			helpers.assert_eq(consumed, false)
			helpers.assert_nil(events)
		end)
	end)
end)

helpers.describe("keyboard hook: the application of an event", function()
	helpers.it("knows no application before the first read", function()
		World.with_adapter("platform.input.keyboard_hook", {}, function(hook)
			helpers.assert_eq(hook.getContext(), { appId = "", windowTitle = "" })
		end)
	end)

	helpers.it("reads the frontmost application at start and on request, never per event", function()
		local options, seen = recorder()
		with_hook(options, function(world)
			helpers.assert_eq(world.hook.getContext(), { appId = "com.example.editor", windowTitle = "Notes" })
			world.front = application("com.example.shell", "zsh")
			world.fire("a", 0)
			helpers.assert_eq(seen.chars[1].appId, "com.example.editor")
			world.hook.refreshContext()
			world.fire("a", 0)
			helpers.assert_eq(seen.chars[2].appId, "com.example.shell")
			helpers.assert_eq(world.hook.getContext(), { appId = "com.example.shell", windowTitle = "zsh" })
		end)
	end)

	helpers.it("gives a copy the caller cannot use to change the context", function()
		with_hook({}, function(world)
			world.hook.getContext().appId = "changed"
			helpers.assert_eq(world.hook.getContext().appId, "com.example.editor")
		end)
	end)

	for _, case in ipairs({
		{ "no application is in front", nil, "com.example.editor", "Notes" },
		{ "the application cannot be read", function() error("workspace gone") end, "com.example.editor", "Notes" },
		{ "it has no bundle id", application(nil, "Tool"), "", "Tool" },
		{ "its bundle id is no text", application(12, "Tool"), "", "Tool" },
		{ "its bundle id raises", {
			bundleID = function() error("app gone") end, focusedWindow = function() return nil end }, "", "" },
		{ "its window raises", {
			bundleID = function() return "x" end, focusedWindow = function() error("no access") end }, "x", "" },
		{ "it has no window", { bundleID = function() return "x" end, focusedWindow = function() return nil end }, "x", "" },
		{ "its window has no title", application("x", nil), "x", "" },
		{ "its title raises", { bundleID = function() return "x" end,
			focusedWindow = function() return { title = function() error("window gone") end } end }, "x", "" },
	}) do
		helpers.it("answers texts when " .. case[1], function()
			with_hook({}, function(world)
				world.front = case[2]
				world.hook.refreshContext()
				helpers.assert_eq(world.hook.getContext(), { appId = case[3], windowTitle = case[4] })
			end)
		end)
	end
end)
