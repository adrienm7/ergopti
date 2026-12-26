--- tests/unit/hotstrings/engine/expander/game_mode/test_game_mode_looks.lua

--- ==============================================================================
--- MODULE: Game Mode, the Looks at the Screen
--- DESCRIPTION:
--- When a look at the game's chat box is armed, what it captures and matches,
--- what stops the looks and why, and which late answers are dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.game_mode_fixture")

local GameChat = require("layouts.engine.emulation.game_chat")
local GameChatVision = require("layouts.engine.emulation.game_chat_vision")

local HIT = { { x = 0, y = 0, width = 2, height = 2 } }

local function ref(changes)
	local copy = {}
	for key, value in pairs(Fixture.REF) do copy[key] = value end
	for key, value in pairs(changes or {}) do copy[key] = value end
	return copy
end

--- One complete look: the region is captured, then matched with `hits`.
local function look(world, hits, elapsed, refused)
	Fixture.tick(world)
	world.clock = world.clock + (elapsed or 0)
	world.on_capture({ name = "image" })
	world.on_match(hits, refused)
end

local function watching(body, setup)
	setup = setup or {}
	setup.config = setup.config or Fixture.config(ref())
	Fixture.with(setup, body)
end

helpers.describe("game mode: what a look reads", function()
	helpers.it("matches the captured region against the game's reference", function()
		watching(function(Mode, world)
			helpers.assert_eq(Fixture.pending(world).ms, 200)
			look(world, {})
			helpers.assert_eq(world.matches[1], { image = { name = "image" }, options = { threshold = 0.7 },
				templates = { { id = "chat", path = "refs/" .. Fixture.REF.image, threshold = 0.7 } } })
			helpers.assert_eq(Fixture.pending(world).ms, 200)
			helpers.assert_eq(Mode.state(), GameChat.GAME)
		end)
	end)

	helpers.it("prefers the reference's own threshold", function()
		watching(function(_, world)
			look(world, {})
			helpers.assert_eq(world.matches[1].templates[1].threshold, 0.8)
		end, { config = Fixture.config(ref({ threshold = 0.8 })) })
	end)

	helpers.it("waits for a window without capturing", function()
		watching(function(_, world)
			local frame = world.frame
			world.frame = nil
			Fixture.tick(world)
			helpers.assert_eq(world.captures, {})
			helpers.assert_eq(Fixture.pending(world).ms, 200)
			world.frame = frame
			Fixture.tick(world)
			helpers.assert_eq(#world.captures, 1)
		end)
	end)

	helpers.it("treats anything but a list of hits as not seen", function()
		watching(function(Mode, world)
			look(world, HIT)
			look(world, nil)
			look(world, HIT)
			helpers.assert_eq(Mode.state(), GameChat.GAME)
			look(world, HIT, 0, { other = "unreadable" })
			helpers.assert_eq(Mode.state(), GameChat.CHAT)
			local infos = Fixture.logged(world, "info")
			helpers.assert_contains(infos[#infos], "Chat seen on screen in " .. Fixture.GAME)
		end)
	end)

	helpers.it("doubles the wait of a slow look and says the new pace", function()
		watching(function(_, world)
			look(world, {}, 90.6)
			helpers.assert_eq(Fixture.pending(world).ms, 400)
			local infos = Fixture.logged(world, "info")
			helpers.assert_eq(infos[#infos],
				"Chat looks in " .. Fixture.GAME .. " every 400 ms (a look took 91 ms, budget 60 ms).")
			local count = #infos
			look(world, {}, 90)
			look(world, {}, 90)
			helpers.assert_eq(Fixture.pending(world).ms, 800)
			helpers.assert_eq(#Fixture.logged(world, "info"), count + 1, "said when the pace changes only")
		end)
	end)

	helpers.it("waits the grace after a chat key before trusting the screen", function()
		watching(function(Mode, world)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.key_up(Fixture.event(), Fixture.KEY.T)
			look(world, {})
			look(world, {})
			helpers.assert_eq(Mode.state(), GameChat.CHAT)
			look(world, {})
			look(world, {})
			helpers.assert_eq(Mode.state(), GameChat.GAME)
		end)
	end)
end)

helpers.describe("game mode: what a look reads, part 2", function()
	helpers.it("waits the grace after a resync, from the key or the shortcut", function()
		for _, way in ipairs({ "key", "shortcut" }) do
			watching(function(Mode, world)
				Mode.key_down(Fixture.event(), Fixture.KEY.T)
				Mode.key_up(Fixture.event(), Fixture.KEY.T)
				world.clock = world.clock + 10000
				if way == "key" then
					Mode.key_down(Fixture.event({ alt = true }, true), Fixture.KEY.GRAVE)
				else
					Mode.resync()
				end
				look(world, HIT)
				look(world, HIT)
				helpers.assert_eq(Mode.state(), GameChat.GAME, way)
			end)
		end
	end)
end)

local function stopped(world, Mode, reason)
	helpers.assert_nil(Fixture.pending(world), reason)
	helpers.assert_eq(Mode.vision_refusal(Fixture.GAME), reason)
	local warnings = Fixture.logged(world, "warn")
	helpers.assert_eq(warnings, { "Chat detection off in " .. Fixture.GAME .. ": " .. reason
		.. "; the chat key alone switches the mode." })
end

helpers.describe("game mode: what stops the looks", function()
	helpers.it("stops on a capture or a matcher refusal, once", function()
		local cases = {
			capture_window_gone = function(world) Fixture.tick(world); world.on_capture(nil, "capture_window_gone") end,
			capture_unavailable = function(world) Fixture.tick(world); world.on_capture(nil) end,
			template_too_large = function(world) look(world, HIT, 0, { chat = "template_too_large" }) end,
		}
		for reason, act in pairs(cases) do
			watching(function(Mode, world)
				act(world)
				stopped(world, Mode, reason)
				Mode.key_down(Fixture.event(), Fixture.KEY.T)
				helpers.assert_nil(Fixture.pending(world), "not looked at again in the same visit")
				helpers.assert_eq(#Fixture.logged(world, "warn"), 1)
				helpers.assert_nil(Mode.vision_refusal(nil))
				Mode.reload()
				helpers.assert_nil(Mode.vision_refusal(Fixture.GAME))
				helpers.assert_not_nil(Fixture.pending(world))
			end)
		end
	end)

	helpers.it("stops on a region too large for a look", function()
		watching(function(Mode, world)
			world.limits.max_region_px = 10
			Fixture.tick(world)
			stopped(world, Mode, GameChatVision.REASON_REGION_TOO_LARGE)
			helpers.assert_eq(world.captures, {})
		end)
	end)

	helpers.it("never starts for a detector this build lacks", function()
		watching(function(Mode, world)
			stopped(world, Mode, GameChatVision.REASON_DETECTOR_UNAVAILABLE)
		end, { config = Fixture.config(ref({ detector = "neural" })) })
	end)

	helpers.it("drops the answers of a look once the game left the front", function()
		for _, stage in ipairs({ "capture", "match" }) do
			watching(function(Mode, world)
				Fixture.tick(world)
				if stage == "match" then world.on_capture({}) end
				Mode.on_front("com.apple.Safari")
				if stage == "capture" then
					world.on_capture(nil, "late")
				else
					world.on_match(HIT, { chat = "late" })
				end
				helpers.assert_nil(Mode.vision_refusal(Fixture.GAME), stage)
				helpers.assert_nil(Fixture.pending(world))
				helpers.assert_eq(Mode.state(), GameChat.NONE)
			end)
		end
	end)

	helpers.it("cancels the armed look when the game leaves or the driver pauses", function()
		for _, leave in ipairs({ function(Mode) Mode.on_front("com.apple.Safari") end,
			function(Mode) Mode.set_paused(true) end }) do
			watching(function(Mode, world)
				local armed = Fixture.pending(world)
				leave(Mode)
				helpers.assert_eq(armed.cancelled, true)
				armed.fn()
				helpers.assert_eq(world.captures, {}, "a cancelled look that still fires reads nothing")
			end)
		end
	end)
end)

helpers.describe("game mode: what stops the looks, part 2", function()
	helpers.it("keeps one run of looks while the same game stays in front", function()
		watching(function(Mode, world)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.on_front(Fixture.GAME)
			helpers.assert_eq(#world.timers, 1)
			local debug_lines = Fixture.logged(world, "debug")
			local started = 0
			for _, line in ipairs(debug_lines) do
				if line:find("Chat detection started", 1, true) then started = started + 1 end
			end
			helpers.assert_eq(started, 1)
		end)
	end)
end)
