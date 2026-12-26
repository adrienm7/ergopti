--- tests/unit/hotstrings/engine/expander/game_mode/test_game_mode_collaborators.lua

--- ==============================================================================
--- MODULE: Game Chat Mode Collaborators
--- DESCRIPTION:
--- What the game mode answers to a wrong wiring, which input sources it takes as
--- QWERTY already, and what it forgets when it is torn down.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.game_mode_fixture")

local THIS_FILE = "test_game_mode_collaborators"

--- The message a call raises, made from this file so a position can be read.
local function refusal(call)
	-- Unwrapped, so the closure that calls the module is the only frame with a position.
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, "the call must be refused")
	return tostring(message)
end

--- The refusal names the caller's line and says `expected`.
local function assert_refused(call, expected)
	local message = refusal(call)
	helpers.assert_true(message:find(THIS_FILE, 1, true) ~= nil, "the caller's position: " .. message)
	helpers.assert_true(message:find(expected, 1, true) ~= nil, message)
end

local function without(ports, name, inner)
	local copy = {}
	for key, value in pairs(ports) do copy[key] = value end
	if inner then
		copy.vision = {}
		for key, value in pairs(ports.vision) do copy.vision[key] = value end
		copy.vision[name] = nil
	else
		copy[name] = nil
	end
	return copy
end

helpers.describe("game chat mode refuses a wrong wiring", function()
	helpers.it("names the missing collaborator to its caller", function()
		Fixture.with({ manual = true }, function(Mode, world)
			assert_refused(function() Mode.init(nil) end, "needs its collaborators")
			assert_refused(function() Mode.init("ports") end, "needs its collaborators")
			assert_refused(function() Mode.init(without(world.ports, "select_source")) end, "needs select_source")
			assert_refused(function() Mode.init(without(world.ports, "vision")) end, "needs its vision ports")
			assert_refused(function() Mode.init(without(world.ports, "capture_region", true)) end,
				"needs vision.capture_region")
			assert_refused(function() Mode.start() end, "needs M.init first")
			assert_refused(function() Mode.listed_games() end, "listed_games needs M.init first")
			assert_refused(function() Mode.reload() end, "reload needs M.init first")
		end)
	end)

	helpers.it("refuses a second init, a second start and a pause that is no boolean", function()
		Fixture.with({}, function(Mode, world)
			assert_refused(function() Mode.init(world.ports) end, "already initialized")
			assert_refused(function() Mode.start() end, "already started")
			assert_refused(function() Mode.set_paused("yes") end, "set_paused needs a boolean")
		end)
	end)
end)

helpers.describe("game mode keeps a source that types QWERTY already", function()
	local QWERTY = { "ABC", "US", "USExtended", "British", "British-PC", "Australian", "Canadian", "Irish",
		"USInternational-PC" }

	helpers.it("switches nothing on any of Apple's QWERTY layouts", function()
		for _, layout in ipairs(QWERTY) do
			Fixture.with({ current = "com.apple.keylayout." .. layout }, function(Mode, world)
				helpers.assert_eq(#world.selected, 0, layout .. " is kept")
				helpers.assert_eq(Mode.qwerty_missing(), false, layout)
			end)
		end
	end)
end)

helpers.describe("game chat mode teardown", function()
	helpers.it("stops following the front application and cancels the armed look", function()
		Fixture.with({ config = Fixture.config(Fixture.REF) }, function(Mode, world)
			local armed = Fixture.pending(world)
			helpers.assert_true(armed ~= nil, "a look is armed")
			Mode._reset_for_test()
			helpers.assert_eq(world.stopped, true)
			helpers.assert_eq(armed.cancelled, true)
			helpers.assert_eq(Mode.state(), "none")
			helpers.assert_eq(Mode.reload_if_started(), nil)
		end)
	end)
end)
