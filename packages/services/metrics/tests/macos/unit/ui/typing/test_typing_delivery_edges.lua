--- tests/unit/metrics/ui/typing/test_typing_delivery_edges.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Delivery Edges
--- DESCRIPTION:
--- What the typing page receives, and what the log says, on the less common
--- paths: an icon-less application, an empty history, a held history, an
--- incomplete usage read, a page that is never ready and a refused job.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

local function contains(lines, text)
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

--- Runs `during` with snapshot unlinks held off the disk.
local function without_unlinks(during)
	local original = os.remove
	os.remove = function() return true end
	local ok, err = xpcall(during, debug.traceback)
	os.remove = original
	if not ok then error(err, 0) end
end

--- The file content the dashboard itself writes for a snapshot.
local function saved_snapshot(payload, generated_at)
	local parts, original = {}, io.open
	io.open = function()
		local file = {}
		function file:write(...) parts[#parts + 1] = table.concat({ ... }); return self end
		function file:close() return true end
		return file
	end
	local ok, saved = pcall(require("metrics.ui.metrics_typing.snapshot").save, payload, generated_at)
	io.open = original
	helpers.assert_true(ok and saved, tostring(saved))
	return table.concat(parts)
end

helpers.describe("typing dashboard publication contents", function()
	helpers.it("sends no icon entry for an application without one, even once remembered", function()
		Page.run(function(desk)
			desk.reader.read_manifest = function() return { ["2026-01-01"] = { Code = {} } }, true end
			desk.open()
			without_unlinks(function()
				desk.post({ action = "clear_cache", reset_id = 1 })
				desk.settle()
			end)
			local publications = Page.publications(desk)
			helpers.assert_eq(#publications, 2)
			for _, publication in ipairs(publications) do
				helpers.assert_nil(publication.data.app_icons.Code)
			end
		end)
	end)

	helpers.it("sends no initial range for an empty history", function()
		Page.run(function(desk)
			desk.open()
			local data = Page.publications(desk)[1].data
			helpers.assert_true(type(data.initial_data) ~= "table", "nothing to prefetch")
		end)
	end)

	helpers.it("omits the history the page already holds under its first serial", function()
		Page.run(function(desk)
			desk.reader.history_fingerprint_exact = true
			desk.reader.fingerprint = function() return "stored" end
			desk.post({ request_id = 1, start_date = "2026-01-01" })
			desk.settle()
			local first = Page.scripts(desk, "window.receive_range_data(")[1]
			helpers.assert_true(first:find('"historical_serial":1,', 1, true) ~= nil, first)
			desk.post({ request_id = 2, start_date = "2026-01-01", historical_serial = 1 })
			desk.settle()
			local again = Page.scripts(desk, "window.receive_range_data(")[2]
			helpers.assert_true(again:find('"historical_reused":true', 1, true) ~= nil, again)
		end)
	end)
end)

helpers.describe("typing dashboard publication failures", function()
	helpers.it("warns when a hotstring usage read was incomplete", function()
		Page.run(function(desk)
			desk.reader.read_hotstring_usage = function() return { incomplete = true } end
			desk.post({ action = "hotstring_usage", request_id = 1 })
			desk.settle()
			helpers.assert_true(contains(desk.warn, "hotstring usage read incomplete"),
				table.concat(desk.warn, " | "))
		end)
	end)

	helpers.it("names the range answer whose script failed", function()
		Page.run(function(desk)
			desk.post({ request_id = 4 })
			desk.context.settle_jobs()
			local answer = desk.evaluations[#desk.evaluations]
			helpers.assert_true(answer.code:find("window.receive_range_data(", 1, true) == 1, answer.code)
			answer.done(nil, { code = 1 })
			helpers.assert_true(contains(desk.errors, "(range; execution;"), table.concat(desk.errors, " | "))
		end)
	end)

	helpers.it("retries the cached paint briefly, then gives up naming it", function()
		Page.run(function(desk)
			local payload = '{"manifest":{}}'
			local stored = saved_snapshot(payload, 100)
			desk.filesystem.read_with_status = function() return stored, "ok" end
			desk.reply = function(code, result)
				if code == "typeof window.publishTypingMetricsData" then return "undefined" end
				return result
			end
			local pending = {}
			local after = desk.scheduler.after
			desk.scheduler.after = function(delay, run)
				if delay == 0.10 then pending[#pending + 1] = run end
				return after(delay, run)
			end
			desk.timers[1]()
			desk.answer()
			local retries = 0
			while pending[retries + 1] do
				retries = retries + 1
				pending[retries]()
				desk.answer()
				helpers.assert_true(retries < 70, "the retries stop")
			end
			helpers.assert_eq(retries, 50)
			helpers.assert_true(contains(desk.errors, "(cache; publication capability unavailable;"),
				table.concat(desk.errors, " | "))
		end)
	end)
end)

helpers.describe("typing dashboard projection jobs", function()
	helpers.it("serves a request after a job that was canceled while its timer was held", function()
		Page.run(function(desk)
			local cancel = desk.scheduler.cancel
			desk.post({ request_id = 1 })
			desk.scheduler.cancel = function() return false end
			desk.post({ action = "clear_cache", reset_id = 1 })
			desk.scheduler.cancel = cancel
			desk.post({ request_id = 2 })
			desk.settle()
			local answers = Page.scripts(desk, "window.receive_range_data(")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1]:match(",(%d+)%)$"), "2")
		end)
	end)

	helpers.it("tells the page the refresh failed when no job can start", function()
		Page.run(function(desk)
			local gap = require("core.timing.engine.paced_job").DEFAULT_GAP_SEC
			local after = desk.scheduler.after
			desk.scheduler.after = function(delay, run)
				if delay == gap then return nil, false end
				return after(delay, run)
			end
			desk.timers[1]()
			desk.answer()
			local states = Page.scripts(desk, "window.setTypingMetricsFreshness(")
			helpers.assert_true(contains(states, '"state":"failed"'), table.concat(states, " | "))
			helpers.assert_true(contains(desk.errors, "fresh-data load could not be scheduled"),
				table.concat(desk.errors, " | "))
		end)
	end)
end)
