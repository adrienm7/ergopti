--- tests/unit/hotstrings/engine/expander/game_mode/test_game_mode_housekeeping.lua

--- ==============================================================================
--- MODULE: Game Mode Housekeeping
--- DESCRIPTION:
--- The chat badge shown once, what a forgotten module answers, the trace of the
--- looks, the timer no longer held once it fired and who a wrong call blames.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.game_mode_fixture")

local NAME = "hotstrings.engine.expander.game_chat_mode"
local SHOW = "show menu.layout.game_chat_indicator"

helpers.describe("game mode: the badge and the looks", function()
	helpers.it("shows the badge once on entering chat and hides it once", function()
		Fixture.with({}, function(Mode, world)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			helpers.assert_eq(world.badge, { SHOW })
			Mode.on_front(Fixture.GAME)
			helpers.assert_eq(world.badge, { SHOW })
			Mode.on_front("com.apple.Safari")
			Mode.on_front("com.apple.Safari")
			helpers.assert_eq(world.badge, { SHOW, "hide" })
		end)
	end)

	helpers.it("traces the end of the looks", function()
		Fixture.with({ config = Fixture.config(Fixture.REF) }, function(Mode, world)
			Mode.on_front("com.apple.Safari")
			helpers.assert_contains(table.concat(Fixture.logged(world, "debug"), "\n"),
				"Chat detection stopped in " .. Fixture.GAME .. ".")
		end)
	end)

	helpers.it("cancels nothing once the look's timer has fired", function()
		Fixture.with({ config = Fixture.config(Fixture.REF) }, function(Mode, world)
			local armed = Fixture.pending(world)
			Fixture.tick(world)
			Mode.on_front("com.apple.Safari")
			helpers.assert_nil(armed.cancelled, "a fired timer is no longer owned")
		end)
	end)

	helpers.it("forgets the missing QWERTY source", function()
		Fixture.with({ enabled = { ids = { Fixture.FRENCH }, names = { "French" } } }, function(Mode)
			helpers.assert_eq(Mode.qwerty_missing(), true)
			Mode._reset_for_test()
			helpers.assert_eq(Mode.qwerty_missing(), false)
		end)
	end)
end)

helpers.describe("game mode: who is told", function()
	--- Loads the module alone, with a logger that keeps the tags.
	local function alone(body)
		helpers.with_fresh_modules({ NAME, "core.logger.engine.logger" }, function()
			local tags = {}
			package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function()
				return function(tag) tags[#tags + 1] = tag end
			end })
			body(require(NAME), tags)
		end)
	end

	helpers.it("logs under its own name", function()
		Fixture.with({ manual = true }, function(_, world)
			alone(function(Mode, tags)
				Mode.init(world.ports)
				helpers.assert_eq(tags, { "keymap.game_chat_mode" })
				Mode._reset_for_test()
			end)
		end)
	end)

	helpers.it("blames the caller that started or reloaded too early", function()
		alone(function(Mode)
			for _, name in ipairs({ "start", "reload" }) do
				local line
				local ok, failure = pcall(function()
					line = debug.getinfo(1, "l").currentline + 1
					Mode[name]()
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(failure, "test_game_mode_housekeeping.lua:" .. line .. ": game_chat_mode." .. name)
			end
		end)
	end)
end)

helpers.describe("game mode: after it was forgotten", function()
	helpers.it("shows the badge and switches the source again from scratch", function()
		Fixture.with({}, function(Mode, world)
			Mode._reset_for_test()
			world.badge, world.current = {}, Fixture.FRENCH
			Mode.init(world.ports)
			Mode.start()
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			helpers.assert_eq(world.badge, { SHOW })
			Mode.on_front("com.apple.Safari")
			Mode.on_front(Fixture.GAME)
			helpers.assert_eq(world.current, Fixture.ABC)
		end)
	end)
end)
