--- tests/unit/metrics/ui/apps/test_apps_saved_and_live_figures.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, The Figures It Saves And Reads
--- DESCRIPTION:
--- What is kept for the next opening, what is painted from it, and what the log
--- tells of each reading. A copy saved after a purge would bring back the
--- history the user has just deleted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")
local Json = require("core.text.engine.json")
local Probe = require("tests.support.metrics.ui.window_probe")

local count = Probe.count

local DAY = Desk.DAY
local TODAY = os.date("%Y-%m-%d")

--- Records the two levels the desk leaves silent.
local function record_reads(desk)
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "trace", "done" }) do
		desk.logs[level] = {}
		logger[level] = function(_, template, ...)
			desk.logs[level][#desk.logs[level] + 1] = string.format(template, ...)
		end
	end
end

helpers.describe("apps dashboard: the copy kept for the next opening", function()
	helpers.it("holds the times, the categories and the icons, and paints them all back", function()
		local kept
		Desk.open(function(_, desk)
			desk.settle()
			helpers.assert_eq(#desk.cache_writes, 1)
			kept = desk.cache_writes[1]
		end, { icons = { Code = "data:code" } })
		Desk.open(function(_, desk)
			desk.turn()
			desk.answer()
			local painted = Desk.publications(desk)[1]
			helpers.assert_eq(painted.manifest, { [DAY] = { Code = { app_time_ms = 1000 } } })
			helpers.assert_eq(painted.categories, { Code = { score = 1, type = "Work" } })
			helpers.assert_eq(painted.icons, { Code = "data:code" })
		end, { cache = kept })
	end)

	helpers.it("is painted without categories and icons when it holds none", function()
		Desk.open(function(_, desk)
			desk.turn()
			desk.answer()
			local painted = Desk.publications(desk)[1]
			helpers.assert_eq({ painted.manifest, painted.categories, painted.icons }, { {}, {}, {} })
		end, { cache = '{"manifest":"{}"}' })
	end)

	helpers.it("is not written when the user purges between the reading and the saving", function()
		Desk.open(function(_, desk)
			while #Desk.publications(desk) == 0 do
				desk.turn()
				desk.answer()
			end
			helpers.assert_eq(#desk.cache_writes, 0, "the copy is saved one turn later")
			require("metrics.engine.save_admission").note_purge()
			desk.settle()
			helpers.assert_eq(desk.cache_writes, {})
		end)
	end)

	helpers.it("is not written unless the reading says it is complete", function()
		for _, answer in ipairs({ false, "partly" }) do
			Desk.open(function(_, desk)
				desk.settle()
				helpers.assert_eq(desk.cache_writes, {})
				helpers.assert_contains(Desk.publications(desk)[1].code, ",manifest_incomplete:true}")
			end, { complete = answer })
		end
	end)
end)

helpers.describe("apps dashboard: what the log tells of a reading", function()
	helpers.it("names the revision read, then the one reused", function()
		Desk.load(function(dashboard, desk)
			record_reads(desk)
			desk.revision = 7
			helpers.assert_eq(dashboard.show(), true)
			desk.settle()
			dashboard.push_live_update()
			desk.settle()
			helpers.assert_eq(desk.logs.trace, { "Manifest cache miss (rev 7) — querying SQLite…" })
			helpers.assert_eq(desk.logs.done, { "Manifest cached (rev 7).", "Manifest cache hit (rev 7)." })
		end)
	end)

	helpers.it("says that the store is gone, and shows a history marked incomplete", function()
		for _, lose in ipairs({ function(desk) desk.store_missing = true end, function()
			package.loaded["metrics.engine.journal.log_manager"].get_sqlite_path = function() return nil end
		end }) do
			Desk.open(function(_, desk)
				lose(desk)
				desk.settle()
				helpers.assert_eq(desk.manifest_reads, 0)
				helpers.assert_eq(Desk.publications(desk)[1].manifest, {})
				helpers.assert_contains(Desk.publications(desk)[1].code, ",manifest_incomplete:true}")
				helpers.assert_eq(count(desk.logs.debug, "db.sqlite not available"), 1)
				helpers.assert_eq(desk.logs.warn,
					{ "Apps dashboard history read incomplete; partial counts shown with a notice, not cached." })
			end)
		end
	end)

	helpers.it("says once that the history is whole again", function()
		Desk.open(function(dashboard, desk)
			desk.settle()
			desk.complete = true
			for _ = 1, 2 do
				dashboard.push_live_update()
				desk.settle()
			end
			helpers.assert_eq(count(desk.logs.info, "Apps dashboard history read complete again; caching resumed."), 1)
		end, { complete = false })
	end)

	helpers.it("names the figures shown", function()
		Desk.open(function(_, desk)
			desk.settle()
			helpers.assert_eq(desk.logs.success, { "Apps time dashboard window opened.",
				"Apps dashboard cache injected.", "Apps dashboard manifest injected." })
		end, { cache = '{"manifest":"{}"}' })
	end)
end)

helpers.describe("apps dashboard: the time of the application in use", function()
	helpers.it("is added to an application that carries the name of a system row", function()
		Desk.open(function(_, desk)
			desk.settle()
			helpers.assert_eq(Desk.publications(desk)[1].manifest[TODAY],
				{ ["_system"] = { app_time_ms = 5 }, ["~_system"] = { app_time_ms = 40 } })
		end, { manifest = { [TODAY] = { _system = { app_time_ms = 5 } } },
			open_interval = { app = "_system", duration_ms = 40 } })
	end)

	helpers.it("leaves the other days and the other applications as they are", function()
		Desk.open(function(_, desk)
			desk.settle()
			helpers.assert_eq(Desk.publications(desk)[1].manifest, {
				[DAY] = { Code = { app_time_ms = 1000 } },
				[TODAY] = { Mail = { app_time_ms = 7 }, Code = { app_time_ms = 1 } },
			})
		end, { manifest = { [DAY] = { Code = { app_time_ms = 1000 } }, [TODAY] = { Mail = { app_time_ms = 7 } } },
			open_interval = { app = "Code", duration_ms = 1 } })
	end)

	helpers.it("shows no application that was not used for a moment", function()
		Desk.open(function(_, desk)
			desk.settle()
			helpers.assert_eq(Desk.publications(desk)[1].manifest, { [DAY] = { Code = { app_time_ms = 1000 } } })
		end, { open_interval = { app = "Mail", duration_ms = 0 } })
	end)

	helpers.it("is never added to the history kept in memory", function()
		Desk.open(function(dashboard, desk)
			for _ = 1, 3 do
				desk.settle()
				dashboard.push_live_update()
			end
			desk.settle()
			local shown = Desk.publications(desk)
			helpers.assert_eq(shown[#shown].manifest[TODAY].Code.app_time_ms, 50)
			helpers.assert_eq(Json.decode(Json.decode(desk.cache_writes[#desk.cache_writes]).manifest)[TODAY].Code.app_time_ms, 10)
		end, { manifest = { [TODAY] = { Code = { app_time_ms = 10 } } }, open_interval = { app = "Code", duration_ms = 40 } })
	end)
end)
