--- tests/unit/metrics/engine/capture_engine/test_engine_owners.lua

--- The engine's startup, pause, resume and stop owners when a native port or a
--- child module refuses.
local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

helpers.describe("engine: resume", function()
	helpers.it("accepts a held modifier timestamp only while it is finite", function()
		World.run(function(w)
			w.start()
			w.tracker.resync_context = function() return true end
			w.state.modifier_down_at = { [55] = 1000 }
			helpers.assert_eq(w.engine.resync_context(), true)
			w.state.modifier_down_at = { [55] = math.huge }
			helpers.assert_eq(w.engine.resync_context(), false)
		end)
	end)

	-- Issue 122: a resume with the metrics off logged an ERROR « called before
	-- M.init() » and a warning, for a context nobody keeps.
	helpers.it("issue-122: has nothing to read again while the metrics never started", function()
		World.run(function(w)
			local asked = 0
			w.tracker.resync_context = function() asked = asked + 1; return false end
			helpers.assert_eq(w.engine.resync_context(), true)
			helpers.assert_eq(asked, 0)
			w.start()
			helpers.assert_eq(w.engine.may_persist(), true, "the skipped resume leaves no refresh pending")
			helpers.assert_eq(w.engine.resync_context(), false, "started metrics report a refused refresh")
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("persists nothing while the context is being re-read", function()
		World.run(function(w)
			w.start()
			local during
			w.tracker.resync_context = function() during = w.engine.may_persist(); return true end
			w.engine.resync_context()
			helpers.assert_eq(during, false)
		end)
	end)

	helpers.it("logs an interval that could not be closed at pause", function()
		World.run(function(w)
			w.start()
			w.tracker.close_active_app = function() error("interval broke") end
			helpers.assert_eq(w.engine.close_app_interval_for_pause(), true)
			helpers.assert_true(w.logged("could not be closed at pause"), table.concat(w.lines, "\n"))
		end)
	end)
end)

helpers.describe("engine: recovery and stop", function()
	helpers.it("reads the front application again once Accessibility is granted", function()
		World.run(function(w)
			w.start()
			local before = w.captures
			w.gate("locked")
			helpers.assert_eq(w.captures, before)
			w.gate(true)
			helpers.assert_eq(w.captures, before + 1)
		end)
	end)

	helpers.it("trusts no context after a tap restart that was refused", function()
		World.run(function(w)
			w.start()
			local before = w.captures
			w.tap_down, w.refuse_tap = true, true
			w.tick()
			helpers.assert_eq(w.captures, before)
			helpers.assert_true(w.logged("restart failed"), table.concat(w.lines, "\n"))
			helpers.assert_eq(w.state.is_secure_field, true)
		end)
	end)

	helpers.it("answers a stop as incomplete while the sleep watcher refuses", function()
		World.run(function(w)
			w.start()
			w.refuse_caffeinate_stop = true
			helpers.assert_eq(w.engine.stop(), false)
			w.refuse_caffeinate_stop = false
			helpers.assert_eq(w.engine.stop(), true)
		end)
	end)

	helpers.it("labels the lifecycle receipts of a stop", function()
		World.run(function(w)
			w.start()
			local sources = {}
			package.loaded["shortcuts.adapters.physical_observation_clock"] = nil
			local ticks = 0
			package.loaded["shortcuts.adapters.physical_observation_clock"] = {
				now = function() ticks = ticks + 1; return ticks end }
			w.engine.bind_physical_lifecycle_observer({}, 16, function(record)
				sources[#sources + 1] = record.source
				return true
			end)
			w.engine.stop()
			helpers.assert_eq(sources, { "binding", "stop", "stop" })
		end)
	end)
end)

helpers.describe("engine: options and suggestions", function()
	helpers.it("opens the vault when options arrive before one exists", function()
		World.run(function(w)
			local opened, keyring = 0, nil
			package.loaded["metrics.engine.privacy.vault"] = {
				keyring = function() return keyring end,
				open = function() opened = opened + 1; keyring = {} end }
			package.loaded["metrics.adapters.transfer_host"] = { attach = function() end, maintain = function() end }
			w.engine.set_options({})
			w.engine.set_options({})
			helpers.assert_eq(opened, 1)
		end)
	end)

	helpers.it("removes what a killed app left of a categories write", function()
		World.run(function(w)
			local cleared = {}
			package.loaded["metrics.engine.privacy.vault"] = {
				keyring = function() return {} end, open = function() end }
			package.loaded["metrics.adapters.transfer_host"] = { attach = function() end, maintain = function() end }
			package.loaded["metrics.adapters.private_copies"] = {
				remove_interrupted_write = function(path) cleared[#cleared + 1] = path; return true end }
			w.engine.set_options({})
			helpers.assert_eq(#cleared, 1)
			helpers.assert_true(cleared[1]:find("app_categories.json", 1, true) ~= nil, cleared[1])
		end)
	end)

	helpers.it("acknowledges an accepted suggestion and keeps only text in the buffer", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.engine.log_llm_accepted("typed", "", 4), true)
			w.engine.set_buffer("after")
			helpers.assert_eq(w.state.buffer_text, "after")
		end)
	end)
end)
