--- tests/unit/settings/preferences/test_preferences_ownership_mutation.lua

--- ==============================================================================
--- MODULE: Preferences Source Exchange And Disk Proof
--- DESCRIPTION:
--- When the disk is proved to hold the loaded settings, who may replace the
--- acknowledged source of config.toml, and what every other owner is refused
--- while a publication runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH
local OTHER = "/virtual/preferences_mutation/other.toml"
local OFF, ON = "[metrics]\nencrypt = false\n", "[metrics]\nencrypt = true\n"

--- Replaces the timer scheduler by a queue the test drains.
--- @param run table
--- @param committed any What the scheduler answers for the commitment.
local function queue_timers(run, committed)
	run.timers = {}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			run.timers[#run.timers + 1] = { delay = delay, callback = callback }
			return {}, committed
		end,
	}
end

--- Fires every queued timer once.
local function drain(run)
	local timers = run.timers
	run.timers = {}
	for _, timer in ipairs(timers) do timer.callback() end
end

--- Prepares a run with a queue that accepts its timers.
local function with_queue(run) queue_timers(run, true) end

helpers.describe("the proof that the disk holds the loaded settings", function()
	helpers.it("is checked once, on a later turn, after a change event", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			local guard = preferences.capture_disk_agreement_guard(PATH)
			helpers.assert_eq(guard(), true)
			helpers.assert_eq(preferences.note_source_event(PATH), true)
			helpers.assert_eq(preferences.note_source_event(PATH), true)
			helpers.assert_eq({ #run.timers, run.timers[1].delay, #run.reads }, { 1, 0, 1 })
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
			drain(run)
			helpers.assert_eq({ #run.timers, #run.reads }, { 0, 2 })
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			helpers.assert_eq(guard(), false, "a receipt taken before the event stays withdrawn")
			preferences.note_source_event(PATH)
			helpers.assert_eq(#run.timers, 1, "a later event is checked again")
			helpers.assert_eq(run.lines, {})
		end, with_queue)
	end)

	helpers.it("needs no read when the file was loaded again before the check", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			preferences.note_source_event(PATH)
			preferences.load(PATH)
			helpers.assert_eq(#run.reads, 2)
			drain(run)
			helpers.assert_eq(#run.reads, 2)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
		end, with_queue)
	end)

	helpers.it("drops the check of a source that is no longer acknowledged", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			preferences.note_source_event(PATH)
			run.unreadable = true
			preferences.load(PATH)
			drain(run)
			helpers.assert_eq(#run.reads, 2)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
			helpers.assert_eq(preferences.note_source_event(PATH), false)
		end, with_queue)
	end)

	helpers.it("ignores a read overtaken by another event", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			preferences.note_source_event(PATH)
			run.on_read = function() run.on_read = nil; preferences.note_source_event(PATH) end
			drain(run)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
			helpers.assert_eq(#run.timers, 1)
			drain(run)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			helpers.assert_eq(run.lines, {})
		end, with_queue)
	end)

	helpers.it("says nothing about a drift read for a record that was replaced meanwhile", function()
		for _, replace in ipairs({ "load", "note_source_event" }) do
			Fixture.with(OFF, function(preferences, run)
				preferences.load(PATH)
				preferences.note_source_event(PATH)
				run.disk[PATH] = ON
				run.on_read = function() run.on_read = nil; preferences[replace](PATH) end
				drain(run)
				helpers.assert_eq(run.lines, {}, replace)
				helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), replace == "load")
			end, with_queue)
		end
	end)
end)

helpers.describe("reports about that proof", function()
	helpers.it("reports a drift once, until the disk agrees again", function()
		Fixture.with(OFF, function(preferences, run)
			local drift = "config.toml no longer holds the loaded settings; physical shortcuts are refused "
				.. "until the settings are reloaded or saved."
			local function event() preferences.note_source_event(PATH); drain(run) end
			preferences.load(PATH)
			run.disk[PATH] = ON
			event(); event()
			helpers.assert_eq(Fixture.texts(run, "warn"), { drift })
			run.disk[PATH] = OFF
			event()
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			run.disk[PATH] = nil
			event()
			helpers.assert_eq(Fixture.texts(run, "warn"), { drift, drift })
			preferences.load(PATH)
			event()
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true, "an absent file stays absent")
			run.disk[PATH] = ON
			event()
			helpers.assert_eq(Fixture.texts(run, "warn"), { drift, drift, drift })
			preferences.load(PATH)
			run.unreadable = true
			event()
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
			helpers.assert_eq(#Fixture.texts(run, "warn"), 4)
		end, with_queue)
	end)

	helpers.it("reports a check it could not schedule and tries again at the next event", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			preferences.note_source_event(PATH)
			preferences.note_source_event(PATH)
			local refused = "The config.toml agreement check could not be scheduled; physical shortcuts stay refused."
			helpers.assert_eq(Fixture.texts(run, "error"), { refused, refused })
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
		end, function(run) queue_timers(run, false) end)
	end)

	helpers.it("proves nothing for a path it never loaded", function()
		Fixture.with(OFF, function(preferences, run)
			helpers.assert_eq(preferences.note_source_event(PATH), false)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
			helpers.assert_eq(#run.timers, 0)
		end, with_queue)
	end)
end)

helpers.describe("exact source ownership", function()
	helpers.it("ends a delivery guard as soon as another source is acknowledged", function()
		Fixture.with(OFF, function(preferences)
			helpers.assert_eq(preferences.capture_source_delivery_guard(PATH)(), false, "no source, no delivery")
			preferences.load(PATH)
			local guard = preferences.capture_source_delivery_guard(PATH)
			helpers.assert_eq(guard(), true)
			preferences.load(PATH)
			helpers.assert_eq(guard(), false)
			helpers.assert_eq(preferences.capture_source_delivery_guard(PATH)(), true)
		end)
	end)

	helpers.it("hands out copies of the acknowledged source", function()
		Fixture.with(OFF, function(preferences)
			preferences.load(PATH)
			preferences.source_snapshot(PATH).content = "changed"
			helpers.assert_eq(preferences.source_snapshot(PATH).content, OFF)
		end)
	end)

	helpers.it("compares only classified sources", function()
		Fixture.with(nil, function(preferences)
			local absent, off, on = { status = "absent" }, { status = "ok", content = OFF }, { status = "ok", content = ON }
			helpers.assert_eq(preferences.source_matches(absent, { status = "absent" }), true)
			helpers.assert_eq(preferences.source_matches(off, { status = "ok", content = OFF }), true)
			helpers.assert_eq(preferences.source_matches(off, on), false)
			helpers.assert_eq(preferences.source_matches(off, absent), false)
			helpers.assert_eq(preferences.source_matches(absent, off), false)
			for _, broken in ipairs({ "ok", {}, { status = "ok" }, { status = "ok", content = 4 }, { status = "error", content = OFF } }) do
				helpers.assert_eq(preferences.source_matches(broken, broken), false)
				helpers.assert_eq(preferences.source_matches(off, broken), false)
			end
			helpers.assert_eq(preferences.source_matches(nil, nil), false)
		end)
	end)

	helpers.it("exchanges a source only against its exact previous one", function()
		Fixture.with(OFF, function(preferences, run)
			local absent, off, on = { status = "absent" }, { status = "ok", content = OFF }, { status = "ok", content = ON }
			helpers.assert_eq(preferences.replace_source(PATH, off, on), false, "nothing is acknowledged yet")
			preferences.load(PATH)
			for _, broken in ipairs({ "ok", {}, { status = "ok" }, { status = "ok", content = 4 }, { status = "absent", content = OFF } }) do
				helpers.assert_eq(preferences.replace_source(PATH, broken, on), false)
				helpers.assert_eq(preferences.replace_source(PATH, off, broken), false)
			end
			helpers.assert_eq(preferences.replace_source(PATH, on, off), false)
			helpers.assert_eq(preferences.replace_source(PATH, absent, off), false)
			helpers.assert_eq(preferences.source_snapshot(PATH), off)
			helpers.assert_eq(preferences.replace_source(PATH, off, on), true)
			on.content = "changed later"
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = ON })
			helpers.assert_eq(preferences.roi_encryption_requested(), true)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false, "the disk does not hold it yet")
			helpers.assert_eq(#run.timers, 1)
			helpers.assert_eq(preferences.replace_source(PATH, { status = "ok", content = ON }, absent), true)
			helpers.assert_eq(preferences.source_snapshot(PATH), absent)
			helpers.assert_eq(preferences.replace_source(PATH, absent, off), true)
			helpers.assert_eq(preferences.roi_encryption_requested(), false)
			helpers.assert_eq(preferences.replace_source(PATH, off, { status = "ok", content = "[broken\n" }), true)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil, "unreadable bytes prove nothing about encryption")
		end, with_queue)
	end)
end)

