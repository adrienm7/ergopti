--- tests/unit/metrics/ui/test_export_purge_requests.lua

--- ==============================================================================
--- MODULE: Dashboard Export And Purge Requests (Linux)
--- DESCRIPTION:
--- The typing dashboard's Export and Purge buttons: which request reaches the
--- statistics, and what the page is told of the outcome.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Dashboard = require("tests.support.metrics.dashboard_world")

--- Statistics that keep the maintenance requests they are handed.
local function recording(asked, accept)
	return { request_metrics_maintenance = function(kind, done)
		asked[#asked + 1] = { kind = kind, done = done }
		return accept ~= false
	end }
end

local function typing(keystats, body)
	Dashboard.with({ app = "metrics_typing", keystats = keystats }, body)
end

H.describe("dashboard export and purge", function()
	H.it("Export asks for an export and Purge for a purge, and nothing else (maintenance-kind)", function()
		local asked = {}
		typing(recording(asked), function(W)
			H.assert_nil(W.ask({ action = "metrics_export", maintenance_id = 3 }))
			H.assert_nil(W.ask({ action = "metrics_purge", maintenance_id = 4 }))
			H.assert_eq({ asked[1].kind, asked[2].kind }, { "export", "purge" })
			H.assert_eq(#W.scripts, 0, "the page is answered once the work is done")
		end)
	end)

	H.it("a request without a whole positive id is ignored (maintenance-id)", function()
		local asked = {}
		typing(recording(asked), function(W, _, lines)
			for _, id in ipairs({ 0, -1, 1.5, "7", false }) do
				W.ask({ action = "metrics_purge", maintenance_id = id or nil })
			end
			H.assert_eq(#asked, 0, "nothing is deleted")
			H.assert_eq(#W.scripts, 0)
			H.assert_contains(World.said(lines, "error"), "without a valid owner id")
			W.ask({ action = "metrics_purge", maintenance_id = 1 })
			H.assert_eq(#asked, 1, "the smallest id is a request")
		end)
	end)

	H.it("the page learns the outcome and the file of its own request (maintenance-outcome)", function()
		local asked = {}
		typing(recording(asked), function(W)
			W.ask({ action = "metrics_export", maintenance_id = 9 })
			asked[1].done(true, "/home/u/export.json")
			local page = W.page()
			H.assert_eq(#page, 1)
			H.assert_eq(page[1].call, "complete_metrics_maintenance")
			H.assert_eq(page[1].args, { 9, true, "/home/u/export.json" })
		end)
	end)

	H.it("only a true outcome is a success (maintenance-truth)", function()
		local asked = {}
		typing(recording(asked), function(W)
			W.ask({ action = "metrics_export", maintenance_id = 2 })
			asked[1].done("yes")
			H.assert_eq(W.page()[1].args, { 2, false })
		end)
	end)

	H.it("the page rebuilds only after a recorded purge that failed (maintenance-reset)", function()
		for _, case in ipairs({
			{ false, true, true }, { true, true, false }, { false, false, false }, { false, "yes", false },
		}) do
			local asked = {}
			typing(recording(asked), function(W)
				W.ask({ action = "metrics_purge", maintenance_id = 5 })
				asked[1].done(case[1], nil, case[2])
				local page = W.page()
				H.assert_eq(#page, case[3] and 2 or 1)
				if case[3] then H.assert_eq(page[2].call, "request_cache_reset") end
			end)
		end
	end)

	H.it("statistics that cannot do it answer a failure at once (maintenance-missing)", function()
		for _, keystats in ipairs({ false, { request_metrics_maintenance = false } }) do
			Dashboard.with({ app = "metrics_typing", keystats = keystats }, function(W, _, lines)
				W.ask({ action = "metrics_purge", maintenance_id = 6 })
				H.assert_eq(W.page()[1].args, { 6, false })
				H.assert_contains(World.said(lines, "error"), "no request_metrics_maintenance")
			end)
		end
	end)
end)

H.describe("dashboard export and purge, continued", function()
	H.it("a refused request answers a failure once (maintenance-refused)", function()
		local asked = {}
		typing(recording(asked, false), function(W)
			W.ask({ action = "metrics_export", maintenance_id = 8 })
			H.assert_eq(#W.scripts, 1)
			H.assert_eq(W.page()[1].args, { 8, false })
		end)
	end)

	H.it("a page that was closed is not answered (maintenance-closed)", function()
		local asked = {}
		typing(recording(asked), function(W)
			W.ask({ action = "metrics_export", maintenance_id = 8 })
			W.epoch = 2
			asked[1].done(true, "/x")
			H.assert_eq(#W.scripts, 0)
		end)
	end)
end)
