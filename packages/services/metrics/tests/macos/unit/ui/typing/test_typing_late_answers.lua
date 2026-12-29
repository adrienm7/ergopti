--- tests/unit/metrics/ui/typing/test_typing_late_answers.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Answers That Come Late
--- DESCRIPTION:
--- A slow page, or a window closed as its reading ends, must neither show old
--- figures nor leave a copy of the history on the disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")
local Probe = require("tests.support.metrics.ui.window_probe")

local has = Probe.has

local SNAPSHOT = 'ERGOPTI_TYPING_METRICS_SNAPSHOT 3 1000 15\n{"manifest":{}}'

--- Runs an order once, from inside the first line of a level that holds this text.
local function on_line(level, text, order)
	local logger = package.loaded["core.logger.engine.logger"]
	local real, done = logger[level], false
	logger[level] = function(tag, template, ...)
		real(tag, template, ...)
		if not done and string.format(template, ...):find(text, 1, true) then
			done = true
			order()
		end
	end
end

helpers.describe("typing dashboard: a slow page", function()
	helpers.it("gets one live refresh, the newest, when the opening goes out first", function()
		Page.run(function(desk)
			local waits = Probe.slow_page(desk)
			desk.open()
			desk.ingest()
			helpers.assert_eq(#waits, 3, "the banner, the opening and the refresh wait")
			desk.ready = true
			waits[2].run()
			desk.settle()
			desk.reader.read_manifest = function() return { ["2026-09-01"] = { Code = { chars = 2 } } }, true end
			desk.ingest()
			waits[3].run()
			desk.settle()
			local live = {}
			for _, publication in ipairs(Page.publications(desk)) do
				if publication.meta.assets_revision == nil then live[#live + 1] = publication end
			end
			helpers.assert_eq(#live, 1)
			helpers.assert_eq(live[1].data.manifest["2026-09-01"].Code.chars, 2)
		end)
	end)
end)

helpers.describe("typing dashboard: a window closed as a reading ends", function()
	helpers.it("saves no copy of the history", function()
		Page.run(function(desk)
			local saved = 0
			package.loaded["metrics.ui.metrics_typing.snapshot"].save = function() saved = saved + 1; return true end
			local after = desk.scheduler.after
			desk.scheduler.after = function(delay, run)
				local _, committed = after(delay, run)
				return { timer = {} }, committed
			end
			desk.scheduler.cancel = function() return false end
			on_line("error", "projection job retained timer cleanup debt", function() desk.dashboard.close() end)
			desk.timers[1]()
			desk.context.settle_jobs()
			helpers.assert_nil(desk.dashboard.window())
			helpers.assert_eq(saved, 0)
		end)
	end)

	helpers.it("never answers in the next window what the last one had asked", function()
		Page.run(function(desk)
			local bootstrap
			desk.reader.read_today_split = function()
				desk.reader.read_today_split = function() return {}, true end
				require("metrics.engine.save_admission").note_purge()
				return {}, true
			end
			on_line("success", "completed in", function()
				desk.dashboard.close()
				helpers.assert_eq(desk.dashboard.show(), true)
				bootstrap = desk.timers[#desk.timers]
			end)
			desk.post({ request_id = 7 })
			desk.settle()
			bootstrap()
			desk.settle()
			helpers.assert_eq(#Page.scripts(desk, "window.receive_range_data("), 0)
		end)
	end)
end)

helpers.describe("typing dashboard: a window closed as its saved copy is read", function()
	helpers.it("says that the fresh figures are not asked for", function()
		Page.run(function(desk)
			desk.filesystem.read_with_status = function() return SNAPSHOT, "ok" end
			on_line("debug", "snapshot loaded", function() desk.dashboard.close() end)
			desk.timers[1]()
			helpers.assert_true(has(desk.errors, "Dashboard fresh-data load could not be scheduled."))
		end)
	end)

	helpers.it("leaves nothing to read to the window opened meanwhile", function()
		Page.run(function(desk)
			desk.filesystem.read_with_status = function() return SNAPSHOT, "ok" end
			on_line("debug", "snapshot loaded", function()
				desk.dashboard.close()
				helpers.assert_eq(desk.dashboard.show(), true)
			end)
			desk.timers[1]()
			desk.ingest()
			local sent = Page.publications(desk)
			helpers.assert_eq(#sent, 1)
			helpers.assert_nil(sent[1].meta.assets_revision, "the refresh reads the days alone")
		end)
	end)
end)

helpers.describe("typing dashboard: an icon macOS cannot draw", function()
	helpers.it("is left out of what the page receives", function()
		Page.run(function(desk)
			desk.reader.read_manifest = function() return { ["2026-09-01"] = { Code = { chars = 1 } } }, true end
			package.loaded["platform.focus.running_application"].by_name = function()
				return { bundleID = function() return "com.example.code" end }
			end
			hs.image = { imageFromAppBundle = function()
				return { setSize = function() end, encodeAsURLString = function() return false end }
			end }
			desk.open()
			helpers.assert_nil(Page.publications(desk)[1].data.app_icons.Code)
		end)
	end)
end)