helpers.describe("ownership while the file is replaced", function()
	helpers.it("follows a cleanup only from the exact bytes it replaced", function()
		Fixture.with(OFF, function(preferences)
			helpers.assert_eq(preferences.adopt_cleanup(PATH, OFF, ON), false, "nothing is acknowledged yet")
			preferences.load(PATH)
			helpers.assert_eq(preferences.adopt_cleanup(PATH, ON, "x = 1\n"), false)
			helpers.assert_eq(preferences.adopt_cleanup(PATH, OFF, nil), false)
			helpers.assert_eq(preferences.source_snapshot(PATH).content, OFF)
			helpers.assert_eq(preferences.adopt_cleanup(PATH, OFF, ON), true)
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = ON })
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
		end)
		Fixture.with(nil, function(preferences)
			preferences.load(PATH)
			helpers.assert_eq(preferences.adopt_cleanup(PATH, nil, ON), false, "an absent file has nothing to clean")
		end)
	end)

	helpers.it("refuses every other owner while a publication runs", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			local off, seen = { status = "ok", content = OFF }, nil
			local row = { { section = "llm", key = "enabled", value = true } }
			run.on_write = function()
				run.on_write = nil
				seen = {
					load = { pcall(preferences.load, PATH) }, view = { preferences.current_view(PATH) },
					gate = tostring(preferences.roi_encryption_requested()), cleanup = preferences.adopt_cleanup(PATH, OFF, ON),
					replace = preferences.replace_source(PATH, off, off), publish = preferences.publish_owned(PATH, row, off),
					save = { preferences.save(PATH, {}, {}, {}) },
				}
			end
			helpers.assert_eq(preferences.publish_owned(PATH, row, off), true)
			helpers.assert_eq(seen.load[1], false)
			helpers.assert_contains(seen.load[2], "preference publication is still active")
			seen.load = nil
			helpers.assert_eq(seen, { view = { nil, nil, "publication_in_flight" }, gate = "nil", cleanup = false,
				replace = false, publish = false, save = { false } })
			helpers.assert_eq(#run.writes, 1)
			helpers.assert_eq(select(2, preferences.load(PATH)), "ok", "the file is free again")
		end)
	end)

	helpers.it("closes the gate of the active file for a view asked during its publication", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			local seen
			run.on_write = function()
				preferences.current_view(PATH)
				seen = { preferences.roi_encryption_requested() }
			end
			helpers.assert_eq(preferences.publish_owned(PATH, { { section = "llm", key = "enabled", value = true } },
				{ status = "ok", content = OFF }), true)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(preferences.roi_encryption_requested(), false, "the published bytes say off")
		end)
	end)

	helpers.it("leaves the active file's gate alone while another file is published", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			run.disk[OTHER] = OFF
			local reason
			run.on_write = function() reason = select(3, preferences.current_view(OTHER)) end
			helpers.assert_eq(preferences.publish_owned(OTHER, { { section = "llm", key = "enabled", value = true } },
				{ status = "ok", content = OFF }), true)
			helpers.assert_eq(reason, "publication_in_flight")
			helpers.assert_eq(preferences.roi_encryption_requested(), false)
		end)
	end)
end)
