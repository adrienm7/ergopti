--- tests/unit/core/lifecycle/daemon/test_daemon_resets.lua

--- ==============================================================================
--- MODULE: What Each Interruption Leaves Of The Word
--- DESCRIPTION:
--- A pause, a lost field, typed text the matcher never saw and a short buffer:
--- where the running daemon then thinks the caret is, and what it tells.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"
local mapping = World.mapping
local WORD_START = mapping("ab", "word", { is_word = true })
local BTW = mapping("btw", "by the way")

--- Boots with a word-start entry and one ordinary entry, then interrupts typing.
local function interrupted(interrupt, body, names)
	World.ready({ mappings = { WORD_START, BTW }, prepare = names and Optional.with(names) or nil }, function(world)
		world.type("x")
		interrupt(world)
		body(world)
	end)
end

helpers.describe("where the caret is after an interruption", function()
	for name, interrupt in pairs({
		["a pause and a resume"] = function(world) world.script.toggle_pause(); world.script.toggle_pause() end,
		["a lost field"] = function(world) world.guard_options.reset_text() end,
		["text a tap-hold typed"] = function(world) world.tap_hold.on_text_injected() end }) do
		helpers.it("is unknown after " .. name .. ": no word starts there", function()
			interrupted(interrupt, function(world)
				helpers.assert_eq(world.engine:current_buffer(), "")
				world.type("ab")
				helpers.assert_eq(#world.injected, 0)
			end)
		end)
	end

	helpers.it("drops the undo and the last word when a tap-hold typed", function()
		World.ready({ mappings = { BTW } }, function(world)
			world.type("btw")
			local moves = {}
			world.engine:attach_typed_word({ find = function() return nil end, backspace = function() end,
				leave = function(_, text) moves[#moves + 1] = text end })
			world.tap_hold.on_text_injected()
			helpers.assert_eq(moves, { "" })
			world.backspace()
			helpers.assert_eq(#world.injected, 1)
		end)
	end)
end)

helpers.describe("an offer counted again", function()
	for name, interrupt in pairs({
		["a pause"] = function(world) world.script.toggle_pause(); world.script.toggle_pause() end,
		["a lost field"] = function(world) world.guard_options.reset_text() end }) do
		helpers.it("after " .. name, function()
			World.ready({ dynamic_rows = { { trigger = "@p" } }, prepare = Optional.with({ "preview", "dynamic" }) },
				function(world)
					local function draw()
						world.type("a")
						local calls = world.called("preview.request")
						calls[#calls][3]({ { trigger = "@p" } })
					end
					draw()
					draw()
					helpers.assert_eq(world.count("keys.record_suggestion"), 1, "control: the same offer")
					interrupt(world)
					draw()
					helpers.assert_eq(world.count("keys.record_suggestion"), 2)
				end)
		end)
	end
end)

helpers.describe("the script controller and the focus status", function()
	helpers.it("quits by the shared owner and lends itself to a timed pause", function()
		World.ready({}, function(world)
			helpers.assert_true(world.called("timed_pause_owner.install")[1][1] == world.script)
			world.script.handlers.script_quit()
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)

	helpers.it("reports a tap-hold that refused the pause", function()
		World.ready({ prepare = function()
			package.loaded["tap_hold.engine.manager"].set_paused = function() return false end
		end }, function(world)
			world.script.toggle_pause()
			helpers.assert_true(world.logged("error", "Pause change listener failed"))
		end)
	end)

	helpers.it("publishes the automation mode and redraws the tray for a lasting notice", function()
		local facts = { args = { "--device", "/d", "--config", "/c", "--tray" },
			prepare = Optional.with({ "tray_icon", "menu_builder" }) }
		World.ready(facts, function(world)
			helpers.assert_eq(world.count("status.bind"), 1)
			world.guard_options.on_state("window", "why")
			helpers.assert_eq(world.called("status.publish")[1], { "window", "why" })
			world.idle()
			local before = world.count("menu.build")
			world.notice_listener()
			world.idle()
			helpers.assert_eq(world.count("menu.build"), before + 1)
		end)
		World.ready({}, function(world)
			world.notice_listener()
			helpers.assert_eq(world.crash, nil)
		end)
	end)

	helpers.it("watches the desktop's focus script and extension each tick", function()
		World.ready({ prepare = Optional.with({ "window" }, function()
			local window = package.loaded["platform.focus.window_info"]
			window.compositor_script_state = function() return "loaded" end
			window.compositor_extension_problem = function() return "old" end
		end) }, function(world)
			world.tick()
			helpers.assert_eq(world.called("status.desktop")[1], { "loaded" })
			helpers.assert_eq(world.called("status.extension")[1],
				{ package.loaded["platform.focus.window_info"].compositor_extension_problem })
			helpers.assert_eq(world.count("status.tick"), 1)
		end)
	end)
end)

helpers.describe("a short buffer and a queued key", function()
	helpers.it("replays a programmable hotstring's queued key with its own key code", function()
		World.ready({ prepare = Optional.with({ "dynamic" }, function(world)
			package.loaded["hotstrings.engine.user_hotstring_runtime"] = { new = function(options)
				world.native_options = options
				return { observe_input = function() end }
			end }
		end) }, function(world)
			world.forget()
			world.native_options.replay_input({ { char = "a", scancode = 44 } })
			helpers.assert_eq(world.called("keys.on_keydown")[1][4], 44)
		end)
	end)

	helpers.it("defers a script chord and a tap key on the loop", function()
		World.ready({}, function(world)
			local ran = 0
			world.deferred = {}
			world.chords.defer(function() ran = ran + 1 end)
			world.tap_options.defer(function() ran = ran + 1 end)
			world.run_deferred()
			helpers.assert_eq(ran, 2)
		end)
	end)

	helpers.it("wraps only for the selection it was offered on", function()
		World.ready({ prepare = Optional.with({ "shortcuts" }) }, function(world)
			local function owner() return { current = function() return true end, cached = function() return true end } end
			local held = owner()
			world.wrap.type_text("(a)", held)
			local destination = world.injected[1].destination
			for _, case in ipairs({ { true, true, true, true }, { false, true, false, true },
				{ true, false, true, false } }) do
				world.owner_current, world.owner_cached = case[1], case[2]
				helpers.assert_eq({ destination.current() and true or false, destination.cached() and true or false },
					{ case[3], case[4] })
			end
			world.owner_current, world.owner_cached = true, true
			for _, field in ipairs({ "current", "cached" }) do
				local kept = held[field]
				held[field] = function() return true end
				helpers.assert_eq(destination[field]() and true or false, false, "a replaced " .. field .. " is not ours")
				held[field] = kept
				held[field] = function() return false end
				helpers.assert_eq(destination[field]() and true or false, false)
				held[field] = kept
			end
		end)
	end)

	helpers.it("keeps the word when a written wrap is no longer owned", function()
		World.ready({ prepare = Optional.with({ "shortcuts" }) }, function(world)
			world.type("abc")
			local live = true
			local owner = { current = function() return live end, cached = function() return live end }
			local output = package.loaded["hotstrings.engine.injector"]
			local inject = output.inject
			output.inject = function(...) local result = inject(...); live = false; return result end
			world.wrap.type_text("(abc)", owner)
			output.inject = inject
			helpers.assert_eq(world.engine:current_buffer(), "abc")
		end)
	end)
end)
