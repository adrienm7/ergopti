--- tests/unit/ai/engine/prediction/selection/test_screen_answer_drafts.lua

--- ==============================================================================
--- MODULE: Screen Answer Drafting (macOS)
--- DESCRIPTION:
--- The answers drafted from a transcribed screen: one request at a time in
--- vision.json's order, each shown as it arrives with the count still
--- expected, skipped ones, and when the drafting stops.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_screen_fixture")
local transcribed, captured, logged, text_of = Fixture.transcribed, Fixture.captured, Fixture.logged, Fixture.text_of

--- Answers the latest request.
local function answer(world, text)
	world.chats[#world.chats].on_raw("ANSWER: " .. text)
end

helpers.describe("screen answer drafting", function()
	helpers.it("asks one answer at a time and shows each with the number still to come", function()
		Fixture.with(function(Screen, world)
			transcribed(world)
			local config = Screen.config()
			helpers.assert_eq(#config.answers, 3)
			for index, spec in ipairs(config.answers) do
				helpers.assert_eq(#world.chats, index, "the next request waits for this answer")
				local chat = world.chats[index]
				helpers.assert_eq(chat.label, "Screen reading answer")
				helpers.assert_eq(chat.system, (spec.prompt:gsub("{language}", "Français")))
				helpers.assert_eq(chat.user, "SCREEN:\nprivate words")
				helpers.assert_eq(chat.max_tokens, config.answer_max_tokens)
				helpers.assert_true(chat.check())
				answer(world, "draft " .. index)
				helpers.assert_eq(#world.shows, index)
				helpers.assert_eq(world.shows[index].session, 11)
				helpers.assert_eq(#world.shows[index].answers, index)
				helpers.assert_eq(world.shows[index].answers[index], "draft " .. index)
				helpers.assert_eq(world.shows[index].expected, 3)
			end
			helpers.assert_eq(#world.chats, 3)
			helpers.assert_eq(#world.shows, 3, "the complete set is not shown twice")
			logged(world, "info", "Screen read (13 char(s)); drafting 3 answer(s).")
			logged(world, "info", "Screen reading offers 3 answer(s).")
			for _, line in ipairs(world.logs) do
				helpers.assert_nil(line.text:find("private words", 1, true))
			end
		end)
	end)

	helpers.it("drafts the error answer set for an error action", function()
		Fixture.with(function(Screen, world)
			transcribed(world, "local", Screen.ANSWERS_ERROR)
			local set = Screen.config().error_answers
			helpers.assert_eq(world.chats[1].system, (set[1].prompt:gsub("{language}", "Français")))
			logged(world, "info", "drafting " .. #set .. " answer(s)")
		end)
	end)

	helpers.it("skips an answer without its block, a failed one and an unsent one", function()
		Fixture.with(function(Screen, world)
			local set = Screen.config().answers
			transcribed(world)
			world.chats[1].on_raw("no block")
			logged(world, "warn", "Screen answer '" .. set[1].id .. "' skipped: it holds no ANSWER: block.")
			answer(world, "second")
			helpers.assert_eq(world.shows[1].expected, 2, "one shown, one still to come")
			world.chats[3].on_fail("timeout")
			logged(world, "warn", "'" .. set[3].id .. "' skipped: the model gave no answer (timeout)")
			helpers.assert_eq(#world.shows, 2)
			helpers.assert_eq(world.shows[2].expected, 1, "the set closes on what arrived")
			logged(world, "info", "offers 1 answer(s)")
		end)
	end)

	helpers.it("fails visibly when no request could be sent", function()
		Fixture.with(function(Screen, world)
			world.chat_sent = false
			transcribed(world)
			helpers.assert_eq(#world.chats, 3)
			helpers.assert_eq(#world.shows, 0)
			helpers.assert_eq(world.closed[1], 11)
			helpers.assert_eq(world.notices[1].content, text_of("llm.vision.read_failed"))
			logged(world, "warn", "'" .. Screen.config().answers[1].id .. "' skipped: the request could not be sent.")
			logged(world, "warn", "no answer could be drafted")
			helpers.assert_nil(LogFixture.find(world.logs, "info", "Screen reading offers"))
		end)
	end)
end)

helpers.describe("screen answer drafting interrupted", function()
	helpers.it("counts a repeated callback once", function()
		Fixture.with(function(_, world)
			transcribed(world)
			local first = world.chats[1]
			answer(world, "one")
			first.on_raw("ANSWER: one again")
			first.on_fail("late")
			helpers.assert_eq(#world.chats, 2)
			helpers.assert_eq(#world.shows, 1)
		end)
	end)

	helpers.it("stops asking once the user dismissed the answers", function()
		Fixture.with(function(_, world)
			world.show_result = false
			transcribed(world)
			answer(world, "one")
			helpers.assert_eq(#world.chats, 1)
			logged(world, "info", "dismissed or replaced")
			helpers.assert_nil(LogFixture.find(world.logs, "info", "Screen reading offers"))
		end)
	end)

	helpers.it("does not announce a set whose closing display was dismissed", function()
		Fixture.with(function(_, world)
			transcribed(world)
			answer(world, "one")
			answer(world, "two")
			world.show_result = false
			world.chats[3].on_fail("timeout")
			helpers.assert_eq(#world.shows, 3)
			helpers.assert_nil(LogFixture.find(world.logs, "info", "Screen reading offers"))
		end)
	end)

	helpers.it("drops late answers once the surface or the reading was replaced", function()
		for _, replace in ipairs({
			function(world) world.revision = 99 end,
			function(world) world.screen.reset() end,
		}) do
			Fixture.with(function(_, world)
				transcribed(world)
				replace(world)
				answer(world, "old")
				world.chats[1].on_fail("timeout")
				world.chats[1].on_raw("no block")
				helpers.assert_eq(world.chats[1].check(), false)
				helpers.assert_eq(#world.shows, 0)
				helpers.assert_eq(#world.chats, 1)
				helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
				helpers.assert_eq(#world.closed, 0)
			end)
		end
	end)

	helpers.it("asks nothing when replaced while the interface language was read", function()
		Fixture.with(function(_, world)
			world.on_language = function() world.revision = 99 end
			transcribed(world)
			helpers.assert_eq(#world.chats, 0)
		end)
	end)

	helpers.it("says nothing of an unsent request that was replaced while being sent", function()
		Fixture.with(function(_, world)
			captured(world)
			world.engine.request_chat_answer = function()
				world.revision = 99
				return false
			end
			world.vision[1].on_text("SCREEN: words")
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
		end)
	end)
end)
