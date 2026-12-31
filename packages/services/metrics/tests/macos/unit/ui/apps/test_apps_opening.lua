--- tests/unit/metrics/ui/apps/test_apps_opening.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, What An Opening Needs
--- DESCRIPTION:
--- The page of the dashboard and its subscription to the figures. Without the
--- first the window is blank, without the second it stays on old figures, so
--- a refusal has to be named and a subscription taken once for all openings.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

helpers.describe("apps dashboard: its subscription to the figures", function()
	helpers.it("is taken once and noted once, however often the window is opened", function()
		Desk.load(function(dashboard, desk)
			for _ = 1, 3 do
				helpers.assert_eq(dashboard.show(), true)
				helpers.assert_eq(dashboard.close(), true)
			end
			helpers.assert_eq(desk.subscriptions, 1)
			local noted = 0
			for _, line in ipairs(desk.logs.debug) do
				if line == "Post-ingest live-update listener registered." then noted = noted + 1 end
			end
			helpers.assert_eq(noted, 1)
		end)
	end)

	for label, answer in pairs({ ["nil"] = {}, ["false"] = { false }, ["yes"] = { "yes" } }) do
		helpers.it("names the answer " .. label .. " of a journal that refused", function()
			Desk.load(function(dashboard, desk)
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_eq(desk.logs.error, { "Apps metrics ingest-listener acquisition failed: " .. label .. "." })
			end, { subscribe = function() return answer[1] end })
		end)
	end

	for label, journal in pairs({ ["no journal"] = true, ["a journal without it"] = {} }) do
		helpers.it("is named as missing with " .. label, function()
			Desk.load(function(dashboard, desk)
				package.loaded["metrics.engine.journal.log_manager"] = journal
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_contains(desk.logs.error[1], "LogManager.on_ingest_done is unavailable")
			end)
		end)
	end
end)

helpers.describe("apps dashboard: its page and its log", function()
	helpers.it("opens the applications page of the shared folder", function()
		Desk.open(function(_, desk)
			local folder = desk.view().options.assets_dir
			helpers.assert_eq(folder:match("([^/]+/[^/]+/)$"), "ui/metrics_apps/")
			local page = io.open(folder .. "index.html", "r")
			helpers.assert_true(page ~= nil, "no page in " .. folder)
			page:close()
			helpers.assert_true(Desk.logged(desk, "debug", "resolve_ui_assets_dir('metrics_apps'): resolved"))
		end)
	end)

	helpers.it("names the page it could not find", function()
		Desk.load(function(dashboard, desk)
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(desk.logs.error, { "resolve_ui_assets_dir('metrics_apps'): directory not found after all attempts.",
				"Cannot open dashboard — shared UI assets not found." })
		end, { assets_missing = true })
	end)

	helpers.it("logs an opening from its start to its success", function()
		Desk.load(function(dashboard, desk)
			local started = {}
			package.loaded["core.logger.engine.logger"].start = function(_, line) started[#started + 1] = line end
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(started, { "Opening apps time dashboard…" })
			helpers.assert_eq(desk.logs.success, { "Apps time dashboard window opened." })
		end)
	end)
end)
