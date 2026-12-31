--- tests/unit/metrics/ui/typing/test_typing_maintenance_outcome.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, What The Page Learns Of An Export Or A Purge
--- DESCRIPTION:
--- The page tells the user whether the file was written, whether the figures
--- are deleted, and whether a deletion still waits. A lost word here would show
--- a purge that is only recorded as one that is finished.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Posts a purge and returns how the journal finishes it.
local function purge(desk)
	local finish
	desk.log_manager.request_metrics_maintenance = function(_, done)
		finish = done
		return true
	end
	desk.post({ action = "metrics_purge", maintenance_id = 4 })
	return finish
end

local CALL = "window.complete_metrics_maintenance&&window.complete_metrics_maintenance("
local RESET = "window.request_cache_reset&&window.request_cache_reset();"

helpers.describe("typing dashboard: the outcome of a purge", function()
	for _, case in ipairs({
		{ name = "finished", args = { true }, script = CALL .. "4,true,null);" },
		{ name = "refused", args = { false }, script = CALL .. "4,false,null);" },
		{ name = "no clear answer", args = { "yes" }, script = CALL .. "4,false,null);" },
		{ name = "held for later", args = { false, nil, "held" }, script = CALL .. "4,false,null,'held');" },
		{ name = "recorded, its figures already gone", args = { false, nil, "recorded" },
			script = CALL .. "4,false,null,'recorded');" .. RESET },
		{ name = "a state the page does not know", args = { false, nil, "lost" }, script = CALL .. "4,false,null);" },
		{ name = "a path", args = { true, "journal" }, script = CALL .. '4,true,"journal");' },
		{ name = "a path that is no text", args = { true, 12 }, script = CALL .. "4,true,null);" },
	}) do
		helpers.it("tells the page: " .. case.name, function()
			Page.run(function(desk)
				purge(desk)(table.unpack(case.args, 1, 3))
				helpers.assert_eq(Page.scripts(desk, "complete_metrics_maintenance"), { case.script })
			end)
		end)
	end
end)

helpers.describe("typing dashboard: an outcome that cannot be told", function()
	local function report(site, category)
		return { "Typing metrics JavaScript delivery failed (" .. site .. "; " .. category
			.. "; content withheld; repeats suppressed)." }
	end

	helpers.it("names a path that is no readable text, and still tells the outcome", function()
		Page.run(function(desk)
			purge(desk)(true, "/out/\255.csv")
			helpers.assert_eq(Page.scripts(desk, "complete_metrics_maintenance"), { CALL .. "4,true,null);" })
			helpers.assert_eq(desk.errors, report("metrics maintenance", "encoding"))
		end)
	end)

	helpers.it("names the answer the page could not run", function()
		Page.run(function(desk)
			purge(desk)(true)
			desk.evaluations[#desk.evaluations].done(nil, { code = 4 })
			helpers.assert_eq(desk.errors, report("metrics maintenance completion", "execution"))
		end)
	end)
end)
