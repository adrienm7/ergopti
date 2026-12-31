--- tests/unit/metrics/ui/apps/test_apps_waits_for_page.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, How Long It Waits
--- DESCRIPTION:
--- The window is asked to come forward four times in its first second, and the
--- page is asked whether it can take figures until it can. A longer wait shows
--- an empty dashboard, or a dashboard hidden behind the window of the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- Runs the desk with a page that never becomes ready, and returns every delay asked.
local function delays_until_given_up(spec)
	local delays, lines = {}, nil
	Desk.open(function(_, desk)
		desk.page = function() return "undefined" end
		desk.on_after = function(entry) delays[#delays + 1] = entry.delay end
		desk.settle()
		lines = desk.logs.error
	end, spec)
	return delays, lines
end

local function occurrences(delays, wanted)
	local found = 0
	for _, delay in ipairs(delays) do if delay == wanted then found = found + 1 end end
	return found
end

helpers.describe("apps dashboard: its first second", function()
	helpers.it("comes forward four times and reads its figures early", function()
		Desk.open(function(_, desk)
			local delays = {}
			for index, entry in ipairs(desk.timers) do delays[index] = entry.delay end
			helpers.assert_eq(delays, { 0.05, 0.15, 0.35, 0.70, 0.05 })
		end)
	end)
end)

helpers.describe("apps dashboard: a page that is not ready", function()
	helpers.it("is asked again every 0.15 s for the fresh figures", function()
		local delays, lines = delays_until_given_up()
		helpers.assert_eq(occurrences(delays, 0.15), 60)
		helpers.assert_eq(lines, { "Apps dashboard JavaScript readiness exhausted (manifest)." })
	end)

	helpers.it("is asked again every 0.10 s for the saved figures", function()
		local delays, lines = delays_until_given_up({ cache = '{"manifest":"{}"}' })
		helpers.assert_eq(occurrences(delays, 0.10), 50)
		helpers.assert_eq(lines, { "Apps dashboard JavaScript readiness exhausted (cache).",
			"Apps dashboard JavaScript readiness exhausted (manifest)." })
	end)
end)

helpers.describe("apps dashboard: its log lines", function()
	helpers.it("carry the name of the dashboard, so they can be told from the others", function()
		Desk.open(function(_, desk)
			local logger, tags = package.loaded["core.logger.engine.logger"], {}
			logger.success = function(tag) tags[tag] = true end
			desk.settle()
			helpers.assert_eq(tags, { metrics_apps = true })
		end)
	end)
end)
