--- tests/unit/metrics/engine/context_tracker/test_correlated_receipt_edges.lua

--- ==============================================================================
--- MODULE: Correlated Receipts, Edges (macOS)
--- DESCRIPTION:
--- Without these, a window whose process cannot be read is paired with the
--- application in front, or an unread field of Ergopti's own window is reported
--- as a public one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sample = require("tests.support.metrics.engine.physical_sample_world")

local OWN_PROCESS = 999

--- Brings the scripted application to the front and returns the last receipt.
local function activate(s)
	s.tracker.app_watcher_cb("Notes", 1, hs.application.frontmostApplication())
	return s.last()
end

--- Runs a scenario whose observer sees the same focused field as the sample.
local function run(scenario)
	Sample.run(function(s)
		local application = hs.axuielement.applicationElementForPID()
		hs.axuielement.applicationElement = function() return application end
		scenario(s)
	end)
end

helpers.describe("correlated receipts: an activation", function()
	helpers.it("pairs the window with the application, whatever its number", function()
		for _, pid in ipairs({ 42, 1 }) do
			run(function(s)
				s.answers.pid = function() return pid end
				s.answers["window pid"] = function() return pid end
				local record = activate(s)
				helpers.assert_eq({ record.source, record.stage, record.allowed, record.correlated, record.app.pid },
					{ "activation", "complete", true, true, pid })
			end)
		end
	end)

	helpers.it("pairs nothing with a window whose process cannot be read", function()
		for name, answer in pairs({
			["window application"] = function() return nil end,
			["window pid"] = function() error("window gone", 0) end,
		}) do
			run(function(s)
				s.answers[name] = answer
				local record = activate(s)
				helpers.assert_eq({ record.fields_complete, record.correlated, record.complete, record.allowed },
					{ true, false, false, false }, name)
			end)
		end
	end)

	helpers.it("asks nothing more of a window once the subscriber left", function()
		run(function(s)
			local released_inside
			s.on_read = function(name)
				if name == "window pid" then
					s.tracker.unbind_physical_context_observer(s.owner, s.token)
					released_inside = s.scope.retired(s.owner, s.token)
				end
			end
			activate(s)
			helpers.assert_eq({ released_inside, s.scope.retired(s.owner, s.token) }, { false, true },
				"it is let go once the activation is over")
			for _, record in ipairs(s.records) do helpers.assert_eq(record.allowed, false) end
		end)
	end)

	helpers.it("knows no field of Ergopti's own window", function()
		run(function(s)
			hs.axuielement.applicationElement = function() return nil end
			s.answers.pid = function() return OWN_PROCESS end
			s.answers["window pid"] = s.answers.pid
			local record = activate(s)
			helpers.assert_eq({ record.stage, record.fields_complete, record.allowed }, { "incomplete", false, false })
		end)
	end)
end)

helpers.describe("receipts: a resume", function()
	helpers.it("vouches for no window whose title it could not read, even when the pause ends meanwhile", function()
		run(function(s)
			s.tracker.unbind_physical_context_observer(s.owner, s.token)
			helpers.assert_eq(s.bind("bind_physical_context_observer"), true)
			local paused = true
			s.pause = function() return paused end
			s.answers.title = function() paused = false; return nil end
			helpers.assert_eq(s.tracker.resync_context(), false)
			helpers.assert_eq({ s.last().source, s.last().stage, s.last().allowed }, { "resync", "incomplete", false })
		end)
	end)
end)

helpers.describe("correlated receipts: failures around a writer", function()
	helpers.it("name a pause that cannot be read, and hand the writer's answer over", function()
		run(function(s)
			s.tracker.close_active_app()
			local questions = 0
			s.pause = function()
				questions = questions + 1
				if questions > 1 then error("pause gone") end
				return false
			end
			s.tracker.update_private_status()
			helpers.assert_eq(s.failures, { "Physical context pause predicate failed" })
		end)
	end)

	helpers.it("hand over a writer's failure as it is, and end the subscription", function()
		run(function(s)
			s.pause = function() error("pause gone", 0) end
			local ok, failure = pcall(s.tracker.update_private_status)
			helpers.assert_eq({ ok, failure }, { false, "pause gone" })
			helpers.assert_eq(s.failures, { "Physical context writer failed" })
		end)
	end)

	helpers.it("hand over a failure met inside an activation as it is", function()
		run(function(s)
			s.on_read = function(name) if name == "title" then error("title gone", 0) end end
			local ok, failure = pcall(activate, s)
			helpers.assert_eq({ ok, failure }, { false, "title gone" })
			s.on_read = nil
			helpers.assert_eq(s.state.foreground_refresh_pending, true)
		end)
	end)
end)
