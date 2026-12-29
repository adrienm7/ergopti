--- tests/unit/updater/engine/test_review_auto_check_answers.lua

--- ==============================================================================
--- MODULE: Malformed Transport Answers (macOS)
--- DESCRIPTION:
--- A release list transport that answers something other than a result table is
--- named as giving no result before the Atom feed is read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.auto_check_world")

helpers.describe("automatic check: an answer that is no result", function()
	helpers.it("says there was no result and reads the Atom feed", function()
		World.with_world(function(world, lines)
			world.due()
			world.requests[1].callback("timeout")
			World.wrote(lines, "info",
				"Background check: the GitHub API gave no list (no result); reading the Atom feed.")
			helpers.assert_eq(world.requests[2].url, World.FEED_URL)
		end)
	end)
end)
