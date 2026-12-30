--- tests/unit/platform/input/keyboard_hook/taken/test_engine_kept_or_retired.lua

--- ==============================================================================
--- MODULE: Which Keyboard's End Retires The Tap-Hold Engine
--- DESCRIPTION:
--- Two keyboards share one engine. It is retired when a keyboard leaves with a key
--- the engine has, and only then: a key the application has goes up by itself, and
--- the other keyboard keeps its hold. An engine replaced meanwhile ends the capture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local SECOND = Dispatch.SECOND_SLOT
local A = 30
local DOWN, REPEAT = 1, 2

--- Runs a session on two keyboards.
--- @param engine table
--- @param body function Receives the session.
local function two_keyboards(engine, body)
	Dispatch.session({ engine = engine, keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, body)
end

--- Presses A on the second keyboard, which then dies.
--- @return integer retired How often the engine was asked to let go meanwhile.
local function press_and_lose(s, engine, ...)
	for _, value in ipairs({ ... }) do s.queue(SECOND, { Dispatch.EV_KEY, A, value }) end
	s.hook.pump()
	local before = Engine.count(engine, "release_all")
	s.queue(SECOND, { fatal = "gone" })
	s.hook.pump()
	return Engine.count(engine, "release_all") - before
end

local function plain(answers) return Engine.new(answers, { has_combinations = false }) end

helpers.describe("keyboard hook: a keyboard that leaves with a key down", function()
	helpers.it("retires the engine that has the key", function()
		local engine = plain({ process = function() return {} end })
		two_keyboards(engine, function(s)
			assert_eq({ press_and_lose(s, engine, DOWN), s.hook.isRunning() }, { 1, true })
		end)
	end)

	helpers.it("leaves the engine alone when it let the key through", function()
		local rows = {}
		local engine = plain({ process = function(_, code, value)
			rows[1] = { code = code, value = value, physical = true, holder = "hold" }
			return {}
		end })
		engine.take_custody = function()
			local taken = rows
			rows = {}
			return taken
		end
		two_keyboards(engine, function(s)
			assert_eq({ press_and_lose(s, engine, DOWN), s.wire }, { 0, { "30:1", "30:0" } })
		end)
	end)

	helpers.it("leaves the engine alone when it only withheld a repeat", function()
		local engine = plain({ process = function(_, _, value) return value == REPEAT and {} or nil end })
		two_keyboards(engine, function(s)
			assert_eq({ press_and_lose(s, engine, DOWN, REPEAT), s.wire }, { 0, { "30:1", "30:0" } })
		end)
	end)

	helpers.it("leaves the engine alone when it gave the press back", function()
		local frames = {
			["a combination"] = function() return Engine.step(nil, {}, { owned = true, fresh = false, replay = true }) end,
			["a list of steps"] = function() return Engine.journal({}, { replay = true }) end,
		}
		for name, build in pairs(frames) do
			local asked = 0
			local engine = Engine.new({ process = function()
				asked = asked + 1
				if asked == 1 then return {}, nil, nil, build() end
			end })
			two_keyboards(engine, function(s)
				assert_eq({ press_and_lose(s, engine, DOWN), s.wire, asked }, { 0, { "30:1", "30:0" }, 2 }, name)
			end)
		end
	end)
end)

helpers.describe("keyboard hook: an engine replaced while it lets go for a keyboard that leaves", function()
	helpers.it("ends the capture", function()
		for _, moment in ipairs({ "release_all", "activate", "capture_input_owner" }) do
			for name, successor in pairs({ ["by itself"] = false, ["by another"] = plain({}) }) do
				local leaving = false
				local engine
				local function replace()
					if not leaving then return end
					leaving = false
					package.loaded["platform.input.keyboard_hook"].set_remapper(successor or engine)
				end
				engine = plain({
					process = function() return {} end,
					release_all = function() if moment == "release_all" then replace() end; return {} end,
					activate = function() if moment == "activate" then replace() end; return true end,
				})
				two_keyboards(engine, function(s)
					s.on.issuer[moment] = moment == "capture_input_owner" and function(issue, ...)
						replace()
						return issue(...)
					end or nil
					s.queue(SECOND, { Dispatch.EV_KEY, A, DOWN })
					s.hook.pump()
					leaving = true
					s.queue(SECOND, { fatal = "gone" })
					s.hook.pump()
					assert_eq({ s.hook.isRunning(), s.hook.last_stop().detail },
						{ false, "could not retire the failed source remapper" }, moment .. ", " .. name)
				end)
			end
		end
	end)
end)
