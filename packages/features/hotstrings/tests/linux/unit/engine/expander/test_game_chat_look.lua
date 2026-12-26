--- tests/unit/hotstrings/engine/expander/test_game_chat_look.lua

--- ==============================================================================
--- MODULE: Game Chat Look (Linux)
--- DESCRIPTION:
--- The chat detection of game mode and chat mode: hotstrings/engine/expander/game_chat_look.lua run
--- with fake captures and matches and a manual clock. The screen changes the
--- mode only after its confirmations and outside the grace that follows a key,
--- a refusal stops the looks and is kept for the menu, a slow look doubles the
--- wait, only the region inside the game window is captured, and the focus
--- owner feeds the looks (layouts/engine/game_keys_focus.lua); the menu rows and
--- the reference capture (layouts/ui/menu/layouts.lua) write the reference.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.game_keys_focus_fixture")
local KEY = Fixture.KEY

local LIMITS = { budget_ms = 60, max_interval_ms = 2000, grace_ms = 800, confirmations = 2, max_region_px = 200000 }
local REF = { image = "game.png", x = 0.125, y = 0.75, width = 0.5, height = 0.05 }
local FRAME = { x = 100, y = 50, width = 1600, height = 1000 }

--- A look loop over fakes: a manual timer queue, a clock, a screen whose
--- answers the test scripts.
local function build(opts)
	opts = opts or {}
	package.loaded["hotstrings.engine.expander.game_chat_look"] = nil
	local Look = require("hotstrings.engine.expander.game_chat_look")
	local world = { now = 0, timers = {}, state = opts.state or "game", seen = {}, captures = {}, visible = {},
		cost = opts.cost or 10, window_reason = opts.window_reason, capture_reason = opts.capture_reason }
	local look = Look.new({
		settings = function()
			return { apps = opts.apps or { ["game.exe"] = REF }, interval_ms = opts.interval or 200 }
		end,
		limits = function() return LIMITS end,
		state = function() return world.state end,
		now_ms = function() return world.now end,
		after = function(ms, callback)
			local timer = { ms = ms, callback = callback, stopped = false }
			world.timers[#world.timers + 1] = timer
			return { stop = function() timer.stopped = true end }
		end,
		window = function()
			if world.window_reason then return nil, world.window_reason end
			return 42
		end,
		frame = function() return FRAME end,
		capture = function(window, part, callback)
			world.captures[#world.captures + 1] = part
			world.now = world.now + world.cost
			if world.capture_reason then return callback(nil, world.capture_reason) end
			callback({ width = part.width, height = part.height, display_scale = 1 })
		end,
		template = function() return { width = 10, height = 2 } end,
		match = function(_, _, callback)
			local seen = table.remove(world.seen, 1)
			callback(seen and { x = 1, y = 1 } or nil)
		end,
		threshold = function() return 0.92 end,
		visible = function(visible) world.visible[#world.visible + 1] = visible end,
	})
	return look, world
end

--- Fires the last armed timer after its delay; returns the delay.
local function tick(world)
	local timer = world.timers[#world.timers]
	assert(timer and not timer.stopped, "no armed look")
	world.now = world.now + timer.ms
	timer.stopped = true
	timer.callback()
	return timer.ms
end

helpers.describe("game chat looks (Linux)", function()
	helpers.it("changes the mode only after the confirmations and outside the grace (game-chat-look-confirm)", function()
		local look, world = build()
		look.update("game.exe", "game")
		helpers.assert_true(look.running(), "a game with a reference is looked at")
		look.key_changed()
		world.seen = { true, true, true }
		tick(world)
		tick(world)
		helpers.assert_eq(#world.visible, 0, "two looks inside the grace change nothing")
		world.now = world.now + 800
		tick(world)
		helpers.assert_eq(world.visible, { true }, "the open chat is seen after the grace")
	end)

	helpers.it("captures only the region inside the game window (game-chat-look-region)", function()
		local look, world = build()
		look.update("game.exe", "game")
		tick(world)
		local part = world.captures[1]
		helpers.assert_true(part.x >= 0 and part.y >= 0, "the part starts inside the window")
		helpers.assert_true(part.x + part.width <= FRAME.width and part.y + part.height <= FRAME.height,
			"the part ends inside the window")
		helpers.assert_eq(part.y, 737, "the reference's region with its margin, in window pixels")
	end)

	helpers.it("stops on a refusal and keeps why for the menu (game-chat-look-refusal)", function()
		local look, world = build({ window_reason = "capture_wayland_region" })
		look.update("game.exe", "game")
		tick(world)
		helpers.assert_true(not look.running(), "no more looks for that game")
		helpers.assert_eq(look.refused("game.exe"), "capture_wayland_region")
		look.update("other.exe", "game")
		look.update("game.exe", "game")
		helpers.assert_true(not look.running(), "a refused game stays stopped")
		look.settings_changed()
		helpers.assert_eq(look.refused("game.exe"), nil, "a menu edit looks afresh")
		local capturing, capture_world = build({ capture_reason = "capture_empty" })
		capturing.update("game.exe", "chat")
		tick(capture_world)
		helpers.assert_eq(capturing.refused("game.exe"), "capture_empty", "a refused capture stops the looks too")
		helpers.assert_true(not capturing.running())
	end)

	helpers.it("doubles the wait after a slow look and stops out of game (game-chat-look-backoff)", function()
		local look, world = build({ cost = 90 })
		look.update("game.exe", "game")
		helpers.assert_eq(tick(world), 200)
		helpers.assert_eq(tick(world), 400, "a look past the budget doubles the wait")
		world.cost = 5
		helpers.assert_eq(tick(world), 800)
		helpers.assert_eq(tick(world), 400, "cheap looks bring the wait back")
		look.update("game.exe", "none")
		helpers.assert_true(not look.running(), "no game, no look")
		look.update("plain.exe", "game")
		helpers.assert_true(not look.running(), "a game without a reference is not looked at")
	end)

	helpers.it("is fed by the focus owner and corrects the state (game-chat-look-focus)", function()
		local M, record = Fixture.build({ unciv = "letters" })
		M.on_focus("unciv")
		helpers.assert_eq(record.looks[#record.looks], "update:unciv:game", "the looks follow the game in front")
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_true(table.concat(record.looks, " "):find("key_changed", 1, true) ~= nil,
			"a key change starts the grace")
		M.on_vision(false)
		helpers.assert_eq(M.chat_state(), "game", "the screen closes a chat the keys missed")
		M.on_vision(true)
		helpers.assert_eq(M.chat_state(), "chat", "the screen opens a chat opened with the mouse")
		M.on_pause_change(true)
		helpers.assert_eq(record.looks[#record.looks], "stop", "a pause stops the looks")
		record.refused.unciv = "capture_empty"
		helpers.assert_eq(M.vision_refused("unciv"), "capture_empty")
		M.vision_changed()
		helpers.assert_eq(record.looks[#record.looks], "settings_changed")
	end)

	helpers.it("captures a chat reference only inside the game window (game-chat-look-menu)", function()
		local Capture = require("hotstrings.engine.expander.game_chat_capture")
		local written, errors, stored = {}, {}, {}
		local function ports(found)
			return {
				info = function() end, show_error = function(text) errors[#errors + 1] = text end,
				select = function(callback) callback("/tmp/drawn.png") end,
				window = function() return 42 end, frame = function() return FRAME end,
				locate = function() return found end,
				store = function(_, name) stored[#stored + 1] = name; return true end,
				remove = function() end,
				write = function(app, ref) written[#written + 1] = { app = app, ref = ref }; return true end,
			}
		end
		helpers.assert_eq(Capture.run("Game.exe", function() end,
			ports({ x = 200, y = 750, width = 800, height = 50 })), true)
		helpers.assert_eq(stored, { "game.exe.png" })
		helpers.assert_eq(written[1].ref.x, 0.125, "the drawing becomes fractions of the window")
		helpers.assert_eq(written[1].ref.y, 0.75)
		helpers.assert_eq(Capture.run("Game.exe", function() end, ports(nil)), false,
			"a drawing not found in the game window is refused")
		helpers.assert_eq(#errors, 1)
		helpers.assert_eq(#written, 1, "nothing is written for a refused drawing")
	end)
end)
