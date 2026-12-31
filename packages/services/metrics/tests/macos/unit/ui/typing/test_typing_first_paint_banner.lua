--- tests/unit/metrics/ui/typing/test_typing_first_paint_banner.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, The Age Of What Is Shown
--- DESCRIPTION:
--- The page opens on the figures saved last time and says how old they are. When
--- the fresh reading fails, the banner must keep that date: old figures without
--- a date would pass for today's.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Opens over figures saved 100 seconds after the epoch.
local function saved(desk)
	package.loaded["metrics.ui.metrics_typing.snapshot"].load = function()
		return { payload = '{"manifest":{"2026-09-01":{"Code":{"chars":8}}}}', generated_at = 100 }
	end
end

local function banner(desk)
	return Page.scripts(desk, "window.setTypingMetricsFreshness(")
end

helpers.describe("typing dashboard: figures saved last time", function()
	helpers.it("are painted first, with their icons and their date", function()
		Page.run(function(desk)
			saved(desk)
			desk.open()
			local first = Page.publications(desk)[1]
			helpers.assert_eq(first.data.manifest["2026-09-01"].Code.chars, 8)
			helpers.assert_eq(first.meta, { manifest_revision = 0, assets_revision = 0,
				freshness = { state = "stale", generated_at = 100000 } })
		end)
	end)

	helpers.it("keep their date when the fresh reading fails", function()
		Page.run(function(desk)
			saved(desk)
			desk.reader.read_manifest = function() error("the store is unreadable") end
			desk.open()
			helpers.assert_eq(banner(desk), { 'window.setTypingMetricsFreshness({"state":"failed","generated_at":100000},1);' })
		end)
	end)
end)

helpers.describe("typing dashboard: a banner the page cannot show", function()
	for label, case in pairs({
		["asked whether it can"] = { ready = false, site = "freshness readiness" },
		["given the banner"] = { ready = true, site = "freshness" },
	}) do
		helpers.it("is named in the log when the page fails once " .. label, function()
			Page.run(function(desk)
				desk.timers[1]()
				if case.ready then desk.evaluations[1].done("function") end
				desk.evaluations[#desk.evaluations].done(nil, { code = 4 })
				helpers.assert_eq(desk.errors, { "Typing metrics JavaScript delivery failed (" .. case.site
					.. "; execution; content withheld; repeats suppressed)." })
			end)
		end)
	end
end)
