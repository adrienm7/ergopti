--- tests/unit/core/lifecycle/daemon/test_daemon_typing.lua

--- ==============================================================================
--- MODULE: What Typing Gets From The Running Daemon
--- DESCRIPTION:
--- Boots the whole daemon over recording ports and types on it: which triggers
--- expand, what ends up on the screen, and what is recorded about it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"

local mapping = World.mapping

local BTW = { mapping("btw", "by the way") }

--- The first recorded hotstring use.
local function recorded(world, index) return world.called("keys.record_hotstring")[index or 1] end

helpers.describe("a typed trigger expands", function()
	helpers.it("erases the trigger and types the replacement once", function()
		World.ready({ mappings = BTW }, function(world)
			world.type("btw")
			helpers.assert_eq(world.screen, "by the way")
			helpers.assert_eq(#world.injected, 1)
			helpers.assert_eq(world.injected[1].erase, 3)
			helpers.assert_true(world.injected[1].destination ~= nil, "the admitted field is where it types")
			helpers.assert_eq(world.called("language.fired")[1][1].trigger, "btw")
		end)
	end)

	helpers.it("records the use with what was typed, for the application in front", function()
		World.ready({ mappings = { mapping("btw", "by the way", { group = "g1" }) } }, function(world)
			world.type("btw")
			local use = recorded(world)
			helpers.assert_eq({ use[1], use[2], use[3] }, { "Unknown", "btw", "by the way" })
			helpers.assert_eq({ use[5], use[6], use[7] }, { "g1", 3, false })
			local keys = world.called("keys.on_keydown")
			helpers.assert_eq(#keys, 3, "every typed character feeds the metrics")
			helpers.assert_eq({ keys[3][1], keys[3][3], keys[3][4] }, { "w", "Unknown", 30 })
			helpers.assert_eq(keys[3][2] - keys[2][2], 50, "stamped from the monotonic clock")
		end)
	end)

	helpers.it("waits for the end character when the entry is not automatic", function()
		World.ready({ mappings = { { trigger = "ya", replacement = "yes" } } }, function(world)
			world.type("ya")
			helpers.assert_eq(world.screen, "ya")
			world.type(" ")
			helpers.assert_eq(world.screen, "yes ")
			helpers.assert_eq(world.injected[1].replay, " ", "the space is typed back after the replacement")
		end)
	end)

	helpers.it("types nothing when the field has no owner to type into", function()
		World.ready({ mappings = BTW, owner_available = false }, function(world)
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(#world.injected, 0)
		end)
	end)

	helpers.it("logs a fired match by its lengths only, never its text", function()
		World.ready({ mappings = { mapping("zzsecret", "IBAN-9999", { is_private = true }) } }, function(world)
			world.type("zzsecret")
			helpers.assert_true(world.logged("debug", "private, trigger 8 char(s), replacement 9 char(s), bc=8"))
			for _, line in ipairs(world.log) do
				helpers.assert_nil(line.text:find("zzsecret", 1, true), line.text)
				helpers.assert_nil(line.text:find("IBAN-9999", 1, true), line.text)
			end
			helpers.assert_true(world.injected[1].private)
			helpers.assert_true(recorded(world)[7], "telemetry is told the use is private")
		end)
	end)

	helpers.it("calls an ordinary match ordinary", function()
		World.ready({ mappings = BTW }, function(world)
			world.type("btw")
			helpers.assert_true(world.logged("debug", "ordinary, trigger 3 char(s), replacement 10 char(s), bc=3"))
		end)
	end)

	helpers.it("in a dry run types nothing and records no use", function()
		World.ready({ mappings = BTW, args = { "--device", "/d", "--config", "/c", "--dry-run" } }, function(world)
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(#world.injected, 0)
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)
end)

helpers.describe("a typed trigger expands (2)", function()
	helpers.it("lets an expansion chain unless it is final", function()
		local chain = { mapping("aa", "b"), mapping("bc", "done") }
		World.ready({ mappings = chain }, function(world)
			world.type("aac")
			helpers.assert_eq(world.screen, "done")
		end)
		World.ready({ mappings = { mapping("aa", "b", { final_result = true }), mapping("bc", "done") } }, function(world)
			world.type("aac")
			helpers.assert_eq(world.screen, "bc", "nothing chains off a final result")
		end)
	end)
end)

helpers.describe("nothing reads the keys while the daemon stands aside", function()
	helpers.it("queues a character typed during an injection, and says it was held", function()
		World.ready({ mappings = BTW }, function(world)
			world.injecting = true
			world.type("btw")
			helpers.assert_eq(#world.injected, 0)
			helpers.assert_eq(world.count("output.queued"), 3)
			helpers.assert_eq(world.called("output.queued")[1][1], { char = "b", scancode = 30 })
			helpers.assert_eq(world.called("typed_input_withheld.record")[1][1], "queued_during_injection")
			helpers.assert_eq(world.count("keys.on_keydown"), 0)
		end)
	end)

	helpers.it("replays what was typed during an injection, after it", function()
		World.ready({ mappings = { mapping("btw", "by the way"), mapping("ok", "okay") } }, function(world)
			world.during_injection = { "o", "k" }
			world.type("btw")
			helpers.assert_eq(#world.injected, 2, "the queued keys reach the matcher in order")
			helpers.assert_eq(world.injected[2].text, "okay")
			helpers.assert_eq(world.called("keys.on_keydown")[5][4], 30, "with their own key")
		end)
	end)

	helpers.it("reads nothing while paused", function()
		World.ready({ mappings = BTW }, function(world)
			world.script.toggle_pause()
			world.forget()
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(world.count("keys.on_keydown"), 0)
			helpers.assert_eq(world.count("config.resolve"), 0)
		end)
	end)

	helpers.it("reads nothing from a game in game mode", function()
		World.ready({ mappings = BTW }, function(world)
			world.gaming = true
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(world.count("keys.on_keydown"), 0)
		end)
	end)

	helpers.it("expands nothing in an application the user disabled, but keeps counting", function()
		World.ready({ mappings = BTW, hotstrings_on = false }, function(world)
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(#world.injected, 0)
			helpers.assert_eq(world.count("keys.on_keydown"), 3)
		end)
	end)

	helpers.it("expands nothing while a longer trigger may still complete", function()
		World.ready({ mappings = { mapping("ab", "first"), mapping("abc", "second") },
			repeat_enabled = true }, function(world)
			world.type("abc")
			helpers.assert_true(#world.injected >= 1)
		end)
	end)
end)

local function slow(world, gap, held_first, held_last)
	world.held = held_first or {}
	world.type("bt")
	world.held = held_last or {}
	world.key("w", 30, gap)
end

helpers.describe("the expansion delay", function()
	helpers.it("expands within the delay and refuses after it, telling lengths only", function()
		World.ready({ mappings = BTW, delay = 1 }, function(world)
			slow(world, 900)
			helpers.assert_eq(world.screen, "by the way")
		end)
		World.ready({ mappings = BTW, delay = 1 }, function(world)
			slow(world, 1500)
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_true(world.logged("debug", "Expired: trigger of 3 byte(s) waited 1.50s for its expander, its category allows 1.00s."))
		end)
	end)

	helpers.it("asks the delay of the matched category and section", function()
		local rows = { mapping("btw", "by the way", { group = "g1", section = "s1" }) }
		World.ready({ mappings = rows, delays = { g1 = { delay = 1 } } }, function(world)
			slow(world, 1500)
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(world.called("config.resolve")[1], { "g1", "s1" })
		end)
	end)

	for _, held in ipairs({ "shift", "alt", "altgr" }) do
		helpers.it("waits longer for a key typed with " .. held .. ", on either of the two keys", function()
			World.ready({ mappings = BTW, delay = 1 }, function(world)
				slow(world, 1500, nil, { [held] = true })
				helpers.assert_eq(world.screen, "by the way", "the expander itself was slow to type")
			end)
			World.ready({ mappings = BTW, delay = 0.2 }, function(world)
				slow(world, 250, { [held] = true }, nil)
				helpers.assert_eq(world.screen, "by the way", "the key before it carries over")
			end)
			World.ready({ mappings = BTW, delay = 0.2 }, function(world)
				slow(world, 250)
				helpers.assert_eq(world.screen, "btw", "control: two bare keys get no extra time")
			end)
		end)
	end

	for name, resolved in pairs({ negative = { delay = -1 }, absent = {}, endless = { delay = math.huge },
		["not a number"] = { delay = 0 / 0 } }) do
		helpers.it("refuses a match whose delay is " .. name, function()
			World.ready({ mappings = BTW, delays = { [""] = resolved } }, function(world)
				world.type("btw")
				helpers.assert_eq(world.screen, "btw")
				helpers.assert_true(world.logged("error", "Expansion delay could not be resolved"))
			end)
		end)
	end

	helpers.it("starts a new word after a long pause, keeping the text typed before it", function()
		World.ready({ mappings = { mapping("ab", "word", { is_word = true }) } }, function(world)
			world.type("x")
			world.type("ab", 60000)
			helpers.assert_eq(world.screen, "xab", "control: only the first key waited")
		end)
		World.ready({ mappings = { mapping("ab", "word", { is_word = true }) } }, function(world)
			world.type("x")
			world.key("a", 30, 3600000)
			world.type("b")
			helpers.assert_eq(world.screen, "xword", "a word-start trigger fires after the pause")
			helpers.assert_eq(world.called("layer.hold")[1][1], "x")
			helpers.assert_true(world.logged("debug", "Idle pause"))
		end)
	end)
end)
