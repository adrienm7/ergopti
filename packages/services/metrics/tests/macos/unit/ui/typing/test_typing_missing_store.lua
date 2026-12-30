--- tests/unit/metrics/ui/typing/test_typing_missing_store.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, A Store That Is Gone
--- DESCRIPTION:
--- When the figures' file disappears nothing proves that the user never typed.
--- The page must say the history is incomplete rather than show zeros as facts,
--- and what is saved for the next opening must not claim more than it holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

local function lose_store(desk)
	desk.log_manager.get_sqlite_path = function() return nil end
end

helpers.describe("typing dashboard: the store disappears", function()
	helpers.it("answers a range request with an empty history marked incomplete", function()
		Page.run(function(desk)
			lose_store(desk)
			desk.post({ request_id = 3, start_date = "2026-01-01" })
			desk.settle()
			helpers.assert_eq(Page.scripts(desk, "window.receive_range_data("),
				{ 'window.receive_range_data({"historical":[],"today":[],"incomplete":true},3)' })
			helpers.assert_eq(desk.warn, { "Typing metrics range read incomplete; partial counts shown with a notice, not cached." })
		end)
	end)

	helpers.it("answers a hotstring usage request with nothing, reads nothing and says why", function()
		Page.run(function(desk)
			local reads = 0
			desk.reader.read_hotstring_usage = function()
				reads = reads + 1
				return {}
			end
			lose_store(desk)
			desk.post({ action = "hotstring_usage", request_id = 5 })
			desk.settle()
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(Page.scripts(desk, "receive_hotstring_usage"), { "window.receive_hotstring_usage(null,5)" })
			helpers.assert_contains(table.concat(desk.errors, "\n"), "no readable metrics store")
		end)
	end)

	helpers.it("marks the next live refresh incomplete, and logs it", function()
		Page.run(function(desk)
			desk.open()
			lose_store(desk)
			desk.ingest()
			local published = Page.publications(desk)
			helpers.assert_eq(published[#published].data.manifest_incomplete, true)
			helpers.assert_eq(desk.warn,
				{ "Typing metrics live manifest read incomplete; partial counts shown with a notice, not cached." })
		end)
	end)
end)

helpers.describe("typing dashboard: what is saved for the next opening", function()
	helpers.it("names no history number, which only this run of the application knows", function()
		Page.run(function(desk)
			desk.reader.history_fingerprint_exact = true
			desk.reader.fingerprint = function() return "stored" end
			desk.reader.read_manifest = function() return { ["2026-01-01"] = { Code = {} } }, true end
			desk.open()
			local data = Page.publications(desk)[1].data.initial_data
			helpers.assert_type(data.historical, "table")
			helpers.assert_nil(data.historical_serial)
		end)
	end)
end)
