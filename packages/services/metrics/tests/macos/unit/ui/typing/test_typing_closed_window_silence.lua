--- tests/unit/metrics/ui/typing/test_typing_closed_window_silence.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Nothing Follows A Closed Window
--- DESCRIPTION:
--- An answer, an export or a request that belongs to a dashboard the user has
--- closed must reach neither the destroyed window nor the next one. Without
--- these guards a purge clicked in one window would run from another, and a
--- script would be sent to a window macOS already destroyed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Accepts every maintenance request and keeps how to finish each.
local function maintenance(desk)
	local asked = {}
	desk.log_manager.request_metrics_maintenance = function(action, done)
		asked[#asked + 1] = { action = action, done = done }
		return true
	end
	return asked
end

helpers.describe("typing dashboard: after the window is closed", function()
	helpers.it("sends nothing to the destroyed window when an export ends", function()
		Page.run(function(desk)
			local asked = maintenance(desk)
			desk.post({ action = "metrics_export", maintenance_id = 1 })
			desk.context.on_close()
			local before = #desk.evaluations
			asked[1].done(true, "/out/file.csv")
			helpers.assert_eq(#desk.evaluations, before)
			helpers.assert_eq(desk.errors, {})
		end)
	end)

	helpers.it("never serves in the next window a purge posted in the closed one", function()
		Page.run(function(desk)
			local asked = maintenance(desk)
			package.loaded["hs.json"].decode = function() return { action = "metrics_purge", maintenance_id = 1 } end
			desk.context.poll()
			local late = desk.evaluations[#desk.evaluations]
			desk.context.on_close()
			helpers.assert_eq(desk.dashboard.show(), true)
			local before = #desk.evaluations
			late.done("request")
			helpers.assert_eq(#desk.evaluations, before, "the late request is not even taken")
			helpers.assert_eq(#asked, 0)
		end)
	end)

	helpers.it("drops a purge whose window closes while the request is being taken", function()
		Page.run(function(desk)
			local asked = maintenance(desk)
			package.loaded["hs.json"].decode = function() return { action = "metrics_purge", maintenance_id = 1 } end
			desk.context.poll()
			desk.evaluations[#desk.evaluations].done("request")
			local taking = desk.evaluations[#desk.evaluations]
			desk.context.on_close()
			helpers.assert_eq(desk.dashboard.show(), true)
			taking.done(true)
			helpers.assert_eq(#asked, 0)
		end)
	end)
end)

helpers.describe("typing dashboard: work queued by a closed window", function()
	for _, kind in ipairs({ { label = "a range" }, { label = "the hotstring usage", action = "hotstring_usage" } }) do
		helpers.it("is forgotten, so the next window is never answered for " .. kind.label .. " it did not ask", function()
			Page.run(function(desk)
				-- The first figures are still being read, so the request waits behind them.
				desk.timers[1]()
				desk.post({ action = kind.action, request_id = 7, start_date = "2026-01-01" })
				desk.context.on_close()
				helpers.assert_eq(desk.dashboard.show(), true)
				desk.timers[#desk.timers]()
				desk.settle()
				helpers.assert_eq(#Page.publications(desk), 1, "the next window shows its own figures")
				helpers.assert_eq(Page.scripts(desk, "window.receive_"), {})
			end)
		end)
	end
end)

helpers.describe("typing dashboard: the date of figures from a closed window", function()
	for label, close in pairs({
		["the user closed"] = function(desk) desk.context.on_close() end,
		["the shortcut closed"] = function(desk) desk.dashboard.close() end,
	}) do
		helpers.it("is not shown again after " .. label .. " it", function()
			Page.run(function(desk)
				package.loaded["metrics.ui.metrics_typing.snapshot"].load = function()
					return { payload = '{"manifest":{}}', generated_at = 100 }
				end
				desk.open()
				close(desk)
				package.loaded["metrics.ui.metrics_typing.snapshot"].load = function() end
				desk.reader.read_manifest = function() error("the store is unreadable") end
				helpers.assert_eq(desk.dashboard.show(), true)
				desk.timers[#desk.timers]()
				desk.settle()
				local shown = Page.scripts(desk, "window.setTypingMetricsFreshness(")
				helpers.assert_eq(shown[#shown], 'window.setTypingMetricsFreshness({"state":"failed"},1);')
			end)
		end)
	end
end)

helpers.describe("typing dashboard: a window that closes while it is brought forward", function()
	helpers.it("answers that nothing was brought forward and sends no script", function()
		Page.run(function(desk)
			package.loaded["core.ui.ui.builder"].force_focus = function() desk.context.on_close() end
			local before = #desk.evaluations
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_eq(#desk.evaluations, before)
		end)
	end)

	helpers.it("is left alone when it closes while macOS says which window has the focus", function()
		Page.run(function(desk)
			desk.context.webview.hswindow = function() desk.context.on_close() end
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_eq(desk.context.presented, 0)
			helpers.assert_nil(table.concat(desk.debug, "\n"):find("bringing to front", 1, true),
				"the log does not speak of a window that is gone")
		end)
	end)

	helpers.it("is not presented when it closes at the last moment", function()
		Page.run(function(desk)
			local asked = 0
			package.loaded["core.ui.ui.builder"].force_focus = function() asked = asked + 1 end
			package.loaded["core.logger.engine.logger"].debug = function(_, template)
				if template:find("bringing to front", 1, true) then desk.context.on_close() end
			end
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("reports no failure for a script its own closing refused", function()
		Page.run(function(desk)
			desk.context.webview.evaluateJavaScript = function() desk.context.on_close() end
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_eq(desk.errors, {}, "the user closed the window: nothing failed")
		end)
	end)
end)

helpers.describe("typing dashboard: an answer macOS delivers twice", function()
	helpers.it("publishes the figures once", function()
		Page.run(function(desk)
			desk.timers[1]()
			desk.context.settle_jobs()
			local probes = 0
			for _, evaluation in ipairs({ table.unpack(desk.evaluations) }) do
				if evaluation.code == "typeof window.publishTypingMetricsData" then
					probes = probes + 1
					evaluation.done("function")
					evaluation.done("function")
				end
			end
			helpers.assert_eq(probes, 1)
			helpers.assert_eq(#Page.publications(desk), 1)
		end)
	end)
end)
