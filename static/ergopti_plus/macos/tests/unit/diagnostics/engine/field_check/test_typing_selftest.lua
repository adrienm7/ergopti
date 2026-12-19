--- tests/unit/diagnostics/engine/field_check/test_typing_selftest.lua

--- ==============================================================================
--- MODULE: Field Run Typing Self-Test and Menu Build Probes
--- DESCRIPTION:
--- The automatic key accounting and the timed menu rebuild over scripted ports:
--- 1. the self-test types the fixed sequence into the scratch field only; a
---    field that never had the focus, a focus lost mid-sequence, a tap that
---    missed or doubled a key and a field holding other text each fail their
---    own step, and the previous app must get the focus back;
--- 2. the Karabiner path and the ledger's double count are named as needing
---    physical keys, and the keys are named as tagged synthetic input;
--- 3. a typing that has not settled when the counter stops fails, never passes;
--- 4. the menu rebuild must be accepted, and its duration and slowest rows are
---    named; a menu that does not exist fails;
--- 5. the header pill must stand within a point of the measured menu's middle;
---    an unmeasured content is skipped, a refused or unowned one fails.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_check.field_check", "diagnostics.engine.field_check.checks", "diagnostics.engine.field_check.probes" }

--- Builds scripted ports.
--- @return table ports, table world
local function make_ports()
	local world = {
		typed = { focused = true, posted = 4, text = "wkjx", latency_ms = 420.7, restored = true },
		presses = 4,
		ledger = { 10, 10 },
		reads = 0,
		menu = { ok = true, ms = 612.4, items = 14, slowest = { { id = "llm", ms = 201.33 }, { id = "hotstrings", ms = 120 } } },
		pill = { state = "confirmed", offset = 0.2, menu_w = 311.6 },
	}
	local ports = {
		keystats_facts = function()
			world.reads = world.reads + 1
			return { ledger_drained = world.ledger[world.reads] or 0, credit_source = "legacy" }
		end,
		count_keys = function(seconds, callback)
			world.count_seconds = seconds
			world.finish_count = function()
				local classes = world.classes or { selftest = world.presses, selftest_distinct = world.presses, owned = 0,
					foreign = 0, unreadable = 0, autorepeats = 0 }
				callback({ tap_running = true, presses = world.presses, selftest = classes.selftest,
					selftest_distinct = classes.selftest_distinct, owned = classes.owned, foreign = classes.foreign,
					unreadable = classes.unreadable, autorepeats = classes.autorepeats })
			end
		end,
		scratch_typing = function(keys, callback)
			world.keys = keys
			if not world.unsettled then callback(world.typed) end
			world.finish_count()
		end,
		menu_rebuild = function() return world.menu end,
		menu_pill = function() return world.pill end,
	}
	return ports, world
end

--- Runs one check and returns its steps keyed by id.
--- @param check string Check id.
--- @param ports table Ports.
--- @return table steps, table result
local function run(check, ports)
	local result
	helpers.with_stub_scope(MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["diagnostics.engine.field_check.field_check"] = nil
		package.loaded["diagnostics.engine.field_check.checks"] = nil
		package.loaded["diagnostics.engine.field_check.probes"] = nil
		local Engine = require("diagnostics.engine.field_check.field_check")
		assert(Engine.run(check, ports, function(done) result = done end), "check did not start")
	end)
	helpers.assert_not_nil(result, "the check never finished")
	local steps = {}
	for _, step in ipairs(result.steps) do steps[step.id] = step end
	return steps, result
end

