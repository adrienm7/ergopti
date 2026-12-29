--- tests/unit/diagnostics/engine/field_run/test_field_run_after_stop.lua

--- ==============================================================================
--- MODULE: Field Run After A Stop Or A Settlement (macOS)
--- DESCRIPTION:
--- A late answer or a stale timer changes nothing, a stop cancels only what is
--- still armed, the in-app observer hears each step and the end, and malformed
--- restore or resume answers are refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local lines, FOLDER = Fixture.lines, Fixture.FOLDER

local function started(steps, change)
	local session, world, FieldRun = Fixture.started(function(spec, w)
		w.runners.alpha = function() end
		w.runners.pull = function() end
		if change then change(spec, w) end
	end)
	if steps then world.request(steps) end
	return session, world, FieldRun
end

helpers.describe("field run: what a stopped run ignores", function()
	helpers.it("records nothing for an answer or a timer that arrives after the stop", function()
		local session, world = started({ "alpha", "pull" })
		local deadline = world.timers[#world.timers]
		session:stop()
		for index = #world.events, 1, -1 do world.events[index] = nil end
		world.finishers.alpha("pass", {})
		deadline.callback()
		world.advance(100000)
		-- The step releases its own timer; nothing is written, logged or run
		helpers.assert_eq(world.events, { "cancel 45" })
	end)

	helpers.it("ignores the deadline of a settled step", function()
		local _, world = started({ "alpha", "pull" })
		local deadline = world.timers[#world.timers]
		world.finishers.alpha("pass", {})
		local count = #world.events
		deadline.callback()
		helpers.assert_eq(#world.events, count)
	end)

	helpers.it("cancels only the timer still armed after a step answered or timed out", function()
		for _, settle in ipairs({ function(w) w.finishers.alpha("pass", {}); w.advance(0) end,
			function(w) w.advance(45000) end }) do
			local session, world = started({ "alpha", "pull" })
			settle(world)
			for index = #world.events, 1, -1 do world.events[index] = nil end
			session:stop()
			helpers.assert_eq(lines(world.events, "cancel"), { "cancel 60" })
		end
	end)

	helpers.it("cancels no guard of a reload that never came, already spent", function()
		local session, world = started({ "again", "alpha" }, function(spec)
			table.insert(spec.steps, 1, table.remove(spec.steps))
		end)
		world.advance(30000)
		helpers.assert_eq(world.json("results/r1/01_again.json").codes, { "reload_not_started" })
		session:stop()
		helpers.assert_eq(lines(world.events, "cancel"), { "cancel 45" })
	end)

	helpers.it("records a timeout that comes before its timer was handed back", function()
		for step, expected in pairs({ alpha = { 45, "timeout", "deadline_45s" }, again = { 30, "timeout", "reload_not_started" } }) do
			local _, world = started({ step }, function(_, w)
				local after = w.ports.after
				w.ports.after = function(seconds, callback)
					if seconds ~= expected[1] then return after(seconds, callback) end
					callback()
					return nil, false
				end
			end)
			local result = world.json("results/r1/01_" .. step .. ".json")
			helpers.assert_eq({ result.verdict, result.codes[1] }, { expected[2], expected[3] }, step)
		end
	end)
end)

helpers.describe("field run: what a stopped run leaves alone", function()
	helpers.it("names no step when the run is stopped before its first", function()
		local session, world = started(nil, function(_, w)
			w.ports.config_snapshot = function() w.session:stop(); return {} end
		end)
		world.session = session
		world.request({ "alpha" })
		helpers.assert_eq(world.json("results/r1/done.json").cause.step, "none")
		helpers.assert_eq(lines(world.events, "run "), {})
	end)

	helpers.it("stops asking a guided person once the run is stopped", function()
		local session, world = started({ "alpha" }, function(spec)
			spec.steps[1] = { id = "alpha", kind = "guided", mode = "attest", gesture = "Tap", gesture_seconds = 30,
				deadline_seconds = 120 }
		end)
		session:stop()
		world.advance(2000)
		helpers.assert_nil(world.files[FOLDER .. "/prompt.json"])
		helpers.assert_eq(lines(world.events, "warn")[2], nil)
	end)

	helpers.it("asks for progress only of a download", function()
		local asked = 0
		local _, world = started(nil, function(_, w)
			w.ports.progress_mark = function() asked = asked + 1; return 1 end
		end)
		world.request({ "alpha" })
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("stops twice without an error", function()
		local session, world = started()
		session:stop()
		session:stop()
		helpers.assert_eq(lines(world.events, "error"), {})
	end)

	helpers.it("leaves a stale reload deadline without effect", function()
		local session, world = started({ "again" })
		local deadline = world.timers[#world.timers]
		session:stop()
		local count = #world.events
		deadline.callback()
		helpers.assert_eq(#world.events, count)
	end)
end)

helpers.describe("field run: the in-app observer", function()
	local function observed(change)
		local session, world = started(nil, change)
		local seen = {}
		local observer = {
			step_recorded = function(_, step) seen[#seen + 1] = "recorded " .. step.id end,
			finished = function(summary) seen[#seen + 1] = "finished " .. tostring(summary.interrupted) end,
		}
		return session, world, observer, seen
	end

	helpers.it("hears each recorded step and the end", function()
		local session, world, observer, seen = observed(function(_, w) w.runners.alpha = nil end)
		session:submit_in_app(observer)
		world.advance(0)
		helpers.assert_true(#seen >= 2, table.concat(seen, ";"))
		helpers.assert_eq(seen[#seen], "finished false")
	end)

	helpers.it("hears a cancellation as an interruption with its cause", function()
		local session, world, observer, seen = observed()
		local submitted = session:submit_in_app(observer)
		helpers.assert_eq(session:cancel_in_app(), true)
		helpers.assert_eq(seen, { "finished true" })
		local done = world.json("results/" .. submitted.request_id .. "/done.json")
		helpers.assert_eq({ done.cause.kind, done.cause.reason }, { "cancelled", "user_cancelled" })
	end)
end)

helpers.describe("field run: malformed answers", function()
	helpers.it("fails a restore that answers no table", function()
		local _, world = started(nil, function(_, w) w.restore = "yes"; w.runners.alpha = nil end)
		world.request({ "alpha" })
		helpers.assert_eq(world.json("results/r1/02_config_guard.json").codes, { "restore_raised" })
		local _, reload = started(nil, function(_, w) w.restore = "yes" end)
		reload.request({ "again" })
		reload.advance(0)
		helpers.assert_eq(reload.json("results/r1/01_again.json").codes, { "restore_raised" })
	end)

	helpers.it("names an empty code and gives an unrun step no time", function()
		local _, world = started({ "alpha" })
		world.finishers.alpha("pass", { "" })
		helpers.assert_eq(world.json("results/r1/01_alpha.json").codes, { "empty" })
		local _, late = started({ "alpha", "pull" })
		late.now = late.now + 1000000
		late.finishers.alpha("pass", {})
		late.advance(0)
		helpers.assert_eq(late.json("results/r1/02_pull.json").elapsed_ms, 0)
		local _, unprotected = started(nil, function(_, w) w.snapshot_raises = true end)
		unprotected.request({ "alpha" })
		helpers.assert_eq(unprotected.json("results/r1/01_alpha.json").elapsed_ms, 0)
	end)

	helpers.it("closes on a resume or running marker that is no table", function()
		for _, case in ipairs({ { "5", '{"request_id":"r1"}' }, { '{"request_id":"r1"}', "5" } }) do
			local events = {}
			local FieldRun = Fixture.load(events)
			local world = Fixture.world(events)
			world.put("resume.json", case[1])
			world.put("running.json", case[2])
			FieldRun.new({ spec = FieldRun.validate(Fixture.declaration()), folder = FOLDER, pid = 3,
				ports = world.ports }):start()
			helpers.assert_eq(lines(events, "warn")[1],
				"warn An unusable field run resume file was left; the run is closed as interrupted.")
		end
	end)
end)
