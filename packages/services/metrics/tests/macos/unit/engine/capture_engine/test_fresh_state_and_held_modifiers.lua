--- tests/unit/metrics/engine/capture_engine/test_fresh_state_and_held_modifiers.lua

--- ==============================================================================
--- MODULE: Fresh Engine State and Held Modifiers
--- DESCRIPTION:
--- Without these, a click made before the first key opens a row with an invented
--- pause or meeting, a filter starts switched off, or a damaged record of the
--- held modifiers lets recording resume and credits a hold nobody made.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local COMMAND, SHIFT, LETTER_A = 55, 56, 0

--- Selected fields of the shared state.
local function pick(state, names)
	local out = {}
	for _, name in ipairs(names) do out[name] = state[name] end
	return out
end

--- Runs a scenario whose resume reads its context.
local function with_resume(w, scenario)
	package.loaded["metrics.engine.context_tracker"].resync_context = function()
		w.state.foreground_refresh_pending = false
		return true
	end
	scenario(function() return w.engine.resync_context() end)
end

helpers.describe("engine: before anything is typed", function()
	World.it("describes a row opened by a click without inventing anything", function(w)
		local expected = { current_session_pause = 0, mouse_distance_px = 0, in_meeting = false,
			is_fullscreen = false, is_micro_idle = false, session_app_name = "Unknown",
			session_win_title = "Unknown", session_field_role = "Unknown", session_layout = "Unknown",
			session_start_time = 0, session_last_active = 0, session_mouse_clicks = 0, session_mouse_scrolls = 0 }
		local names = {}
		for name in pairs(expected) do names[#names + 1] = name end
		helpers.assert_eq(pick(w.state, names), expected)
	end)

	World.it("has every privacy filter on and no application excluded", function(w)
		local snapshot = w.engine.configuration_snapshot()
		helpers.assert_eq({ snapshot.private_filter_enabled, snapshot.secure_field_filter_enabled,
			snapshot.system_auth_filter_enabled, snapshot.disabled_apps, snapshot.options },
			{ true, true, true, {}, {} })
	end)

	World.it("takes only a text as the text typed so far", function(w)
		w.engine.set_buffer("draft")
		helpers.assert_eq(w.state.buffer_text, "draft")
		w.engine.set_buffer(5)
		helpers.assert_eq(w.state.buffer_text, "")
	end)

	World.it("shows no speed, no source and no time", function(w)
		local stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.wpm, stats.wpm_physical, stats.source, stats.source_variant, stats.source_time,
			stats.source_holds }, { 0, 0, "none", "none", 0, {} })
	end)
end)

helpers.describe("engine: held modifiers at the resume", function()
	World.it("credits no hold across a resume and hears the next press", function(w)
		with_resume(w, function(resume)
			w.modifier(COMMAND, { cmd = true })
			helpers.assert_eq(resume(), true)
			helpers.assert_eq(resume(), true, "the release still to come survives a second resume")
			w.wait(500)
			w.modifier(COMMAND, {})
			helpers.assert_eq({ #w.presses, #w.holds }, { 1, 0 })
			w.modifier(COMMAND, { cmd = true })
			w.wait(20)
			w.modifier(COMMAND, {})
			helpers.assert_eq({ #w.presses, w.holds }, { 2, { { COMMAND, "Editor", 20 } } })
		end)
	end)

	World.it("does not resume over a damaged record and keeps it for the next try", function(w)
		with_resume(w, function(resume)
			local damaged = {
				{ "no held record", 5, {} },
				{ "no release record", {}, 5 },
				{ "a scripted held record", setmetatable({}, {}), {} },
				{ "a scripted release record", {}, setmetatable({}, {}) },
				{ "a letter awaiting its release", {}, { [LETTER_A] = true } },
				{ "a release that is no mark", {}, { [SHIFT] = 1 } },
				{ "a letter held", { [LETTER_A] = 5 }, {} },
				{ "a hold with no time", { [COMMAND] = "5" }, {} },
				{ "a hold before the clock", { [COMMAND] = -1 }, {} },
				{ "a hold without end", { [COMMAND] = math.huge }, {} },
				{ "a hold at no time", { [COMMAND] = 0 / 0 }, {} },
			}
			for _, case in ipairs(damaged) do
				w.state.modifier_down_at, w.state.modifier_suppressed_releases = case[2], case[3]
				helpers.assert_eq(resume(), false, case[1])
				helpers.assert_true(rawequal(w.state.modifier_down_at, case[2]), case[1])
				helpers.assert_true(rawequal(w.state.modifier_suppressed_releases, case[3]), case[1])
				helpers.assert_eq(w.state.foreground_refresh_pending, true, case[1])
			end
			w.state.modifier_down_at, w.state.modifier_suppressed_releases = { [COMMAND] = 0 }, { [SHIFT] = true }
			helpers.assert_eq(resume(), true)
			helpers.assert_eq({ w.state.modifier_down_at, w.state.modifier_suppressed_releases },
				{ {}, { [COMMAND] = true, [SHIFT] = true } })
		end)
	end)

	World.it("records nothing while a damaged record blocks an exclusion", function(w)
		w.state.active_app_bundle = "com.example.vault"
		w.state.modifier_down_at = { [LETTER_A] = 5 }
		local ok, failure = pcall(w.engine.set_disabled_apps, { { bundleID = "com.example.vault" } })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("settlement remains pending", 1, true) ~= nil, tostring(failure))
		w.state.active_app_bundle = "com.example.other"
		w.type("a")
		helpers.assert_eq({ w.engine.may_persist(), w.stored() }, { false, {} })
		w.state.modifier_down_at = { [COMMAND] = 5 }
		w.engine.set_disabled_apps({})
		w.type("a")
		helpers.assert_eq({ w.engine.may_persist(), w.stored() }, { true, { "a" } })
		w.modifier(COMMAND, {})
		helpers.assert_eq({ #w.presses, #w.holds }, { 0, 0 })
	end)
end)
