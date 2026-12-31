--- tests/unit/metrics/ui/apps/test_apps_unusable_snapshot.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, Saved Figures That Cannot Be Shown
--- DESCRIPTION:
--- The fresh figures wait 0.40 s when the saved ones are on screen, so that the
--- opening stays fluid. When the saved ones could not be shown the page is
--- empty, and the fresh ones must come at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local SOON, LATER = 0.05, 0.40
local SAVED = '{"manifest":"{}"}'

helpers.describe("apps dashboard: how soon the fresh figures come", function()
	for _, case in ipairs({
		{ name = "later, when the page took the saved ones", delay = LATER,
			evaluate = function(view, _, done) done("function"); return view end },
		{ name = "at once, when the page failed on the saved ones", delay = SOON,
			evaluate = function(view, _, done) done(nil, { code = 4 }); return view end },
		{ name = "at once, when macOS refused the script", delay = SOON, evaluate = function() return nil end },
		{ name = "at once, when what was saved is damaged", delay = SOON,
			cache = '{"manifest":"{}","user_cats":{"Code":1}}',
			evaluate = function(view, _, done) done("function"); return view end },
	}) do
		helpers.it(case.name, function()
			Desk.open(function(_, desk)
				desk.evaluate = case.evaluate
				desk.turn()
				helpers.assert_eq(desk.timers[#desk.timers].delay, case.delay)
			end, { cache = case.cache or SAVED })
		end)
	end
end)