helpers.describe("typing self-test probe", function()
	helpers.it("passes when the scratch field got every key once and the focus came back", function()
		local ports, world = make_ports()
		local steps, result = run("typing_selftest", ports)
		helpers.assert_true(result.passed)
		helpers.assert_eq(table.concat(world.keys), "wkjx")
		helpers.assert_eq(steps.scratch_focus.value, "focused")
		helpers.assert_eq(steps.keys_posted.value, "4")
		helpers.assert_eq(steps.presses_seen.value, "seen_4_of_4")
		helpers.assert_eq(steps.field_text.value, "exact")
		helpers.assert_eq(steps.type_latency_ms.value, "420")
		helpers.assert_eq(steps.ledger_credits.value, "0")
		helpers.assert_eq(steps.karabiner_path.value, "physical_keys_only")
		helpers.assert_eq(steps.double_count.state, "skip")
		helpers.assert_eq(steps.keystats_effect.value, "selftest_never_counted")
	end)

	helpers.it("fails a field that never had the focus, without typing", function()
		local ports, world = make_ports()
		world.typed = { focused = false, posted = 0, aborted = "not_frontmost", restored = true }
		world.presses = 0
		local steps, result = run("typing_selftest", ports)
		helpers.assert_true(not result.passed)
		helpers.assert_eq(steps.scratch_focus.value, "not_frontmost")
		helpers.assert_eq(steps.keys_posted.value, "posted_0_of_4:not_frontmost")
		helpers.assert_eq(steps.presses_seen.state, "fail")
		helpers.assert_eq(steps.field_text.state, "skip")
	end)

	helpers.it("names a focus lost mid-sequence, a missed or doubled key and other text", function()
		local ports, world = make_ports()
		world.typed = { focused = true, posted = 2, aborted = "focus_lost_window_unfocused", text = "wk", restored = true }
		world.presses = 2
		local steps = run("typing_selftest", ports)
		helpers.assert_eq(steps.keys_posted.value, "posted_2_of_4:focus_lost_window_unfocused")
		helpers.assert_eq(steps.field_text.value, "mismatch_2_chars")
		world.typed = { focused = true, posted = 4, text = "wkjx", restored = true }
		world.presses = 8
		world.reads = 0
		steps = run("typing_selftest", ports)
		helpers.assert_eq(steps.presses_seen.value, "seen_8_of_4")
		helpers.assert_eq(steps.presses_seen.state, "fail")
	end)

	helpers.it("(key-count-classes-2026-11-15) names the class of every press and where the field text departs", function()
		local ports, world = make_ports()
		world.typed = { focused = true, posted = 4, text = "wkkjx", restored = true }
		world.presses = 12
		world.classes = { selftest = 12, selftest_distinct = 4, owned = 0, foreign = 0, unreadable = 0, autorepeats = 2 }
		local steps, result = run("typing_selftest", ports)
		helpers.assert_true(not result.passed)
		helpers.assert_eq(steps.presses_seen.value, "seen_12_of_4")
		helpers.assert_eq(steps.presses_seen.state, "fail", "a key delivered three times still fails")
		helpers.assert_eq(steps.key_down_classes.state, "info")
		helpers.assert_eq(steps.key_down_classes.value, "self_12_4:owned_0:foreign_0:unread_0")
		helpers.assert_eq(steps.autorepeats_seen.value, "2")
		helpers.assert_eq(steps.field_text.value, "mismatch_5_chars")
		helpers.assert_eq(steps.field_text_shape.value, "len_5:prefix_2:suffix_2:extra_typed",
			"the doubled k is named by position, never by character")
		world.reads = 0
		world.typed = { focused = true, posted = 4, text = "wkjx", restored = true }
		world.presses = 4
		world.classes = nil
		steps = run("typing_selftest", ports)
		helpers.assert_eq(steps.key_down_classes.value, "self_4_4:owned_0:foreign_0:unread_0")
		helpers.assert_nil(steps.field_text_shape, "an exact field has no shape to name")
		helpers.assert_nil(steps.autorepeats_seen)
	end)

	helpers.it("fails a focus that did not come back and a typing that did not settle", function()
		local ports, world = make_ports()
		world.typed.restored = false
		local steps, result = run("typing_selftest", ports)
		helpers.assert_true(not result.passed)
		helpers.assert_eq(steps.front_restored.state, "fail")
		world.reads = 0
		world.unsettled = true
		steps, result = run("typing_selftest", ports)
		helpers.assert_true(not result.passed)
		helpers.assert_eq(steps.scratch_focus.value, "typing_unsettled")
	end)
end)

helpers.describe("menu build probe", function()
	helpers.it("names the rebuild's duration and its slowest rows", function()
		local ports = make_ports()
		local steps, result = run("menu_build", ports)
		helpers.assert_true(result.passed)
		helpers.assert_eq(steps.menu_rebuild_ms.value, "612")
		helpers.assert_eq(steps.menu_top_items.value, "14")
		helpers.assert_eq(steps.menu_slowest_1.value, "llm:201.3")
		helpers.assert_eq(steps.menu_slowest_2.value, "hotstrings:120.0")
		helpers.assert_nil(steps.menu_slowest_3)
		helpers.assert_eq(steps.menu_layout_slowest.value, "none")
	end)

	helpers.it("(menu-rebuild-2026-10-31) names the costliest keyboard-layout stage of the rebuild", function()
		local ports, world = make_ports()
		world.menu.layout_slowest = { id = "menu_keyboard_layout.number_row", ms = 61.04 }
		local steps = run("menu_build", ports)
		helpers.assert_eq(steps.menu_layout_slowest.state, "info")
		helpers.assert_eq(steps.menu_layout_slowest.value, "number_row:61.0")
	end)

	helpers.it("(menu-pill-centre-2026-12-19) fails a header pill more than a point off the measured middle", function()
		local ports, world = make_ports()
		local steps, result = run("menu_build", ports)
		helpers.assert_true(result.passed)
		helpers.assert_eq(steps.menu_pill_offset.state, "pass")
		helpers.assert_eq(steps.menu_pill_offset.value, "0.2")
		-- The field photo: 46 px at 3.45 px a point, left of the middle.
		world.pill = { state = "confirmed", offset = -13.3, menu_w = 311.6 }
		steps, result = run("menu_build", ports)
		helpers.assert_true(not result.passed)
		helpers.assert_eq(steps.menu_pill_offset.state, "fail")
		helpers.assert_eq(steps.menu_pill_offset.value, "-13.3")
		world.pill = { state = "refused", reason = "no_window_list" }
		steps = run("menu_build", ports)
		helpers.assert_eq(steps.menu_pill_offset.state, "fail")
		helpers.assert_eq(steps.menu_pill_offset.value, "no_window_list")
		world.pill = { state = "pending" }
		steps, result = run("menu_build", ports)
		helpers.assert_true(result.passed)
		helpers.assert_eq(steps.menu_pill_offset.state, "skip")
		world.pill = nil
		steps = run("menu_build", ports)
		helpers.assert_eq(steps.menu_pill_offset.value, "unowned")
	end)

	helpers.it("fails a refused rebuild and a menu that does not exist", function()
		local ports, world = make_ports()
		world.menu.ok = false
		helpers.assert_eq(run("menu_build", ports).menu_rebuild.value, "refused")
		world.menu = nil
		local steps, result = run("menu_build", ports)
		helpers.assert_true(not result.passed)
		helpers.assert_eq(steps.menu_rebuild.value, "menu_absent")
	end)
end)
