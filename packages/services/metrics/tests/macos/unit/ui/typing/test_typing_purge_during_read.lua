--- tests/unit/metrics/ui/typing/test_typing_purge_during_read.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, A Purge While It Reads
--- DESCRIPTION:
--- A user who deletes the history while the dashboard is reading it must not see
--- the deleted figures appear a moment later. The reading starts again, and
--- the page receives only what is left after the deletion.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Figures which the user deletes during the first reading made from now on.
local function purge_during_next_read(desk, during)
	local reads = 0
	desk.reader.read_manifest = function()
		reads = reads + 1
		if reads == 1 then
			require("metrics.engine.save_admission").note_purge()
			if during then during() end
			return { ["2026-09-01"] = { Deleted = { chars = 1 } } }, true
		end
		return { ["2026-09-02"] = { Kept = { chars = 1 } } }, true
	end
	return function() return reads end
end

--- The days each publication shows, after the first `skipped` ones.
local function days(desk, skipped)
	local out = {}
	for index, publication in ipairs(Page.publications(desk)) do
		if index > (skipped or 0) then out[#out + 1] = (next(publication.data.manifest)) end
	end
	return out
end

helpers.describe("typing dashboard: a purge while it reads", function()
	helpers.it("shows only what is left when it was opening", function()
		Page.run(function(desk)
			local reads = purge_during_next_read(desk)
			desk.open()
			helpers.assert_eq(days(desk), { "2026-09-02" })
			helpers.assert_eq(reads(), 2)
		end)
	end)

	helpers.it("shows only what is left when it was refreshing", function()
		Page.run(function(desk)
			desk.open()
			purge_during_next_read(desk)
			desk.ingest()
			helpers.assert_eq(days(desk, 1), { "2026-09-02" })
		end)
	end)

	helpers.it("answers the newest request when the user changed the range meanwhile", function()
		Page.run(function(desk)
			local reads = 0
			desk.reader.read_today_split = function(_, start_date)
				reads = reads + 1
				if reads == 1 then
					require("metrics.engine.save_admission").note_purge()
					desk.post({ request_id = 2, start_date = "2026-02-01" })
				end
				return { from = start_date }, true
			end
			desk.post({ request_id = 1, start_date = "2026-01-01" })
			desk.settle()
			local answers = Page.scripts(desk, "window.receive_range_data(")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1]:match(",(%d+)%)$"), "2")
			helpers.assert_contains(answers[1], "2026-02-01")
		end)
	end)

	helpers.it("reads the history again for the next request, instead of the one it had kept", function()
		Page.run(function(desk)
			desk.reader.history_fingerprint_exact = true
			desk.reader.fingerprint = function() return "stored" end
			local reads = 0
			desk.reader.read_ngrams = function()
				reads = reads + 1
				return {}, true
			end
			local function ask(id)
				desk.post({ request_id = id, start_date = "2026-01-01" })
				desk.settle()
				return reads
			end
			helpers.assert_eq({ ask(1), ask(2) }, { 1, 1 }, "an unchanged history is read once")
			require("metrics.engine.save_admission").note_purge()
			helpers.assert_eq({ ask(3), ask(4) }, { 2, 2 }, "a purge drops the history kept in memory")
		end)
	end)
end)
