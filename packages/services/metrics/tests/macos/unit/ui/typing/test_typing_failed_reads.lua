--- tests/unit/metrics/ui/typing/test_typing_failed_reads.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, A Reading That Breaks
--- DESCRIPTION:
--- A reading that breaks has no figures at all, unlike one that is incomplete.
--- The page keeps what it shows, a request is answered so that its spinner
--- ends, and the log does not speak of partial counts nobody was shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

local function broken() error("the store is unreadable") end

helpers.describe("typing dashboard: a reading that breaks", function()
	helpers.it("leaves the page as it was when it was a live refresh", function()
		Page.run(function(desk)
			desk.open()
			desk.reader.read_manifest = broken
			desk.ingest()
			helpers.assert_eq(#Page.publications(desk), 1, "only the figures of the opening")
			helpers.assert_eq(desk.warn, {})
			helpers.assert_eq(#desk.errors, 1)
			helpers.assert_contains(desk.errors[1], "Typing metrics live projection failed after 1 slice(s)")
			helpers.assert_contains(desk.errors[1], "the store is unreadable")
		end)
	end)

	for _, case in ipairs({
		{ name = "a range", post = { request_id = 2 }, reader = "read_today_split",
			answer = "window.receive_range_data(null,2)" },
		{ name = "a range asked by an older page", post = {}, reader = "read_today_split",
			answer = "window.receive_range_data(null)" },
		{ name = "the hotstring usage", post = { action = "hotstring_usage", request_id = 2 },
			reader = "read_hotstring_usage", answer = "window.receive_hotstring_usage(null,2)" },
	}) do
		helpers.it("answers nothing to a request for " .. case.name, function()
			Page.run(function(desk)
				desk.reader[case.reader] = broken
				desk.post(case.post)
				desk.settle()
				helpers.assert_eq(Page.scripts(desk, "window.receive_"), { case.answer })
				helpers.assert_eq(desk.warn, {}, "nothing partial was shown")
			end)
		end)
	end
end)

helpers.describe("typing dashboard: what the log names", function()
	helpers.it("the history, when the opening reads it in part", function()
		Page.run(function(desk)
			desk.reader.read_manifest = function() return {}, false end
			desk.open()
			helpers.assert_eq(desk.warn,
				{ "Typing metrics history read incomplete; partial counts shown with a notice, not cached." })
		end)
	end)

	helpers.it("the hotstring usage, when the page fails to take it", function()
		Page.run(function(desk)
			desk.reader.read_hotstring_usage = function() return { rows = {} } end
			desk.post({ action = "hotstring_usage", request_id = 2 })
			desk.context.settle_jobs()
			desk.evaluations[#desk.evaluations].done(nil, { code = 4 })
			helpers.assert_eq(desk.errors, { "Typing metrics JavaScript delivery failed (hotstring usage; execution;"
				.. " content withheld; repeats suppressed)." })
			helpers.assert_eq(desk.warn, {})
		end)
	end)
end)
