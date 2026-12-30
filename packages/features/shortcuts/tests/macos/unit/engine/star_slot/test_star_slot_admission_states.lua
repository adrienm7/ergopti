--- tests/unit/shortcuts/engine/star_slot/test_star_slot_admission_states.lua

--- ==============================================================================
--- MODULE: ★ key slot admission (macOS)
--- DESCRIPTION:
--- Why the slot is silent, when it takes no native key at all, and which live
--- changes stop a press that was already bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.star_slot.star_slot_states_world")

helpers.describe("★ key slot: why it is silent", function()
	helpers.it("(star-reason) says nothing before start and names each gate in order", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.reason(), nil)
			w.bound()
			helpers.assert_eq(w.subject.reason(), nil, "an active slot has no reason")
			w.state.inhibited = true
			helpers.assert_eq(w.subject.reason(), "inhibited")
			w.state.paused = true
			helpers.assert_eq(w.subject.reason(), "paused")
			w.state.current = false
			helpers.assert_eq(w.subject.reason(), "shortcuts_disabled")
			w.spec.action = "none"
			helpers.assert_eq(w.subject.reason(), "shortcut_disabled")
		end)
	end)

	helpers.it("(star-reason) treats an unknown gate answer as closed", function()
		World.run(function(w)
			w.bound()
			w.state.inhibited = nil
			helpers.assert_eq(w.subject.reason(), "inhibited")
			w.state.paused = nil
			helpers.assert_eq(w.subject.reason(), "paused")
			w.state.current = "yes"
			helpers.assert_eq(w.subject.reason(), "shortcuts_disabled")
		end)
	end)

	helpers.it("(star-reason) reports a stopped slot as disabled and an explicit assignment", function()
		World.run(function(w)
			w.bound()
			w.spec.context.assignment_unavailable = true
			helpers.assert_eq(w.subject.reason(), "explicit_assignment")
			w.spec.context.assignment_unavailable = nil
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(w.subject.reason(), "shortcuts_disabled")
		end)
	end)

	helpers.it("(star-reason) is waiting for its source until the proof arrives", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			helpers.assert_eq(w.subject.reason(), "source_unavailable")
		end)
	end)

	helpers.it("(star-reason) names why a source cannot carry the slot, and logs it once", function()
		World.run(function(w)
			w.bound({ { code = 8, text = "★", direct = false, dead = true } })
			helpers.assert_eq(w.subject.reason(), "source_dead")
			helpers.assert_eq(w.logs, { { "debug", "The ★ key slot is inactive: source_dead." } })
		end)
	end)

	helpers.it("(star-reason) logs the probe's own refusal", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			local request = w.state.requests[1]
			request.settled = true
			request.observer(nil, "probe_timeout")
			helpers.assert_eq(w.logs, { { "debug", "The ★ key slot is inactive: probe_timeout." } })
			helpers.assert_eq(w.registrar.live_count(), 0)
		end)
	end)
end)

helpers.describe("★ key slot: when no native key is asked for", function()
	helpers.it("(star-idle) asks no proof for a disabled, unavailable or unidentified source", function()
		for _, arrange in ipairs({
			function(w) w.spec.action = "none" end,
			function(w) w.spec.context.assignment_unavailable = true end,
			function(w) w.state.source_id = nil end,
		}) do
			World.run(function(w)
				arrange(w)
				helpers.assert_eq(w.subject.start(w.spec), true)
				helpers.assert_eq(#w.state.requests, 0)
				helpers.assert_eq(w.subject.stop(), true)
			end)
		end
	end)

	helpers.it("(star-idle) proves every distinct key code once, in order", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			helpers.assert_eq(w.state.requests[1].request, { source_id = "source.first", codes = { 0, 8, 10, 11, 38, 50 } })
		end)
	end)

	helpers.it("(star-idle) refuses a start whose source subscription is refused", function()
		World.run(function(w)
			package.loaded["layouts.adapters.input_source_broker"].subscribe = function() return false end
			helpers.assert_eq(w.subject.start(w.spec), false)
			helpers.assert_eq(#w.state.requests, 0)
		end)
	end)

	helpers.it("(star-idle) refuses a replaced source probe", function()
		for _, replace in ipairs({
			function(probe) package.loaded["layouts.adapters.keyboard_source_probe"] = { current_source_id = probe.current_source_id, request = probe.request } end,
			function(probe) setmetatable(probe, {}) end,
			function(probe) probe.current_source_id = function() return "forged" end end,
			function(probe) probe.request = function() end end,
		}) do
			World.run(function(w)
				replace(package.loaded["layouts.adapters.keyboard_source_probe"])
				helpers.assert_eq(w.subject.start(w.spec), false)
				helpers.assert_eq(#w.state.requests, 0)
				helpers.assert_eq(w.subject.refresh(), false)
			end)
		end
	end)

	helpers.it("(star-idle) names an unreadable key registry", function()
		for _, content in ipairs({ false, "not json", '{"other":1}', '{"keys":3}' }) do
			World.run(function(w)
				package.loaded["core.fs.adapters.file_system"].read = function() return content or nil end
				local ok, reason = pcall(w.subject.start, w.spec)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find("physical keyboard registry unavailable", 1, true) ~= nil,
					tostring(reason))
			end)
		end
	end)
end)
