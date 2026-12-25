--- tests/unit/ai/engine/prediction/selection/test_screen_answer_dropped_stages.lua

--- ==============================================================================
--- MODULE: Dropped Screen Readings (macOS)
--- DESCRIPTION:
--- A screen reading crosses the capture, the vision model and the drafts, and
--- the user may start another one at any of these points. The older one then
--- stops there: it says which stage was dropped, and touches neither the
--- tooltip nor the user's attention any more.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_screen_fixture")
local captured, logged = Fixture.captured, Fixture.logged

local OFFER = "ai.engine.ollama.local_model_offer"

--- Runs something while the failure is told apart from a missing model.
--- @param interrupt function
local function while_classifying(interrupt)
	local classify = package.loaded[OFFER].is_missing
	package.loaded[OFFER].is_missing = function(...)
		interrupt()
		return classify(...)
	end
end

-- Each case replaces the reading at one point; closed counts the surfaces this
-- reading still had to close itself.
local STAGES = {
	{ stage = "loading surface", closed = 1, drive = function(world, replace)
		world.on_open = replace
		captured(world)
	end },
	{ stage = "vision dispatch", closed = 1, drive = function(world, replace)
		captured(world)
		replace()
		helpers.assert_eq(world.vision[1].check(), false)
	end },
	{ stage = "dispatch admission", closed = 1, drive = function(world, replace)
		world.on_admit = function(count) if count == 3 then replace() end end
		captured(world)
		helpers.assert_eq(#world.vision, 0)
	end },
	{ stage = "transcription", closed = 0, drive = function(world, replace)
		captured(world)
		replace()
		world.vision[1].on_text("SCREEN: old")
	end },
	{ stage = "transcription", closed = 0, drive = function(world, replace)
		captured(world)
		replace()
		world.vision[1].on_fail("cancelled")
	end },
	{ stage = "failure", closed = 0, drive = function(world, replace)
		captured(world)
		while_classifying(replace)
		world.vision[1].on_fail("timeout")
	end },
	{ stage = "failure notice", closed = 1, drive = function(world, replace)
		captured(world)
		world.on_close = replace
		world.vision[1].on_fail("timeout")
	end },
	{ stage = "model failure", closed = 0, drive = function(world, replace)
		captured(world)
		while_classifying(replace)
		world.vision[1].on_fail("model_missing", { model = "llava:7b" })
	end },
	{ stage = "model consent", closed = 1, offered = 1, drive = function(world, replace)
		captured(world)
		world.vision[1].on_fail("model_missing", { model = "llava:7b" })
		replace()
		helpers.assert_eq(world.offers[1].context.current(), false)
	end },
	{ stage = "answer", closed = 0, drive = function(world, replace)
		Fixture.transcribed(world)
		replace()
		world.chats[1].on_raw("ANSWER: old")
	end },
}

helpers.describe("a screen reading replaced by a newer one", function()
	for _, case in ipairs(STAGES) do
		helpers.it("stops at its " .. case.stage, function()
			Fixture.with(function(Screen, world)
				case.drive(world, function() Screen.reset() end)
				logged(world, "info", "Screen reading " .. case.stage .. " dropped")
				local dropped = 0
				for _, line in ipairs(world.logs) do
					if line.text:find(" dropped: ", 1, true) then dropped = dropped + 1 end
				end
				helpers.assert_eq(dropped, 1)
				helpers.assert_eq(#world.closed, case.closed)
				helpers.assert_eq({ #world.shows, #world.notices, #world.offers }, { 0, 0, case.offered or 0 })
			end)
		end)
	end
end)

helpers.describe("a screen reading whose tooltip another request took", function()
	helpers.it("closes nothing when its own request is cancelled or fails", function()
		for _, reason in ipairs({ "cancelled", "timeout" }) do
			Fixture.with(function(_, world)
				captured(world)
				world.revision = 99
				world.vision[1].on_fail(reason)
				helpers.assert_eq({ #world.closed, #world.notices }, { 0, 0 })
				helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
			end)
		end
	end)

	helpers.it("offers no model once the failure is told apart", function()
		Fixture.with(function(_, world)
			captured(world)
			while_classifying(function() world.revision = 99 end)
			world.vision[1].on_fail("model_missing", { model = "llava:7b" })
			helpers.assert_eq({ #world.closed, #world.offers }, { 0, 0 })
		end)
	end)

	helpers.it("transcribes nothing", function()
		Fixture.with(function(_, world)
			captured(world)
			world.revision = 99
			world.vision[1].on_text("SCREEN: old")
			helpers.assert_nil(LogFixture.find(world.logs, "info", "Screen read ("))
		end)
	end)
end)
