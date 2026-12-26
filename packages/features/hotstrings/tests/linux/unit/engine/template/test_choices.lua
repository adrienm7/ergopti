--- tests/unit/hotstrings/engine/template/test_choices.lua

--- ==============================================================================
--- MODULE: Hotstring Choices And Category Draws (Linux)
--- DESCRIPTION:
--- A trigger with several results in choose mode, `{random:#category}` and
--- `{palette:#category}` through the real runner, against a fake palette and a fake
--- output: nothing is erased before the choice, the choice replaces the trigger,
--- closing the list leaves it, a category with nothing to type says so, and a draw
--- never repeats.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.support.template_fakes")
local Paths = require("core.fs.engine.paths")
local Runner = require("hotstrings.engine.template.runner")
local TemplateEntry = require("hotstrings.engine.template.entry")

local ENTRIES = {
	{ id = "h1", trigger = "bjr", output = "Bonjour", category = "personal", category_label = "Yours" },
	{ id = "h2", trigger = "sig", output = "A", category = "personal", category_label = "Yours" },
	{ id = "h3", trigger = "x", output = "y", category = "other", category_label = "Other" },
}
local RECORDS = {
	h1 = { trigger = "bjr", output = "Bonjour", kind = "text" },
	h2 = { trigger = "sig", output = "A{Enter}B", kind = "keys" },
	h3 = { trigger = "x", output = "y", kind = "text" },
}

--- Fires an entry with a palette that records what it was asked to show.
--- @param entry table { output, alternatives?, pick? }.
--- @return table run { outcome, events, notices, asked, landed, compiled, again }
local function fire(entry, opens)
	entry.template = true
	local compiled = assert(TemplateEntry.admit(TemplateEntry.shared_engine(Paths.shared, require("core.fs.engine.file_head").read), entry, { os = "linux", executor = true })).template
	local sources = Fakes.sources()
	local sink, events = Fakes.sink()
	local run = { events = events, notices = {}, asked = {}, landed = 0, compiled = compiled }
	local function ask(request) run.asked[#run.asked + 1] = request; return opens ~= false end
	function run.again()
		run.outcome = Runner.fire({ template = compiled, backspace_count = 2, replay_terminator = " " }, { tag = "destination" }, {
			sink = sink, provider_sources = sources, counters_path = os.tmpname() .. ".absent",
			random = function(low) return low end, secure_random = function(low) return low end,
			language = function() return "fr" end, deadline_ms = 1500, now_ms = function() return 0 end,
			notify = function(text) run.notices[#run.notices + 1] = text end,
			landed = function() run.landed = run.landed + 1 end,
			palette = function()
				return { choose = ask, open = ask, catalogue = function() return ENTRIES, RECORDS end }
			end,
		})
		return run
	end
	return run.again()
end

helpers.describe("hotstring choices and category draws (template-choices)", function()
	helpers.it("(template-choices) the list opens with the trigger untouched, and the choice replaces it", function()
		local run = fire({ output = "Hello", alternatives = { "Hi {clipboard|upper}", "Hey" } })
		helpers.assert_eq(run.outcome, { ok = false, refused = true, reason = "pending" })
		helpers.assert_eq(#run.events, 0, "nothing is erased before the choice")
		helpers.assert_eq(run.asked[1].lines[1], "Hello")
		helpers.assert_eq(run.asked[1].lines[2], "Hi HTTPS://DOCS.GOOGLE.COM/SPREADSHEETS/D/1ABC_DEF-9/EDIT#GID=0")
		run.asked[1].chosen(3)
		helpers.assert_eq(run.events[1][2], 2, "the trigger goes with the text")
		helpers.assert_eq(run.events[1][3], { { text = "Hey" }, { terminator = " " } })
		helpers.assert_eq(run.landed, 1, "the matcher forgets the line it no longer knows")
		helpers.assert_eq(#run.notices, 0)
	end)

	helpers.it("(template-choices) a list that cannot open types nothing", function()
		local run = fire({ output = "Hello", alternatives = { "Hey" } }, false)
		helpers.assert_eq(run.outcome.refused, true)
		helpers.assert_eq(#run.events, 0)
		helpers.assert_eq(run.landed, 0)
	end)

	helpers.it("(template-choices) a category draw types one of its hotstrings, never the last again", function()
		local run = fire({ output = "{random:#yours}" })
		helpers.assert_eq(run.outcome.ok, true)
		helpers.assert_eq(run.events[1][3][1], { text = "Bonjour" })
		run.again()
		helpers.assert_eq(run.events[2][3][1], { text = "A" }, "the next draw is another hotstring")
		helpers.assert_eq(run.events[2][3][2].chord.key, "enter", "its keys are pressed")
		run.again()
		helpers.assert_eq(run.events[3][3][1], { text = "Bonjour" })
	end)

	helpers.it("(template-choices) the palette opens on the category alone and its choice replaces the trigger", function()
		local run = fire({ output = "{palette:#personal}" })
		helpers.assert_eq(run.outcome.reason, "pending")
		helpers.assert_eq(#run.asked[1].catalogue.entries, 2)
		run.asked[1].chosen(RECORDS.h1)
		helpers.assert_eq(run.events[1][2], 2)
		helpers.assert_eq(run.events[1][3][1], { text = "Bonjour" })
		helpers.assert_eq(run.landed, 1)
	end)

	helpers.it("(template-choices) a category with nothing to type leaves the trigger and says so", function()
		for _, from in ipairs({ "random", "palette" }) do
			local run = fire({ output = "{" .. from .. ":#nowhere}" })
			helpers.assert_eq(run.outcome.reason, "empty_category")
			helpers.assert_eq(#run.events + #run.asked, 0)
			helpers.assert_eq(#run.notices, 1)
			helpers.assert_true(run.notices[1]:find("nowhere", 1, true) ~= nil, "the notice names the category")
		end
	end)
end)
