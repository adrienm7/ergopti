--- tests/unit/ai/engine/prediction/selection/test_selection_translation_refusals.lua

--- ==============================================================================
--- MODULE: Selection Translation Refusals (macOS)
--- DESCRIPTION:
--- Every reason a translation does not start or produces nothing, over faked
--- ports: what is called, what notice the user sees, whether the tooltip
--- surface is closed, and that a refused trigger leaves the one in flight
--- current.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_translation_fixture")
local selected, logged, text_of = Fixture.selected, Fixture.logged, Fixture.text_of

--- Offers a translation of "bonjour" and returns its accept callback.
local function offered(world)
	selected(world, "bonjour")
	world.requests[1].on_raw("TRANSLATION: hello")
	return world.shown[1].accept
end

helpers.describe("selection translation admission", function()
	helpers.it("copies nothing when the engine refuses or the application is excluded", function()
		Fixture.with(function(Translation, world)
			world.admitted = false
			helpers.assert_eq(Translation.run("en"), false)
			helpers.assert_eq(world.labels[1], "Selection translation")
			world.admitted, world.excluded = true, true
			helpers.assert_eq(Translation.run("en"), false)
			helpers.assert_eq(#world.reads, 0)
			logged(world, "info", "excluded from the AI")
		end)
	end)

	helpers.it("refuses a window it cannot identify, then a parameter that names no language", function()
		Fixture.with(function(Translation, world)
			world.focus = nil
			helpers.assert_eq(Translation.run("en"), false)
			logged(world, "warn", "focused window cannot be identified")
			world.focus = "7:101"
			helpers.assert_eq(Translation.run("a|b"), false)
			logged(world, "warn", "invalid language parameter 'a|b'")
			helpers.assert_eq(#world.reads, 0)
		end)
	end)

	helpers.it("reports an interface locale without a native name", function()
		Fixture.with(function(Translation, world)
			world.ui = "xx"
			helpers.assert_eq(Translation.run("ui"), false)
			logged(world, "error", "locale 'xx' has no native name")
			helpers.assert_eq(#world.reads, 0)
		end)
	end)

	helpers.it("names a text action that is not there", function()
		Fixture.with(function(Translation, world)
			world.text.read_copied_selection = nil
			helpers.assert_eq(Translation.run("en"), false)
			logged(world, "error", "'shortcuts.engine.actions.text.read_copied_selection' is unavailable")
			world.engine.admit_answer_request = nil
			helpers.assert_eq(Translation.run("en"), false)
			logged(world, "error", "'ai.engine.prediction.engine.admit_answer_request' is unavailable")
		end)
	end)
end)

helpers.describe("selection translation left in flight and its receipt", function()
	helpers.it("refuses an unclassified destination and keeps the translation in flight", function()
		Fixture.with(function(Translation, world)
			selected(world)
			world.destination = false
			helpers.assert_eq(Translation.run("en"), false)
			logged(world, "info", "destination is not classified")
			world.destination = true
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_true(world.requests[1].check(), "the earlier translation is still current")
		end)
	end)

	helpers.it("keeps the translation in flight when the selection cannot be read", function()
		Fixture.with(function(Translation, world)
			selected(world)
			world.read_started = false
			helpers.assert_eq(Translation.run("en"), false)
			logged(world, "info", "selection cannot be read now")
			helpers.assert_true(world.requests[1].check())
		end)
	end)

	helpers.it("starts under its parent with the resolved language, revoked by a later request", function()
		Fixture.with(function(Translation, world)
			helpers.assert_eq(Translation.run("ui", "tap_4"), true)
			helpers.assert_eq(world.reads[1].parent, "tap_4")
			logged(world, "info", "Translation 1 started (target 'fr').")
			local receipt = world.reads[1].check
			helpers.assert_true(receipt.current())
			world.revision = 5
			helpers.assert_eq(receipt.current(), false, "another request took over while copying")
			world.revision = 4
			world.enabled = false
			helpers.assert_eq(receipt.current(), false, "the AI was switched off")
		end)
	end)
end)

helpers.describe("selection translation of the copied text", function()
	helpers.it("says nothing is selected for an empty or blank copy", function()
		for _, deliver in ipairs({
			function(read) read.on_empty() end,
			function(read) read.on_selection(" \n ") end,
			function(read) read.on_selection(nil) end,
		}) do
			Fixture.with(function(Translation, world)
				Translation.run("en")
				deliver(world.reads[1])
				helpers.assert_eq(#world.requests, 0)
				helpers.assert_eq(#world.notices, 1)
				helpers.assert_eq(world.notices[1].content, text_of("llm.translate.no_selection"))
				helpers.assert_eq(world.notices[1].flags[1], true)
				helpers.assert_eq(world.notices[1].flags[2], true)
				helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
			end)
		end
	end)

	helpers.it("stays silent about a copy that a newer translation superseded", function()
		for _, deliver in ipairs({
			function(read) read.on_empty() end,
			function(read) read.on_selection("") end,
			function(read) read.on_selection("bonjour") end,
		}) do
			Fixture.with(function(Translation, world)
				Translation.run("en")
				Translation.run("en")
				deliver(world.reads[1])
				helpers.assert_eq(#world.notices, 0)
				helpers.assert_eq(#world.requests, 0)
				logged(world, "info", "Translation selection dropped")
			end)
		end
	end)

	helpers.it("warns when a notice cannot be shown", function()
		for _, breakage in ipairs({
			function(world) world.tooltip_result = false end,
			function(world) world.tooltip.show = function() error("no canvas") end end,
			function(world) world.tooltip.show = nil end,
		}) do
			Fixture.with(function(Translation, world)
				breakage(world)
				Translation.run("en")
				world.reads[1].on_empty()
				logged(world, "warn", "Translation notice 'llm.translate.no_selection' was not shown")
			end)
		end
	end)
end)

helpers.describe("selection translation request of the copied text", function()
	helpers.it("stops when the tooltip cannot be opened", function()
		Fixture.with(function(_, world)
			world.session = nil
			selected(world)
			helpers.assert_eq(#world.requests, 0)
			logged(world, "warn", "tooltip could not be opened")
		end)
	end)

	helpers.it("closes the tooltip it opened when the translation was revoked meanwhile", function()
		Fixture.with(function(_, world)
			world.on_open = function() world.enabled = false end
			selected(world)
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_true(world.closed[1] == world.session)
		end)
	end)

	helpers.it("requests the configured prompt and budget, free of the request revision", function()
		Fixture.with(function(Translation, world)
			-- Opening the answer surface itself advances the engine's revision
			world.on_open = function() world.revision = 9 end
			selected(world, "bonjour secret", "en")
			local request, config = world.requests[1], Translation.config()
			local names = require("core.text.engine.json").decode(Fixture.real(Fixture.FILES.names))
			helpers.assert_eq(request.label, "Selection translation")
			helpers.assert_eq(request.system, (config.prompt:gsub("{language}", names.locales.en.name)))
			helpers.assert_eq(request.user, config.user_prefix .. "bonjour secret")
			helpers.assert_eq(request.max_tokens, config.max_tokens)
			helpers.assert_true(request.check())
			logged(world, "info", "Translation 1 requested into " .. names.locales.en.name .. " (14 byte(s)).")
		end)
	end)

	helpers.it("closes the tooltip and says so when the request cannot be sent", function()
		Fixture.with(function(_, world)
			world.sent = false
			selected(world)
			helpers.assert_true(world.closed[1] == world.session)
			helpers.assert_eq(world.notices[1].content, text_of("llm.translate.failed"))
			logged(world, "warn", "Translation failed: the request could not be sent.")
			helpers.assert_nil(LogFixture.find(world.logs, "info", "requested into"))
		end)
	end)
end)

helpers.describe("selection translation answers", function()
	helpers.it("offers one candidate and never logs the text", function()
		Fixture.with(function(_, world)
			selected(world)
			world.requests[1].on_raw("TRANSLATION: hello hidden")
			helpers.assert_true(world.shown[1].session == world.session)
			helpers.assert_eq(world.shown[1].answers[1], "hello hidden")
			helpers.assert_eq(#world.shown[1].answers, 1)
			helpers.assert_eq(world.shown[1].expected, 1)
			logged(world, "info", "Translation offered (12 byte(s)).")
			for _, line in ipairs(world.logs) do
				helpers.assert_nil(line.text:find("secret", 1, true), line.text)
				helpers.assert_nil(line.text:find("hidden", 1, true), line.text)
			end
		end)
	end)

	helpers.it("does not count a candidate the tooltip no longer takes", function()
		Fixture.with(function(_, world)
			world.answers_shown = false
			selected(world)
			world.requests[1].on_raw("TRANSLATION: hello")
			logged(world, "info", "tooltip was dismissed or replaced")
			helpers.assert_nil(LogFixture.find(world.logs, "info", "Translation offered"))
		end)
	end)

	helpers.it("fails an answer without the tag, giving its length only", function()
		Fixture.with(function(Translation, world)
			selected(world)
			world.requests[1].on_raw("no block")
			helpers.assert_eq(#world.shown, 0)
			helpers.assert_true(world.closed[1] == world.session)
			helpers.assert_eq(world.notices[1].content, text_of("llm.translate.failed"))
			logged(world, "warn", "the answer holds no " .. Translation.config().tag .. " block (8 char(s))")
		end)
	end)

	helpers.it("closes quietly on a cancelled request and reports any other failure", function()
		Fixture.with(function(_, world)
			selected(world)
			world.requests[1].on_fail("cancelled")
			helpers.assert_true(world.closed[1] == world.session)
			helpers.assert_eq(#world.notices, 0)
			world.requests[1].on_fail("timeout")
			helpers.assert_eq(#world.closed, 2)
			helpers.assert_eq(world.notices[1].content, text_of("llm.translate.failed"))
			logged(world, "warn", "the model gave no answer (timeout)")
		end)
	end)

	helpers.it("drops the answer and the failure of a superseded translation", function()
		Fixture.with(function(Translation, world)
			selected(world)
			Translation.run("en")
			world.requests[1].on_raw("TRANSLATION: hello")
			world.requests[1].on_fail("timeout")
			helpers.assert_eq(#world.shown, 0)
			helpers.assert_eq(#world.closed, 0)
			helpers.assert_eq(#world.notices, 0)
			logged(world, "info", "Translation answer dropped")
		end)
	end)
end)

helpers.describe("selection translation acceptance", function()
	helpers.it("replaces the translated selection under the same receipt", function()
		Fixture.with(function(_, world)
			local accept = offered(world)
			helpers.assert_eq(accept("hello"), true)
			local replace = world.replaces[1]
			helpers.assert_eq(replace.expected, "bonjour")
			helpers.assert_eq(replace.text, "hello")
			helpers.assert_eq(replace.parent, "tap_4")
			helpers.assert_true(replace.check == world.reads[1].check)
			replace.on_checked(true)
			logged(world, "info", "Translation replacement admitted (5 byte(s)).")
			replace.on_checked(false)
			logged(world, "info", "selection changed since it was read")
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
		end)
	end)

	helpers.it("types nothing once the focus left the window", function()
		for _, other in ipairs({ "8:202", false }) do
			Fixture.with(function(_, world)
				local accept = offered(world)
				world.focus = other or nil
				helpers.assert_eq(accept("hello"), false)
				helpers.assert_eq(#world.replaces, 0)
				logged(world, "info", "focus moved to another window (7:101 → " .. tostring(other or nil) .. ")")
			end)
		end
	end)

	helpers.it("reports a replacement that could not start", function()
		Fixture.with(function(_, world)
			local accept = offered(world)
			world.replace_started = false
			helpers.assert_eq(accept("hello"), false)
			logged(world, "warn", "another text action still owns the clipboard")
			world.text.replace_copied_selection = nil
			helpers.assert_eq(accept("hello"), false)
			logged(world, "error", "replace_copied_selection' is unavailable")
		end)
	end)

	helpers.it("retires an accepted translation when the AI is switched off, not on any other switch", function()
		Fixture.with(function(_, world)
			offered(world)
			world.listeners.selection_translation()
			helpers.assert_true(world.reads[1].check.current(), "an AI that stays on changes nothing")
			world.off = true
			world.listeners.selection_translation()
			helpers.assert_eq(world.reads[1].check.current(), false)
		end)
	end)

	helpers.it("retires everything in flight on reset", function()
		Fixture.with(function(Translation, world)
			offered(world)
			Translation.reset()
			helpers.assert_eq(world.reads[1].check.current(), false)
			logged(world, "debug", "generation advanced to 2.")
		end)
	end)
end)
