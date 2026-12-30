--- tests/unit/metrics/ui/apps/test_apps_purge_during_refresh.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, A Purge While It Refreshes
--- DESCRIPTION:
--- A user who deletes the history while the application dashboard is refreshing
--- must not see the deleted times appear a moment later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

helpers.describe("apps dashboard: a purge while it refreshes", function()
	helpers.it("publishes what is left, never the times read before the purge", function()
		Desk.open(function(_, desk)
			while desk.manifest_reads == 0 do desk.turn() end
			require("metrics.engine.save_admission").note_purge()
			desk.revision, desk.manifest = 2, {}
			desk.settle()
			local publications = Desk.publications(desk)
			helpers.assert_true(#publications > 0, "the refresh starts again by itself")
			for _, publication in ipairs(publications) do
				helpers.assert_eq(publication.manifest, {}, "the deleted times are shown again")
			end
		end)
	end)
end)
