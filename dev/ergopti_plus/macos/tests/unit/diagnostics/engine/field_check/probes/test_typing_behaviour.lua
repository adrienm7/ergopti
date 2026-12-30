--- tests/unit/diagnostics/engine/field_check/probes/test_typing_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Probes, Menu and Typing Behaviour
--- DESCRIPTION:
--- Drives the menu, typing, chord and touch frame probes
--- over scripted ports: whole ordered step lists, exact port calls and both
--- sides of every decision.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probes = require("diagnostics.engine.field_check.probes")
local Driver = require("tests.support.diagnostics.probe_driver")
local probe = Driver.probe
local step = Driver.step
local with = Driver.with





-- =============================
-- =============================
-- ======= 1/ Menu build =======
-- =============================
-- =============================

--- @return string|nil pill step as "state|value".
local function pill_step(observation)
	return step("menu_build", {
		menu_rebuild = function() return { ok = true } end,
		menu_pill = function() return observation end,
	}, "menu_pill_offset")
end

helpers.describe("field probes: menu steps", function()
	helpers.it("reads a bare outcome as zeros and three slowest rows at most", function()
		local lines, seen = probe("menu_build", { menu_rebuild = function() return { ok = false } end })
		helpers.assert_eq(lines, {
			"menu_rebuild|fail|refused", "menu_rebuild_ms|info|0", "menu_top_items|info|0",
			"menu_layout_slowest|info|none", "menu_pill_offset|fail|unowned",
		})
		helpers.assert_eq(seen.finished, 1)
		lines = probe("menu_build", { menu_rebuild = function()
			return { ok = true, ms = 5.9, items = 4, layout_slowest = { id = "x.menu_keyboard_layout.y" },
				slowest = { { id = "a", ms = "no" }, { id = "b", ms = "2" }, { id = "c" }, { id = "d", ms = 1 } } }
		end })
		helpers.assert_eq(lines, {
			"menu_rebuild|pass|rebuilt", "menu_rebuild_ms|info|5", "menu_top_items|info|4",
			"menu_slowest_1|info|a:0.0", "menu_slowest_2|info|b:2.0", "menu_slowest_3|info|c:0.0",
			"menu_layout_slowest|info|x.menu_keyboard_layout.y:0.0", "menu_pill_offset|fail|unowned",
		})
	end)

	helpers.it("reports only the absent menu and settles", function()
		local lines, seen = probe("menu_build", { menu_rebuild = function() return nil end })
		helpers.assert_eq(lines, { "menu_rebuild|fail|menu_absent" })
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("allows one point either way and waits for a confirmed number", function()
		helpers.assert_eq(pill_step({ state = "confirmed", offset = 1 }), "pass|1.0")
		helpers.assert_eq(pill_step({ state = "confirmed", offset = -1 }), "pass|-1.0")
		helpers.assert_eq(pill_step({ state = "confirmed", offset = 1.06 }), "fail|1.1")
		helpers.assert_eq(pill_step({ state = "confirmed", offset = -1.06 }), "fail|-1.1")
		helpers.assert_eq(pill_step({ state = "confirmed" }), "skip|awaiting_menu_open")
		helpers.assert_eq(pill_step({ state = "measuring", offset = 0 }), "skip|awaiting_menu_open")
		helpers.assert_eq(pill_step({ state = "stopped", offset = 0 }), "fail|unowned")
		helpers.assert_eq(pill_step({}), "fail|unowned")
		helpers.assert_eq(pill_step("confirmed"), "fail|unowned")
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Typed self-test =======
-- ==================================
-- ==================================

local OBSERVED = { tap_running = true, presses = 4, selftest = 4, selftest_distinct = 3, owned = 2, foreign = 1,
	unreadable = 5, autorepeats = 0 }

--- @param world table typed, observed, before, after.
--- @return table ports
local function selftest_ports(world)
	world.events = {}
	local reads, finish_count = 0, nil
	return {
		keystats_facts = function()
			reads = reads + 1
			world.events[#world.events + 1] = "facts"
			return reads % 2 == 1 and world.before or world.after
		end,
		count_keys = function(seconds, callback)
			world.events[#world.events + 1] = "count " .. seconds
			finish_count = callback
		end,
		scratch_typing = function(keys, callback)
			world.events[#world.events + 1] = "type " .. table.concat(keys)
			if world.typed ~= nil then callback(world.typed) end
			finish_count(world.observed)
		end,
	}
end

--- @return table world
local function selftest_world()
	return { typed = { focused = true, posted = 4, text = "wkjx", restored = true }, observed = with(OBSERVED, {}),
		before = { ledger_drained = 3 }, after = { ledger_drained = 8, credit_source = "tap" } }
end

helpers.describe("field probes: typing self-test steps", function()
	helpers.it("counts before typing and reports every step in order", function()
		local world = selftest_world()
		world.typed.latency_ms = 12.9
		local lines, seen = probe("typing_selftest", selftest_ports(world))
		helpers.assert_eq(world.events, { "facts", "count 6", "type wkjx", "facts" })
		helpers.assert_eq(lines, {
			"scratch_focus|pass|focused", "selftest_gate|pass|admitted", "keys_posted|pass|4", "tap_running|pass|yes",
			"presses_seen|pass|seen_4_of_4", "key_down_classes|info|self_4_3:owned_2:foreign_1:unread_5",
			"field_text|pass|exact", "type_latency_ms|info|12", "ledger_credits|info|5", "source|info|tap",
			"karabiner_path|skip|physical_keys_only", "double_count|skip|physical_keys_only", "front_restored|pass|yes",
			"keystats_effect|info|selftest_never_counted",
		})
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("names a dead tap, nothing posted, an unfocused field and a lost focus back", function()
		local world = selftest_world()
		world.typed = {}
		world.observed = with(OBSERVED, { tap_running = false, autorepeats = 1 })
		world.observed.presses = nil
		world.before, world.after = {}, { credit_source = "none" }
		local lines = probe("typing_selftest", selftest_ports(world))
		helpers.assert_eq(lines, {
			"scratch_focus|fail|not_focused", "keys_posted|fail|posted_0_of_4", "tap_running|fail|no",
			"presses_seen|fail|seen_0_of_0", "key_down_classes|info|self_4_3:owned_2:foreign_1:unread_5",
			"autorepeats_seen|info|1", "field_text|skip|unreadable", "ledger_credits|info|0", "source|info|none",
			"karabiner_path|skip|physical_keys_only", "double_count|skip|physical_keys_only", "front_restored|fail|no",
			"keystats_effect|info|selftest_never_counted",
		})
	end)

	helpers.it("fails an unreadable field after keys were posted and a refused key", function()
		local world = selftest_world()
		world.typed = { focused = true, posted = 1, gate_refusal = "other_window" }
		local _, seen = probe("typing_selftest", selftest_ports(world))
		helpers.assert_eq(seen.values.field_text, "fail|unreadable")
		helpers.assert_eq(seen.values.selftest_gate, "fail|other_window")
		helpers.assert_eq(seen.values.keys_posted, "fail|posted_1_of_4")
		helpers.assert_eq(seen.values.presses_seen, "fail|seen_4_of_1")
		helpers.assert_eq(seen.values.ledger_credits, "info|5")
	end)

	helpers.it("passes one key seen once and fails a field holding other text", function()
		local world = selftest_world()
		world.typed = { focused = true, posted = 1, text = "w", restored = true }
		world.observed.presses = 1
		world.before, world.after = {}, { ledger_drained = 5, credit_source = "tap" }
		local _, seen = probe("typing_selftest", selftest_ports(world))
		helpers.assert_eq(seen.values.presses_seen, "pass|seen_1_of_1")
		helpers.assert_eq(seen.values.field_text, "fail|mismatch_1_chars")
		helpers.assert_eq(seen.values.field_text_shape, "info|len_1:prefix_1:suffix_0")
		helpers.assert_eq(seen.values.ledger_credits, "info|5")
	end)

	helpers.it("reads an extra punctuation byte literally, not as a pattern", function()
		helpers.assert_eq(Probes.text_shape("ab", "a.b", "ab"), "len_3:prefix_1:suffix_1:extra_other")
		helpers.assert_eq(Probes.text_shape("ab", "aZb", "ab"), "len_3:prefix_1:suffix_1:extra_other")
	end)

	helpers.it("never counts a negative ledger difference", function()
		local world = selftest_world()
		world.before, world.after = { ledger_drained = 9 }, { ledger_drained = 2, credit_source = "tap" }
		helpers.assert_eq(step("typing_selftest", selftest_ports(world), "ledger_credits"), "info|0")
	end)

	helpers.it("fails only the focus step when the typing has not settled", function()
		local world = selftest_world()
		world.typed = nil
		local lines, seen = probe("typing_selftest", selftest_ports(world))
		helpers.assert_eq(lines, { "scratch_focus|fail|typing_unsettled" })
		helpers.assert_eq(seen.finished, 1)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Chord and gestures =======
-- =====================================
-- =====================================

--- Chord helper.
local function chord(facts)
	local lines, seen = probe("capslock_chord", { capslock_chord_facts = function() return facts end })
	helpers.assert_eq(seen.finished, 1)
	return lines
end

helpers.describe("field probes: chord and touch frame steps", function()
	helpers.it("judges the chord from the action, the binding and the counts", function()
		helpers.assert_eq(chord({ presses = 0, deliveries = 2 }), {
			"capslock_slot_action|info|none", "capslock_slot_bound|skip|unassigned",
			"capslock_chord_presses|info|0", "capslock_chord_delivered|skip|not_pressed",
		})
		helpers.assert_eq(chord({ presses = 1, deliveries = 1 })[4], "capslock_chord_delivered|pass|delivered:1")
		helpers.assert_eq(chord({ action = "a", presses = 1, deliveries = 0 }), {
			"capslock_slot_action|info|a", "capslock_slot_bound|fail|no", "capslock_chord_presses|info|1",
			"capslock_chord_delivered|skip|slot_inactive",
		})
		helpers.assert_eq(chord({ bound = true, presses = 1, deliveries = 0 })[4],
			"capslock_chord_delivered|skip|slot_inactive")
		helpers.assert_eq(chord({ action = "a", bound = true, presses = 1, deliveries = 0 }), {
			"capslock_slot_action|info|a", "capslock_slot_bound|pass|yes", "capslock_chord_presses|info|1",
			"capslock_chord_delivered|fail|never_delivered",
		})
	end)

	helpers.it("reads equal counts of stamped and unstamped frames as touched", function()
		local ports = { gesture_frame_counts = function() return { stamped = 2, unstamped = 2 } end }
		helpers.assert_eq(step("gesture_frames", ports, "gesture_frames_stamped"), "fail|unstamped:2")
	end)

	helpers.it("settles on every touch frame outcome", function()
		local function frames(counts)
			local lines, seen = probe("gesture_frames", { gesture_frame_counts = function() return counts end })
			helpers.assert_eq(seen.finished, 1)
			return lines
		end
		helpers.assert_eq(frames({ stamped = 0, unstamped = 0 }),
			{ "gesture_frames_stamped|skip|no_touch", "gesture_frame_spacing_ms|skip|no_touch" })
		helpers.assert_eq(frames({ stamped = 0, unstamped = 2 }),
			{ "gesture_frames_stamped|fail|unstamped:2", "gesture_frame_spacing_ms|info|single_frame" })
		helpers.assert_eq(frames({ stamped = 1, unstamped = 0, mean_spacing_ms = 7.96 }),
			{ "gesture_frames_stamped|pass|1", "gesture_frame_spacing_ms|info|8.0" })
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Typed steps =======
-- ==============================
-- ==============================

--- Runs the hotstring probe with the given scratch outcome.
--- @return table lines, table seen, table call
local function hotstring(outcome)
	local call = {}
	local lines, seen = probe("hotstring_roundtrip", {
		hotstring_candidates = function()
			return { candidates = { { trigger = "ab", expansion = "XY" } }, space_terminates = true }
		end,
		scratch_typing = function(keys, callback, options)
			call.keys, call.options = keys, options
			callback(outcome)
		end,
	})
	return lines, seen, call
end

--- Runs the prediction probe.
--- @return table lines, table seen, table call
local function prediction(facts, outcome)
	local call = {}
	local lines, seen = probe("prediction_tooltip", {
		prediction_readiness = function(callback) callback(facts) end,
		scratch_typing = function(keys, callback, options)
			call.keys, call.options = keys, options
			callback(outcome)
		end,
	})
	return lines, seen, call
end

helpers.describe("field probes: typed steps", function()
	helpers.it("reports the hotstring round-trip in order with its bounds", function()
		local lines, seen, call = hotstring({ focused = true, posted = 4, text = " XY ", effect_ms = 3.7,
			restored = true })
		helpers.assert_eq(lines, {
			"hotstring_trigger|pass|candidates_1", "hotstring_trigger_chars|info|2", "space_consumed|info|no",
			"scratch_focus|pass|focused", "selftest_gate|pass|admitted", "keys_posted|pass|4",
			"hotstring_expanded|pass|exact", "terminator_to_text_ms|info|3", "front_restored|pass|yes",
		})
		helpers.assert_eq(call.keys, { "space", "a", "b", "space" })
		helpers.assert_eq(call.options, { bound_seconds = 15, wait_seconds = 3, until_text = " XY " })
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("names an incomplete typing and an unreadable or lost field", function()
		local lines = hotstring({ aborted = "gone", text = " ab " })
		helpers.assert_eq(lines, {
			"hotstring_trigger|pass|candidates_1", "hotstring_trigger_chars|info|2", "space_consumed|info|no",
			"scratch_focus|fail|gone", "keys_posted|fail|posted_0_of_4:gone",
			"hotstring_expanded|fail|typing_incomplete", "front_restored|fail|no",
		})
		local _, seen = hotstring({ focused = false, aborted = "skipped_by_person" })
		helpers.assert_eq(seen.values.hotstring_expanded, "fail|unreadable")
		helpers.assert_eq(seen.values.scratch_skipped, "skip|skipped_by_person")
		helpers.assert_eq(seen.values.keys_posted, "fail|posted_0_of_4:skipped_by_person")
		_, seen = hotstring({})
		helpers.assert_eq(seen.values.scratch_focus, "fail|not_focused")
		helpers.assert_eq(seen.values.keys_posted, "fail|posted_0_of_4")
		helpers.assert_nil(seen.values.scratch_skipped)
	end)

	helpers.it("counts the trigger's Space among the typed bytes of a mismatch", function()
		local _, seen = hotstring({ focused = true, posted = 4, text = " XY  " })
		helpers.assert_eq(seen.values.hotstring_text_shape, "info|len_5:prefix_4:suffix_0:extra_typed")
		_, seen = hotstring({ focused = true, posted = 4, text = " XYa " })
		helpers.assert_eq(seen.values.hotstring_text_shape, "info|len_5:prefix_3:suffix_1:extra_typed")
	end)

	helpers.it("settles once on each unmet hotstring assumption", function()
		local candidates = { { trigger = "ab", expansion = "XY" } }
		for _, facts in ipairs({ false, {}, { candidates = candidates } }) do
			local ports = { hotstring_candidates = function() return facts or nil end }
			local lines, seen = probe("hotstring_roundtrip", ports)
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq(seen.finished, 1)
		end
	end)

	helpers.it("skips a skipped field, fails an empty one and names a foreign byte", function()
		local _, seen = hotstring({ focused = true, posted = 1, text = " ", aborted = "skipped_by_person" })
		helpers.assert_eq(seen.values.hotstring_expanded, "skip|skipped_by_person")
		_, seen = hotstring({ focused = true, posted = 4, text = "" })
		helpers.assert_eq(seen.values.hotstring_expanded, "fail|field_empty")
		_, seen = hotstring({ focused = true, posted = 4, text = " XYZ " })
		helpers.assert_eq(seen.values.hotstring_text_shape, "info|len_5:prefix_3:suffix_1:extra_other")
	end)

	helpers.it("types the prediction text with its bounds and reports in order", function()
		local facts = { enabled = true, installed = true, backend = "mlx" }
		local lines, seen, call = prediction(facts, { focused = true, posted = 20, effect_ms = 9.9, restored = true })
		helpers.assert_eq(lines, {
			"prediction_backend|info|mlx", "prediction_ready|pass|installed_model", "scratch_focus|pass|focused",
			"selftest_gate|pass|admitted", "keys_posted|pass|20", "prediction_shown|pass|shown",
			"keystroke_to_tooltip_ms|info|9", "front_restored|pass|yes",
		})
		helpers.assert_eq(table.concat(call.keys, ","),
			"l,e,space,c,h,a,t,space,d,o,r,t,space,s,u,r,space,l,e,space")
		helpers.assert_eq(call.options, { bound_seconds = 60, wait_seconds = 45, until_prediction = true })
		helpers.assert_eq(seen.finished, 1)
	end)
end)

helpers.describe("field probes: typed steps, part 2", function()
	helpers.it("names a prediction typing cut short and an unknown backend", function()
		local facts = { enabled = true, installed = true, backend = "ollama" }
		local lines = prediction(facts, { focused = true, posted = 19 })
		helpers.assert_eq({ lines[5], lines[6], lines[7] }, {
			"keys_posted|fail|posted_19_of_20", "prediction_shown|fail|typing_incomplete", "front_restored|fail|no",
		})
		for _, case in ipairs({
			{ { enabled = false }, "info|unknown", "skip|llm_disabled" },
			{ { enabled = true }, "info|unknown", "skip|remote_backend" },
			{ { enabled = true, backend = "mlx" }, "info|mlx", "fail|no_installed_model" },
		}) do
			local early, seen = prediction(case[1], nil)
			helpers.assert_eq(early, { "prediction_backend|" .. case[2], "prediction_ready|" .. case[3] })
			helpers.assert_eq(seen.finished, 1)
		end
	end)
end)
