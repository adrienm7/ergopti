--- tests/unit/hotstrings/engine/expander/test_game_chat_look_refusals.lua

--- ==============================================================================
--- MODULE: Game Chat Look Refusals (Linux)
--- DESCRIPTION:
--- What stops the chat looks of a game, what the menu and the log are told,
--- and what a wrongly built loop answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.game_chat_look_world")

local STOPPED = "warn keymap.game_chat_look Chat detection stopped for game.exe: %s. The chat key alone switches the mode."

--- Looks once in the described world and reads why the looks stopped.
local function expect_refusal(fields, reason)
	World.run(fields, function(look, world, said)
		look.update("game.exe", "game")
		World.tick(world)
		helpers.assert_eq(look.refused("game.exe"), reason)
		helpers.assert_eq(World.armed(world), 0, "no further look is armed")
		helpers.assert_true(said():find(STOPPED:format(reason), 1, true) ~= nil, said())
		look.update("game.exe", "none")
		helpers.assert_true(said():find("Chat looks stopped", 1, true) == nil, "nothing was left running: " .. said())
	end)
end

helpers.describe("game chat looks: refusals (Linux)", function()
	helpers.it("names why the frame, the region or the reference is refused (game-chat-look-why)", function()
		expect_refusal({ no_frame = true, frame_reason = "capture_refused" }, "capture_refused")
		expect_refusal({ no_frame = true }, "no_foreground_window")
		expect_refusal({ limits = { max_region_px = 100 } }, "region_too_large")
		expect_refusal({ no_template = true, template_reason = "bad_png" }, "bad_png")
		expect_refusal({ no_template = true }, "template_unreadable")
		expect_refusal({ blind = true, capture_reason = "capture_empty" }, "capture_empty")
		expect_refusal({ blind = true }, "capture_unavailable")
	end)

	helpers.it("never looks with a detector it does not have (game-chat-look-detector)", function()
		World.run({ apps = { ["game.exe"] = World.reference({ detector = "ai" }) } }, function(look, world)
			look.update("game.exe", "game")
			helpers.assert_eq(look.refused("game.exe"), "detector_unavailable")
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("logs unreadable settings and stays stopped (game-chat-look-settings)", function()
		World.run({ settings_error = "broken file" }, function(look, world, said)
			local ok, problem = pcall(look.update, "game.exe", "game")
			helpers.assert_true(ok, tostring(problem))
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_true(said():find(
				"error keymap.game_chat_look The chat detection settings could not be read: broken file.", 1, true) ~= nil,
				said())
		end)
	end)

	helpers.it("waits for a window that has not appeared yet (game-chat-look-no-window)", function()
		World.run({ no_window = true }, function(look, world)
			look.update("game.exe", "game")
			World.tick(world)
			helpers.assert_eq(look.refused("game.exe"), nil)
			helpers.assert_eq(World.armed(world), 1, "the next look is armed")
			helpers.assert_eq(#world.parts, 0)
			world.no_window = false
			World.tick(world)
			helpers.assert_eq(#world.parts, 1)
		end)
	end)

	helpers.it("refuses a loop without its ports and blames the caller (game-chat-look-ports)", function()
		local Look, ports = World.parts()
		local function refused(given, message)
			local line
			local ok, problem = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				Look.new(given)
			end)
			helpers.assert_true(not ok, message)
			helpers.assert_true(tostring(problem):find(":" .. line .. ": " .. message, 1, true) ~= nil, tostring(problem))
		end
		refused(nil, "game_chat_look.new needs its ports")
		refused("ports", "game_chat_look.new needs its ports")
		for _, name in ipairs({ "settings", "limits", "state", "now_ms", "after", "window", "frame", "capture",
			"template", "match", "threshold", "visible" }) do
			local kept = ports[name]
			ports[name] = nil
			refused(ports, "game_chat_look.new needs the port " .. name)
			ports[name] = kept
		end
	end)
end)
